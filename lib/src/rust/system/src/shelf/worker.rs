use super::model::Kind;
use super::selected;
use crate::api::ShelfThumbnail;
use std::fs::{File, OpenOptions};
use std::io::{Read, Seek};
use std::os::unix::fs::OpenOptionsExt;
use std::path::Path;
use std::process::Stdio;
use std::time::Duration;
use tokio::io::AsyncReadExt;
use tokio::process::Command;
use tokio::sync::Semaphore;
use tokio::task::spawn_blocking;

const TEXT_BYTES: usize = 8 * 1024;
const IMAGE_BYTES: usize = 512 * 1024;
const NO_PREVIEW: &str = "No preview";

#[unsafe(no_mangle)]
pub extern "C" fn remya_bar_preview_image() -> i32 {
    remya_preview::image_worker(512)
}

pub(crate) async fn thumbnail(id: u32) -> Result<ShelfThumbnail, String> {
    static WORKERS: Semaphore = Semaphore::const_new(2);
    let item = selected(&[id]).await?.remove(0);
    let Kind::File { path, .. } = item.kind else {
        return Err(NO_PREVIEW.into());
    };
    let _permit = WORKERS.acquire().await.map_err(|error| error.to_string())?;
    let file = spawn_blocking(move || image_file(&path))
        .await
        .ok()
        .flatten()
        .ok_or(NO_PREVIEW)?;
    let worker = std::env::current_exe().map_err(|error| error.to_string())?;
    tokio::time::timeout(Duration::from_secs(5), async {
        let mut child = Command::new(worker)
            .arg("--preview-image")
            .stdin(Stdio::from(file))
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .kill_on_drop(true)
            .spawn()
            .map_err(|error| error.to_string())?;
        let mut bytes = Vec::new();
        child
            .stdout
            .take()
            .expect("piped stdout")
            .take((IMAGE_BYTES + 1) as u64)
            .read_to_end(&mut bytes)
            .await
            .map_err(|error| error.to_string())?;
        if !(9..=IMAGE_BYTES).contains(&bytes.len())
            || !child
                .wait()
                .await
                .map_err(|error| error.to_string())?
                .success()
        {
            return Err(NO_PREVIEW.into());
        }
        let width = u32::from_be_bytes(bytes[..4].try_into().unwrap());
        let height = u32::from_be_bytes(bytes[4..8].try_into().unwrap());
        let png = bytes.split_off(8);
        if width == 0 || height == 0 || !png.starts_with(b"\x89PNG\r\n\x1a\n") {
            return Err(NO_PREVIEW.into());
        }
        Ok(ShelfThumbnail { width, height, png })
    })
    .await
    .map_err(|_| "Image preview timed out".to_string())?
}

fn regular_file(path: &Path, limit: u64, flags: i32) -> Option<File> {
    let file = OpenOptions::new()
        .read(true)
        .custom_flags(libc::O_NONBLOCK | flags)
        .open(path)
        .ok()?;
    let meta = file.metadata().ok()?;
    (meta.is_file() && meta.len() <= limit).then_some(file)
}

fn image_file(path: &Path) -> Option<File> {
    let mut file = regular_file(path, 50 * 1024 * 1024, libc::O_NOFOLLOW)?;
    let mut header = [0; 12];
    file.read_exact(&mut header).ok()?;
    let supported = header.starts_with(b"\x89PNG\r\n\x1a\n")
        || header.starts_with(b"\xff\xd8\xff")
        || (&header[..4] == b"RIFF" && &header[8..] == b"WEBP");
    if !supported {
        return None;
    }
    file.rewind().ok()?;
    Some(file)
}

pub(crate) async fn text_preview(id: u32) -> Result<String, String> {
    let item = selected(&[id]).await?.remove(0);
    match item.kind {
        Kind::Text { text } => Ok(text_prefix(&text)),
        Kind::File { path, .. } => spawn_blocking(move || read_text(&path))
            .await
            .ok()
            .flatten()
            .ok_or_else(|| NO_PREVIEW.into()),
    }
}

fn read_text(path: &Path) -> Option<String> {
    let file = regular_file(path, 10 * 1024 * 1024, 0)?;
    let mut bytes = Vec::new();
    file.take((TEXT_BYTES + 1) as u64)
        .read_to_end(&mut bytes)
        .ok()?;
    let truncated = bytes.len() > TEXT_BYTES;
    bytes.truncate(TEXT_BYTES);
    if bytes.contains(&0) {
        return None;
    }
    let text = match std::str::from_utf8(&bytes) {
        Ok(text) => text,
        Err(error) if truncated && error.error_len().is_none() => {
            std::str::from_utf8(&bytes[..error.valid_up_to()]).ok()?
        }
        Err(_) => return None,
    };
    Some(text_prefix(text))
}

fn text_prefix(text: &str) -> String {
    let mut end = text.len().min(TEXT_BYTES);
    while !text.is_char_boundary(end) {
        end -= 1;
    }
    text[..end].lines().take(16).collect::<Vec<_>>().join("\n")
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;

    #[test]
    fn previews_limit_lines_and_bytes() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("text");
        let text = (1..=20)
            .map(|line| line.to_string())
            .collect::<Vec<_>>()
            .join("\n");
        fs::write(&path, &text).unwrap();
        let expected = (1..=16)
            .map(|line| line.to_string())
            .collect::<Vec<_>>()
            .join("\n");
        assert_eq!(read_text(&path), Some(expected.clone()));
        assert_eq!(text_prefix(&text), expected);

        let prefix = "x".repeat(TEXT_BYTES - 1);
        let text = format!("{prefix}例");
        fs::write(&path, &text).unwrap();
        assert_eq!(read_text(&path), Some(prefix.clone()));
        assert_eq!(text_prefix(&text), prefix);
    }

    #[test]
    fn refuses_invalid_utf8_nul_and_large_files() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("text");
        for data in [b"abc\0def".as_slice(), b"abc\xff", b"abc\xe4"] {
            fs::write(&path, data).unwrap();
            assert!(read_text(&path).is_none());
        }
        assert!(read_text(dir.path()).is_none());
        File::create(&path)
            .unwrap()
            .set_len(10 * 1024 * 1024 + 1)
            .unwrap();
        assert!(read_text(&path).is_none());
    }
}
