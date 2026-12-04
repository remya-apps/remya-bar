use serde::{Deserialize, Serialize};

use super::spec::Spec;

const MAX_ITEMS: usize = 64;
const MAX_OUTCOMES: usize = 64;
const MAX_LAPS: usize = 200;

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub(super) struct Countdown {
    pub id: u32,
    pub label: String,
    pub alarm: bool,
    pub ring: bool,
    pub total_ms: i64,
    pub status: Status,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub(super) enum Status {
    Running { due_ms: i64 },
    Paused { left_ms: i64 },
    Ringing { since_ms: i64, due_ms: i64 },
    Missed { due_ms: i64 },
    Finished { due_ms: i64, until_ms: i64 },
}

impl Status {
    pub(super) fn name(self) -> &'static str {
        match self {
            Self::Running { .. } => "running",
            Self::Paused { .. } => "paused",
            Self::Ringing { .. } => "ringing",
            Self::Missed { .. } => "missed",
            Self::Finished { .. } => "finished",
        }
    }

    pub(super) fn dismissible(self) -> bool {
        matches!(
            self,
            Self::Ringing { .. } | Self::Missed { .. } | Self::Finished { .. }
        )
    }

    pub(super) fn due_ms(self) -> Option<i64> {
        match self {
            Self::Running { due_ms }
            | Self::Ringing { due_ms, .. }
            | Self::Missed { due_ms }
            | Self::Finished { due_ms, .. } => Some(due_ms),
            Self::Paused { .. } => None,
        }
    }
}

pub(super) type Fired = Countdown;

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub(super) struct State {
    pub next_id: u32,
    pub items: Vec<Countdown>,
    pub stopwatch: Stopwatch,
    pub pinned: Option<u32>,
    pub outcomes: Vec<Outcome>,
    #[serde(skip)]
    last_cancelled: Option<Countdown>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub(super) struct Outcome {
    pub id: u32,
    pub done: bool,
}

impl Default for State {
    fn default() -> Self {
        Self {
            next_id: 1,
            items: Vec::new(),
            stopwatch: Stopwatch::default(),
            pinned: None,
            outcomes: Vec::new(),
            last_cancelled: None,
        }
    }
}

impl State {
    pub(super) fn add(&mut self, spec: Spec, ring: Option<bool>) -> Result<u32, String> {
        self.check_capacity()?;
        let id = self.next_id;
        self.next_id = id.checked_add(1).ok_or("No countdown IDs available")?;
        self.items.push(Countdown {
            id,
            label: spec.label,
            alarm: spec.alarm,
            ring: ring.unwrap_or(spec.alarm),
            total_ms: spec.total_ms,
            status: Status::Running {
                due_ms: spec.due_ms,
            },
        });
        Ok(id)
    }

    fn check_capacity(&self) -> Result<(), String> {
        if self.items.len() >= MAX_ITEMS {
            return Err("Too many countdowns".into());
        }
        Ok(())
    }

    fn item(&mut self, id: u32) -> Result<&mut Countdown, String> {
        self.items
            .iter_mut()
            .find(|item| item.id == id)
            .ok_or_else(|| missing(id))
    }

    fn remove(&mut self, index: usize) -> Countdown {
        let item = self.items.remove(index);
        if self.pinned == Some(item.id) {
            self.pinned = None;
        }
        item
    }

    pub(super) fn pause(&mut self, id: u32, now_ms: i64) -> Result<(), String> {
        let item = self.item(id)?;
        if item.alarm {
            return Err("Alarms cannot be paused".into());
        }
        let Status::Running { due_ms } = item.status else {
            return Err("Countdown is not running".into());
        };
        item.status = Status::Paused {
            left_ms: due_ms.saturating_sub(now_ms).max(0),
        };
        Ok(())
    }

    pub(super) fn resume(&mut self, id: u32, now_ms: i64) -> Result<(), String> {
        let item = self.item(id)?;
        let Status::Paused { left_ms } = item.status else {
            return Err("Countdown is not paused".into());
        };
        item.status = Status::Running {
            due_ms: now_ms.saturating_add(left_ms),
        };
        Ok(())
    }

    pub(super) fn toggle(&mut self, id: u32, now_ms: i64) -> Result<(), String> {
        if matches!(self.item(id)?.status, Status::Paused { .. }) {
            self.resume(id, now_ms)
        } else {
            self.pause(id, now_ms)
        }
    }

    pub(super) fn reset(&mut self, id: u32, now_ms: i64) -> Result<(), String> {
        let item = self.item(id)?;
        if item.alarm {
            return Err("Alarms cannot be reset".into());
        }
        item.status = Status::Running {
            due_ms: now_ms.saturating_add(item.total_ms),
        };
        Ok(())
    }

    pub(super) fn cancel(&mut self, id: u32, now_ms: i64) -> Result<(), String> {
        let index = self
            .items
            .iter()
            .position(|item| item.id == id)
            .ok_or_else(|| missing(id))?;
        let item = self.remove(index);
        let not_due = match item.status {
            Status::Running { due_ms } => due_ms > now_ms,
            Status::Paused { .. } => true,
            _ => false,
        };
        if not_due && self.outcome(id) != Some(true) {
            self.record_outcome(id, false);
        }
        self.last_cancelled = Some(item);
        Ok(())
    }

    pub(super) fn undo(&mut self) -> Result<(), String> {
        if self.last_cancelled.is_none() {
            return Err("Nothing to undo".into());
        }
        self.check_capacity()?;
        let item = self.last_cancelled.take().unwrap();
        self.outcomes.retain(|outcome| outcome.id != item.id);
        self.items.push(item);
        Ok(())
    }

    pub(super) fn can_undo(&self) -> bool {
        self.last_cancelled.is_some()
    }

    pub(super) fn dismiss(&mut self, id: u32) -> Result<(), String> {
        let index = self
            .items
            .iter()
            .position(|item| item.id == id && item.status.dismissible())
            .ok_or("Nothing to dismiss")?;
        self.remove(index);
        Ok(())
    }

    pub(super) fn snooze(&mut self, id: u32, now_ms: i64, ms: i64) -> Result<(), String> {
        let item = self.item(id)?;
        if !matches!(item.status, Status::Ringing { .. } | Status::Missed { .. }) {
            return Err("Nothing to snooze".into());
        }
        item.status = Status::Running {
            due_ms: now_ms.saturating_add(ms),
        };
        Ok(())
    }

    pub(super) fn extend(&mut self, id: u32, now_ms: i64, ms: i64) -> Result<(), String> {
        let item = self.item(id)?;
        let shifted = |value: i64, minimum: i64| {
            value
                .checked_add(ms)
                .filter(|value| *value >= minimum)
                .ok_or("Countdown must have at least 1 second remaining")
        };
        let status = match item.status {
            Status::Running { due_ms } => Status::Running {
                due_ms: shifted(due_ms, now_ms.saturating_add(1_000))?,
            },
            Status::Paused { left_ms } => Status::Paused {
                left_ms: shifted(left_ms, 1_000)?,
            },
            _ => return Err("Countdown is not running or paused".into()),
        };
        item.total_ms = item
            .total_ms
            .checked_add(ms)
            .ok_or("Countdown duration is too large")?
            .max(1_000);
        item.status = status;
        Ok(())
    }

    pub(super) fn tick(&mut self, now_ms: i64, _startup: bool) -> Vec<Fired> {
        let mut index = 0;
        let mut fired = Vec::new();
        while index < self.items.len() {
            let item = &mut self.items[index];
            match item.status {
                Status::Finished { until_ms, .. } if until_ms <= now_ms => {
                    self.remove(index);
                    continue;
                }
                Status::Running { due_ms } if due_ms <= now_ms => {
                    item.status =
                        if (item.alarm || item.ring) && now_ms.saturating_sub(due_ms) > 60_000 {
                            Status::Missed { due_ms }
                        } else if item.ring {
                            Status::Ringing {
                                since_ms: now_ms,
                                due_ms,
                            }
                        } else {
                            Status::Finished {
                                due_ms,
                                until_ms: now_ms.saturating_add(10_000),
                            }
                        };
                    fired.push(item.clone());
                    let id = item.id;
                    self.record_outcome(id, true);
                }
                _ => {}
            }
            index += 1;
        }
        fired
    }

    pub(super) fn next_wake(&self, now_ms: i64) -> Option<i64> {
        self.items
            .iter()
            .filter_map(|item| match item.status {
                Status::Running { due_ms } => Some(due_ms.max(now_ms)),
                Status::Finished { until_ms, .. } => Some(until_ms.max(now_ms)),
                _ => None,
            })
            .min()
    }

    pub(super) fn primary(&self) -> Option<u32> {
        self.items
            .iter()
            .min_by_key(|item| match item.status {
                Status::Ringing { since_ms, .. } => (0, since_ms),
                Status::Missed { .. } => (1, 0),
                Status::Running { due_ms } => (2, due_ms),
                Status::Paused { left_ms } => (3, left_ms),
                Status::Finished { .. } => (4, 0),
            })
            .map(|item| item.id)
    }

    pub(super) fn pin(&mut self, target: Option<u32>) -> Result<(), String> {
        if let Some(id) = target.filter(|id| *id != 0) {
            self.item(id)?;
        }
        self.pinned = target;
        Ok(())
    }

    pub(super) fn outcome(&self, id: u32) -> Option<bool> {
        self.outcomes
            .iter()
            .find(|outcome| outcome.id == id)
            .map(|outcome| outcome.done)
    }

    fn record_outcome(&mut self, id: u32, done: bool) {
        self.outcomes.retain(|outcome| outcome.id != id);
        if self.outcomes.len() == MAX_OUTCOMES {
            self.outcomes.remove(0);
        }
        self.outcomes.push(Outcome { id, done });
    }

    pub(super) fn valid(&self) -> bool {
        let valid_id = |id| id > 0 && id < self.next_id;
        self.next_id > 0
            && self.items.len() <= MAX_ITEMS
            && self.outcomes.len() <= MAX_OUTCOMES
            && self.stopwatch.accumulated_ms >= 0
            && self.stopwatch.laps.len() <= MAX_LAPS
            && self.stopwatch.laps.iter().all(|lap| *lap >= 0)
            && self.pinned.is_none_or(|id| id == 0 || self.items.iter().any(|item| item.id == id))
            && self.items.iter().enumerate().all(|(index, item)| {
                valid_id(item.id)
                    && item.total_ms > 0
                    && item.label.chars().count() <= 200
                    && !item.label.chars().any(char::is_control)
                    && !self.items[..index].iter().any(|prior| prior.id == item.id)
                    && !matches!(item.status, Status::Paused { left_ms } if item.alarm || left_ms < 0)
            })
            && self.outcomes.iter().enumerate().all(|(index, outcome)| {
                valid_id(outcome.id)
                    && !self.outcomes[..index].iter().any(|prior| prior.id == outcome.id)
            })
    }

    pub(super) fn ringing_until(&self, now_ms: i64) -> Option<i64> {
        self.items
            .iter()
            .filter_map(|item| match item.status {
                Status::Ringing { since_ms, .. } => Some(since_ms.saturating_add(60_000)),
                _ => None,
            })
            .max()
            .filter(|until| *until > now_ms)
    }
}

pub(super) fn missing(id: u32) -> String {
    format!("Unknown countdown: {id}")
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub(super) struct Stopwatch {
    pub accumulated_ms: i64,
    pub started_ms: Option<i64>,
    pub laps: Vec<i64>,
}

impl Stopwatch {
    pub(super) fn elapsed(&self, now_ms: i64) -> i64 {
        let session_ms = self
            .started_ms
            .map_or(0, |started| now_ms.saturating_sub(started).max(0));
        self.accumulated_ms.saturating_add(session_ms)
    }

    pub(super) fn start(&mut self, now_ms: i64) {
        self.started_ms.get_or_insert(now_ms);
    }

    pub(super) fn toggle(&mut self, now_ms: i64) {
        if self.started_ms.is_some() {
            self.accumulated_ms = self.elapsed(now_ms);
            self.started_ms = None;
        } else {
            self.start(now_ms);
        }
    }

    pub(super) fn lap(&mut self, now_ms: i64) -> Result<(), String> {
        if self.started_ms.is_none() {
            return Err("Stopwatch is not running".into());
        }
        if self.laps.len() == MAX_LAPS {
            return Err("Too many laps".into());
        }
        self.laps.push(self.elapsed(now_ms));
        Ok(())
    }

    pub(super) fn reset(&mut self) {
        *self = Self::default();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn add(state: &mut State, due_ms: i64, alarm: bool, ring: Option<bool>) -> u32 {
        state
            .add(
                Spec {
                    alarm,
                    due_ms,
                    total_ms: due_ms,
                    label: String::new(),
                },
                ring,
            )
            .unwrap()
    }

    fn status(state: &mut State, id: u32) -> Status {
        state.item(id).unwrap().status
    }

    #[test]
    fn timer_pause_resume_reset_and_extension() {
        let mut state = State::default();
        let id = add(&mut state, 10_000, false, None);
        assert!(!state.items[0].ring);
        state.pause(id, 2_000).unwrap();
        assert_eq!(state.next_wake(2_000), None);
        assert_eq!(status(&mut state, id), Status::Paused { left_ms: 8_000 });
        assert!(state.extend(id, 2_000, -7_001).is_err());
        state.extend(id, 2_000, -7_000).unwrap();
        assert_eq!(state.items[0].total_ms, 3_000);
        state.toggle(id, 10_000).unwrap();
        assert_eq!(status(&mut state, id), Status::Running { due_ms: 11_000 });
        state.extend(id, 10_000, 2_000).unwrap();
        state.pause(id, 10_500).unwrap();
        state.reset(id, 20_000).unwrap();
        assert_eq!(state.next_wake(20_000), Some(25_000));
    }

    #[test]
    fn firing_handles_lateness_retention_and_pinning() {
        let mut state = State::default();
        let missed_alarm = add(&mut state, 1_000, true, Some(false));
        let missed_ring = add(&mut state, 1_000, false, Some(true));
        let finished = add(&mut state, 1_000, false, None);
        let ringing = add(&mut state, 1_001, true, None);
        state.pin(Some(finished)).unwrap();
        assert_eq!(
            state.pause(ringing, 10),
            Err("Alarms cannot be paused".into())
        );
        assert!(state.reset(ringing, 10).is_err());
        assert_eq!(state.tick(61_001, true).len(), 4);
        assert_eq!(
            status(&mut state, missed_alarm),
            Status::Missed { due_ms: 1_000 }
        );
        assert_eq!(
            status(&mut state, missed_ring),
            Status::Missed { due_ms: 1_000 }
        );
        assert_eq!(
            status(&mut state, ringing),
            Status::Ringing {
                since_ms: 61_001,
                due_ms: 1_001
            }
        );
        assert_eq!(
            status(&mut state, finished),
            Status::Finished {
                due_ms: 1_000,
                until_ms: 71_001
            }
        );
        assert_eq!(state.primary(), Some(ringing));
        assert_eq!(state.next_wake(61_001), Some(71_001));
        assert_eq!(state.ringing_until(61_001), Some(121_001));
        assert!(state.tick(71_001, false).is_empty());
        assert_eq!(state.pinned, None);
        assert_eq!(state.outcome(finished), Some(true));
        state.snooze(ringing, 80_000, 300_000).unwrap();
        assert_eq!(
            status(&mut state, ringing),
            Status::Running { due_ms: 380_000 }
        );
        assert!(state.item(ringing).unwrap().ring);
        assert_eq!(state.primary(), Some(missed_alarm));
        assert_eq!(state.dismiss(ringing), Err("Nothing to dismiss".into()));
        state.dismiss(missed_alarm).unwrap();
        state.dismiss(missed_ring).unwrap();
        assert_eq!(state.primary(), Some(ringing));
    }

    #[test]
    fn undo_restores_a_timer_that_became_due_while_cancelled() {
        let mut state = State::default();
        let id = add(&mut state, 1_000, false, None);
        state.pin(Some(id)).unwrap();
        state.cancel(id, 500).unwrap();
        assert_eq!(state.outcome(id), Some(false));
        assert_eq!(state.pinned, None);
        assert!(state.can_undo());
        state.undo().unwrap();
        assert_eq!(state.outcome(id), None);
        assert!(!state.can_undo());
        assert_eq!(state.tick(2_000, false)[0].id, id);
        assert_eq!(state.outcome(id), Some(true));
        state.cancel(id, 2_000).unwrap();
        assert_eq!(state.outcome(id), Some(true));
        assert_eq!(add(&mut state, 5_000, false, None), id + 1);
    }

    #[test]
    fn primary_prefers_oldest_ring_then_soonest_running_then_shortest_pause() {
        let mut state = State::default();
        let later_ring = add(&mut state, 3_000, false, Some(true));
        let earlier_ring = add(&mut state, 2_000, false, Some(true));
        let later_timer = add(&mut state, 15_000, false, None);
        let earlier_timer = add(&mut state, 12_000, false, None);
        let finished = add(&mut state, 1_000, false, None);
        state.tick(2_000, false);
        state.tick(3_000, false);
        assert_eq!(state.primary(), Some(earlier_ring));
        state.dismiss(earlier_ring).unwrap();
        assert_eq!(state.primary(), Some(later_ring));
        state.dismiss(later_ring).unwrap();
        assert_eq!(state.primary(), Some(earlier_timer));
        state.pause(earlier_timer, 3_000).unwrap();
        assert_eq!(state.primary(), Some(later_timer));
        state.pause(later_timer, 3_000).unwrap();
        assert_eq!(state.primary(), Some(earlier_timer));
        state.cancel(earlier_timer, 3_000).unwrap();
        state.cancel(later_timer, 3_000).unwrap();
        assert_eq!(state.primary(), Some(finished));
    }

    #[test]
    fn outcome_and_item_limits() {
        let mut state = State::default();
        for _ in 0..65 {
            let id = add(&mut state, 1_000, false, None);
            state.cancel(id, 100).unwrap();
        }
        assert_eq!(state.outcomes.len(), 64);
        assert_eq!(state.outcome(1), None);
        assert_eq!(state.outcome(65), Some(false));
        for _ in 0..64 {
            add(&mut state, 1_000, false, None);
        }
        assert!(state.check_capacity().is_err());
        assert!(state.undo().is_err());
        assert!(state.can_undo());
    }

    #[test]
    fn stopwatch_accumulates_sessions_and_records_cumulative_laps() {
        let mut watch = Stopwatch::default();
        assert!(watch.lap(0).is_err());
        watch.start(100);
        watch.start(150);
        watch.lap(200).unwrap();
        watch.toggle(250);
        assert_eq!(watch.elapsed(1_000), 150);
        watch.toggle(1_000);
        for _ in 1..200 {
            watch.lap(1_100).unwrap();
        }
        assert_eq!(watch.laps[0], 100);
        assert_eq!(watch.laps[199], 250);
        assert!(watch.lap(1_200).is_err());
        assert_eq!(watch.elapsed(1_200), 350);
        watch.reset();
        assert_eq!(watch, Stopwatch::default());
    }
}
