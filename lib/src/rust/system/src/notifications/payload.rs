//! Validates notification hints and converts markup and images for the UI.

use super::IMAGE_LIMIT;
use crate::api::{NotificationAction, NotificationSnapshot, NotificationText};
use std::collections::HashMap;
use zbus::fdo;
use zbus::zvariant::{OwnedValue, Signature, Value};

const APP_NAME_BYTES: usize = 512;
const TEXT_FIELD_BYTES: usize = 4096;
const BODY_BYTES: usize = 16 * 1024;
const ACTION_LIMIT: usize = 16;
const ACTION_KEY_BYTES: usize = 128;
const ACTION_LABEL_BYTES: usize = 512;
const HINT_LIMIT: usize = 64;
const HINT_KEY_BYTES: usize = 128;
const RAW_IMAGE_BYTES: usize = 1024 * 1024;
const WIRE_BYTES: u32 = (1024 + 128) * 1024;
const MARKUP_DEPTH: usize = 32;
const MARKUP_RUNS: usize = 128;
const LINK_BYTES: usize = 2048;

pub(super) fn validate_wire_size(body_len: u32) -> fdo::Result<()> {
    if body_len > WIRE_BYTES {
        return Err(fdo::Error::LimitsExceeded(
            "Notification exceeds the message limit".into(),
        ));
    }
    Ok(())
}

pub(super) fn validate_inputs(
    app_name: &str,
    app_icon: &str,
    summary: &str,
    body: &str,
    actions: &[String],
    hints: &HashMap<String, OwnedValue>,
) -> fdo::Result<()> {
    if !valid_text_fields(app_name, app_icon, summary)
        || body.len() > BODY_BYTES
        || actions.len() > ACTION_LIMIT * 2
        || actions.iter().enumerate().any(|(index, action)| {
            action.len()
                > if index % 2 == 0 {
                    ACTION_KEY_BYTES
                } else {
                    ACTION_LABEL_BYTES
                }
        })
        || hints.len() > HINT_LIMIT
        || hints.keys().any(|key| key.len() > HINT_KEY_BYTES)
    {
        return Err(fdo::Error::LimitsExceeded(
            "Notification exceeds a field limit".into(),
        ));
    }
    Ok(())
}

pub(super) fn valid_history(snapshot: &NotificationSnapshot) -> bool {
    valid_text_fields(&snapshot.app_name, &snapshot.app_icon, &snapshot.summary)
        && [
            &snapshot.desktop_entry,
            &snapshot.image_path,
            &snapshot.category,
        ]
        .into_iter()
        .all(|value| value.len() <= TEXT_FIELD_BYTES)
        && snapshot.body.len() <= MARKUP_RUNS
        && snapshot
            .body
            .iter()
            .all(|run| run.href.len() <= LINK_BYTES && safe_link(&run.href))
        && snapshot
            .body
            .iter()
            .map(|run| run.text.len() + run.href.len())
            .sum::<usize>()
            <= BODY_BYTES
}

fn valid_text_fields(app_name: &str, app_icon: &str, summary: &str) -> bool {
    app_name.len() <= APP_NAME_BYTES
        && app_icon.len() <= TEXT_FIELD_BYTES
        && summary.len() <= TEXT_FIELD_BYTES
}

pub(super) fn hint_string(hints: &HashMap<String, OwnedValue>, key: &str) -> Option<String> {
    hints
        .get(key)
        .and_then(|value| <&str>::try_from(value).ok())
        .filter(|value| !value.is_empty() && value.len() <= TEXT_FIELD_BYTES)
        .map(str::to_owned)
}

pub(super) fn hint_bool(hints: &HashMap<String, OwnedValue>, key: &str) -> bool {
    hints.get(key).is_some_and(|value| match &**value {
        Value::Bool(value) => *value,
        Value::U8(value) => *value != 0,
        Value::I32(value) => *value != 0,
        _ => false,
    })
}

pub(super) fn hint_byte(hints: &HashMap<String, OwnedValue>, key: &str) -> Option<u8> {
    hint_int(hints, key).and_then(|value| u8::try_from(value).ok())
}

pub(super) fn hint_int(hints: &HashMap<String, OwnedValue>, key: &str) -> Option<i32> {
    match &**hints.get(key)? {
        Value::U8(value) => Some(i32::from(*value)),
        Value::I16(value) => Some(i32::from(*value)),
        Value::U16(value) => Some(i32::from(*value)),
        Value::I32(value) => Some(*value),
        Value::U32(value) => i32::try_from(*value).ok(),
        Value::I64(value) => i32::try_from(*value).ok(),
        Value::U64(value) => i32::try_from(*value).ok(),
        _ => None,
    }
}

pub(super) fn parse_actions(flat: Vec<String>) -> (Vec<NotificationAction>, bool) {
    let mut default_action = false;
    let mut actions = Vec::new();
    for pair in flat.as_chunks::<2>().0 {
        if pair[0] == "default" {
            default_action = true;
        } else if !pair[0].is_empty() {
            actions.push(NotificationAction {
                key: pair[0].clone(),
                label: pair[1].clone(),
            });
        }
    }
    (actions, default_action)
}

/// Decodes `(iiibiiay)` image hints into tray-compatible ARGB, at most 128 px.
pub(super) fn image_data(value: &OwnedValue) -> Option<(Vec<u8>, u32, u32)> {
    let Value::Structure(structure) = &**value else {
        return None;
    };
    let fields = structure.fields();
    if fields.len() != 7 {
        return None;
    }
    let int = |index: usize| match &fields[index] {
        Value::I32(value) => Some(*value),
        _ => None,
    };
    let (width, height, rowstride) = (int(0)?, int(1)?, int(2)?);
    let Value::Bool(has_alpha) = fields[3] else {
        return None;
    };
    let (bits, channels) = (int(4)?, int(5)?);
    let Value::Array(array) = &fields[6] else {
        return None;
    };
    if *array.element_signature() != Signature::U8 {
        return None;
    }
    decode_pixels(
        [width, height, rowstride],
        has_alpha,
        bits,
        channels,
        array.len(),
        |offset| u8::try_from(&array.inner()[offset]).ok(),
    )
}

fn decode_pixels(
    [width, height, rowstride]: [i32; 3],
    has_alpha: bool,
    bits: i32,
    channels: i32,
    data_len: usize,
    byte: impl Fn(usize) -> Option<u8>,
) -> Option<(Vec<u8>, u32, u32)> {
    if data_len > RAW_IMAGE_BYTES
        || !(1..=4096).contains(&width)
        || !(1..=4096).contains(&height)
        || bits != 8
        || channels != if has_alpha { 4 } else { 3 }
        || rowstride < width * channels
    {
        return None;
    }
    let (width, height, rowstride, channels) = (
        width as usize,
        height as usize,
        rowstride as usize,
        channels as usize,
    );
    let required = rowstride
        .checked_mul(height - 1)?
        .checked_add(width * channels)?;
    if data_len < required {
        return None;
    }
    let scale = (width.max(height) as f64 / f64::from(IMAGE_LIMIT)).max(1.0);
    let target_width = ((width as f64 / scale).round() as usize).max(1);
    let target_height = ((height as f64 / scale).round() as usize).max(1);
    let mut argb = Vec::with_capacity(target_width * target_height * 4);
    for y in 0..target_height {
        let source_y = ((y as f64 + 0.5) * scale) as usize;
        for x in 0..target_width {
            let source_x = ((x as f64 + 0.5) * scale) as usize;
            let offset = source_y.min(height - 1) * rowstride + source_x.min(width - 1) * channels;
            argb.extend_from_slice(&[
                if has_alpha { byte(offset + 3)? } else { 255 },
                byte(offset)?,
                byte(offset + 1)?,
                byte(offset + 2)?,
            ]);
        }
    }
    Some((argb, target_width as u32, target_height as u32))
}

/// Keeps `<b> <i> <u> <a href>` runs; malformed markup falls back to the raw text.
pub(super) fn parse_body(body: &str) -> Vec<NotificationText> {
    parse_markup(body).unwrap_or_else(|| {
        if body.is_empty() {
            Vec::new()
        } else {
            vec![run(body.to_owned(), [false; 3], String::new())]
        }
    })
}

struct MarkupFrame<'a> {
    name: &'a str,
    style: [bool; 3],
    previous_link: Option<MarkupLink>,
}

#[derive(Default)]
struct MarkupLink {
    // A repeated run can identify the same link without scanning the full URL again.
    offset: usize,
    href: String,
}

fn run(text: String, style: [bool; 3], href: String) -> NotificationText {
    NotificationText {
        text,
        bold: style[0],
        italic: style[1],
        underline: style[2],
        href,
    }
}

fn parse_markup(body: &str) -> Option<Vec<NotificationText>> {
    let mut runs: Vec<NotificationText> = Vec::new();
    let mut open: Vec<MarkupFrame<'_>> = Vec::new();
    let mut style = [false; 3];
    let mut link = MarkupLink::default();
    let mut text = String::new();
    let mut rest = body;
    let mut remaining = BODY_BYTES;
    let mut last_link = 0;
    let mut flush = |text: &mut String, style: [bool; 3], link: &MarkupLink| {
        if text.is_empty() {
            return Some(());
        }
        remaining = remaining.checked_sub(text.len())?;
        match runs.last_mut() {
            Some(last)
                if [last.bold, last.italic, last.underline] == style
                    && (last_link == link.offset || last.href == link.href) =>
            {
                last.text.push_str(text);
                text.clear();
            }
            _ => {
                if runs.len() == MARKUP_RUNS {
                    return None;
                }
                remaining = remaining.checked_sub(link.href.len())?;
                runs.push(run(std::mem::take(text), style, link.href.clone()));
            }
        }
        last_link = link.offset;
        Some(())
    };
    while let Some(start) = rest.find(['<', '&']) {
        text.push_str(&rest[..start]);
        rest = &rest[start..];
        if rest.starts_with('&') {
            let end = rest.bytes().take(11).position(|byte| byte == b';')?;
            text.push(entity(&rest[1..end])?);
            rest = &rest[end + 1..];
            continue;
        }
        let end = rest.find('>')?;
        let tag = rest[1..end].trim();
        rest = &rest[end + 1..];
        let closing = tag.strip_prefix('/');
        let name = closing
            .unwrap_or(tag)
            .split(|c: char| c.is_whitespace() || c == '/')
            .next()?;
        if name.is_empty() || !name.chars().all(|c| c.is_ascii_alphanumeric()) {
            return None;
        }
        if name.eq_ignore_ascii_case("br") || name.eq_ignore_ascii_case("img") {
            if name.eq_ignore_ascii_case("br") {
                text.push('\n');
            }
            continue;
        }
        flush(&mut text, style, &link)?;
        if closing.is_some() {
            let frame = open.pop()?;
            if !frame.name.eq_ignore_ascii_case(name) {
                return None;
            }
            style = frame.style;
            if let Some(previous_link) = frame.previous_link {
                link = previous_link;
            }
        } else if !tag.ends_with('/') {
            if open.len() == MARKUP_DEPTH {
                return None;
            }
            let previous_link = name.eq_ignore_ascii_case("a").then(|| {
                let current = MarkupLink {
                    offset: body.len() - rest.len(),
                    href: parse_href(tag).unwrap_or_default(),
                };
                std::mem::replace(&mut link, current)
            });
            open.push(MarkupFrame {
                name,
                style,
                previous_link,
            });
            for (active, supported) in style.iter_mut().zip(["b", "i", "u"]) {
                *active |= name.eq_ignore_ascii_case(supported);
            }
        }
    }
    if !open.is_empty() {
        return None;
    }
    text.push_str(rest);
    flush(&mut text, style, &link)?;
    Some(runs)
}

fn entity(name: &str) -> Option<char> {
    match name {
        "amp" => Some('&'),
        "lt" => Some('<'),
        "gt" => Some('>'),
        "quot" => Some('"'),
        "apos" => Some('\''),
        _ => {
            let number = name.strip_prefix('#')?;
            let code = match number.strip_prefix(['x', 'X']) {
                Some(hex) => u32::from_str_radix(hex, 16).ok()?,
                None => number.parse().ok()?,
            };
            char::from_u32(code)
        }
    }
}

/// Only web and mail links open from a notification body.
fn parse_href(tag: &str) -> Option<String> {
    let start = tag.find("href=")? + 5;
    let value = &tag[start..];
    let quote = value.chars().next().filter(|c| *c == '"' || *c == '\'')?;
    let value = &value[1..];
    let href = &value[..value.find(quote)?];
    (href.len() <= LINK_BYTES && safe_link(href)).then(|| href.replace("&amp;", "&"))
}

fn safe_link(href: &str) -> bool {
    href.is_empty()
        || ["https://", "http://", "mailto:"].iter().any(|scheme| {
            href.get(..scheme.len())
                .is_some_and(|prefix| prefix.eq_ignore_ascii_case(scheme))
        })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn text(runs: &[NotificationText]) -> String {
        runs.iter().map(|run| run.text.as_str()).collect()
    }

    #[test]
    fn markup_keeps_supported_tags_and_safe_links() {
        let runs = parse_body(
            "Hi <b>bold <i>both</i></b> &amp; <a href=\"https://x.test/?a=1&amp;b\">link</a><br/>end",
        );
        assert_eq!(text(&runs), "Hi bold both & link\nend");
        assert!(
            runs.iter()
                .any(|run| run.bold && run.italic && run.text == "both")
        );
        assert_eq!(
            runs.iter().find(|run| run.text == "link").unwrap().href,
            "https://x.test/?a=1&b"
        );
        let unsafe_link = parse_body("<a href='file:///etc/passwd'>x</a>");
        assert_eq!(unsafe_link[0].href, "");
    }

    #[test]
    fn malformed_markup_falls_back_to_plain_text() {
        for body in ["a < b", "<b>open", "<b>x</i>", "AT&T rocks"] {
            assert_eq!(text(&parse_body(body)), body);
        }
        assert!(parse_body("").is_empty());
    }

    #[test]
    fn markup_restores_outer_state_and_limits_rendered_output() {
        let runs = parse_body(
            "<a href='https://outer.test'><b>outer <a href='https://inner.test'>inner</a> outer</b></a> end",
        );
        assert_eq!(text(&runs), "outer inner outer end");
        assert_eq!(runs[0].href, runs[2].href);
        assert!(runs[2].bold);
        assert!(!runs[3].bold);

        let deep = format!(
            "{}text{}",
            "<b>".repeat(MARKUP_DEPTH + 1),
            "</b>".repeat(MARKUP_DEPTH + 1)
        );
        let many = "<b>b</b>i".repeat(MARKUP_RUNS);
        let long_href = format!("https://example.test/{}", "a".repeat(LINK_BYTES / 2));
        let repeated_href = format!("<a href='{long_href}'>{}</a>", "<b>b</b>i".repeat(20));
        for body in [deep, many, repeated_href] {
            let runs = parse_body(&body);
            assert_eq!(runs, [run(body, [false; 3], String::new())]);
        }
    }

    #[test]
    fn notification_input_limits_use_bytes_and_bound_the_collections() {
        let hints = HashMap::new();
        assert!(validate_wire_size(WIRE_BYTES).is_ok());
        assert!(validate_wire_size(WIRE_BYTES + 1).is_err());
        assert!(
            validate_inputs("mail", "", "subject", &"a".repeat(BODY_BYTES), &[], &hints).is_ok()
        );
        assert!(
            validate_inputs(
                "mail",
                "",
                "subject",
                &"é".repeat(BODY_BYTES / 2 + 1),
                &[],
                &hints
            )
            .is_err()
        );
        assert!(
            validate_inputs(
                "mail",
                "",
                "subject",
                "body",
                &vec![String::new(); 2 * ACTION_LIMIT + 1],
                &hints
            )
            .is_err()
        );
        let hints = (0..=HINT_LIMIT)
            .map(|index| (index.to_string(), OwnedValue::from(false)))
            .collect();
        assert!(validate_inputs("mail", "", "subject", "body", &[], &hints).is_err());
    }

    fn pixels(
        [width, height, rowstride]: [i32; 3],
        has_alpha: bool,
        channels: i32,
        data: &[u8],
    ) -> Option<(Vec<u8>, u32, u32)> {
        decode_pixels(
            [width, height, rowstride],
            has_alpha,
            8,
            channels,
            data.len(),
            |offset| data.get(offset).copied(),
        )
    }

    #[test]
    fn images_honor_rowstride_and_downscale() {
        // 2x1 RGB with one padding byte per row.
        let (argb, width, height) = pixels([2, 1, 7], false, 3, &[1, 2, 3, 4, 5, 6, 0]).unwrap();
        assert_eq!((width, height), (2, 1));
        assert_eq!(argb, vec![255, 1, 2, 3, 255, 4, 5, 6]);
        assert!(pixels([2, 2, 7], false, 3, &[0; 9]).is_none());
        assert!(pixels([2, 1, 8], true, 3, &[0; 8]).is_none());
        assert!(
            decode_pixels([2, 1, 8], true, 8, 4, RAW_IMAGE_BYTES + 1, |_| panic!(
                "Oversized images must be rejected before sampling"
            ))
            .is_none()
        );
        let large = vec![9; 512 * 256 * 4];
        let (_, width, height) = pixels([512, 256, 2048], true, 4, &large).unwrap();
        assert_eq!((width, height), (128, 64));
    }

    #[test]
    fn actions_split_default_and_ignore_odd_tail() {
        let (actions, default_action) = parse_actions(
            ["default", "", "reply", "Reply", "dangling"]
                .map(String::from)
                .to_vec(),
        );
        assert!(default_action);
        assert_eq!(actions.len(), 1);
        assert_eq!(actions[0].label, "Reply");
    }
}
