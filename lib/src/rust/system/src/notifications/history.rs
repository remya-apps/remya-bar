use super::payload::valid_history;
use super::{Entry, HISTORY_LIMIT, IMAGE_LIMIT, NotificationSnapshot};
use rusqlite::{Connection, OptionalExtension, params};
use std::fs::{DirBuilder, File, OpenOptions};
use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt};
use std::path::{Path, PathBuf};
use std::time::Duration;
use zbus::names::OwnedUniqueName;

const SNAPSHOT_BYTES: u32 = 256 * 1024;
const IMAGE_BYTES: u32 = IMAGE_LIMIT * IMAGE_LIMIT * 4;

pub(super) fn open(bus_guid: &str) -> Result<(History, Vec<Entry>, u32), String> {
    let absolute = |name| {
        std::env::var_os(name)
            .map(PathBuf::from)
            .filter(|path| path.is_absolute())
    };
    let root = absolute("XDG_STATE_HOME")
        .or_else(|| absolute("HOME").map(|home| home.join(".local/state")))
        .ok_or("An absolute XDG_STATE_HOME or HOME is required")?;
    History::open(&root.join("remya/bar"), bus_guid)
}

pub(super) struct History {
    db: Connection,
    bus_guid: String,
    // Session buses are separate but can share the same XDG state directory.
    _lock: HistoryLock,
    dirty: bool,
}

struct HistoryLock(File);

impl Drop for HistoryLock {
    fn drop(&mut self) {
        // Close-on-exec descriptors can still be inherited briefly during fork.
        let _ = self.0.unlock();
    }
}

#[derive(serde::Serialize, serde::Deserialize)]
struct StoredSnapshot<Snapshot, Owner> {
    #[serde(flatten)]
    snapshot: Snapshot,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    owner: Option<Owner>,
}

impl History {
    pub(super) fn open(
        directory: &Path,
        bus_guid: &str,
    ) -> Result<(Self, Vec<Entry>, u32), String> {
        DirBuilder::new()
            .recursive(true)
            .mode(0o700)
            .create(directory)
            .map_err(|error| error.to_string())?;
        let private_file = |path| {
            OpenOptions::new()
                .write(true)
                .create(true)
                .truncate(false)
                .mode(0o600)
                .open(path)
                .map_err(|error| error.to_string())
        };
        let lock = private_file(directory.join("notifications.lock"))?;
        lock.try_lock().map_err(|error| error.to_string())?;
        let lock = HistoryLock(lock);
        let path = directory.join("notifications.sqlite3");
        private_file(path.clone())?;
        let db = Connection::open(path).map_err(|error| error.to_string())?;
        db.busy_timeout(Duration::from_millis(250))
            .and_then(|()| {
                db.execute_batch(
                    "PRAGMA synchronous = FULL;
                     PRAGMA secure_delete = ON;
                     CREATE TABLE IF NOT EXISTS history (
                         id INTEGER PRIMARY KEY, sort_order INTEGER NOT NULL,
                         snapshot TEXT NOT NULL, image BLOB NOT NULL
                     );
                     CREATE TABLE IF NOT EXISTS state (
                         id INTEGER PRIMARY KEY CHECK (id = 1), next_id INTEGER NOT NULL
                     );",
                )
            })
            .map_err(|error| error.to_string())?;
        let next_id = db
            .query_row("SELECT next_id FROM state WHERE id = 1", [], |row| {
                row.get(0)
            })
            .optional()
            .map_err(|error| error.to_string())?
            .filter(|id| *id != 0)
            .unwrap_or(1);
        let entries = Self::load(&db, bus_guid).map_err(|error| error.to_string())?;
        Ok((
            Self {
                db,
                bus_guid: bus_guid.to_owned(),
                _lock: lock,
                dirty: false,
            },
            entries,
            next_id,
        ))
    }

    fn load(db: &Connection, bus_guid: &str) -> rusqlite::Result<Vec<Entry>> {
        let mut statement = db.prepare(
            "SELECT id, sort_order, snapshot,
                    CASE WHEN typeof(image) = 'blob' AND length(image) <= ?3
                         THEN image ELSE X'' END
             FROM history
             WHERE typeof(snapshot) = 'text' AND octet_length(snapshot) <= ?2
             ORDER BY sort_order DESC LIMIT ?1",
        )?;
        let mut rows =
            statement.query(params![HISTORY_LIMIT as i64, SNAPSHOT_BYTES, IMAGE_BYTES])?;
        let mut entries = Vec::new();
        while let Some(row) = rows.next()? {
            let id: u32 = row.get(0)?;
            let payload = row.get_ref(2)?.as_str().ok();
            let record = payload.and_then(|payload| {
                serde_json::from_str::<StoredSnapshot<NotificationSnapshot, (String, String)>>(
                    payload,
                )
                .ok()
            });
            let Some(record) = record.filter(|record| {
                record.snapshot.id == id && id != 0 && valid_history(&record.snapshot)
            }) else {
                eprintln!("Notification history: skipped invalid record {id}");
                continue;
            };
            let mut snapshot = record.snapshot;
            let owner = record
                .owner
                .filter(|(record_guid, _)| record_guid == bus_guid)
                .and_then(|(_, sender)| OwnedUniqueName::try_from(sender).ok());
            let image: Vec<u8> = row.get(3)?;
            let (width, height) = (snapshot.image_width, snapshot.image_height);
            if (1..=IMAGE_LIMIT).contains(&width)
                && (1..=IMAGE_LIMIT).contains(&height)
                && image.len() == (width * height * 4) as usize
            {
                snapshot.image_argb = image;
            } else {
                snapshot.image_width = 0;
                snapshot.image_height = 0;
            }
            entries.push(Entry {
                snapshot,
                order: row.get(1)?,
                owner,
                timeout: None,
                deadline: None,
                remaining: None,
            });
        }
        Ok(entries)
    }

    pub(super) fn needs_retry(&self) -> bool {
        self.dirty
    }

    pub(super) fn save(
        &mut self,
        entries: &[Entry],
        next_id: u32,
        changed: Option<u32>,
        removed: &[u32],
    ) -> Result<(), String> {
        let result = self
            .write(entries, next_id, changed, removed)
            .map_err(|error| error.to_string());
        self.dirty = result.is_err();
        result
    }

    fn write(
        &mut self,
        entries: &[Entry],
        next_id: u32,
        changed: Option<u32>,
        removed: &[u32],
    ) -> Result<(), Box<dyn std::error::Error>> {
        let transaction = self.db.transaction()?;
        if self.dirty {
            transaction.execute("DELETE FROM history", [])?;
        } else {
            let mut delete = transaction.prepare_cached("DELETE FROM history WHERE id = ?1")?;
            for id in changed.iter().chain(removed) {
                delete.execute([id])?;
            }
        }
        {
            let mut insert =
                transaction.prepare_cached("INSERT INTO history VALUES (?1, ?2, ?3, ?4)")?;
            for entry in entries {
                let item = &entry.snapshot;
                if !item.transient && (self.dirty || changed == Some(item.id)) {
                    let record = StoredSnapshot {
                        snapshot: item,
                        owner: entry
                            .owner
                            .as_ref()
                            .map(|sender| (self.bus_guid.as_str(), sender.as_str())),
                    };
                    insert.execute(params![
                        item.id,
                        entry.order,
                        serde_json::to_string(&record)?,
                        item.image_argb
                    ])?;
                }
            }
        }
        transaction.execute(
            "INSERT INTO state VALUES (1, ?1)
             ON CONFLICT(id) DO UPDATE SET next_id = excluded.next_id",
            [next_id],
        )?;
        transaction.commit()?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn skips_oversized_snapshots_and_restores_text_from_oversized_images() {
        let directory = tempfile::tempdir().unwrap();
        let (history, _, _) = History::open(directory.path(), "test-bus").unwrap();
        let snapshot = serde_json::json!({
            "id": 1, "app_name": "Mail", "app_icon": "", "desktop_entry": "",
            "summary": "New message", "body": [], "urgency": 1, "received_unix_ms": 0,
            "image_width": 128, "image_height": 128, "image_path": "", "category": ""
        });
        history
            .db
            .execute(
                "INSERT INTO history VALUES (1, 1, ?1, zeroblob(?2)),
                                        (2, 2, CAST(zeroblob(?3) AS TEXT), X'')",
                params![snapshot.to_string(), IMAGE_BYTES + 1, SNAPSHOT_BYTES + 1],
            )
            .unwrap();
        drop(history);

        let (_, entries, _) = History::open(directory.path(), "test-bus").unwrap();
        assert_eq!(entries.len(), 1);
        let item = &entries[0].snapshot;
        assert_eq!(item.summary, "New message");
        assert_eq!((item.image_width, item.image_height), (0, 0));
        assert!(item.image_argb.is_empty());
    }
}
