//! KDBX Auto-Type sequence parser and bounded expander.
//! Output `InputStep::Text` payloads stay in `Zeroizing<String>`.

use keepass::db::{EntryRef, fields};
use keeva_platform::{InputKey, InputStep};
use zeroize::Zeroizing;

use super::{MAX_AUTOTYPE_STEPS, MAX_AUTOTYPE_TOTAL_DELAY_MS};
use crate::autofill::OTP_FIELD;

pub const DEFAULT_AUTOTYPE_SEQUENCE: &str = "{USERNAME}{TAB}{PASSWORD}{ENTER}";
const MAX_SINGLE_DELAY_MS: u32 = 5_000;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SequenceError {
    MalformedPlaceholder,
    UnknownPlaceholder,
    MissingTotp,
    StepLimitExceeded,
    DelayLimitExceeded,
    EmptySequence,
}

fn push_text(
    steps: &mut Vec<InputStep>,
    text: &str,
    per_char_delay_ms: u32,
    total_delay_ms: &mut u32,
) -> Result<(), SequenceError> {
    if text.is_empty() {
        return Ok(());
    }
    if per_char_delay_ms == 0 {
        if let Some(InputStep::Text(prev)) = steps.last_mut() {
            prev.push_str(text);
            return Ok(());
        }
        if steps.len() >= MAX_AUTOTYPE_STEPS {
            return Err(SequenceError::StepLimitExceeded);
        }
        steps.push(InputStep::Text(Zeroizing::new(text.to_owned())));
        return Ok(());
    }
    for ch in text.chars() {
        if steps.len() >= MAX_AUTOTYPE_STEPS {
            return Err(SequenceError::StepLimitExceeded);
        }
        let mut buf = Zeroizing::new(String::with_capacity(ch.len_utf8()));
        buf.push(ch);
        steps.push(InputStep::Text(buf));
        push_delay(steps, per_char_delay_ms, total_delay_ms)?;
    }
    Ok(())
}

fn push_key(
    steps: &mut Vec<InputStep>,
    key: InputKey,
    per_char_delay_ms: u32,
    total_delay_ms: &mut u32,
) -> Result<(), SequenceError> {
    if steps.len() >= MAX_AUTOTYPE_STEPS {
        return Err(SequenceError::StepLimitExceeded);
    }
    steps.push(InputStep::Key(key));
    if per_char_delay_ms > 0 {
        push_delay(steps, per_char_delay_ms, total_delay_ms)?;
    }
    Ok(())
}

fn push_delay(
    steps: &mut Vec<InputStep>,
    ms: u32,
    total_delay_ms: &mut u32,
) -> Result<(), SequenceError> {
    if ms == 0 {
        return Ok(());
    }
    if ms > MAX_SINGLE_DELAY_MS {
        return Err(SequenceError::DelayLimitExceeded);
    }
    let next_total = total_delay_ms
        .checked_add(ms)
        .ok_or(SequenceError::DelayLimitExceeded)?;
    if next_total > MAX_AUTOTYPE_TOTAL_DELAY_MS {
        return Err(SequenceError::DelayLimitExceeded);
    }
    if steps.len() >= MAX_AUTOTYPE_STEPS {
        return Err(SequenceError::StepLimitExceeded);
    }
    *total_delay_ms = next_total;
    steps.push(InputStep::DelayMs(ms));
    Ok(())
}

fn field_value<'a>(entry: &'a EntryRef<'_>, name: &str) -> &'a str {
    entry
        .fields
        .get(name)
        .map(|v| v.get().as_str())
        .unwrap_or_default()
}

fn custom_field_value<'a>(entry: &'a EntryRef<'_>, name: &str) -> &'a str {
    if let Some(val) = entry.fields.get(name) {
        return val.get().as_str();
    }
    entry
        .fields
        .iter()
        .find(|(k, _)| k.eq_ignore_ascii_case(name))
        .map(|(_, v)| v.get().as_str())
        .unwrap_or_default()
}

pub fn expand_sequence(
    entry: &EntryRef<'_>,
    sequence: &str,
    now_ms: u64,
) -> Result<Vec<InputStep>, SequenceError> {
    let source = if sequence.trim().is_empty() {
        DEFAULT_AUTOTYPE_SEQUENCE
    } else {
        sequence
    };
    let mut steps = Vec::new();
    let mut per_char_delay_ms: u32 = 0;
    let mut total_delay_ms: u32 = 0;
    let mut pos = 0usize;

    while pos < source.len() {
        let rest = &source[pos..];
        let Some(open_rel) = rest.find('{') else {
            push_text(&mut steps, rest, per_char_delay_ms, &mut total_delay_ms)?;
            break;
        };
        if open_rel > 0 {
            push_text(
                &mut steps,
                &rest[..open_rel],
                per_char_delay_ms,
                &mut total_delay_ms,
            )?;
        }
        let after_open = &rest[open_rel + 1..];
        // Handle literal `{{}` escaping.
        if after_open.starts_with('{') {
            if after_open.len() >= 2 && after_open.as_bytes()[1] == b'}' {
                push_text(&mut steps, "{", per_char_delay_ms, &mut total_delay_ms)?;
                pos += open_rel + 3;
                continue;
            }
            return Err(SequenceError::MalformedPlaceholder);
        }
        let Some(close_rel) = after_open.find('}') else {
            return Err(SequenceError::MalformedPlaceholder);
        };
        let token = &after_open[..close_rel];
        pos += open_rel + 1 + close_rel + 1;
        // Handle `{}}` literal closing brace.
        if token.is_empty() && source[pos..].starts_with('}') {
            push_text(&mut steps, "}", per_char_delay_ms, &mut total_delay_ms)?;
            pos += 1;
            continue;
        }
        if token.is_empty() {
            return Err(SequenceError::MalformedPlaceholder);
        }

        if let Some(custom_name) = token
            .strip_prefix("S:")
            .or_else(|| token.strip_prefix("s:"))
        {
            if custom_name.is_empty() {
                return Err(SequenceError::MalformedPlaceholder);
            }
            push_text(
                &mut steps,
                custom_field_value(entry, custom_name),
                per_char_delay_ms,
                &mut total_delay_ms,
            )?;
            continue;
        }

        let upper = token.to_ascii_uppercase();
        if let Some(delay_str) = upper.strip_prefix("DELAY=") {
            let ms: u32 = delay_str
                .trim()
                .parse()
                .map_err(|_| SequenceError::MalformedPlaceholder)?;
            if ms > MAX_SINGLE_DELAY_MS {
                return Err(SequenceError::DelayLimitExceeded);
            }
            per_char_delay_ms = ms;
            continue;
        }
        if let Some(delay_str) = upper.strip_prefix("DELAY ") {
            let ms: u32 = delay_str
                .trim()
                .parse()
                .map_err(|_| SequenceError::MalformedPlaceholder)?;
            push_delay(&mut steps, ms, &mut total_delay_ms)?;
            continue;
        }

        match upper.as_str() {
            "USERNAME" => push_text(
                &mut steps,
                field_value(entry, fields::USERNAME),
                per_char_delay_ms,
                &mut total_delay_ms,
            )?,
            "PASSWORD" => push_text(
                &mut steps,
                field_value(entry, fields::PASSWORD),
                per_char_delay_ms,
                &mut total_delay_ms,
            )?,
            "TITLE" => push_text(
                &mut steps,
                field_value(entry, fields::TITLE),
                per_char_delay_ms,
                &mut total_delay_ms,
            )?,
            "URL" => push_text(
                &mut steps,
                field_value(entry, fields::URL),
                per_char_delay_ms,
                &mut total_delay_ms,
            )?,
            "NOTES" => push_text(
                &mut steps,
                field_value(entry, fields::NOTES),
                per_char_delay_ms,
                &mut total_delay_ms,
            )?,
            "TOTP" => {
                let uri = entry
                    .fields
                    .get(OTP_FIELD)
                    .map(|v| v.get().as_str())
                    .ok_or(SequenceError::MissingTotp)?;
                let now_i64 = i64::try_from(now_ms).unwrap_or(i64::MAX);
                let code = crate::totp::code_at(uri, now_i64).ok_or(SequenceError::MissingTotp)?;
                push_text(
                    &mut steps,
                    code.code.as_str(),
                    per_char_delay_ms,
                    &mut total_delay_ms,
                )?;
            }
            "TAB" => push_key(
                &mut steps,
                InputKey::Tab,
                per_char_delay_ms,
                &mut total_delay_ms,
            )?,
            "ENTER" => push_key(
                &mut steps,
                InputKey::Enter,
                per_char_delay_ms,
                &mut total_delay_ms,
            )?,
            "SPACE" => push_key(
                &mut steps,
                InputKey::Space,
                per_char_delay_ms,
                &mut total_delay_ms,
            )?,
            "BACKSPACE" | "BS" | "BKSP" => push_key(
                &mut steps,
                InputKey::Backspace,
                per_char_delay_ms,
                &mut total_delay_ms,
            )?,
            "DELETE" | "DEL" => push_key(
                &mut steps,
                InputKey::Delete,
                per_char_delay_ms,
                &mut total_delay_ms,
            )?,
            "ESC" | "ESCAPE" => push_key(
                &mut steps,
                InputKey::Escape,
                per_char_delay_ms,
                &mut total_delay_ms,
            )?,
            "UP" => push_key(
                &mut steps,
                InputKey::Up,
                per_char_delay_ms,
                &mut total_delay_ms,
            )?,
            "DOWN" => push_key(
                &mut steps,
                InputKey::Down,
                per_char_delay_ms,
                &mut total_delay_ms,
            )?,
            "LEFT" => push_key(
                &mut steps,
                InputKey::Left,
                per_char_delay_ms,
                &mut total_delay_ms,
            )?,
            "RIGHT" => push_key(
                &mut steps,
                InputKey::Right,
                per_char_delay_ms,
                &mut total_delay_ms,
            )?,
            "HOME" => push_key(
                &mut steps,
                InputKey::Home,
                per_char_delay_ms,
                &mut total_delay_ms,
            )?,
            "END" => push_key(
                &mut steps,
                InputKey::End,
                per_char_delay_ms,
                &mut total_delay_ms,
            )?,
            "CLEARFIELD" => push_key(
                &mut steps,
                InputKey::ClearField,
                per_char_delay_ms,
                &mut total_delay_ms,
            )?,
            "+" | "^" | "%" | "~" => {
                push_text(&mut steps, token, per_char_delay_ms, &mut total_delay_ms)?;
            }
            _ => return Err(SequenceError::UnknownPlaceholder),
        }
    }

    if steps.is_empty() {
        return Err(SequenceError::EmptySequence);
    }
    Ok(steps)
}
