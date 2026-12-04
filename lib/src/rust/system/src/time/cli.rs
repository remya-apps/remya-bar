use chrono::{DateTime, Local};
use serde::Serialize;

use crate::cli::CliReply;

use super::model::{Countdown, Status, Stopwatch};
use super::{
    Action, FIVE_MINUTES, StopwatchAction, Target, add_countdown, apply_action, display_order,
    engine, local_due, now_ms, pin, pin_primary, show, spec, start, stopwatch, undo, wait,
};

const TIMER_HELP: &str = "Usage: remya_bar timer [list [--json]]
       remya_bar timer TIMESPEC [LABEL...] [--ring|--notify] [--pin]
       remya_bar timer pause|resume|toggle|reset|cancel|dismiss [ID|--all]
       remya_bar timer snooze [DURATION] [ID]
       remya_bar timer add DURATION [ID]
       remya_bar timer wait ID
       remya_bar timer pin [ID] | unpin | undo | show
";
const STOPWATCH_HELP: &str = "Usage: remya_bar stopwatch [start|toggle|lap|reset|status] [--json]
";

#[derive(Debug, PartialEq, Eq)]
enum Command {
    Help,
    List {
        json: bool,
    },
    Add {
        spec: spec::Spec,
        ring: Option<bool>,
        pin: bool,
    },
    Action {
        action: Action,
        target: Target,
    },
    Wait(u32),
    Show,
    Pin(Option<u32>),
    Unpin,
    Undo,
    Stopwatch {
        action: Option<StopwatchAction>,
        json: bool,
    },
}

#[derive(Default)]
struct Flags {
    json: bool,
    ring: Option<bool>,
    all: bool,
    pin: bool,
    help: bool,
}

fn parse(args: &[String], now: DateTime<Local>) -> Result<Command, String> {
    let mut flags = Flags::default();
    let mut positional = Vec::new();
    let mut parse_flags = true;
    for word in args.iter().skip(1).map(String::as_str) {
        match (parse_flags, word) {
            (true, "--") => parse_flags = false,
            (true, "--help") => flags.help = true,
            (true, "--json") => flags.json = true,
            (true, "--all") => flags.all = true,
            (true, "--pin") => flags.pin = true,
            (true, "--ring" | "--notify") => {
                let ring = word == "--ring";
                if flags.ring.is_some_and(|prior| prior != ring) {
                    return Err("Choose either --ring or --notify".into());
                }
                flags.ring = Some(ring);
            }
            (true, word) if word.starts_with('-') => return Err(format!("Unknown flag: {word}")),
            _ => positional.push(word),
        }
    }
    let (verb, rest) = positional
        .split_first()
        .map_or(("", &[][..]), |(verb, rest)| (*verb, rest));
    if flags.help || verb == "help" {
        return Ok(Command::Help);
    }
    if args.first().is_some_and(|noun| noun == "stopwatch") {
        check_flags(&flags, true, false, false)?;
        if !rest.is_empty() {
            return Err("Unexpected stopwatch arguments".into());
        }
        let action = match verb {
            "" | "status" => None,
            verb => Some(StopwatchAction::named(verb).ok_or("Unknown stopwatch command")?),
        };
        return Ok(Command::Stopwatch {
            action,
            json: flags.json,
        });
    }

    if verb.as_bytes().first().is_some_and(u8::is_ascii_digit) {
        check_flags(&flags, false, true, false)?;
        return Ok(Command::Add {
            spec: spec::parse(&positional.join(" "), now)?,
            ring: flags.ring,
            pin: flags.pin,
        });
    }
    if let Some(action) = Action::named(verb) {
        check_flags(&flags, false, false, true)?;
        let target = if flags.all {
            expect_empty(rest)?;
            Target::All
        } else {
            optional_id(rest)?.map_or(Target::Primary, Target::Id)
        };
        return Ok(Command::Action { action, target });
    }
    check_flags(&flags, matches!(verb, "" | "list"), false, false)?;
    match verb {
        "" | "list" => {
            expect_empty(rest)?;
            Ok(Command::List { json: flags.json })
        }
        "snooze" => {
            let (ms, rest) = if let Some((first, rest)) = rest.split_first()
                && first
                    .bytes()
                    .any(|b| matches!(b, b'd' | b'h' | b'm' | b's'))
            {
                (spec::parse_duration(first)?, rest)
            } else {
                (FIVE_MINUTES, rest)
            };
            Ok(Command::Action {
                action: Action::Snooze(ms),
                target: optional_id(rest)?.map_or(Target::Primary, Target::Id),
            })
        }
        "add" => {
            let (duration, rest) = rest.split_first().ok_or("A duration is required")?;
            Ok(Command::Action {
                action: Action::Extend(spec::parse_duration(duration)?),
                target: optional_id(rest)?.map_or(Target::Primary, Target::Id),
            })
        }
        "wait" => Ok(Command::Wait(
            optional_id(rest)?.ok_or("A countdown ID is required")?,
        )),
        "pin" => Ok(Command::Pin(optional_id(rest)?)),
        "unpin" | "undo" | "show" => {
            expect_empty(rest)?;
            Ok(match verb {
                "unpin" => Command::Unpin,
                "undo" => Command::Undo,
                _ => Command::Show,
            })
        }
        _ => Err(format!("Unknown timer command: {verb}")),
    }
}

fn check_flags(flags: &Flags, json: bool, creation: bool, all: bool) -> Result<(), String> {
    if let Some(flag) = [
        (flags.json && !json, "--json"),
        (flags.ring == Some(true) && !creation, "--ring"),
        (flags.ring == Some(false) && !creation, "--notify"),
        (flags.pin && !creation, "--pin"),
        (flags.all && !all, "--all"),
    ]
    .into_iter()
    .find_map(|(unexpected, flag)| unexpected.then_some(flag))
    {
        return Err(format!("Unexpected flag: {flag}"));
    }
    Ok(())
}

fn expect_empty(args: &[&str]) -> Result<(), String> {
    if args.is_empty() {
        Ok(())
    } else {
        Err("Unexpected arguments".into())
    }
}

fn optional_id(args: &[&str]) -> Result<Option<u32>, String> {
    match args {
        [] => Ok(None),
        [id] => id
            .parse()
            .map(Some)
            .map_err(|_| format!("Invalid countdown ID: {id}")),
        _ => Err("Expected one countdown ID".into()),
    }
}

pub(crate) async fn cli(args: &[String]) -> CliReply {
    let noun = args.first().map_or("timer", String::as_str);
    let cmd = match parse(args, Local::now()) {
        Ok(cmd) => cmd,
        Err(error) => {
            let error = error.replace(['\r', '\n'], " ");
            return CliReply::fail(2, format!("{error}\nSee: remya_bar {noun} --help\n"));
        }
    };
    match execute(cmd, noun).await {
        Ok(output) => CliReply::ok(output),
        Err(error) => CliReply::fail(1, format!("{error}\n")),
    }
}

async fn execute(cmd: Command, noun: &str) -> Result<String, String> {
    match cmd {
        Command::Help => {
            return Ok(if noun == "stopwatch" {
                STOPWATCH_HELP
            } else {
                TIMER_HELP
            }
            .into());
        }
        Command::List { json } => {
            start();
            let mut items = engine().await.lock().await.state.items.clone();
            items.sort_by_key(|item| display_order(item.status));
            return list(&items, Local::now(), json);
        }
        Command::Add { spec, ring, pin } => {
            return Ok(format!("{}\n", add_countdown(spec, ring, pin).await?));
        }
        Command::Action { action, target } => apply_action(target, action).await?,
        Command::Wait(id) => wait(id).await?,
        Command::Show => show().await?,
        Command::Pin(Some(id)) => pin(Some(id)).await?,
        Command::Pin(None) => pin_primary().await?,
        Command::Unpin => pin(None).await?,
        Command::Undo => undo().await?,
        Command::Stopwatch { action, json } => {
            let (watch, elapsed) = if let Some(action) = action {
                stopwatch(action).await?
            } else {
                start();
                let watch = engine().await.lock().await.state.stopwatch.clone();
                let elapsed = watch.elapsed(now_ms());
                (watch, elapsed)
            };
            if json
                || action.is_none()
                || matches!(action, Some(StopwatchAction::Toggle | StopwatchAction::Lap))
            {
                return stopwatch_output(&watch, elapsed, action.is_none(), json);
            }
        }
    }
    Ok(String::new())
}

#[derive(Serialize)]
struct ListItem<'a> {
    id: u32,
    label: &'a str,
    kind: &'static str,
    alert: &'static str,
    status: &'static str,
    due: Option<String>,
    remaining_seconds: Option<i64>,
    total_seconds: f64,
}

fn list(items: &[Countdown], now: DateTime<Local>, json: bool) -> Result<String, String> {
    let now_ms = now.timestamp_millis();
    if json {
        let output: Vec<_> = items
            .iter()
            .map(|item| ListItem {
                id: item.id,
                label: &item.label,
                kind: if item.alarm { "alarm" } else { "timer" },
                alert: if item.ring { "ring" } else { "notify" },
                status: item.status.name(),
                due: item
                    .status
                    .due_ms()
                    .and_then(local_due)
                    .map(|due| due.to_rfc3339()),
                remaining_seconds: remaining(item.status, now_ms).map(rounded_up_seconds),
                total_seconds: item.total_ms as f64 / 1_000.0,
            })
            .collect();
        return pretty_json(&output);
    }
    if items.is_empty() {
        return Ok("No countdowns\n".into());
    }

    let mut rows = vec![["ID".into(), "TIME".into(), "STATUS".into(), "LABEL".into()]];
    rows.extend(items.iter().map(|item| {
        let time = if item.alarm {
            item.status
                .due_ms()
                .and_then(local_due)
                .map(|due| {
                    let format = if due.date_naive() == now.date_naive() {
                        "%H:%M"
                    } else {
                        "%Y-%m-%d %H:%M"
                    };
                    due.format(format).to_string()
                })
                .unwrap_or_default()
        } else {
            clock_text(rounded_up_seconds(
                remaining(item.status, now_ms).unwrap_or(0),
            ))
        };
        [
            item.id.to_string(),
            time,
            item.status.name().into(),
            item.label.clone(),
        ]
    }));
    let widths: [usize; 3] =
        std::array::from_fn(|i| rows.iter().map(|row| row[i].len()).max().unwrap());
    Ok(rows
        .into_iter()
        .map(|[id, time, status, label]| {
            format!(
                "{id:<a$}  {time:<b$}  {status:<c$}  {label}\n",
                a = widths[0],
                b = widths[1],
                c = widths[2]
            )
        })
        .collect())
}

fn remaining(status: Status, now_ms: i64) -> Option<i64> {
    match status {
        Status::Running { due_ms } => Some(due_ms.saturating_sub(now_ms).max(0)),
        Status::Paused { left_ms } => Some(left_ms),
        _ => None,
    }
}

fn rounded_up_seconds(ms: i64) -> i64 {
    ms / 1_000 + i64::from(ms % 1_000 > 0)
}

fn clock_text(seconds: i64) -> String {
    let (hours, minutes, seconds) = (seconds / 3_600, seconds / 60 % 60, seconds % 60);
    if hours > 0 {
        format!("{hours}:{minutes:02}:{seconds:02}")
    } else {
        format!("{minutes}:{seconds:02}")
    }
}

fn stopwatch_output(
    watch: &Stopwatch,
    elapsed: i64,
    status: bool,
    json: bool,
) -> Result<String, String> {
    let running = watch.started_ms.is_some();
    if json {
        return pretty_json(&serde_json::json!({
            "running": running,
            "elapsed_ms": elapsed,
            "laps_ms": &watch.laps,
        }));
    }
    let time = clock_text(elapsed / 1_000);
    let ms = elapsed % 1_000;
    if status {
        let status = if running { "Running" } else { "Stopped" };
        Ok(format!("{status} {time}.{ms:03}\n"))
    } else {
        Ok(format!("{time}.{ms:03}\n"))
    }
}

fn pretty_json(value: &impl Serialize) -> Result<String, String> {
    serde_json::to_string_pretty(value)
        .map(|text| text + "\n")
        .map_err(|error| error.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn parse_words(args: &[&str]) -> Result<Command, String> {
        parse(
            &args.iter().map(|arg| (*arg).to_owned()).collect::<Vec<_>>(),
            local_due(0).unwrap(),
        )
    }

    #[test]
    fn accepts_creation_flags_anywhere_until_the_terminator() {
        assert_eq!(
            parse_words(&["timer", "--ring", "10m", "Tea", "--pin", "--", "--notify"]),
            Ok(Command::Add {
                spec: spec::Spec {
                    alarm: false,
                    due_ms: 600_000,
                    total_ms: 600_000,
                    label: "Tea --notify".into(),
                },
                ring: Some(true),
                pin: true
            }),
        );
        assert!(parse_words(&["timer", "10m", "--ring", "--notify"]).is_err());
        assert!(parse_words(&["timer", "10m", "--typo"]).is_err());
        assert!(
            parse_words(&["timer", "10"])
                .unwrap_err()
                .starts_with("Add a unit")
        );
    }

    #[test]
    fn selects_one_primary_or_all_and_distinguishes_snooze_duration_from_id() {
        for (args, action, target) in [
            (&["pause", "--all"][..], Action::Pause, Target::All),
            (&["toggle", "42"], Action::Toggle, Target::Id(42)),
            (&["dismiss"], Action::Dismiss, Target::Primary),
            (&["snooze", "42"], Action::Snooze(300_000), Target::Id(42)),
            (
                &["snooze", "1.5m", "42"],
                Action::Snooze(90_000),
                Target::Id(42),
            ),
            (&["snooze"], Action::Snooze(300_000), Target::Primary),
            (&["add", "2m"], Action::Extend(120_000), Target::Primary),
        ] {
            let words: Vec<_> = std::iter::once("timer")
                .chain(args.iter().copied())
                .collect();
            assert_eq!(parse_words(&words), Ok(Command::Action { action, target }));
        }
        assert!(parse_words(&["timer", "cancel", "--all", "1"]).is_err());
        assert!(parse_words(&["timer", "pause", "1", "2"]).is_err());
        assert!(parse_words(&["timer", "snooze", "--all"]).is_err());
        assert!(parse_words(&["timer", "wait"]).is_err());
    }

    #[test]
    fn parses_listing_help_pinning_and_stopwatch_status() {
        assert_eq!(parse_words(&["timer"]), Ok(Command::List { json: false }));
        assert_eq!(
            parse_words(&["timer", "--json", "list"]),
            Ok(Command::List { json: true })
        );
        assert_eq!(parse_words(&["timer", "pin"]), Ok(Command::Pin(None)));
        assert_eq!(parse_words(&["timer", "wait", "42"]), Ok(Command::Wait(42)));
        assert_eq!(parse_words(&["timer", "--help"]), Ok(Command::Help));
        assert_eq!(parse_words(&["stopwatch", "help"]), Ok(Command::Help));
        assert_eq!(
            parse_words(&["stopwatch"]),
            Ok(Command::Stopwatch {
                action: None,
                json: false
            })
        );
        assert_eq!(
            parse_words(&["stopwatch", "lap", "--json"]),
            Ok(Command::Stopwatch {
                action: Some(StopwatchAction::Lap),
                json: true
            }),
        );
        assert!(parse_words(&["stopwatch", "--pin"]).is_err());
    }

    #[test]
    fn displays_local_due_dates_and_status_json() {
        use chrono::TimeZone;

        let now = Local
            .with_ymd_and_hms(2026, 1, 18, 10, 0, 0)
            .earliest()
            .unwrap();
        let spec = spec::parse("2026-01-19T12:30 Tea", now).unwrap();
        let mut state = super::super::model::State::default();
        state.add(spec, None).unwrap();
        assert!(
            list(&state.items, now, false)
                .unwrap()
                .contains("2026-01-19 12:30")
        );
        let json: serde_json::Value =
            serde_json::from_str(&list(&state.items, now, true).unwrap()).unwrap();
        assert_eq!(json[0]["alert"], "ring");
        assert_eq!(json[0]["kind"], "alarm");
        assert_eq!(json[0]["status"], "running");
        assert_eq!(json[0]["remaining_seconds"], 95_400);
        assert_eq!(list(&[], now, false).unwrap(), "No countdowns\n");
    }
}
