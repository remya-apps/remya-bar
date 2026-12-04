use chrono::{DateTime, Days, Local, NaiveDateTime, NaiveTime, TimeZone};

#[derive(Debug, PartialEq, Eq)]
pub(super) struct Spec {
    pub alarm: bool,
    pub due_ms: i64,
    pub total_ms: i64,
    pub label: String,
}

pub(super) fn parse(text: &str, now: DateTime<Local>) -> Result<Spec, String> {
    let mut words = text.split_whitespace();
    let token = words.next().unwrap_or_default();
    let label = words
        .map(|word| word.chars().filter(|c| !c.is_control()).collect::<String>())
        .filter(|word| !word.is_empty())
        .collect::<Vec<_>>()
        .join(" ")
        .chars()
        .take(200)
        .collect();
    let now_ms = now.timestamp_millis();
    let (alarm, due_ms) = if let Ok(total_ms) = parse_duration(token) {
        (false, now_ms + total_ms)
    } else if let Some(clock) = parse_clock(token) {
        let today = now.date_naive();
        let due = match local_time(today.and_time(clock)) {
            Ok(due) if due > now => due,
            Err(error) if clock > now.time() => return Err(error),
            _ => {
                let tomorrow = today
                    .checked_add_days(Days::new(1))
                    .ok_or_else(|| unknown(token))?;
                local_time(tomorrow.and_time(clock))?
            }
        };
        (true, due.timestamp_millis())
    } else if let Some(date_time) = parse_iso(token) {
        let due = local_time(date_time)?;
        if due <= now {
            return Err("That time is in the past".into());
        }
        (true, due.timestamp_millis())
    } else {
        return Err(time_error(token));
    };
    Ok(Spec {
        alarm,
        due_ms,
        total_ms: due_ms - now_ms,
        label,
    })
}

pub(super) fn parse_duration(text: &str) -> Result<i64, String> {
    let mut rest = text;
    let mut previous = u8::MAX;
    let mut seconds = 0.0;
    while !rest.is_empty() {
        let index = rest
            .find(|c: char| !c.is_ascii_digit() && c != '.')
            .ok_or_else(|| time_error(text))?;
        let (number, with_unit) = rest.split_at(index);
        let (rank, scale) = match with_unit.as_bytes()[0] {
            b'd' => (4, 86_400.0),
            b'h' => (3, 3_600.0),
            b'm' => (2, 60.0),
            b's' => (1, 1.0),
            _ => return Err(unknown(text)),
        };
        if rank >= previous {
            return Err(unknown(text));
        }
        let value = number.parse::<f64>().map_err(|_| unknown(text))?;
        seconds += value * scale;
        previous = rank;
        rest = &with_unit[1..];
    }
    if seconds <= 0.0 || seconds > 366.0 * 86_400.0 {
        return Err(time_error(text));
    }
    Ok((seconds * 1_000.0).round().max(1.0) as i64)
}

fn parse_clock(text: &str) -> Option<NaiveTime> {
    let lower = text.to_ascii_lowercase();
    let suffix = lower
        .strip_suffix("am")
        .map(|clock| (clock, false))
        .or_else(|| lower.strip_suffix("pm").map(|clock| (clock, true)));
    if let Some((clock, pm)) = suffix {
        let (hour, minute) = match clock.split_once(':') {
            Some((hour, minute)) => (hour, clock_number(minute, 2, 2)?),
            None => (clock, 0),
        };
        let hour = clock_number(hour, 1, 2)?;
        if !(1..=12).contains(&hour) {
            return None;
        }
        return NaiveTime::from_hms_opt(hour % 12 + u32::from(pm) * 12, minute, 0);
    }
    let (hour, rest) = text.split_once(':')?;
    let (minute, second) = match rest.split_once(':') {
        Some((minute, second)) => (minute, clock_number(second, 2, 2)?),
        None => (rest, 0),
    };
    NaiveTime::from_hms_opt(
        clock_number(hour, 1, 2)?,
        clock_number(minute, 2, 2)?,
        second,
    )
}

fn clock_number(text: &str, min: usize, max: usize) -> Option<u32> {
    if !(min..=max).contains(&text.len()) || !text.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    text.parse().ok()
}

fn parse_iso(text: &str) -> Option<NaiveDateTime> {
    let format = match text.len() {
        16 => "%Y-%m-%dT%H:%M",
        19 => "%Y-%m-%dT%H:%M:%S",
        _ => return None,
    };
    let date_time = NaiveDateTime::parse_from_str(text, format).ok()?;
    (date_time.format(format).to_string() == text).then_some(date_time)
}

fn local_time(time: NaiveDateTime) -> Result<DateTime<Local>, String> {
    Local
        .from_local_datetime(&time)
        .earliest()
        .ok_or_else(|| "That time does not exist on that day".into())
}

fn time_error(text: &str) -> String {
    if text.parse::<f64>().is_ok_and(f64::is_finite) {
        "Add a unit, for example 10m, or a clock time such as 10:00".into()
    } else {
        unknown(text)
    }
}

fn unknown(text: &str) -> String {
    format!("Unknown time: {text}")
}

#[cfg(test)]
mod tests {
    use super::*;

    fn now() -> DateTime<Local> {
        Local
            .with_ymd_and_hms(2026, 1, 18, 10, 0, 0)
            .earliest()
            .unwrap()
    }

    #[test]
    fn duration_units_and_limits() {
        for (text, ms) in [
            ("10m", 600_000),
            ("1h30m", 5_400_000),
            ("90s", 90_000),
            ("0.5h", 1_800_000),
            ("1d", 86_400_000),
            ("1.5m", 90_000),
            ("0.0001s", 1),
            ("366d", 31_622_400_000),
        ] {
            assert_eq!(parse_duration(text), Ok(ms), "{text}");
        }
        for text in [
            "0s", "367d", "366d1s", "1m1h", "1m1m", "1h30", "1.2.3s", "1w",
        ] {
            assert_eq!(parse_duration(text), Err(unknown(text)));
        }
        assert_eq!(
            parse("30", now()).unwrap_err(),
            "Add a unit, for example 10m, or a clock time such as 10:00"
        );
    }

    #[test]
    fn clocks_use_the_next_local_occurrence() {
        for (text, day, hour, minute, second) in [
            ("15:30", 18, 15, 30, 0),
            ("15:30:10", 18, 15, 30, 10),
            ("9AM", 19, 9, 0, 0),
            ("10:00", 19, 10, 0, 0),
            ("3:30pm", 18, 15, 30, 0),
            ("12am", 19, 0, 0, 0),
            ("12pm", 18, 12, 0, 0),
        ] {
            let spec = parse(text, now()).unwrap();
            let due = Local
                .with_ymd_and_hms(2026, 1, day, hour, minute, second)
                .earliest()
                .unwrap();
            assert!(spec.alarm);
            assert_eq!(spec.due_ms, due.timestamp_millis(), "{text}");
            assert_eq!(spec.total_ms, (due - now()).num_milliseconds(), "{text}");
        }
        for text in ["24:00", "0am", "13pm", "3:60pm", "15:00:60"] {
            assert_eq!(parse(text, now()).unwrap_err(), unknown(text));
        }
    }

    #[test]
    fn iso_alarms_and_labels() {
        let due = Local
            .with_ymd_and_hms(2026, 12, 24, 18, 0, 0)
            .earliest()
            .unwrap();
        assert_eq!(
            parse("2026-12-24T18:00", now()).unwrap().due_ms,
            due.timestamp_millis()
        );
        assert_eq!(
            parse("2026-12-24T18:00:10", now()).unwrap().due_ms,
            due.timestamp_millis() + 10_000
        );
        assert_eq!(
            parse("2026-12-24", now()).unwrap_err(),
            unknown("2026-12-24")
        );
        assert_eq!(
            parse("2026-01-18T10:00", now()).unwrap_err(),
            "That time is in the past"
        );
        let spec = parse(&format!("10m\tTea\0   {}", "é".repeat(300)), now()).unwrap();
        assert!(!spec.alarm);
        assert_eq!(spec.total_ms, 600_000);
        assert_eq!(spec.due_ms, now().timestamp_millis() + 600_000);
        assert_eq!(spec.label, format!("Tea {}", "é".repeat(196)));
    }
}
