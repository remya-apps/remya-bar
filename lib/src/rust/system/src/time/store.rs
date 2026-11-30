use std::fs::{self, DirBuilder, File};
use std::io::{self, Read};
use std::os::unix::fs::{DirBuilderExt, PermissionsExt};
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};

use super::model::State;

const VERSION: u32 = 1;
const READ_LIMIT: u64 = 1024 * 1024;

#[derive(Serialize, Deserialize)]
struct SavedState<T> {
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
            .join("remya/bar/time.json"),
    )
}

pub(super) fn load(path: &Path) -> State {
    match read(path) {
        Ok(state) => state,
        Err(error) if error.kind() == io::ErrorKind::NotFound => State::default(),
        Err(error) => {
            eprintln!("Could not read countdown state {}: {error}", path.display());
            if let Err(error) = fs::rename(path, path.with_extension("json.invalid")) {
                eprintln!(
                    "Could not move invalid countdown state {}: {error}",
                    path.display()
                );
            }
            State::default()
        }
    }
}

fn read(path: &Path) -> io::Result<State> {
    let mut encoded = Vec::new();
    File::open(path)?
        .take(READ_LIMIT + 1)
        .read_to_end(&mut encoded)?;
    if encoded.len() as u64 > READ_LIMIT {
        return Err(io::Error::new(
            io::ErrorKind::InvalidData,
            "Countdown state exceeds 1 MiB",
        ));
    }
    let saved: SavedState<State> = serde_json::from_slice(&encoded)?;
    if saved.version != VERSION || !saved.state.valid() {
        return Err(io::Error::new(
            io::ErrorKind::InvalidData,
            "Invalid countdown state",
        ));
    }
    Ok(saved.state)
}

pub(super) fn save(path: &Path, state: &State) -> io::Result<()> {
    let directory = path.parent().expect("countdown state has a parent");
    DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(directory)?;
    let mut file = tempfile::NamedTempFile::new_in(directory)?;
    file.as_file()
        .set_permissions(fs::Permissions::from_mode(0o600))?;
    serde_json::to_writer(
        &mut file,
        &SavedState {
            version: VERSION,
            state,
        },
    )?;
    file.as_file().sync_all()?;
    file.persist(path)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::time::spec::Spec;

    #[test]
    fn saves_state_with_private_permissions_but_without_undo() {
        let root = tempfile::tempdir().unwrap();
        let path = root.path().join("remya/bar/time.json");
        assert_eq!(load(&path), State::default());
        let mut state = State::default();
        let mut add = || {
            state
                .add(
                    Spec {
                        alarm: false,
                        due_ms: 10_000,
                        total_ms: 10_000,
                        label: "Tea".into(),
                    },
                    None,
                )
                .unwrap()
        };
        let cancelled = add();
        let pinned = add();
        state.pin(Some(pinned)).unwrap();
        state.cancel(cancelled, 1_000).unwrap();
        state.stopwatch.start(1_000);
        state.stopwatch.lap(3_000).unwrap();
        save(&path, &state).unwrap();
        assert_eq!(
            fs::metadata(&path).unwrap().permissions().mode() & 0o777,
            0o600
        );
        assert_eq!(
            fs::metadata(path.parent().unwrap())
                .unwrap()
                .permissions()
                .mode()
                & 0o777,
            0o700
        );
        let loaded = load(&path);
        assert_eq!(loaded.items, state.items);
        assert_eq!(loaded.next_id, state.next_id);
        assert_eq!(loaded.pinned, state.pinned);
        assert_eq!(loaded.stopwatch, state.stopwatch);
        assert_eq!(loaded.outcomes, state.outcomes);
        assert!(!loaded.can_undo());
    }

    #[test]
    fn preserves_invalid_state_under_the_invalid_name() {
        let directory = tempfile::tempdir().unwrap();
        let path = directory.path().join("time.json");
        for bad in [b"not JSON".to_vec(), vec![b' '; READ_LIMIT as usize + 1]] {
            fs::write(&path, &bad).unwrap();
            assert_eq!(load(&path), State::default());
            assert!(!path.exists());
            assert_eq!(fs::read(path.with_extension("json.invalid")).unwrap(), bad);
        }
    }
}
