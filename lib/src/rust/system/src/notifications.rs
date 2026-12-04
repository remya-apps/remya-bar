//! Process-wide `org.freedesktop.Notifications` server shared by every output.
mod delivery;
mod history;
mod payload;
pub(crate) mod send;
mod server;

use crate::api::{NotificationCenter, NotificationPreferences, NotificationSnapshot};
use crate::frb_generated::StreamSink;
use chrono::{Local, NaiveDateTime};
use delivery::{bypasses, next_schedule_boundary, scheduled};
use history::History;
use server::{BoundedServer, Server, closed, notification_emitter};
use std::collections::HashSet;
use std::sync::OnceLock;
use std::time::{Duration, Instant};
use tokio::sync::{Mutex, Notify, watch};
use zbus::names::{OwnedUniqueName, UniqueName};

const NAME: &str = "org.freedesktop.Notifications";
const PATH: &str = "/org/freedesktop/Notifications";
const HISTORY_LIMIT: usize = 200;
const IMAGE_LIMIT: u32 = 128;

const EXPIRED: u32 = 1;
const DISMISSED: u32 = 2;
const CLOSED: u32 = 3;

struct Entry {
    snapshot: NotificationSnapshot,
    owner: Option<OwnedUniqueName>,
    order: i64,
    timeout: Option<Duration>,
    deadline: Option<Instant>,
    remaining: Option<Duration>,
}

impl Entry {
    fn recipient(&self) -> Recipient {
        Recipient {
            id: self.snapshot.id,
            owner: self.owner.clone(),
        }
    }

    fn hide_popup(&mut self) {
        self.snapshot.popup = false;
        self.deadline = None;
        self.remaining = None;
    }
}

struct Recipient {
    id: u32,
    owner: Option<OwnedUniqueName>,
}

struct Daemon {
    entries: Vec<Entry>,
    next_id: u32,
    popup_sequence: u32,
    history: Option<History>,
    preferences: NotificationPreferences,
    preferences_loaded: bool,
    fullscreen: HashSet<String>,
    quiet: Option<&'static str>,
    hovered: bool,
    /// The output showing the popup stack until it empties.
    popup_host: Option<String>,
    error: Option<String>,
    connection: Option<zbus::Connection>,
}

impl Daemon {
    fn new() -> Self {
        Self {
            entries: Vec::new(),
            next_id: 1,
            popup_sequence: 0,
            history: None,
            preferences: NotificationPreferences {
                do_not_disturb: false,
                clear_critical: false,
                timeout_seconds: 5,
                sounds: true,
                schedule: false,
                schedule_start_minutes: 22 * 60,
                schedule_end_minutes: 7 * 60,
                schedule_days: (1..=7).collect(),
                fullscreen: false,
                priority_calls: true,
                priority_apps: Vec::new(),
            },
            preferences_loaded: false,
            fullscreen: HashSet::new(),
            quiet: None,
            hovered: false,
            popup_host: None,
            error: Some("Notification service starting".into()),
            connection: None,
        }
    }

    fn allocate_id(&mut self) -> u32 {
        loop {
            let id = self.next_id;
            self.next_id = self.next_id.checked_add(1).unwrap_or(1);
            if id != 0 && !self.entries.iter().any(|entry| entry.snapshot.id == id) {
                return id;
            }
        }
    }

    fn center(&self) -> NotificationCenter {
        NotificationCenter {
            notifications: self
                .entries
                .iter()
                .map(|entry| entry.snapshot.clone())
                .collect(),
            do_not_disturb: self
                .preferences_loaded
                .then_some(self.preferences.do_not_disturb),
            quiet_reason: self.quiet.unwrap_or_default().into(),
            quiet_until_minutes: (self.quiet == Some("schedule"))
                .then_some(self.preferences.schedule_end_minutes),
            clear_critical: self.preferences.clear_critical,
            popup_host: self.popup_host.clone(),
            error: self.error.clone(),
        }
    }

    fn update_popup(&mut self, index: usize, alert: bool) {
        let entry = &mut self.entries[index];
        let critical = entry.snapshot.urgency == 2;
        entry.snapshot.breakthrough = bypasses(&self.preferences, &entry.snapshot);
        entry.snapshot.popup = self.preferences_loaded
            && (alert || entry.snapshot.popup)
            && entry.snapshot.urgency != 0
            && (self.quiet.is_none() || entry.snapshot.breakthrough);
        if entry.snapshot.popup && alert {
            self.popup_sequence = self.popup_sequence.wrapping_add(1);
            entry.snapshot.popup_sequence = self.popup_sequence;
        }
        let timeout = entry.timeout.filter(|_| entry.snapshot.popup && !critical);
        if alert || timeout.is_none() {
            entry.remaining = None;
            entry.deadline = None;
        }
        if let Some(timeout) = timeout
            && entry.remaining.is_none()
            && entry.deadline.is_none()
        {
            if self.hovered {
                entry.remaining = Some(timeout);
            } else {
                entry.deadline = Some(Instant::now() + timeout);
            }
        }
    }

    fn receive(
        &mut self,
        mut snapshot: NotificationSnapshot,
        replaces_id: u32,
        sender: &UniqueName<'_>,
        timeout: Option<Duration>,
    ) -> (usize, bool) {
        if let Some(index) = self.owned_index(replaces_id, sender) {
            let entry = &mut self.entries[index];
            let alert = entry.snapshot.summary != snapshot.summary;
            snapshot.id = replaces_id;
            snapshot.popup = entry.snapshot.popup;
            snapshot.popup_sequence = entry.snapshot.popup_sequence;
            entry.snapshot = snapshot;
            entry.timeout = timeout;
            self.update_popup(index, alert);
            return (index, false);
        }

        snapshot.id = self.allocate_id();
        self.entries.insert(
            0,
            Entry {
                snapshot,
                owner: Some(sender.to_owned().into()),
                order: self
                    .entries
                    .first()
                    .map_or(0, |entry| entry.order.saturating_add(1)),
                timeout,
                deadline: None,
                remaining: None,
            },
        );
        self.update_popup(0, true);
        (0, true)
    }

    fn owned_index(&self, id: u32, sender: &UniqueName<'_>) -> Option<usize> {
        self.entries
            .iter()
            .position(|entry| entry.snapshot.id == id && entry.owner.as_deref() == Some(sender))
    }

    fn close_owned(&mut self, id: u32, sender: &UniqueName<'_>) -> Option<Recipient> {
        let index = self.owned_index(id, sender)?;
        Some(self.entries.remove(index).recipient())
    }

    fn apply_action(&mut self, id: u32, action: &str) -> Result<(Recipient, bool), String> {
        let index = self
            .entries
            .iter()
            .position(|entry| entry.snapshot.id == id)
            .ok_or("Notification is gone")?;
        let entry = &mut self.entries[index];
        let known = if action == "default" {
            entry.snapshot.default_action
        } else {
            entry.snapshot.actions.iter().any(|item| item.key == action)
        };
        if !known {
            return Err("Unknown notification action".into());
        }
        let recipient = entry.recipient();
        if entry.snapshot.resident {
            entry.hide_popup();
            return Ok((recipient, false));
        }
        self.entries.remove(index);
        self.save_history(None, &[id]);
        Ok((recipient, true))
    }

    fn save_history(&mut self, changed: Option<u32>, removed: &[u32]) {
        if let Some(history) = &mut self.history
            && let Err(error) = history.save(&self.entries, self.next_id, changed, removed)
        {
            eprintln!("Notification history save: {error}");
        }
    }

    /// Ends due popups. Transient notifications leave with them.
    fn expire(&mut self, now: Instant) -> Vec<Recipient> {
        let mut closed = Vec::new();
        self.entries.retain_mut(|entry| {
            if entry.deadline.is_some_and(|deadline| deadline <= now) {
                entry.hide_popup();
                if entry.snapshot.transient {
                    closed.push(entry.recipient());
                    return false;
                }
            }
            true
        });
        closed
    }

    fn set_hovered(&mut self, hovered: bool) {
        if self.hovered == hovered {
            return;
        }
        self.hovered = hovered;
        let now = Instant::now();
        for entry in &mut self.entries {
            if hovered {
                if let Some(deadline) = entry.deadline.take() {
                    entry.remaining = Some(deadline.saturating_duration_since(now));
                }
            } else if let Some(remaining) = entry.remaining.take() {
                entry.deadline = Some(now + remaining);
            }
        }
    }

    fn timeout(&self, requested_ms: i32) -> Option<Duration> {
        let millis = match requested_ms {
            0 => return None,
            value if value > 0 => value as u64,
            _ => u64::from(self.preferences.timeout_seconds.clamp(1, 600)) * 1000,
        };
        Some(Duration::from_millis(millis.max(2000)))
    }

    /// Recomputes Do Not Disturb and hides popups it now silences. Returns
    /// transient notifications that leave with their popup.
    fn refresh_quiet(&mut self, now: NaiveDateTime) -> Vec<Recipient> {
        let preferences = &self.preferences;
        let quiet = if preferences.do_not_disturb {
            Some("manual")
        } else if preferences.schedule && scheduled(preferences, now) {
            Some("schedule")
        } else if preferences.fullscreen && !self.fullscreen.is_empty() {
            Some("fullscreen")
        } else {
            None
        };
        let started = quiet.is_some() && self.quiet.is_none();
        self.quiet = quiet;
        let mut closed = Vec::new();
        self.entries.retain_mut(|entry| {
            entry.snapshot.breakthrough = bypasses(preferences, &entry.snapshot);
            if started && entry.snapshot.popup && !entry.snapshot.breakthrough {
                entry.hide_popup();
                if entry.snapshot.transient {
                    closed.push(entry.recipient());
                    return false;
                }
            }
            true
        });
        closed
    }

    fn apply_preferences(
        &mut self,
        preferences: NotificationPreferences,
        now: NaiveDateTime,
    ) -> Vec<Recipient> {
        let first = !self.preferences_loaded;
        self.preferences = preferences;
        self.preferences_loaded = true;
        let ended = self.refresh_quiet(now);
        if first {
            for index in (0..self.entries.len()).rev() {
                if self.entries[index].snapshot.fullscreen_alarm {
                    self.update_popup(index, true);
                }
            }
        }
        ended
    }

    fn claim(&mut self, output: String) -> bool {
        release_host(self);
        if !self.entries.iter().any(|entry| entry.snapshot.popup) {
            return false;
        }
        match &self.popup_host {
            Some(host) => *host == output,
            None => {
                self.popup_host = Some(output);
                true
            }
        }
    }

    fn next_deadline(&self) -> Option<Instant> {
        self.entries.iter().filter_map(|entry| entry.deadline).min()
    }
}

fn daemon() -> &'static Mutex<Daemon> {
    static DAEMON: OnceLock<Mutex<Daemon>> = OnceLock::new();
    DAEMON.get_or_init(|| Mutex::new(Daemon::new()))
}

fn updates() -> &'static watch::Sender<NotificationCenter> {
    static UPDATES: OnceLock<watch::Sender<NotificationCenter>> = OnceLock::new();
    UPDATES.get_or_init(|| watch::channel(Daemon::new().center()).0)
}

fn timers() -> &'static Notify {
    static TIMERS: OnceLock<Notify> = OnceLock::new();
    TIMERS.get_or_init(Notify::new)
}

fn publish(daemon: &mut Daemon) {
    release_host(daemon);
    updates().send_replace(daemon.center());
    timers().notify_one();
}

/// Starts the D-Bus server and timer once for the process.
fn ensure_started() {
    static STARTED: OnceLock<()> = OnceLock::new();
    STARTED.get_or_init(|| {
        tokio::spawn(serve());
        tokio::spawn(expire_popups());
    });
}

async fn serve() {
    while !start_server(own_name).await {
        let _ = tokio::time::timeout(Duration::from_secs(5), server_retry().notified()).await;
    }
}

fn server_retry() -> &'static Notify {
    static RETRY: OnceLock<Notify> = OnceLock::new();
    RETRY.get_or_init(Notify::new)
}

pub(crate) fn retry() {
    ensure_started();
    server_retry().notify_one();
}

async fn start_server(claim: impl AsyncFnOnce(Server) -> Result<zbus::Connection, String>) -> bool {
    let (ready, server) = watch::channel(false);
    let result = tokio::time::timeout(Duration::from_secs(3), claim(Server { ready: server }))
        .await
        .unwrap_or_else(|_| Err("Notification D-Bus ownership timed out".into()));
    match result {
        Ok(connection) => {
            let guid = connection.server_guid().to_string();
            let history = tokio::task::spawn_blocking(move || history::open(&guid)).await;
            let mut daemon = daemon().lock().await;
            match history {
                Ok(Ok((history, entries, next_id))) => {
                    daemon.history = Some(history);
                    daemon.entries = entries;
                    daemon.next_id = next_id;
                }
                Ok(Err(error)) => eprintln!("Notification history open: {error}"),
                Err(error) => eprintln!("Notification history worker: {error}"),
            }
            daemon.connection = Some(connection);
            daemon.error = None;
            publish(&mut daemon);
            // Calls can arrive as soon as the bus grants the name.
            ready.send_replace(true);
            true
        }
        Err(error) => {
            let mut daemon = daemon().lock().await;
            if daemon.error.as_deref() != Some(error.as_str()) {
                daemon.error = Some(error);
                publish(&mut daemon);
            }
            false
        }
    }
}

async fn own_name(server: Server) -> Result<zbus::Connection, String> {
    use zbus::fdo::{RequestNameFlags, RequestNameReply};
    let connection = zbus::Connection::session()
        .await
        .map_err(|e| e.to_string())?;
    connection
        .object_server()
        .at(PATH, BoundedServer(server))
        .await
        .map_err(|e| e.to_string())?;
    let reply = connection
        .request_name_with_flags(NAME, RequestNameFlags::DoNotQueue.into())
        .await;
    match reply {
        Ok(RequestNameReply::PrimaryOwner | RequestNameReply::AlreadyOwner) => Ok(connection),
        Ok(_) | Err(zbus::Error::NameTaken) => Err("Another notification daemon is running".into()),
        Err(error) => Err(error.to_string()),
    }
}

async fn expire_popups() {
    loop {
        let (next_popup, next_schedule, next_retry) = {
            let daemon = daemon().lock().await;
            let now_instant = Instant::now();
            (
                daemon.next_deadline(),
                next_schedule_boundary(&daemon.preferences, Local::now().naive_local())
                    .map(|delay| now_instant + delay),
                daemon
                    .history
                    .as_ref()
                    .is_some_and(History::needs_retry)
                    .then(|| now_instant + Duration::from_secs(30)),
            )
        };
        let deadline = [next_popup, next_schedule, next_retry]
            .into_iter()
            .flatten()
            .min();
        let wake = timers().notified();
        if let Some(deadline) = deadline {
            let _ = tokio::time::timeout_at(deadline.into(), wake).await;
        } else {
            wake.await;
        }
        let mut daemon = daemon().lock().await;
        let before = daemon.center();
        let mut ended = daemon.refresh_quiet(Local::now().naive_local());
        ended.extend(daemon.expire(Instant::now()));
        if daemon.history.as_ref().is_some_and(History::needs_retry) {
            daemon.save_history(None, &[]);
        }
        release_host(&mut daemon);
        let after = daemon.center();
        if after != before {
            updates().send_replace(after);
        }
        let connection = daemon.connection.clone();
        drop(daemon);
        closed(connection, ended, EXPIRED).await;
    }
}

fn release_host(daemon: &mut Daemon) {
    if !daemon.entries.iter().any(|entry| entry.snapshot.popup) {
        daemon.popup_host = None;
        daemon.hovered = false;
    }
}

/// The first output to claim a non-empty stack hosts it until it empties.
pub(crate) async fn claim_popups(output: String) -> bool {
    let mut daemon = daemon().lock().await;
    let unclaimed = daemon.popup_host.is_none();
    let claimed = daemon.claim(output);
    if claimed && unclaimed {
        publish(&mut daemon);
    }
    claimed
}

pub(crate) async fn subscribe(sink: StreamSink<NotificationCenter>) {
    ensure_started();
    let mut changes = updates().subscribe();
    loop {
        let center = changes.borrow_and_update().clone();
        if sink.add(center).is_err() || changes.changed().await.is_err() {
            return;
        }
    }
}

pub(crate) async fn configure(preferences: NotificationPreferences) {
    let mut daemon = daemon().lock().await;
    let ended = daemon.apply_preferences(preferences, Local::now().naive_local());
    publish(&mut daemon);
    timers().notify_one();
    let connection = daemon.connection.clone();
    drop(daemon);
    if tokio::time::timeout(Duration::from_secs(2), closed(connection, ended, EXPIRED))
        .await
        .is_err()
    {
        eprintln!("Timed out sending notification close signals after settings change");
    }
}

pub(crate) async fn fullscreen(output: String, fullscreen: bool) {
    let mut daemon = daemon().lock().await;
    let changed = if fullscreen {
        daemon.fullscreen.insert(output)
    } else {
        daemon.fullscreen.remove(&output)
    };
    if !changed {
        return;
    }
    let ended = daemon.refresh_quiet(Local::now().naive_local());
    publish(&mut daemon);
    timers().notify_one();
    let connection = daemon.connection.clone();
    drop(daemon);
    closed(connection, ended, EXPIRED).await;
}

pub(crate) async fn hover(hovered: bool) {
    let mut daemon = daemon().lock().await;
    let hovered = hovered && daemon.entries.iter().any(|entry| entry.snapshot.popup);
    daemon.set_hovered(hovered);
    timers().notify_one();
}

pub(crate) async fn dismiss(id: Option<u32>) -> Result<(), String> {
    dismiss_matching(id, None, None).await
}

pub(crate) async fn clear(urgency: Option<u8>, group: Option<&str>) -> Result<(), String> {
    dismiss_matching(None, urgency, group).await
}

async fn dismiss_matching(
    id: Option<u32>,
    urgency: Option<u8>,
    group: Option<&str>,
) -> Result<(), String> {
    let mut daemon = daemon().lock().await;
    let clear_critical = daemon.preferences.clear_critical || urgency.is_some() || group.is_some();
    let removed = remove_matching(&mut daemon.entries, id, urgency, group, clear_critical);
    if removed.is_empty() {
        return if id.is_some() {
            Err("Notification is gone".into())
        } else {
            Ok(())
        };
    }
    let removed_ids = removed.iter().map(|item| item.id).collect::<Vec<_>>();
    daemon.save_history(None, &removed_ids);
    publish(&mut daemon);
    let connection = daemon.connection.clone();
    drop(daemon);
    closed(connection, removed, DISMISSED).await;
    Ok(())
}

fn remove_matching(
    entries: &mut Vec<Entry>,
    id: Option<u32>,
    urgency: Option<u8>,
    group: Option<&str>,
    clear_critical: bool,
) -> Vec<Recipient> {
    let mut removed = Vec::new();
    entries.retain(|entry| {
        let item = &entry.snapshot;
        let matches = match id {
            Some(id) => id == item.id,
            None => {
                !item.resident
                    && !item.transient
                    && (clear_critical || item.urgency != 2)
                    && urgency.is_none_or(|urgency| urgency == item.urgency)
                    && group.is_none_or(|group| {
                        group
                            == if item.desktop_entry.is_empty() {
                                item.app_name.as_str()
                            } else {
                                item.desktop_entry.as_str()
                            }
                    })
            }
        };
        if matches {
            removed.push(entry.recipient());
        }
        !matches
    });
    removed
}

/// Invokes an action; non-resident notifications close afterwards.
pub(crate) async fn invoke(id: u32, action: &str) -> Result<(), String> {
    let mut daemon = daemon().lock().await;
    let (recipient, dismissed) = daemon.apply_action(id, action)?;
    publish(&mut daemon);
    let connection = daemon.connection.clone();
    drop(daemon);
    if let Some(emitter) = notification_emitter(connection.as_ref(), &recipient)
        && let Err(error) = Server::action_invoked(&emitter, id, action).await
    {
        eprintln!("Notification signal ActionInvoked: {error}");
    }
    if dismissed {
        closed(connection, vec![recipient], DISMISSED).await;
    }
    Ok(())
}

#[cfg(test)]
mod tests;
