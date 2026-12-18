use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};

pub(super) const ITEM_LIMIT: usize = 50;
pub(super) const TEXT_LIMIT: usize = 256 * 1024;
const DAY_MS: i64 = 24 * 60 * 60 * 1000;

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub(super) struct Item {
    pub id: u32,
    pub kind: Kind,
    pub added_ms: i64,
    pub auto_staged: bool,
    pub kept: bool,
    pub seen: bool,
    pub used: bool,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "lowercase")]
pub(super) enum Kind {
    File {
        #[serde(with = "path_bytes")]
        path: PathBuf,
        dev: u64,
        ino: u64,
        size: u64,
        mtime_ms: i64,
        directory: bool,
    },
    Text {
        text: String,
    },
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) struct Meta {
    pub dev: u64,
    pub ino: u64,
    pub size: u64,
    pub mtime_ms: i64,
    pub directory: bool,
}

impl Kind {
    fn file(path: PathBuf, meta: Meta) -> Self {
        Self::File {
            path,
            dev: meta.dev,
            ino: meta.ino,
            size: meta.size,
            mtime_ms: meta.mtime_ms,
            directory: meta.directory,
        }
    }

    pub fn path(&self) -> Option<&Path> {
        match self {
            Self::File { path, .. } => Some(path),
            Self::Text { .. } => None,
        }
    }

    fn same_entry(&self, other: &Self) -> bool {
        match (self, other) {
            (Self::File { path, .. }, Self::File { path: other, .. }) => path == other,
            (Self::Text { text }, Self::Text { text: other }) => text == other,
            _ => false,
        }
    }
}

impl Item {
    fn expires_at(&self) -> Option<i64> {
        let days = if self.auto_staged || matches!(self.kind, Kind::Text { .. }) {
            1
        } else {
            7
        };
        (!self.kept).then(|| self.added_ms.saturating_add(days * DAY_MS))
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub(super) struct State {
    next_id: u32,
    pub items: Vec<Item>,
    #[serde(skip)]
    last_removed: Vec<(usize, Item)>,
}

impl Default for State {
    fn default() -> Self {
        Self {
            next_id: 1,
            items: Vec::new(),
            last_removed: Vec::new(),
        }
    }
}

impl State {
    pub fn add_file(
        &mut self,
        path: PathBuf,
        meta: Meta,
        auto: bool,
        now_ms: i64,
    ) -> Result<u32, String> {
        self.add(Kind::file(path, meta), auto, now_ms)
    }

    pub fn add_text(&mut self, text: String, now_ms: i64) -> Result<u32, String> {
        validate_text(&text)?;
        self.add(Kind::Text { text }, false, now_ms)
    }

    pub fn edit_text(&mut self, id: u32, text: String, now_ms: i64) -> Result<(), String> {
        validate_text(&text)?;
        let index = self
            .items
            .iter()
            .position(|item| item.id == id)
            .ok_or("Shelf item not found")?;
        let mut item = self.items[index].clone();
        match &item.kind {
            Kind::File { .. } => return Err("Only text can be edited".into()),
            Kind::Text { text: old } if *old == text => return Ok(()),
            Kind::Text { .. } => item.kind = Kind::Text { text },
        }
        item.added_ms = now_ms;
        item.used = false;
        // Texts are unique, so an equal item merges into the edited one.
        item.kept |= self
            .items
            .iter()
            .any(|other| other.kept && other.kind.same_entry(&item.kind));
        self.items
            .retain(|other| other.id == id || !other.kind.same_entry(&item.kind));
        if let Some(edited) = self.items.iter_mut().find(|other| other.id == id) {
            *edited = item;
        }
        Ok(())
    }

    /// Whether an item, or a removed one that undo can restore, is this file.
    pub fn references(&self, path: &Path) -> bool {
        self.items
            .iter()
            .chain(self.last_removed.iter().map(|(_, item)| item))
            .any(|item| item.kind.path() == Some(path))
    }

    fn add(&mut self, kind: Kind, auto: bool, now_ms: i64) -> Result<u32, String> {
        let item = if let Some(index) = self
            .items
            .iter()
            .position(|item| item.kind.same_entry(&kind))
        {
            let mut item = self.items.remove(index);
            item.kind = kind;
            item.added_ms = now_ms;
            item.auto_staged &= auto;
            item.used = false;
            item
        } else {
            let id = self.next_id;
            let next = id.checked_add(1).ok_or("The shelf ran out of IDs")?;
            if self.items.len() == ITEM_LIMIT {
                let index = self
                    .items
                    .iter()
                    .rposition(|item| !item.kept)
                    .ok_or("The shelf is full")?;
                self.items.remove(index);
            }
            self.next_id = next;
            Item {
                id,
                kind,
                added_ms: now_ms,
                auto_staged: auto,
                kept: false,
                seen: false,
                used: false,
            }
        };
        let id = item.id;
        self.items.insert(0, item);
        Ok(id)
    }

    pub fn remove(&mut self, ids: &[u32]) {
        self.remove_matching(|item| ids.contains(&item.id));
    }

    pub fn clear(&mut self, all: bool) {
        self.remove_matching(|item| all || !item.kept);
    }

    fn remove_matching(&mut self, matches: impl Fn(&Item) -> bool) {
        let mut removed = Vec::new();
        let mut index = 0;
        self.items.retain(|item| {
            let remove = matches(item);
            if remove {
                removed.push((index, item.clone()));
            }
            index += 1;
            !remove
        });
        if !removed.is_empty() {
            self.last_removed = removed;
        }
    }

    pub fn can_undo(&self) -> bool {
        !self.last_removed.is_empty()
    }

    pub fn undo(&mut self) -> Result<(), String> {
        if !self.can_undo() {
            return Err("Nothing to undo".into());
        }
        let mut items = self.items.clone();
        items.retain(|item| {
            !self
                .last_removed
                .iter()
                .any(|(_, old)| old.kind.same_entry(&item.kind))
        });
        while items.len() + self.last_removed.len() > ITEM_LIMIT {
            let index = items
                .iter()
                .rposition(|item| !item.kept)
                .ok_or("The shelf is full")?;
            items.remove(index);
        }
        for (index, item) in self.last_removed.drain(..) {
            items.insert(index.min(items.len()), item);
        }
        self.items = items;
        Ok(())
    }

    pub fn keep(&mut self, id: u32, keep: bool) -> Result<(), String> {
        self.items
            .iter_mut()
            .find(|item| item.id == id)
            .ok_or("Shelf item not found")?
            .kept = keep;
        Ok(())
    }

    pub fn mark_used(&mut self, ids: &[u32]) {
        for item in &mut self.items {
            if ids.contains(&item.id) {
                item.used = true;
            }
        }
    }

    pub fn seen(&mut self) {
        for item in &mut self.items {
            item.seen = true;
        }
    }

    pub fn close(&mut self) {
        self.items
            .retain(|item| !(item.auto_staged && item.used && !item.kept));
    }

    pub fn expire(&mut self, now_ms: i64) -> bool {
        let before = self.items.len();
        self.items
            .retain(|item| item.expires_at().is_none_or(|expires| expires > now_ms));
        self.items.len() != before
    }

    pub fn next_expiry(&self) -> Option<i64> {
        self.items.iter().filter_map(Item::expires_at).min()
    }

    pub fn gone(&mut self, path: &Path) {
        self.items.retain(|item| item.kind.path() != Some(path));
    }

    pub fn refresh(&mut self, stat: impl Fn(&Path) -> Option<Meta>) {
        self.items.retain_mut(|item| {
            let Kind::File {
                path,
                dev,
                ino,
                mtime_ms,
                ..
            } = &item.kind
            else {
                return true;
            };
            let Some(meta) = stat(path) else {
                return false;
            };
            if item.auto_staged {
                if (*dev, *ino) != (meta.dev, meta.ino) {
                    return false;
                }
                item.used |= *mtime_ms != meta.mtime_ms;
            }
            item.kind = Kind::file(path.clone(), meta);
            true
        });
    }

    pub fn valid(&self) -> bool {
        self.next_id > 0
            && self.items.len() <= ITEM_LIMIT
            && self.items.iter().enumerate().all(|(index, item)| {
                item.id > 0
                    && item.id < self.next_id
                    && self.items[..index]
                        .iter()
                        .all(|other| other.id != item.id && !other.kind.same_entry(&item.kind))
                    && match &item.kind {
                        Kind::File { path, .. } => {
                            path.is_absolute() && !path.as_os_str().as_encoded_bytes().contains(&0)
                        }
                        Kind::Text { text } => !item.auto_staged && validate_text(text).is_ok(),
                    }
            })
    }
}

pub(super) fn validate_text(text: &str) -> Result<(), String> {
    if text.trim().is_empty() {
        return Err("Text is empty".into());
    }
    if text.contains('\0') {
        return Err("Text contains NUL".into());
    }
    if text.len() > TEXT_LIMIT {
        return Err("Text exceeds 256 KiB".into());
    }
    Ok(())
}

mod path_bytes {
    use serde::{Deserialize, Deserializer, Serialize, Serializer};
    use std::ffi::OsString;
    use std::os::unix::ffi::{OsStrExt, OsStringExt};
    use std::path::{Path, PathBuf};

    pub(super) fn serialize<S: Serializer>(path: &Path, serializer: S) -> Result<S::Ok, S::Error> {
        match path.to_str() {
            Some(path) => path.serialize(serializer),
            None => path.as_os_str().as_bytes().serialize(serializer),
        }
    }

    pub(super) fn deserialize<'de, D: Deserializer<'de>>(
        deserializer: D,
    ) -> Result<PathBuf, D::Error> {
        #[derive(Deserialize)]
        #[serde(untagged)]
        enum PathValue {
            Text(String),
            Bytes(Vec<u8>),
        }
        Ok(match PathValue::deserialize(deserializer)? {
            PathValue::Text(path) => path.into(),
            PathValue::Bytes(path) => OsString::from_vec(path).into(),
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const META: Meta = Meta {
        dev: 1,
        ino: 2,
        size: 3,
        mtime_ms: 4,
        directory: false,
    };

    fn ids(state: &State) -> Vec<u32> {
        state.items.iter().map(|item| item.id).collect()
    }

    #[test]
    fn readding_refreshes_and_promotes_a_file_and_deduplicates_text() {
        let mut state = State::default();
        let path = PathBuf::from("/download");
        let first = state.add_file(path.clone(), META, true, 1).unwrap();
        let text = state.add_text("text".into(), 2).unwrap();
        state.keep(first, true).unwrap();
        state.seen();
        state.mark_used(&[first]);
        let next = Meta { size: 10, ..META };
        assert_eq!(state.add_file(path.clone(), next, false, 3), Ok(first));
        assert_eq!(ids(&state), [first, text]);
        let item = &state.items[0];
        assert_eq!(item.kind, Kind::file(path.clone(), next));
        assert_eq!(item.added_ms, 3);
        assert!(item.kept && item.seen && !item.used && !item.auto_staged);
        state.add_file(path, next, true, 4).unwrap();
        assert!(!state.items[0].auto_staged);
        assert_eq!(state.add_text("text".into(), 5), Ok(text));
        assert_eq!(ids(&state), [text, first]);
        assert_eq!(state.items[0].added_ms, 5);
        assert_eq!(state.add_text("new".into(), 6), Ok(text + 1));
    }

    #[test]
    fn text_checks_byte_limit_whitespace_and_nul() {
        let mut state = State::default();
        for text in [
            String::new(),
            " \r\n\t".into(),
            "x\0".into(),
            "é".repeat(TEXT_LIMIT / 2 + 1),
        ] {
            assert!(state.add_text(text, 0).is_err());
        }
        assert_eq!(state.add_text("é".repeat(TEXT_LIMIT / 2), 0), Ok(1));
    }

    #[test]
    fn editing_text_merges_duplicates_and_rejects_invalid_edits() {
        let mut state = State::default();
        let first = state.add_text("first".into(), 1).unwrap();
        let second = state.add_text("second".into(), 1).unwrap();
        let file = state.add_file("/file".into(), META, false, 1).unwrap();
        state.mark_used(&[first]);
        state.edit_text(first, "changed".into(), 2).unwrap();
        assert_eq!(ids(&state), [file, second, first]);
        let item = &state.items[2];
        assert_eq!((item.added_ms, item.used, item.kept), (2, false, false));
        assert_eq!(
            item.kind,
            Kind::Text {
                text: "changed".into()
            }
        );

        let before = state.clone();
        state.edit_text(first, "changed".into(), 3).unwrap();
        for (id, text) in [(first, " "), (file, "text"), (99, "text")] {
            assert!(state.edit_text(id, text.into(), 3).is_err());
        }
        assert_eq!(state, before);

        state.keep(second, true).unwrap();
        state.edit_text(first, "second".into(), 4).unwrap();
        assert_eq!(ids(&state), [file, first]);
        assert!(state.items[1].kept && state.valid());
    }

    #[test]
    fn limit_evicts_oldest_unkept_and_keeps_ids_monotonic() {
        let mut state = State::default();
        for index in 1..=ITEM_LIMIT {
            assert_eq!(state.add_text(index.to_string(), 0), Ok(index as u32));
        }
        state.keep(1, true).unwrap();
        assert_eq!(state.add_text("new".into(), 0), Ok(51));
        assert_eq!(state.items.len(), ITEM_LIMIT);
        assert_eq!(state.items.last().unwrap().id, 1);
        assert!(!ids(&state).contains(&2));
        for id in ids(&state) {
            state.keep(id, true).unwrap();
        }
        assert_eq!(
            state.add_text("full".into(), 0),
            Err("The shelf is full".into())
        );
        assert_eq!(state.add_text("1".into(), 1), Ok(1));
        state.keep(1, false).unwrap();
        assert_eq!(state.add_text("space".into(), 0), Ok(52));
    }

    #[test]
    fn removals_restore_positions_and_clear_respects_kept() {
        let mut state = State::default();
        for index in 1..=5 {
            state.add_text(index.to_string(), 0).unwrap();
        }
        state.keep(3, true).unwrap();
        state.remove(&[2, 4]);
        assert_eq!(ids(&state), [5, 3, 1]);
        assert!(state.can_undo());
        state.undo().unwrap();
        assert_eq!(ids(&state), [5, 4, 3, 2, 1]);
        assert!(!state.can_undo());
        assert!(state.undo().is_err());

        state.clear(false);
        assert_eq!(ids(&state), [3]);
        state.undo().unwrap();
        assert_eq!(ids(&state), [5, 4, 3, 2, 1]);
        state.clear(true);
        assert!(state.items.is_empty());
        state.undo().unwrap();
        assert!(state.items[2].kept);
    }

    #[test]
    fn close_and_expiry_leave_previous_undo_and_preserve_kept_items() {
        let mut state = State::default();
        for (path, auto) in [
            ("/used", true),
            ("/kept", true),
            ("/unused", true),
            ("/manual", false),
        ] {
            state.add_file(path.into(), META, auto, 100).unwrap();
        }
        state.add_text("text".into(), 100).unwrap();
        let removed = state.add_text("removed".into(), 100).unwrap();
        state.keep(2, true).unwrap();
        state.mark_used(&[1, 2, 4]);
        state.remove(&[removed]);
        state.close();
        assert_eq!(ids(&state), [5, 4, 3, 2]);
        assert!(state.can_undo());

        assert_eq!(state.next_expiry(), Some(100 + DAY_MS));
        assert!(!state.expire(99 + DAY_MS));
        assert!(state.expire(100 + DAY_MS));
        assert_eq!(ids(&state), [4, 2]);
        assert_eq!(state.next_expiry(), Some(100 + 7 * DAY_MS));
        assert!(state.expire(100 + 7 * DAY_MS));
        assert_eq!(ids(&state), [2]);
        assert_eq!(state.next_expiry(), None);
    }

    #[test]
    fn refresh_marks_auto_changes_and_updates_manual_replacements() {
        let mut state = State::default();
        for (path, auto) in [
            ("/auto-changed", true),
            ("/auto-replaced", true),
            ("/missing", false),
            ("/manual-replaced", false),
            ("/auto-size", true),
        ] {
            state.add_file(path.into(), META, auto, 0).unwrap();
        }
        let replaced = Meta {
            dev: 4,
            ino: 5,
            size: 6,
            mtime_ms: 7,
            directory: true,
        };
        state.refresh(|path| match path.to_str().unwrap() {
            "/auto-changed" => Some(Meta {
                mtime_ms: 8,
                ..META
            }),
            "/auto-replaced" | "/manual-replaced" => Some(replaced),
            "/auto-size" => Some(Meta { size: 9, ..META }),
            _ => None,
        });
        assert_eq!(ids(&state), [5, 4, 1]);
        assert!(!state.items[0].used);
        assert!(!state.items[1].used);
        assert!(state.items[2].used);
        assert_eq!(
            state.items[1].kind,
            Kind::file("/manual-replaced".into(), replaced)
        );
        state.gone(Path::new("/manual-replaced"));
        state.gone(Path::new("/auto-size"));
        assert_eq!(ids(&state), [1]);
        assert!(!state.can_undo());
    }
}
