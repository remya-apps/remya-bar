use super::model::{Kind, TEXT_LIMIT, validate_text};
use super::{selected, stage_files, used};
use std::ffi::OsString;
use std::io;
use std::os::unix::ffi::{OsStrExt, OsStringExt};
use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::time::Duration;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::process::Command;
use tokio::time::{Instant, timeout, timeout_at};

const CLIPBOARD_TIMEOUT: Duration = Duration::from_secs(5);
const URI_LIST_LIMIT: usize = 16 * 1024 * 1024;
const IMAGE_LIMIT: usize = 64 * 1024 * 1024;
const IMAGE_TYPES: [(&str, &str); 6] = [
    ("image/png", "png"),
    ("image/jpeg", "jpg"),
    ("image/webp", "webp"),
    ("image/gif", "gif"),
    ("image/svg+xml", "svg"),
    ("image/bmp", "bmp"),
];

/// The image to read and its file extension. Plain text wins, as office apps
/// also offer copied text as a picture; browsers offer only HTML with an image.
fn image_type(types: &str) -> Option<(&'static str, &'static str)> {
    let plain = types.lines().any(|mime| {
        matches!(mime, "text/plain" | "UTF8_STRING" | "STRING" | "TEXT")
            || mime.starts_with("text/plain;")
    });
    IMAGE_TYPES
        .into_iter()
        .find(|(image, _)| !plain && types.lines().any(|mime| mime == *image))
}

fn command_error(error: io::Error) -> String {
    if error.kind() == io::ErrorKind::NotFound {
        "wl-clipboard is not installed".into()
    } else {
        error.to_string()
    }
}

pub(crate) async fn copy(ids: Vec<u32>) -> Result<(), String> {
    let items = selected(&ids).await?;
    if items.is_empty() {
        return Err("Nothing to copy".into());
    }
    let paths: Vec<_> = items
        .iter()
        .filter_map(|item| item.kind.path())
        .map(file_uri)
        .collect();
    let mut command = Command::new("wl-copy");
    let payload = if paths.is_empty() {
        items
            .iter()
            .filter_map(|item| match &item.kind {
                Kind::Text { text } => Some(text.as_str()),
                Kind::File { .. } => None,
            })
            .collect::<Vec<_>>()
            .join("\n")
    } else {
        command.args(["--type", "text/uri-list"]);
        paths.join("\r\n")
    };
    timeout(CLIPBOARD_TIMEOUT, async {
        let mut child = command
            .kill_on_drop(true)
            .stdin(Stdio::piped())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .map_err(command_error)?;
        child
            .stdin
            .take()
            .expect("piped stdin")
            .write_all(payload.as_bytes())
            .await
            .map_err(command_error)?;
        if child.wait().await.map_err(command_error)?.success() {
            Ok(())
        } else {
            Err("Could not copy to the clipboard".to_string())
        }
    })
    .await
    .map_err(|_| "Clipboard copy timed out".to_string())??;
    used(ids).await;
    Ok(())
}

pub(crate) async fn paste() -> Result<u32, String> {
    let deadline = Instant::now() + CLIPBOARD_TIMEOUT;
    let types = read_paste(&["--list-types"], TEXT_LIMIT, deadline)
        .await?
        .ok_or("Nothing to paste")?;
    let types = String::from_utf8_lossy(&types);
    if types
        .lines()
        .any(|mime| mime == "x-kde-passwordManagerHint")
    {
        return Err("The clipboard holds a password".into());
    }
    if types.lines().any(|mime| mime == "text/uri-list")
        && let Some(bytes) = read_paste(
            &["--no-newline", "--type", "text/uri-list"],
            URI_LIST_LIMIT,
            deadline,
        )
        .await?
    {
        let paths = bytes
            .split(|byte| *byte == b'\n')
            .filter_map(|line| uri_path(line.strip_suffix(b"\r").unwrap_or(line)))
            .collect();
        let ids = stage_files(paths, true).await?;
        if !ids.is_empty() {
            return Ok(ids.len() as u32);
        }
    }
    if let Some((mime, extension)) = image_type(&types) {
        let bytes = read_paste(&["--no-newline", "--type", mime], IMAGE_LIMIT, deadline)
            .await?
            .ok_or("The image cannot be read or is larger than 64 MiB")?;
        if bytes.is_empty() {
            return Err("Nothing to paste".into());
        }
        super::add_image(bytes, extension).await?;
        return Ok(1);
    }
    if let Some(bytes) =
        read_paste(&["--no-newline", "--type", "text"], TEXT_LIMIT, deadline).await?
        && let Ok(text) = String::from_utf8(bytes)
        && validate_text(&text).is_ok()
    {
        super::add_text(text).await?;
        return Ok(1);
    }
    Err("Nothing to paste".into())
}

async fn read_paste(
    args: &[&str],
    limit: usize,
    deadline: Instant,
) -> Result<Option<Vec<u8>>, String> {
    timeout_at(deadline, async {
        let mut child = Command::new("wl-paste")
            .args(args)
            .kill_on_drop(true)
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
            .map_err(command_error)?;
        let mut bytes = Vec::new();
        child
            .stdout
            .take()
            .expect("piped stdout")
            .take(limit as u64 + 1)
            .read_to_end(&mut bytes)
            .await
            .map_err(command_error)?;
        if bytes.len() > limit {
            child.kill().await.map_err(command_error)?;
            return Ok(None);
        }
        Ok(child
            .wait()
            .await
            .map_err(command_error)?
            .success()
            .then_some(bytes))
    })
    .await
    .map_err(|_| "Clipboard paste timed out".to_string())?
}

pub(super) fn file_uri(path: &Path) -> String {
    const HEX: &[u8] = b"0123456789ABCDEF";
    let mut uri = String::from("file://");
    for &byte in path.as_os_str().as_bytes() {
        if byte.is_ascii_alphanumeric() || b"-._~/".contains(&byte) {
            uri.push(char::from(byte));
        } else {
            uri.push('%');
            uri.push(char::from(HEX[(byte >> 4) as usize]));
            uri.push(char::from(HEX[(byte & 15) as usize]));
        }
    }
    uri
}

fn uri_path(uri: &[u8]) -> Option<PathBuf> {
    let rest = uri.strip_prefix(b"file://")?;
    let slash = rest.iter().position(|&byte| byte == b'/')?;
    let host = &rest[..slash];
    if !host.is_empty() && !host.eq_ignore_ascii_case(b"localhost") {
        return None;
    }
    let mut bytes = rest[slash..].iter().copied();
    let mut path = Vec::new();
    while let Some(byte) = bytes.next() {
        let byte = match byte {
            b'%' => {
                let high = char::from(bytes.next()?).to_digit(16)?;
                let low = char::from(bytes.next()?).to_digit(16)?;
                (high * 16 + low) as u8
            }
            b'?' | b'#' => return None,
            _ => byte,
        };
        if byte == 0 {
            return None;
        }
        path.push(byte);
    }
    Some(OsString::from_vec(path).into())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn images_are_read_only_without_plain_text() {
        assert_eq!(
            image_type("text/html\nimage/jpeg\nimage/png"),
            Some(("image/png", "png"))
        );
        assert_eq!(
            image_type("image/tiff\nimage/bmp"),
            Some(("image/bmp", "bmp"))
        );
        for types in [
            "image/png\ntext/plain;charset=utf-8",
            "UTF8_STRING\nimage/png",
            "text/html",
            "",
        ] {
            assert_eq!(image_type(types), None, "{types}");
        }
    }

    #[test]
    fn local_uris_preserve_path_bytes() {
        let path = PathBuf::from(OsString::from_vec(b"/tmp/a b%#?+\xff".to_vec()));
        let uri = file_uri(&path);
        assert_eq!(uri, "file:///tmp/a%20b%25%23%3F%2B%FF");
        assert_eq!(uri_path(uri.as_bytes()), Some(path));
        assert_eq!(
            uri_path(b"file://localhost/tmp/a~b"),
            Some("/tmp/a~b".into())
        );
        for invalid in [
            "file://remote/tmp/a",
            "file://localhost",
            "file:///tmp/%xy",
            "file:///tmp/%",
            "file:///tmp/%00",
            "file:///tmp/a#fragment",
            "https://localhost/tmp/a",
            "# comment",
        ] {
            assert_eq!(uri_path(invalid.as_bytes()), None, "{invalid}");
        }
    }
}
