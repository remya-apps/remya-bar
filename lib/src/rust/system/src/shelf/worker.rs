use super::model::Kind;
use super::selected;
use remya_preview::{PreviewOptions, read, version};
use serde_json::{Value, json};
use std::fs;
use std::os::unix::fs::MetadataExt;
use std::path::Path;
use tokio::sync::Semaphore;
use tokio::task::spawn_blocking;

const TEXT_BYTES: usize = 8 * 1024;

#[unsafe(no_mangle)]
pub extern "C" fn remya_bar_preview_image() -> i32 {
    remya_preview::image_worker(remya_preview::THUMBNAIL_EDGE)
}

pub(crate) async fn preview(id: u32) -> Result<String, String> {
    static WORKERS: Semaphore = Semaphore::const_new(2);
    let item = selected(&[id]).await?.remove(0);
    let preview = match item.kind {
        Kind::Text { text } => text_preview(&text),
        Kind::File { path, dev, ino, .. } => {
            let permit = WORKERS.acquire().await.map_err(|error| error.to_string())?;
            spawn_blocking(move || {
                let _permit = permit;
                file_preview(&path, (dev, ino))
            })
            .await
            .map_err(|error| error.to_string())??
        }
    };
    Ok(preview.to_string())
}

fn file_preview(path: &Path, identity: (u64, u64)) -> Result<Value, String> {
    let meta = fs::symlink_metadata(path).map_err(|error| error.to_string())?;
    if (meta.dev(), meta.ino()) != identity {
        return Err("Shelf item changed".into());
    }
    let expected = version(&meta);
    read(
        path,
        &PreviewOptions {
            version: Some(&expected),
            ..PreviewOptions::default()
        },
        |_| true,
    )
}

fn text_preview(text: &str) -> Value {
    let end = text.floor_char_boundary(text.len().min(TEXT_BYTES));
    let text = text[..end].lines().take(16).collect::<Vec<_>>().join("\n");
    json!({ "kind": "text", "text": text })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::shelf::stat;

    fn staged_identity(path: &Path) -> (u64, u64) {
        let meta = stat(path).unwrap();
        (meta.dev, meta.ino)
    }

    #[test]
    fn staged_text_and_links_keep_the_bounded_text_preview() {
        let text = "line\n".repeat(20);
        assert_eq!(
            text_preview(&text),
            json!({ "kind": "text", "text": "line\n".repeat(16).trim_end() })
        );

        let text = "https://example.com";
        assert_eq!(text_preview(text), json!({ "kind": "text", "text": text }));

        let prefix = "x".repeat(TEXT_BYTES - 1);
        assert_eq!(text_preview(&format!("{prefix}例"))["text"], prefix);
    }

    #[test]
    fn staged_dirs_list_children_and_replaced_files_are_refused() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("readme.txt");
        fs::write(&path, "example").unwrap();
        fs::write(dir.path().join(".hidden"), "").unwrap();
        let identity = staged_identity(&path);
        let preview = file_preview(&path, identity).unwrap();
        assert_eq!(preview["kind"], "text");
        assert_eq!(preview["text"], "example");

        let preview = file_preview(dir.path(), staged_identity(dir.path())).unwrap();
        assert_eq!(
            preview["children"],
            json!([{ "name": "readme.txt", "directory": false }])
        );

        fs::rename(&path, dir.path().join("moved.txt")).unwrap();
        fs::write(&path, "replacement").unwrap();
        assert_eq!(
            file_preview(&path, identity),
            Err("Shelf item changed".into())
        );
    }
}
