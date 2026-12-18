mod cli;
mod clipboard;
mod downloads;
mod model;
mod store;
mod worker;

pub(crate) use cli::cli;
pub(super) use clipboard::{copy, paste};
pub(super) use worker::preview;

use crate::api::{ShelfItem, ShelfSnapshot};
use crate::frb_generated::StreamSink;
use model::{ITEM_LIMIT, Item, Kind, Meta, State};
use std::ffi::OsStr;
use std::fs;
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::sync::OnceLock;
use std::time::Duration;
use tokio::process::Command;
use tokio::sync::{Mutex, Notify, OnceCell, mpsc, watch};
use tokio::task::{JoinHandle, spawn_blocking};

#[derive(Default)]
struct Engine {
    state: State,
    path: Option<PathBuf>,
    watcher: Option<(downloads::Watcher, JoinHandle<()>)>,
    show_requests: u32,
    error: String,
}

impl Engine {
    fn load() -> Self {
        let path = store::path();
        let state = path.as_deref().map(store::load).unwrap_or_default();
        let mut engine = Self {
            state,
            path,
            ..Self::default()
        };
        if engine.state.expire(now_ms()) {
            log_error(engine.save(&engine.state));
        }
        engine
    }

    fn snapshot(&self) -> ShelfSnapshot {
        ShelfSnapshot {
            items: self.state.items.iter().map(shelf_item).collect(),
            can_undo: self.state.can_undo(),
            show_requests: self.show_requests,
            error: self.error.clone(),
        }
    }

    fn save(&self, state: &State) -> Result<(), String> {
        if let Some(path) = &self.path {
            store::save(path, state).map_err(|error| format!("Cannot save the shelf: {error}"))?;
        }
        Ok(())
    }

    fn publish(&self) {
        updates().send_replace(self.snapshot());
        WAKE.notify_one();
    }

    fn apply<T>(
        &mut self,
        change: impl FnOnce(&mut State) -> Result<T, String>,
    ) -> Result<T, String> {
        let mut state = self.state.clone();
        let result = change(&mut state)?;
        if state != self.state {
            self.save(&state)?;
            self.state = state;
            self.publish();
        }
        Ok(result)
    }
}

static ENGINE: OnceCell<Mutex<Engine>> = OnceCell::const_new();
static WAKE: Notify = Notify::const_new();

fn now_ms() -> i64 {
    chrono::Utc::now().timestamp_millis()
}

fn updates() -> &'static watch::Sender<ShelfSnapshot> {
    static UPDATES: OnceLock<watch::Sender<ShelfSnapshot>> = OnceLock::new();
    UPDATES.get_or_init(|| watch::channel(ShelfSnapshot::default()).0)
}

async fn start() -> &'static Mutex<Engine> {
    let engine = ENGINE
        .get_or_init(|| async {
            let engine = spawn_blocking(Engine::load).await.unwrap_or_default();
            updates().send_replace(engine.snapshot());
            Mutex::new(engine)
        })
        .await;
    static STARTED: OnceLock<()> = OnceLock::new();
    STARTED.get_or_init(|| {
        tokio::spawn(expiry_loop(engine));
    });
    engine
}

async fn expiry_loop(engine: &'static Mutex<Engine>) {
    loop {
        let wait = {
            let guard = engine.lock().await;
            guard.state.next_expiry().map(|deadline| {
                Duration::from_millis(deadline.saturating_sub(now_ms()).clamp(0, 3_600_000) as u64)
            })
        };
        let Some(wait) = wait else {
            WAKE.notified().await;
            continue;
        };
        if tokio::time::timeout(wait, WAKE.notified()).await.is_ok() {
            continue;
        }
        let mut guard = engine.lock().await;
        if guard
            .state
            .next_expiry()
            .is_some_and(|deadline| deadline <= now_ms())
        {
            let result = spawn_blocking(move || {
                guard.state.expire(now_ms());
                let result = guard.save(&guard.state);
                guard.publish();
                result
            })
            .await;
            log_error(
                result
                    .map_err(|error| error.to_string())
                    .and_then(|result| result),
            );
        }
    }
}

pub(super) async fn subscribe(sink: StreamSink<ShelfSnapshot>) {
    start().await;
    let mut changes = updates().subscribe();
    loop {
        let snapshot = changes.borrow_and_update().clone();
        if sink.add(snapshot).is_err() || changes.changed().await.is_err() {
            return;
        }
    }
}

fn stat(path: &Path) -> Option<Meta> {
    let meta = fs::metadata(path).ok()?;
    (meta.is_file() || meta.is_dir()).then(|| Meta {
        dev: meta.dev(),
        ino: meta.ino(),
        size: meta.len(),
        mtime_ms: meta.mtime().saturating_mul(1000) + meta.mtime_nsec() / 1_000_000,
        directory: meta.is_dir(),
    })
}

async fn mutate<T: Send + 'static>(
    change: impl FnOnce(&mut State) -> Result<T, String> + Send + 'static,
) -> Result<T, String> {
    let mut engine = start().await.lock().await;
    spawn_blocking(move || engine.apply(change))
        .await
        .map_err(|error| error.to_string())?
}

fn log_error(result: Result<(), String>) {
    if let Err(error) = result {
        eprintln!("Bar shelf: {error}");
    }
}

pub(super) async fn set_auto_stage(enabled: bool) {
    let mut engine = start().await.lock().await;
    if enabled && engine.watcher.is_some()
        || !enabled && engine.watcher.is_none() && engine.error.is_empty()
    {
        return;
    }
    let result = spawn_blocking(move || {
        engine.error.clear();
        if enabled {
            let (tx, rx) = mpsc::channel(64);
            match downloads::directory()
                .filter(|path| path.is_dir())
                .ok_or_else(|| "Downloads folder not found".to_string())
                .and_then(|path| downloads::watch(path, tx))
            {
                Ok(watcher) => engine.watcher = Some((watcher, tokio::spawn(download_changes(rx)))),
                Err(error) => engine.error = error,
            }
        } else if let Some((watcher, task)) = engine.watcher.take() {
            task.abort();
            drop(watcher);
        }
        let result = engine.save(&engine.state);
        engine.publish();
        result
    })
    .await;
    log_error(
        result
            .map_err(|error| error.to_string())
            .and_then(|result| result),
    );
}

async fn download_changes(mut changes: mpsc::Receiver<downloads::Change>) {
    while let Some(change) = changes.recv().await {
        log_error(
            mutate(move |state| {
                match change {
                    downloads::Change::Added(path) => {
                        if let Some(meta) = stat(&path).filter(|meta| !meta.directory) {
                            state.add_file(path, meta, true, now_ms())?;
                        }
                    }
                    downloads::Change::Gone(path) => state.gone(&path),
                }
                Ok(())
            })
            .await,
        );
    }
    let task_id = tokio::task::id();
    let mut engine = start().await.lock().await;
    if engine
        .watcher
        .as_ref()
        .is_some_and(|(_, task)| task.id() == task_id)
    {
        let result = spawn_blocking(move || {
            engine.watcher = None;
            engine.error = "Downloads watch stopped".into();
            let result = engine.save(&engine.state);
            engine.publish();
            result
        })
        .await;
        log_error(
            result
                .map_err(|error| error.to_string())
                .and_then(|result| result),
        );
    }
}

async fn stage_files(paths: Vec<PathBuf>, skip_missing: bool) -> Result<Vec<u32>, String> {
    mutate(move |state| {
        let now = now_ms();
        let mut ids = Vec::new();
        for path in paths {
            let path = std::path::absolute(path).map_err(|error| error.to_string())?;
            match stat(&path) {
                Some(meta) => ids.push(state.add_file(path, meta, false, now)?),
                None if skip_missing => continue,
                None => return Err(format!("File not found: {}", path.display())),
            }
            if ids.len() == ITEM_LIMIT {
                break;
            }
        }
        Ok(ids)
    })
    .await
}

pub(super) async fn add_files(paths: Vec<PathBuf>) -> Result<Vec<u32>, String> {
    if paths.len() > ITEM_LIMIT {
        return Err("Add at most 50 files at a time".into());
    }
    stage_files(paths, false).await
}

pub(super) async fn add_text(text: String) -> Result<u32, String> {
    mutate(|state| state.add_text(text, now_ms())).await
}

pub(super) async fn edit_text(id: u32, text: String) -> Result<(), String> {
    mutate(move |state| state.edit_text(id, text, now_ms())).await
}

/// Stages clipboard image data as a file the shelf owns.
async fn add_image(bytes: Vec<u8>, extension: &'static str) -> Result<u32, String> {
    // Writing under the engine lock keeps a concurrent save from sweeping it.
    mutate(move |state| {
        let store = store::path().ok_or("No state directory")?;
        let path = store::save_image(&store, &bytes, extension)
            .map_err(|error| format!("Cannot save the image: {error}"))?;
        let result = stat(&path)
            .ok_or_else(|| "Cannot read the saved image".to_string())
            .and_then(|meta| state.add_file(path.clone(), meta, false, now_ms()));
        if result.is_err() {
            let _ = fs::remove_file(&path);
        }
        result
    })
    .await
}

pub(super) async fn remove(ids: Vec<u32>) -> Result<(), String> {
    mutate(move |state| {
        state.remove(&ids);
        Ok(())
    })
    .await
}

async fn clear(all: bool) -> Result<(), String> {
    mutate(move |state| {
        state.clear(all);
        Ok(())
    })
    .await
}

pub(super) async fn undo() -> Result<(), String> {
    mutate(State::undo).await
}

pub(super) async fn keep(id: u32, keep: bool) -> Result<(), String> {
    mutate(move |state| state.keep(id, keep)).await
}

pub(super) async fn used(ids: Vec<u32>) {
    log_error(
        mutate(move |state| {
            state.mark_used(&ids);
            Ok(())
        })
        .await,
    );
}

pub(super) async fn seen() {
    log_error(
        mutate(|state| {
            state.seen();
            state.refresh(stat);
            Ok(())
        })
        .await,
    );
}

pub(super) async fn closed() {
    log_error(
        mutate(|state| {
            state.close();
            Ok(())
        })
        .await,
    );
}

async fn show() -> Result<(), String> {
    let mut engine = start().await.lock().await;
    spawn_blocking(move || {
        engine.save(&engine.state)?;
        engine.show_requests = engine.show_requests.wrapping_add(1);
        engine.publish();
        Ok(())
    })
    .await
    .map_err(|error| error.to_string())?
}

async fn selected(ids: &[u32]) -> Result<Vec<Item>, String> {
    let engine = start().await.lock().await;
    ids.iter()
        .map(|id| {
            engine
                .state
                .items
                .iter()
                .find(|item| item.id == *id)
                .cloned()
                .ok_or_else(|| "Shelf item not found".into())
        })
        .collect()
}

pub(super) async fn text(ids: Vec<u32>) -> Result<String, String> {
    Ok(selected(&ids)
        .await?
        .into_iter()
        .filter_map(|item| match item.kind {
            Kind::Text { text } => Some(text),
            Kind::File { .. } => None,
        })
        .collect::<Vec<_>>()
        .join("\n"))
}

pub(super) async fn open(id: u32) -> Result<(), String> {
    let item = selected(&[id]).await?.remove(0);
    let target = match item.kind {
        Kind::File { path, .. } => path.into_os_string(),
        Kind::Text { text }
            if link_title(&text).is_some() && reqwest::Url::parse(&text).is_ok() =>
        {
            text.into()
        }
        Kind::Text { .. } => return Err("Text cannot be opened".into()),
    };
    xdg_open(&target)?;
    used(vec![id]).await;
    Ok(())
}

pub(super) async fn open_location(id: u32) -> Result<(), String> {
    let item = selected(&[id]).await?.remove(0);
    let path = item.kind.path().ok_or("Text has no file location")?;
    let shown = async {
        zbus::Connection::session()
            .await?
            .call_method(
                Some("org.freedesktop.FileManager1"),
                "/org/freedesktop/FileManager1",
                Some("org.freedesktop.FileManager1"),
                "ShowItems",
                &(vec![clipboard::file_uri(path)], ""),
            )
            .await
    };
    if let Err(error) = shown.await {
        eprintln!("Bar shelf: cannot show the file: {error}");
        xdg_open(path.parent().unwrap_or(path).as_os_str())?;
    }
    Ok(())
}

fn xdg_open(target: &OsStr) -> Result<(), String> {
    let mut child = Command::new("xdg-open")
        .arg(target)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|error| error.to_string())?;
    tokio::spawn(async move {
        let _ = child.wait().await;
    });
    Ok(())
}

fn link_title(text: &str) -> Option<&str> {
    if text.chars().any(char::is_whitespace) {
        return None;
    }
    text.strip_prefix("http://")
        .or_else(|| text.strip_prefix("https://"))
}

fn shelf_item(item: &Item) -> ShelfItem {
    let (kind, title, path, size, lines) = match &item.kind {
        Kind::File {
            path,
            size,
            directory,
            ..
        } => (
            if *directory { "directory" } else { "file" },
            path.file_name()
                .unwrap_or(path.as_os_str())
                .to_string_lossy()
                .into_owned(),
            path.to_string_lossy().into_owned(),
            i64::try_from(*size).unwrap_or(i64::MAX),
            0,
        ),
        Kind::Text { text } => {
            let (kind, title) = match link_title(text) {
                Some(title) => ("link", title.to_owned()),
                None => (
                    "text",
                    text.lines()
                        .map(str::trim)
                        .find(|line| !line.is_empty())
                        .unwrap_or_default()
                        .chars()
                        .take(120)
                        .collect(),
                ),
            };
            (
                kind,
                title,
                String::new(),
                text.len() as i64,
                text.lines().count() as i32,
            )
        }
    };
    ShelfItem {
        id: item.id,
        kind: kind.into(),
        title,
        path,
        size,
        lines,
        added_ms: item.added_ms,
        auto_staged: item.auto_staged,
        kept: item.kept,
        is_new: item.auto_staged && !item.seen,
        used: item.used,
    }
}
