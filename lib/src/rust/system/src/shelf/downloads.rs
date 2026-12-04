//! Watches the download directory for finished files.

use std::collections::HashMap;
use std::ffi::{CStr, CString, OsStr, OsString};
use std::io::{self, Read};
use std::os::fd::{AsRawFd, FromRawFd};
use std::os::unix::ffi::OsStrExt;
use std::path::{Path, PathBuf};
use std::time::Duration;
use std::{env, fs, mem};
use tokio::io::Interest;
use tokio::io::unix::AsyncFd;
use tokio::sync::mpsc;
use tokio::task::AbortHandle;
use tokio::time::{Instant, timeout_at};

const SETTLE_TIME: Duration = Duration::from_millis(500);
const BURST_WINDOW: Duration = Duration::from_secs(2);
const BURST_LIMIT: usize = 20;

#[derive(Debug, PartialEq)]
pub(super) enum Change {
    Added(PathBuf),
    Gone(PathBuf),
}

/// Stops watching when dropped.
pub(super) struct Watcher(AbortHandle);

impl Drop for Watcher {
    fn drop(&mut self) {
        self.0.abort();
    }
}

pub(super) fn watch(directory: PathBuf, changes: mpsc::Sender<Change>) -> Result<Watcher, String> {
    let inotify = open_watch(&directory)
        .map_err(|error| format!("Watch downloads at {}: {error}", directory.display()))?;
    let task = tokio::spawn(run(inotify, directory, changes));
    Ok(Watcher(task.abort_handle()))
}

pub(super) fn directory() -> Option<PathBuf> {
    let home = PathBuf::from(env::var_os("HOME")?);
    if !home.is_absolute() {
        return None;
    }
    let config = env::var_os("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .filter(|path| path.is_absolute())
        .unwrap_or_else(|| home.join(".config"));
    match fs::read_to_string(config.join("user-dirs.dirs")) {
        Ok(contents) => parse_directory(&home, &contents),
        Err(error) if error.kind() == io::ErrorKind::NotFound => parse_directory(&home, ""),
        Err(_) => None,
    }
}

fn parse_directory(home: &Path, contents: &str) -> Option<PathBuf> {
    let path = contents
        .lines()
        .find_map(|line| {
            let value = line.trim().strip_prefix("XDG_DOWNLOAD_DIR=")?;
            let value = value.strip_prefix('"')?.strip_suffix('"')?;
            if let Some(relative) = value.strip_prefix("$HOME/") {
                return Some(home.join(relative.trim_start_matches('/')));
            }
            Path::new(value).is_absolute().then(|| PathBuf::from(value))
        })
        .unwrap_or_else(|| home.join("Downloads"));
    (path != home).then_some(path)
}

#[derive(Default)]
struct Settler {
    pending: HashMap<OsString, Instant>,
    recent: HashMap<OsString, Instant>,
    last_suppressed: Option<Instant>,
}

impl Settler {
    fn event(&mut self, now: Instant, mask: u32, name: &OsStr) -> bool {
        if mask & libc::IN_ISDIR != 0 || ignored_name(name) {
            return false;
        }
        if mask & (libc::IN_MOVED_FROM | libc::IN_DELETE) != 0 {
            self.pending.remove(name);
            return true;
        }
        if mask & (libc::IN_CLOSE_WRITE | libc::IN_MOVED_TO) != 0 {
            self.candidate(now, name);
        }
        false
    }

    fn candidate(&mut self, now: Instant, name: &OsStr) {
        if self
            .last_suppressed
            .is_some_and(|last| now - last < BURST_WINDOW)
        {
            self.last_suppressed = Some(now);
            return;
        }
        self.last_suppressed = None;
        self.recent.retain(|_, seen| now - *seen < BURST_WINDOW);
        self.recent.insert(name.to_owned(), now);
        if self.recent.len() > BURST_LIMIT {
            self.pending.clear();
            self.recent.clear();
            self.last_suppressed = Some(now);
        } else {
            self.pending.insert(name.to_owned(), now + SETTLE_TIME);
        }
    }

    fn deadline(&self) -> Option<Instant> {
        self.pending.values().copied().min()
    }

    fn ready(&mut self, now: Instant) -> impl Iterator<Item = OsString> + '_ {
        self.pending
            .extract_if(move |_, deadline| *deadline <= now)
            .map(|(name, _)| name)
    }
}

fn ignored_name(name: &OsStr) -> bool {
    let name = name.as_bytes();
    name.starts_with(b".")
        || name.ends_with(b"~")
        || [
            ".part",
            ".crdownload",
            ".tmp",
            ".download",
            ".partial",
            ".opdownload",
        ]
        .iter()
        .any(|suffix| {
            name.len() >= suffix.len()
                && name[name.len() - suffix.len()..].eq_ignore_ascii_case(suffix.as_bytes())
        })
}

fn open_watch(directory: &Path) -> io::Result<AsyncFd<fs::File>> {
    let directory = CString::new(directory.as_os_str().as_bytes())?;
    // Take ownership before adding the watch so any setup error closes the descriptor.
    let fd = unsafe { libc::inotify_init1(libc::IN_NONBLOCK | libc::IN_CLOEXEC) };
    if fd < 0 {
        return Err(io::Error::last_os_error());
    }
    let file = unsafe { fs::File::from_raw_fd(fd) };
    let mask = libc::IN_CLOSE_WRITE
        | libc::IN_MOVED_TO
        | libc::IN_MOVED_FROM
        | libc::IN_DELETE
        | libc::IN_ONLYDIR
        | libc::IN_EXCL_UNLINK;
    if unsafe { libc::inotify_add_watch(file.as_raw_fd(), directory.as_ptr(), mask) } < 0 {
        return Err(io::Error::last_os_error());
    }
    // The File owns the descriptor for the lifetime of the AsyncFd.
    Ok(unsafe { AsyncFd::register_with_interest(file, Interest::READABLE)? })
}

async fn read_events(inotify: &AsyncFd<fs::File>, buffer: &mut [u8]) -> io::Result<usize> {
    loop {
        let mut ready = inotify.readable().await?;
        match ready.try_io(|inner| inner.get_ref().read(buffer)) {
            Ok(Err(error)) if error.kind() == io::ErrorKind::Interrupted => continue,
            Ok(result) => return result,
            Err(_) => continue,
        }
    }
}

async fn run(inotify: AsyncFd<fs::File>, directory: PathBuf, changes: mpsc::Sender<Change>) {
    let mut settler = Settler::default();
    let mut buffer = [0u8; 4096];
    loop {
        for name in settler.ready(Instant::now()) {
            let path = directory.join(name);
            if fs::symlink_metadata(&path).is_ok_and(|meta| meta.is_file() && meta.len() > 0)
                && changes.send(Change::Added(path)).await.is_err()
            {
                return;
            }
        }

        let read = read_events(&inotify, &mut buffer);
        let result = match settler.deadline() {
            Some(deadline) => match timeout_at(deadline, read).await {
                Ok(result) => result,
                Err(_) => continue,
            },
            None => read.await,
        };
        let size = match result {
            Ok(size) => size,
            Err(error) => {
                eprintln!("Watch downloads at {}: {error}", directory.display());
                return;
            }
        };
        let mut events = &buffer[..size];
        while !events.is_empty() {
            let (header, names) = events.split_at(mem::size_of::<libc::inotify_event>());
            // The kernel returns whole records, but a byte buffer has no alignment guarantee.
            let event = unsafe {
                header
                    .as_ptr()
                    .cast::<libc::inotify_event>()
                    .read_unaligned()
            };
            if event.mask & libc::IN_IGNORED != 0 {
                eprintln!("Downloads watch removed at {}", directory.display());
                return;
            }
            let (name, rest) = names.split_at(event.len as usize);
            events = rest;
            if let Ok(name) = CStr::from_bytes_until_nul(name) {
                let name = OsStr::from_bytes(name.to_bytes());
                if settler.event(Instant::now(), event.mask, name)
                    && changes
                        .send(Change::Gone(directory.join(name)))
                        .await
                        .is_err()
                {
                    return;
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_download_directory() {
        let home = Path::new("/home/user");
        for (contents, expected) in [
            ("", Some("/home/user/Downloads")),
            (
                "XDG_DESKTOP_DIR=\"$HOME/Desktop\"",
                Some("/home/user/Downloads"),
            ),
            (
                "XDG_DOWNLOAD_DIR=\"relative\"",
                Some("/home/user/Downloads"),
            ),
            ("XDG_DOWNLOAD_DIR=/unquoted", Some("/home/user/Downloads")),
            (
                "XDG_DOWNLOAD_DIR=\"$HOME/My Downloads\"",
                Some("/home/user/My Downloads"),
            ),
            (
                "XDG_DOWNLOAD_DIR=\"/mnt/$HOME/downloads\"",
                Some("/mnt/$HOME/downloads"),
            ),
            ("XDG_DOWNLOAD_DIR=\"$HOME/\"", None),
            ("XDG_DOWNLOAD_DIR=\"/home/user\"", None),
        ] {
            assert_eq!(parse_directory(home, contents), expected.map(PathBuf::from));
        }
    }

    #[test]
    fn settles_only_eligible_names_and_restarts_or_cancels_timers() {
        let mut settler = Settler::default();
        let start = Instant::now();
        for name in [
            ".hidden",
            "file.PART",
            "file.CrDoWnLoAd",
            "file.tmp",
            "file.download",
            "file.partial",
            "file.opdownload",
            "file~",
        ] {
            assert!(!settler.event(start, libc::IN_CLOSE_WRITE, name.as_ref()));
        }
        assert!(!settler.event(start, libc::IN_MOVED_TO | libc::IN_ISDIR, "folder".as_ref()));
        assert_eq!(settler.deadline(), None);

        let name = OsStr::new("file.pdf");
        settler.event(start, libc::IN_CLOSE_WRITE, name);
        let restart = start + Duration::from_millis(300);
        settler.event(restart, libc::IN_MOVED_TO, name);
        assert_eq!(settler.deadline(), Some(restart + SETTLE_TIME));
        assert_eq!(settler.ready(start + SETTLE_TIME).next(), None);
        assert_eq!(
            settler.ready(restart + SETTLE_TIME).next().as_deref(),
            Some(name)
        );
        assert_eq!(settler.deadline(), None);

        for removal in [libc::IN_MOVED_FROM, libc::IN_DELETE] {
            settler.event(restart, libc::IN_MOVED_TO, name);
            assert!(settler.event(restart, removal, name));
            assert_eq!(settler.deadline(), None);
        }
    }

    #[test]
    fn suppresses_bursts_until_candidates_have_been_quiet_for_two_seconds() {
        let mut settler = Settler::default();
        let start = Instant::now();
        let close = libc::IN_CLOSE_WRITE;
        for index in 0..BURST_LIMIT {
            settler.event(start, close, index.to_string().as_ref());
        }
        let next = start + Duration::from_secs(1);
        settler.event(next, close, "0".as_ref());
        assert!(settler.deadline().is_some());
        settler.event(next, close, "overflow".as_ref());
        assert_eq!(settler.deadline(), None);

        let suppressed = next + Duration::from_secs(1);
        assert!(settler.event(suppressed, libc::IN_DELETE, "0".as_ref()));
        settler.event(suppressed, close, "another".as_ref());
        assert_eq!(settler.deadline(), None);
        settler.event(suppressed + BURST_WINDOW, close, "resumed".as_ref());
        assert_eq!(
            settler.deadline(),
            Some(suppressed + BURST_WINDOW + SETTLE_TIME)
        );
    }

    #[test]
    fn watches_real_download_directory() {
        tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .unwrap()
            .block_on(async {
                tokio::time::timeout(Duration::from_millis(2500), async {
                    let directory = tempfile::tempdir().unwrap();
                    let (send, mut receive) = mpsc::channel(8);
                    assert!(watch(directory.path().join("missing"), send.clone()).is_err());
                    let watcher = watch(directory.path().into(), send.clone()).unwrap();

                    let empty = directory.path().join("empty");
                    fs::write(&empty, b"").unwrap();
                    assert!(watch(empty, send).is_err());

                    let plain = directory.path().join("plain.txt");
                    fs::write(&plain, b"finished").unwrap();
                    let link = directory.path().join(".link");
                    std::os::unix::fs::symlink(&plain, &link).unwrap();
                    fs::rename(link, directory.path().join("link")).unwrap();
                    assert_eq!(receive.recv().await, Some(Change::Added(plain)));

                    let partial = directory.path().join("x.crdownload");
                    let finished = directory.path().join("x.pdf");
                    fs::write(&partial, b"finished").unwrap();
                    fs::rename(partial, &finished).unwrap();
                    assert_eq!(receive.recv().await, Some(Change::Added(finished.clone())));

                    fs::remove_file(&finished).unwrap();
                    assert_eq!(receive.recv().await, Some(Change::Gone(finished)));

                    drop(watcher);
                    assert_eq!(receive.recv().await, None);

                    let removed = tempfile::tempdir().unwrap();
                    let (send, mut receive) = mpsc::channel(1);
                    let _watcher = watch(removed.path().into(), send).unwrap();
                    removed.close().unwrap();
                    assert_eq!(receive.recv().await, None);
                })
                .await
                .unwrap();
            });
    }
}
