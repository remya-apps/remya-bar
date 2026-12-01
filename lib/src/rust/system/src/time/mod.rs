mod cli;
mod model;
mod spec;
mod store;

use std::collections::VecDeque;
use std::path::PathBuf;
use std::sync::OnceLock;
use std::time::Duration;

use chrono::{DateTime, Local};
use flutter_rust_bridge::for_generated::futures::future::{Either, select};
use tokio::sync::{Mutex, Notify, OnceCell, broadcast, watch};
use tokio::time::{sleep, timeout};

use crate::api::{CountdownItem, StopwatchState, TimePreview, TimeSnapshot};
use crate::notifications::send::{self, Event, Message};

pub(crate) use cli::cli;

use model::{Countdown, Fired, State, Status};
use spec::Spec;

const FIVE_MINUTES: i64 = 300_000;

struct Engine {
    state: State,
    path: Option<PathBuf>,
    show_requests: u32,
    notifications: VecDeque<(u32, Countdown)>,
    sound: watch::Sender<Option<i64>>,
}

pub(crate) fn start() {
    static STARTED: OnceLock<()> = OnceLock::new();
    STARTED.get_or_init(|| {
        let events = send::events();
        tokio::spawn(expire_countdowns());
        tokio::spawn(notification_events(events));
    });
}

fn wake() -> &'static Notify {
    static WAKE: Notify = Notify::const_new();
    &WAKE
}

fn updates() -> &'static watch::Sender<TimeSnapshot> {
    static UPDATES: OnceLock<watch::Sender<TimeSnapshot>> = OnceLock::new();
    UPDATES.get_or_init(|| watch::channel(TimeSnapshot::default()).0)
}

async fn engine() -> &'static Mutex<Engine> {
    static ENGINE: OnceCell<Mutex<Engine>> = OnceCell::const_new();
    ENGINE
        .get_or_init(|| async {
            let path = store::path();
            let load_path = path.clone();
            let mut state = match tokio::task::spawn_blocking(move || {
                load_path.as_deref().map(store::load).unwrap_or_default()
            })
            .await
            {
                Ok(state) => state,
                Err(error) => {
                    eprintln!("Countdown state load: {error}");
                    State::default()
                }
            };
            let before = state.clone();
            state
                .items
                .retain(|item| !matches!(item.status, Status::Finished { .. }));
            if state
                .pinned
                .is_some_and(|id| id != 0 && !state.items.iter().any(|item| item.id == id))
            {
                state.pinned = None;
            }
            let mut fired: Vec<_> = state
                .items
                .iter()
                .filter(|item| matches!(item.status, Status::Ringing { .. }))
                .cloned()
                .collect();
            let now = now_ms();
            fired.extend(state.tick(now, true));
            let (sound, receiver) = watch::channel(None);
            tokio::spawn(alarm_sound(receiver));
            let engine = Engine {
                state,
                path,
                show_requests: 0,
                notifications: VecDeque::new(),
                sound,
            };
            if engine.state != before {
                engine.save().await;
            }
            engine.publish();
            dispatch_alerts(fired);
            Mutex::new(engine)
        })
        .await
}

pub(crate) async fn subscribe() -> watch::Receiver<TimeSnapshot> {
    start();
    engine().await;
    updates().subscribe()
}

impl Engine {
    async fn save(&self) {
        let Some(path) = self.path.clone() else {
            eprintln!("Countdown state save requires an absolute XDG_STATE_HOME or HOME");
            return;
        };
        let state = self.state.clone();
        match tokio::task::spawn_blocking(move || store::save(&path, &state)).await {
            Ok(Ok(())) => {}
            Ok(Err(error)) => eprintln!("Countdown state save: {error}"),
            Err(error) => eprintln!("Countdown state worker: {error}"),
        }
    }

    fn publish(&self) {
        let sound_until = self.state.ringing_until(now_ms());
        self.sound.send_if_modified(|until| {
            if *until == sound_until {
                return false;
            }
            *until = sound_until;
            true
        });

        let mut items: Vec<_> = self.state.items.iter().collect();
        items.sort_by_key(|item| display_order(item.status));
        updates().send_replace(TimeSnapshot {
            items: items.into_iter().map(snapshot_item).collect(),
            stopwatch: StopwatchState {
                accumulated_ms: self.state.stopwatch.accumulated_ms,
                started_ms: self.state.stopwatch.started_ms,
                laps_ms: self.state.stopwatch.laps.clone(),
            },
            primary: self.state.primary(),
            pinned: self.state.pinned,
            show_requests: self.show_requests,
            can_undo: self.state.can_undo(),
        });
    }

    async fn apply<T>(
        &mut self,
        action: impl FnOnce(&mut Engine, i64) -> Result<T, String>,
    ) -> Result<T, String> {
        let before = self.state.clone();
        let show_requests = self.show_requests;
        let now = now_ms();
        let mut fired = self.state.tick(now, false);
        let result = action(self, now);
        fired.extend(self.state.tick(now, false));
        if self.state != before || self.show_requests != show_requests {
            fired.extend(
                self.state
                    .items
                    .iter()
                    .filter(|item| {
                        persistent(item.status)
                            && !before.items.iter().any(|prior| prior.id == item.id)
                            && !fired.iter().any(|prior| prior.id == item.id)
                    })
                    .cloned()
                    .collect::<Vec<_>>(),
            );
            self.save().await;
            self.publish();
            self.notifications.retain(|(id, item)| {
                let stale = persistent(item.status) && !is_current(&self.state, item);
                if stale {
                    tokio::spawn(send::close(*id));
                }
                !stale
            });
            dispatch_alerts(fired);
            wake().notify_one();
        }
        result
    }
}

async fn mutate<T: Send + 'static>(
    action: impl FnOnce(&mut Engine, i64) -> Result<T, String> + Send + 'static,
) -> Result<T, String> {
    start();
    // Keep save and publication serialized even if a caller goes away.
    tokio::spawn(async move { engine().await.lock().await.apply(action).await })
        .await
        .map_err(|error| error.to_string())?
}

async fn expire_countdowns() {
    loop {
        let next_wake = engine().await.lock().await.state.next_wake(now_ms());
        if let Some(deadline) = next_wake {
            // Wall clock can step and tokio time stops during suspend.
            let delay = deadline.saturating_sub(now_ms()).clamp(0, 60_000) as u64;
            let _ = timeout(Duration::from_millis(delay), wake().notified()).await;
        } else {
            wake().notified().await;
        }
        let _ = engine().await.lock().await.apply(|_, _| Ok(())).await;
    }
}

fn now_ms() -> i64 {
    Local::now().timestamp_millis()
}

fn display_order(status: Status) -> (u8, i64) {
    match status {
        Status::Ringing { since_ms, .. } => (0, since_ms),
        Status::Missed { .. } => (1, 0),
        Status::Finished { .. } => (2, 0),
        Status::Running { due_ms } => (3, due_ms),
        Status::Paused { left_ms } => (4, left_ms),
    }
}

fn snapshot_item(item: &Countdown) -> CountdownItem {
    let left_ms = if let Status::Paused { left_ms } = item.status {
        left_ms
    } else {
        0
    };
    CountdownItem {
        id: item.id,
        label: item.label.clone(),
        alarm: item.alarm,
        ring: item.ring,
        status: item.status.name().into(),
        due_ms: item.status.due_ms().unwrap_or(0),
        left_ms,
        total_ms: item.total_ms,
    }
}

pub(crate) fn preview(text: &str) -> Result<TimePreview, String> {
    let spec = spec::parse(text, Local::now())?;
    Ok(TimePreview {
        alarm: spec.alarm,
        due_ms: spec.due_ms,
        label: spec.label,
    })
}

pub(crate) async fn add(text: String, ring: Option<bool>) -> Result<u32, String> {
    add_countdown(spec::parse(&text, Local::now())?, ring, false).await
}

async fn add_countdown(spec: Spec, ring: Option<bool>, pin: bool) -> Result<u32, String> {
    mutate(move |engine, _| {
        let id = engine.state.add(spec, ring)?;
        if pin {
            engine.state.pinned = Some(id);
        }
        Ok(id)
    })
    .await
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Target {
    Primary,
    Id(u32),
    All,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Action {
    Pause,
    Resume,
    Toggle,
    Reset,
    Cancel,
    Dismiss,
    Snooze(i64),
    Extend(i64),
}

impl Action {
    fn named(name: &str) -> Option<Self> {
        match name {
            "pause" => Some(Self::Pause),
            "resume" => Some(Self::Resume),
            "toggle" => Some(Self::Toggle),
            "reset" => Some(Self::Reset),
            "cancel" => Some(Self::Cancel),
            "dismiss" => Some(Self::Dismiss),
            _ => None,
        }
    }

    fn apply(self, state: &mut State, id: u32, now: i64) -> Result<(), String> {
        match self {
            Self::Pause => state.pause(id, now),
            Self::Resume => state.resume(id, now),
            Self::Toggle => state.toggle(id, now),
            Self::Reset => state.reset(id, now),
            Self::Cancel => state.cancel(id, now),
            Self::Dismiss => state.dismiss(id),
            Self::Snooze(ms) => state.snooze(id, now, ms),
            Self::Extend(ms) => state.extend(id, now, ms),
        }
    }
}

pub(crate) async fn action(id: u32, name: &str) -> Result<(), String> {
    let action = match name {
        "snooze" => Some(Action::Snooze(FIVE_MINUTES)),
        "add1" => Some(Action::Extend(60_000)),
        "sub1" => Some(Action::Extend(-60_000)),
        name => Action::named(name),
    }
    .ok_or("Unknown countdown action")?;
    apply_action(Target::Id(id), action).await
}

async fn apply_action(target: Target, action: Action) -> Result<(), String> {
    mutate(move |engine, now| {
        let state = &mut engine.state;
        let id = match target {
            Target::Id(id) => id,
            Target::Primary if action == Action::Dismiss => {
                let Some(item) = state
                    .items
                    .iter()
                    .filter(|item| item.status.dismissible())
                    .min_by_key(|item| display_order(item.status))
                else {
                    return Err(if state.items.is_empty() {
                        "No countdowns"
                    } else {
                        "Nothing to dismiss"
                    }
                    .into());
                };
                item.id
            }
            Target::Primary => state.primary().ok_or("No countdowns")?,
            Target::All => {
                let ids: Vec<_> = state.items.iter().map(|item| item.id).collect();
                let mut result = Err("No countdowns".into());
                for id in ids {
                    let next = action.apply(state, id, now);
                    if result.is_err() {
                        result = next;
                    }
                }
                return result;
            }
        };
        action.apply(state, id, now)
    })
    .await
}

pub(crate) async fn undo() -> Result<(), String> {
    mutate(|engine, _| engine.state.undo()).await
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum StopwatchAction {
    Start,
    Toggle,
    Lap,
    Reset,
}

impl StopwatchAction {
    fn named(name: &str) -> Option<Self> {
        match name {
            "start" => Some(Self::Start),
            "toggle" => Some(Self::Toggle),
            "lap" => Some(Self::Lap),
            "reset" => Some(Self::Reset),
            _ => None,
        }
    }
}

pub(crate) async fn stopwatch_action(name: &str) -> Result<(), String> {
    let action = StopwatchAction::named(name).ok_or("Unknown stopwatch action")?;
    stopwatch(action).await.map(|_| ())
}

async fn stopwatch(action: StopwatchAction) -> Result<(model::Stopwatch, i64), String> {
    mutate(move |engine, now| {
        let stopwatch = &mut engine.state.stopwatch;
        match action {
            StopwatchAction::Start => stopwatch.start(now),
            StopwatchAction::Toggle => stopwatch.toggle(now),
            StopwatchAction::Lap => stopwatch.lap(now)?,
            StopwatchAction::Reset => stopwatch.reset(),
        }
        Ok((stopwatch.clone(), stopwatch.elapsed(now)))
    })
    .await
}

pub(crate) async fn pin(target: Option<u32>) -> Result<(), String> {
    mutate(move |engine, _| engine.state.pin(target)).await
}

async fn pin_primary() -> Result<(), String> {
    mutate(|engine, _| {
        let id = engine.state.primary().ok_or("No countdowns")?;
        engine.state.pin(Some(id))
    })
    .await
}

async fn show() -> Result<(), String> {
    mutate(|engine, _| {
        engine.show_requests = engine.show_requests.wrapping_add(1);
        Ok(())
    })
    .await
}

async fn wait(id: u32) -> Result<(), String> {
    let mut updates = subscribe().await;
    loop {
        updates.borrow_and_update();
        {
            let engine = engine().await.lock().await;
            match engine.state.outcome(id) {
                Some(true) => return Ok(()),
                Some(false) => return Err(format!("Countdown {id} was cancelled")),
                None => match engine.state.items.iter().find(|item| item.id == id) {
                    Some(item) if item.status.dismissible() => return Ok(()),
                    Some(_) => {}
                    None => return Err(model::missing(id)),
                },
            }
        }
        updates.changed().await.map_err(|error| error.to_string())?;
    }
}

fn local_due(ms: i64) -> Option<DateTime<Local>> {
    DateTime::from_timestamp_millis(ms).map(|due| due.with_timezone(&Local))
}

fn persistent(status: Status) -> bool {
    matches!(status, Status::Ringing { .. } | Status::Missed { .. })
}

fn is_current(state: &State, item: &Countdown) -> bool {
    state
        .items
        .iter()
        .any(|current| current.id == item.id && current.status == item.status)
}

fn dispatch_alerts(fired: Vec<Fired>) {
    for item in fired {
        tokio::spawn(deliver_alert(item));
    }
}

async fn deliver_alert(item: Countdown) {
    let mut attempts = 0;
    let id = loop {
        attempts += 1;
        match send::send(alert(&item)).await {
            Ok(id) => break id,
            Err(error) if attempts == 30 => {
                eprintln!("Countdown notification: {error}");
                return;
            }
            Err(_) => {}
        }
        sleep(Duration::from_secs(1)).await;
        if persistent(item.status) && !is_current(&engine().await.lock().await.state, &item) {
            return;
        }
    };

    let mut engine = engine().await.lock().await;
    if persistent(item.status)
        && (!is_current(&engine.state, &item)
            || engine.notifications.iter().any(|(_, prior)| prior == &item))
    {
        drop(engine);
        send::close(id).await;
        return;
    }
    engine.notifications.retain(|(prior, _)| *prior != id);
    if engine.notifications.len() == 32
        && let Some((old_id, old_item)) = engine.notifications.pop_front()
        && persistent(old_item.status)
    {
        tokio::spawn(send::close(old_id));
    }
    engine.notifications.push_back((id, item));
}

fn alert(item: &Countdown) -> Message {
    let due = item
        .status
        .due_ms()
        .and_then(local_due)
        .map(|due| due.format("%H:%M").to_string())
        .unwrap_or_default();
    let actions = |values: &[(&str, &str)]| {
        values
            .iter()
            .map(|&(key, label)| (key.into(), label.into()))
            .collect()
    };
    let label = item.label.replace(['•', '·'], "");
    let mut message = Message {
        summary: if label.trim().is_empty() {
            if item.alarm && persistent(item.status) {
                "Alarm".into()
            } else {
                "Timer".into()
            }
        } else {
            label
        },
        ..Default::default()
    };
    match item.status {
        Status::Finished { .. } => {
            message.urgency = 1;
            message.sound_name = Some("complete".into());
            message.timeout_ms = -1;
            if item.alarm {
                message.body = format!("Alarm for {due}");
            } else {
                message.body = format!("{} timer finished", duration_text(item.total_ms));
                message.actions = actions(&[("repeat", "Repeat"), ("add5", "+5 min")]);
            }
        }
        Status::Ringing { .. } => {
            message.urgency = 2;
            message.fullscreen_alarm = true;
            // A re-exec sends it again; saved history would keep every copy.
            message.transient = true;
            message.body = due;
            message.suppress_sound = true;
            message.actions = actions(&[("dismiss", "Dismiss"), ("snooze", "Snooze 5 min")]);
        }
        Status::Missed { .. } => {
            message.urgency = 2;
            message.fullscreen_alarm = true;
            message.transient = true;
            message.body = format!("Missed at {due}");
            message.actions = actions(&[("dismiss", "Dismiss")]);
        }
        _ => unreachable!("only due countdowns produce notifications"),
    }
    message
}

fn duration_text(mut ms: i64) -> String {
    let mut parts = Vec::new();
    for (unit, scale) in [("d", 86_400_000), ("h", 3_600_000), ("m", 60_000)] {
        if ms >= scale {
            parts.push(format!("{}{unit}", ms / scale));
            ms %= scale;
        }
    }
    if ms > 0 || parts.is_empty() {
        let seconds = format!("{:.3}", ms as f64 / 1_000.0);
        parts.push(format!(
            "{}s",
            seconds.trim_end_matches('0').trim_end_matches('.')
        ));
    }
    parts.join(" ")
}

async fn notification_events(mut events: broadcast::Receiver<Event>) {
    loop {
        let event = match events.recv().await {
            Ok(event) => event,
            Err(broadcast::error::RecvError::Lagged(_)) => continue,
            Err(broadcast::error::RecvError::Closed) => return,
        };
        let mut engine = engine().await.lock().await;
        if let Err(error) = engine
            .apply(|engine, now| notification_action(engine, event, now))
            .await
        {
            eprintln!("Countdown notification action: {error}");
        }
    }
}

fn notification_action(engine: &mut Engine, event: Event, now: i64) -> Result<(), String> {
    let id = match &event {
        Event::Action { id, .. } | Event::Closed { id, .. } => *id,
    };
    let Some(index) = engine.notifications.iter().position(|(key, _)| *key == id) else {
        return Ok(());
    };
    // ActionInvoked is followed by Closed for the same notification.
    let (_, item) = engine.notifications.remove(index).unwrap();
    let state = &mut engine.state;
    let active = persistent(item.status) && is_current(state, &item);
    match event {
        Event::Closed { reason: 2, .. } if active => state.dismiss(item.id),
        Event::Action { key, .. } => match key.as_str() {
            "dismiss" if active => state.dismiss(item.id),
            "snooze" if active => state.snooze(item.id, now, FIVE_MINUTES),
            "repeat" | "add5" if !item.alarm && matches!(item.status, Status::Finished { .. }) => {
                let total_ms = if key == "repeat" {
                    item.total_ms
                } else {
                    FIVE_MINUTES
                };
                state.add(
                    Spec {
                        alarm: false,
                        due_ms: now.saturating_add(total_ms),
                        total_ms,
                        label: item.label,
                    },
                    Some(item.ring),
                )?;
                Ok(())
            }
            _ => Ok(()),
        },
        _ => Ok(()),
    }
}

async fn alarm_sound(mut until: watch::Receiver<Option<i64>>) {
    while until
        .wait_for(|until| until.is_some_and(|until| until > now_ms()))
        .await
        .is_ok()
    {
        // The bridge generator's parser rejects the `super let` in `pin!` expansion.
        let playback = Box::pin(play_alarm());
        let deadline = Box::pin(sound_deadline(&mut until));
        if let Either::Left(((), deadline)) = select(playback, deadline).await {
            deadline.await;
        }
    }
}

async fn sound_deadline(until: &mut watch::Receiver<Option<i64>>) {
    loop {
        let remaining = until
            .borrow_and_update()
            .map_or(0, |until| until.saturating_sub(now_ms()));
        if remaining <= 0 {
            return;
        }
        if !matches!(
            timeout(Duration::from_millis(remaining as u64), until.changed()).await,
            Ok(Ok(()))
        ) {
            return;
        }
    }
}

async fn play_alarm() {
    loop {
        let child = tokio::process::Command::new("canberra-gtk-play")
            .args(["-i", "alarm-clock-elapsed", "-d", "Alarm"])
            .kill_on_drop(true)
            .spawn();
        match child {
            Ok(mut child) => {
                let _ = child.wait().await;
            }
            Err(error) => {
                eprintln!("Countdown alarm sound: {error}");
                return;
            }
        }
        sleep(Duration::from_secs(1)).await;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_ringing_and_missed_countdowns_request_a_fullscreen_alarm() {
        let due_ms = 60_000;
        let mut item = Countdown {
            id: 1,
            label: String::new(),
            alarm: true,
            ring: true,
            total_ms: 60_000,
            status: Status::Finished {
                due_ms,
                until_ms: 120_000,
            },
        };
        assert!(!alert(&item).fullscreen_alarm);
        item.status = Status::Ringing {
            due_ms,
            since_ms: due_ms,
        };
        assert!(alert(&item).fullscreen_alarm);
        item.status = Status::Missed { due_ms };
        assert!(alert(&item).fullscreen_alarm);
    }

    #[test]
    fn a_snooze_action_consumes_the_notification_before_the_close_signal() {
        let mut state = State::default();
        let id = state
            .add(
                Spec {
                    alarm: true,
                    due_ms: 60_000,
                    total_ms: 60_000,
                    label: String::new(),
                },
                None,
            )
            .unwrap();
        let fired = state.tick(60_000, false).pop().unwrap();
        let mut engine = Engine {
            state,
            path: None,
            show_requests: 0,
            notifications: VecDeque::from([(99, fired)]),
            sound: watch::channel(None).0,
        };
        notification_action(
            &mut engine,
            Event::Action {
                id: 99,
                key: "snooze".into(),
            },
            61_000,
        )
        .unwrap();
        notification_action(&mut engine, Event::Closed { id: 99, reason: 2 }, 61_000).unwrap();
        assert!(engine.notifications.is_empty());
        assert_eq!(engine.state.primary(), Some(id));
        assert_eq!(
            engine.state.items[0].status,
            Status::Running { due_ms: 361_000 }
        );
        assert!(engine.state.items[0].ring);
    }
}
