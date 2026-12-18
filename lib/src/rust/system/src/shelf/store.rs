use super::model::State;
use serde::{Deserialize, Serialize};
use std::fs::{self, DirBuilder, OpenOptions};
use std::io::{self, Read, Write};
use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt};
use std::path::{Path, PathBuf};

// Fifty texts of 256 KiB, when JSON escapes every byte.
const READ_LIMIT: u64 = 96 * 1024 * 1024;

#[derive(Serialize, Deserialize)]
struct Stored<T> {
    version: u32,
    #[serde(flatten)]
    state: T,
}

pub(super) fn path() -> Option<PathBuf> {
    let absolute = |name| {
        std::env::var_os(name)
            .map(PathBuf::from)
            .filter(|path| path.is_absolute())
    };
    Some(
        absolute("XDG_STATE_HOME")
            .or_else(|| absolute("HOME").map(|home| home.join(".local/state")))?
            .join("remya/bar/shelf.json"),
    )
}

pub(super) fn load(path: &Path) -> State {
    match read(path) {
        Ok(state) => state,
        Err(error) if error.kind() == io::ErrorKind::NotFound => State::default(),
        Err(error) => {
            eprintln!("Bar shelf: cannot read {}: {error}", path.display());
            if (error.kind() == io::ErrorKind::InvalidData
                || error.raw_os_error() == Some(libc::ELOOP))
                && let Err(error) = fs::rename(path, path.with_extension("json.invalid"))
            {
                eprintln!("Bar shelf: cannot rename {}: {error}", path.display());
            }
            State::default()
        }
    }
}

fn read(path: &Path) -> io::Result<State> {
    let file = OpenOptions::new()
        .read(true)
        .custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK)
        .open(path)?;
    let invalid = || io::Error::new(io::ErrorKind::InvalidData, "Invalid shelf state");
    if !file.metadata()?.is_file() {
        return Err(invalid());
    }
    let mut bytes = Vec::new();
    file.take(READ_LIMIT + 1).read_to_end(&mut bytes)?;
    if bytes.len() as u64 > READ_LIMIT {
        return Err(invalid());
    }
    let stored: Stored<State> = serde_json::from_slice(&bytes)
        .map_err(|error| io::Error::new(io::ErrorKind::InvalidData, error))?;
    if stored.version != 1 || !stored.state.valid() {
        return Err(invalid());
    }
    Ok(stored.state)
}

pub(super) fn save(path: &Path, state: &State) -> io::Result<()> {
    let stored = Stored { version: 1, state };
    let bytes = serde_json::to_vec(&stored)?;
    if bytes.len() as u64 > READ_LIMIT {
        return Err(io::Error::new(
            io::ErrorKind::InvalidData,
            "Shelf state exceeds 96 MiB",
        ));
    }
    let directory = path.parent().expect("shelf store has a parent");
    DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(directory)?;
    let mut file = tempfile::NamedTempFile::new_in(directory)?;
    file.write_all(&bytes)?;
    file.as_file().sync_all()?;
    file.persist(path)?;
    sweep_images(path, state);
    Ok(())
}

/// Pasted images have no other copy, so the shelf owns these files.
fn images(path: &Path) -> PathBuf {
    path.with_file_name("shelf-images")
}

pub(super) fn save_image(path: &Path, bytes: &[u8], extension: &str) -> io::Result<PathBuf> {
    let directory = images(path);
    DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(&directory)?;
    let name = chrono::Local::now().format("Pasted %Y-%m-%d %H.%M.%S%.3f");
    let image = directory.join(format!("{name}.{extension}"));
    let mut file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(&image)?;
    if let Err(error) = file.write_all(bytes).and_then(|()| file.sync_all()) {
        let _ = fs::remove_file(&image);
        return Err(error);
    }
    Ok(image)
}

/// Deletes pasted images that left the shelf and cannot be restored by undo.
fn sweep_images(path: &Path, state: &State) {
    let Ok(entries) = fs::read_dir(images(path)) else {
        return;
    };
    for image in entries.flatten().map(|entry| entry.path()) {
        if !state.references(&image)
            && let Err(error) = fs::remove_file(&image)
        {
            eprintln!("Bar shelf: cannot delete {}: {error}", image.display());
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs::File;
    use std::os::unix::fs::PermissionsExt;

    #[test]
    fn round_trip_keeps_ids_but_not_undo() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("bar/shelf.json");
        let mut state = State::default();
        let gone = state.add_text("gone".into(), 10).unwrap();
        let kept = state.add_text("kept".into(), 20).unwrap();
        state.keep(kept, true).unwrap();
        use std::os::unix::ffi::OsStringExt;
        let non_utf8 = std::ffi::OsString::from_vec(b"/file-\xff".to_vec());
        let file = state
            .add_file(
                non_utf8.into(),
                super::super::model::Meta {
                    dev: 1,
                    ino: 2,
                    size: 3,
                    mtime_ms: 4,
                    directory: false,
                },
                false,
                25,
            )
            .unwrap();
        state.remove(&[gone]);
        save(&path, &state).unwrap();

        let mode = |path: &Path| fs::metadata(path).unwrap().permissions().mode() & 0o777;
        assert_eq!(mode(path.parent().unwrap()), 0o700);
        assert_eq!(mode(&path), 0o600);
        let mut loaded = load(&path);
        assert_eq!(loaded.items, state.items);
        assert!(!loaded.can_undo());
        assert_eq!(loaded.add_text("new".into(), 30).unwrap(), file + 1);
    }

    #[test]
    fn pasted_images_stay_until_undo_cannot_restore_them() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("bar/shelf.json");
        let image = save_image(&path, b"png", "png").unwrap();
        assert_eq!(fs::read(&image).unwrap(), b"png");
        let mode = |path: &Path| fs::metadata(path).unwrap().permissions().mode() & 0o777;
        assert_eq!(mode(image.parent().unwrap()), 0o700);
        assert_eq!(mode(&image), 0o600);
        let outside = dir.path().join("bar/outside.png");
        fs::write(&outside, "png").unwrap();

        let mut state = State::default();
        let meta = super::super::stat(&image).unwrap();
        let id = state.add_file(image.clone(), meta, false, 0).unwrap();
        save(&path, &state).unwrap();
        state.remove(&[id]);
        save(&path, &state).unwrap();
        assert!(image.exists());
        save(&path, &State::default()).unwrap();
        assert!(!image.exists() && outside.exists());
    }

    #[test]
    fn quarantines_malformed_unsupported_and_oversized_state() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("shelf.json");
        let invalid = path.with_extension("json.invalid");
        for contents in [
            "broken",
            r#"{"version":2,"next_id":1,"items":[]}"#,
            r#"{"version":1,"next_id":0,"items":[]}"#,
        ] {
            fs::write(&path, contents).unwrap();
            assert!(load(&path).items.is_empty());
            assert!(!path.exists());
            assert_eq!(fs::read_to_string(&invalid).unwrap(), contents);
        }
        File::create(&path)
            .unwrap()
            .set_len(READ_LIMIT + 1)
            .unwrap();
        assert!(load(&path).items.is_empty());
        assert_eq!(fs::metadata(invalid).unwrap().len(), READ_LIMIT + 1);
    }
}
