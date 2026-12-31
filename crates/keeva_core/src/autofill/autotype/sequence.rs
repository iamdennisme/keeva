//! KDBX Auto-Type sequence parser and bounded expander.
//! Output `InputStep::Text` payloads stay in `Zeroizing<String>`.

use keepass::db::{EntryRef, fields};
use keeva_platform::{HOTKEY_MOD_ALT, HOTKEY_MOD_CTRL, HOTKEY_MOD_SHIFT, InputKey, InputStep};
use zeroize::Zeroizing;

use super::{MAX_AUTOTYPE_STEPS, MAX_AUTOTYPE_TOTAL_DELAY_MS};
use crate::autofill::OTP_FIELD;

pub const DEFAULT_AUTOTYPE_SEQUENCE: &str = "{USERNAME}{TAB}{PASSWORD}{ENTER}";
const MAX_SINGLE_DELAY_MS: u32 = 5_000;
const MAX_MODIFIER_GROUP_DEPTH: usize = 8;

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
    modifiers: u32,
    per_char_delay_ms: u32,
    total_delay_ms: &mut u32,
) -> Result<(), SequenceError> {
    if steps.len() >= MAX_AUTOTYPE_STEPS {
        return Err(SequenceError::StepLimitExceeded);
    }
    if modifiers == 0 {
        steps.push(InputStep::Key(key));
    } else {
        steps.push(InputStep::ModifiedKey { modifiers, key });
    }
    if per_char_delay_ms > 0 {
        push_delay(steps, per_char_delay_ms, total_delay_ms)?;
    }
    Ok(())
}

fn push_char(
    steps: &mut Vec<InputStep>,
    ch: char,
    modifiers: u32,
    per_char_delay_ms: u32,
    total_delay_ms: &mut u32,
) -> Result<(), SequenceError> {
    if modifiers == 0 {
        let mut buf = [0u8; 4];
        return push_text(
            steps,
            ch.encode_utf8(&mut buf),
            per_char_delay_ms,
            total_delay_ms,
        );
    }
    if ch == ' ' {
        return push_key(
            steps,
            InputKey::Space,
            modifiers,
            per_char_delay_ms,
            total_delay_ms,
        );
    }
    if steps.len() >= MAX_AUTOTYPE_STEPS {
        return Err(SequenceError::StepLimitExceeded);
    }
    let (norm_mods, norm_ch) = if ch.is_ascii_uppercase() {
        (modifiers | HOTKEY_MOD_SHIFT, ch.to_ascii_lowercase())
    } else {
        (modifiers, ch)
    };
    steps.push(InputStep::ModifiedChar {
        modifiers: norm_mods,
        ch: norm_ch,
    });
    if per_char_delay_ms > 0 {
        push_delay(steps, per_char_delay_ms, total_delay_ms)?;
    }
    Ok(())
}

fn collect_group_path(group: &keepass::db::GroupRef<'_>, parts: &mut Vec<String>, depth: usize) {
    if depth >= 128 {
        return;
    }
    if let Some(parent) = group.parent() {
        collect_group_path(&parent, parts, depth + 1);
    }
    let name = group.name.trim();
    if !name.is_empty() {
        parts.push(name.to_owned());
    }
}

fn group_path(entry: &EntryRef<'_>) -> String {
    let mut parts: Vec<String> = Vec::new();
    let parent = entry.parent();
    collect_group_path(&parent, &mut parts, 0);
    parts.join("/")
}

fn map_input_key(upper_name: &str) -> Option<InputKey> {
    match upper_name {
        "TAB" => Some(InputKey::Tab),
        "ENTER" => Some(InputKey::Enter),
        "SPACE" => Some(InputKey::Space),
        "BACKSPACE" | "BS" | "BKSP" => Some(InputKey::Backspace),
        "DELETE" | "DEL" => Some(InputKey::Delete),
        "INSERT" | "INS" => Some(InputKey::Insert),
        "ESC" | "ESCAPE" => Some(InputKey::Escape),
        "UP" => Some(InputKey::Up),
        "DOWN" => Some(InputKey::Down),
        "LEFT" => Some(InputKey::Left),
        "RIGHT" => Some(InputKey::Right),
        "HOME" => Some(InputKey::Home),
        "END" => Some(InputKey::End),
        "PGUP" | "PAGEUP" => Some(InputKey::PageUp),
        "PGDN" | "PAGEDOWN" => Some(InputKey::PageDown),
        "F1" => Some(InputKey::F1),
        "F2" => Some(InputKey::F2),
        "F3" => Some(InputKey::F3),
        "F4" => Some(InputKey::F4),
        "F5" => Some(InputKey::F5),
        "F6" => Some(InputKey::F6),
        "F7" => Some(InputKey::F7),
        "F8" => Some(InputKey::F8),
        "F9" => Some(InputKey::F9),
        "F10" => Some(InputKey::F10),
        "F11" => Some(InputKey::F11),
        "F12" => Some(InputKey::F12),
        "F13" => Some(InputKey::F13),
        "F14" => Some(InputKey::F14),
        "F15" => Some(InputKey::F15),
        "F16" => Some(InputKey::F16),
        "CLEARFIELD" => Some(InputKey::ClearField),
        _ => None,
    }
}

fn split_token_repeat(token: &str) -> Result<(&str, usize, bool), SequenceError> {
    if let Some(ws_idx) = token.find(char::is_whitespace) {
        let name = &token[..ws_idx];
        let count_str = token[ws_idx..].trim();
        if name.is_empty() || count_str.is_empty() {
            return Err(SequenceError::MalformedPlaceholder);
        }
        let count: usize = count_str
            .parse()
            .map_err(|_| SequenceError::MalformedPlaceholder)?;
        if count == 0 {
            return Err(SequenceError::MalformedPlaceholder);
        }
        if count > MAX_AUTOTYPE_STEPS {
            return Err(SequenceError::StepLimitExceeded);
        }
        return Ok((name, count, true));
    }
    Ok((token, 1, false))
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
    let mut pending_mods: u32 = 0;
    let mut group_stack: Vec<u32> = Vec::new();
    let mut pos = 0usize;

    while pos < source.len() {
        let ch = source[pos..].chars().next().expect("pos < len");
        match ch {
            '+' => {
                pending_mods |= HOTKEY_MOD_SHIFT;
                pos += ch.len_utf8();
            }
            '^' => {
                pending_mods |= HOTKEY_MOD_CTRL;
                pos += ch.len_utf8();
            }
            '%' => {
                pending_mods |= HOTKEY_MOD_ALT;
                pos += ch.len_utf8();
            }
            '~' => {
                let effective_mods = group_stack.last().copied().unwrap_or(0) | pending_mods;
                pending_mods = 0;
                push_key(
                    &mut steps,
                    InputKey::Enter,
                    effective_mods,
                    per_char_delay_ms,
                    &mut total_delay_ms,
                )?;
                pos += ch.len_utf8();
            }
            '(' => {
                if pending_mods != 0 {
                    if group_stack.len() >= MAX_MODIFIER_GROUP_DEPTH {
                        return Err(SequenceError::MalformedPlaceholder);
                    }
                    let combined = group_stack.last().copied().unwrap_or(0) | pending_mods;
                    group_stack.push(combined);
                    pending_mods = 0;
                } else if !group_stack.is_empty() {
                    if group_stack.len() >= MAX_MODIFIER_GROUP_DEPTH {
                        return Err(SequenceError::MalformedPlaceholder);
                    }
                    let inherited = *group_stack.last().expect("non-empty");
                    group_stack.push(inherited);
                } else {
                    push_text(&mut steps, "(", per_char_delay_ms, &mut total_delay_ms)?;
                }
                pos += ch.len_utf8();
            }
            ')' => {
                if !group_stack.is_empty() {
                    if pending_mods != 0 {
                        return Err(SequenceError::MalformedPlaceholder);
                    }
                    group_stack.pop();
                } else {
                    let effective_mods = pending_mods;
                    pending_mods = 0;
                    push_char(
                        &mut steps,
                        ')',
                        effective_mods,
                        per_char_delay_ms,
                        &mut total_delay_ms,
                    )?;
                }
                pos += ch.len_utf8();
            }
            '{' => {
                let effective_mods = group_stack.last().copied().unwrap_or(0) | pending_mods;
                let after_open = &source[pos + 1..];
                // Handle literal `{{}` escaping.
                if after_open.starts_with('{') {
                    if after_open.len() >= 2 && after_open.as_bytes()[1] == b'}' {
                        pending_mods = 0;
                        push_char(
                            &mut steps,
                            '{',
                            effective_mods,
                            per_char_delay_ms,
                            &mut total_delay_ms,
                        )?;
                        pos += 3;
                        continue;
                    }
                    return Err(SequenceError::MalformedPlaceholder);
                }
                let Some(close_rel) = after_open.find('}') else {
                    return Err(SequenceError::MalformedPlaceholder);
                };
                let token = &after_open[..close_rel];
                pos += 1 + close_rel + 1;
                // Handle `{}}` literal closing brace.
                if token.is_empty() && source[pos..].starts_with('}') {
                    pending_mods = 0;
                    push_char(
                        &mut steps,
                        '}',
                        effective_mods,
                        per_char_delay_ms,
                        &mut total_delay_ms,
                    )?;
                    pos += 1;
                    continue;
                }
                if token.is_empty() {
                    return Err(SequenceError::MalformedPlaceholder);
                }

                // Comment placeholder `{C:...}` produces no output steps.
                if token.starts_with("C:") || token.starts_with("c:") {
                    if pending_mods != 0 {
                        return Err(SequenceError::MalformedPlaceholder);
                    }
                    continue;
                }

                if let Some(custom_name) = token
                    .strip_prefix("S:")
                    .or_else(|| token.strip_prefix("s:"))
                {
                    if effective_mods != 0 || custom_name.is_empty() {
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
                    if pending_mods != 0 {
                        return Err(SequenceError::MalformedPlaceholder);
                    }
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
                    if pending_mods != 0 {
                        return Err(SequenceError::MalformedPlaceholder);
                    }
                    let ms: u32 = delay_str
                        .trim()
                        .parse()
                        .map_err(|_| SequenceError::MalformedPlaceholder)?;
                    push_delay(&mut steps, ms, &mut total_delay_ms)?;
                    continue;
                }

                match upper.as_str() {
                    "USERNAME" | "PASSWORD" | "TITLE" | "URL" | "NOTES" | "TOTP" | "TIMEOTP"
                    | "GROUP" | "GROUP_PATH" | "UUID" => {
                        if effective_mods != 0 {
                            return Err(SequenceError::MalformedPlaceholder);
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
                            "TOTP" | "TIMEOTP" => {
                                let uri = entry
                                    .fields
                                    .get(OTP_FIELD)
                                    .map(|v| v.get().as_str())
                                    .ok_or(SequenceError::MissingTotp)?;
                                let now_i64 = i64::try_from(now_ms).unwrap_or(i64::MAX);
                                let code = crate::totp::code_at(uri, now_i64)
                                    .ok_or(SequenceError::MissingTotp)?;
                                push_text(
                                    &mut steps,
                                    code.code.as_str(),
                                    per_char_delay_ms,
                                    &mut total_delay_ms,
                                )?;
                            }
                            "GROUP" => push_text(
                                &mut steps,
                                entry.parent().name.trim(),
                                per_char_delay_ms,
                                &mut total_delay_ms,
                            )?,
                            "GROUP_PATH" => {
                                let path = group_path(entry);
                                push_text(
                                    &mut steps,
                                    &path,
                                    per_char_delay_ms,
                                    &mut total_delay_ms,
                                )?;
                            }
                            "UUID" => {
                                let uuid_hex =
                                    entry.id().uuid().simple().to_string().to_ascii_uppercase();
                                push_text(
                                    &mut steps,
                                    &uuid_hex,
                                    per_char_delay_ms,
                                    &mut total_delay_ms,
                                )?;
                            }
                            _ => unreachable!(),
                        }
                        continue;
                    }
                    _ => {}
                }

                let (name_part, count, count_explicit) = split_token_repeat(token)?;
                if matches!(name_part, "+" | "^" | "%" | "~" | "(" | ")") {
                    let sym = name_part.chars().next().expect("single char");
                    pending_mods = 0;
                    for _ in 0..count {
                        push_char(
                            &mut steps,
                            sym,
                            effective_mods,
                            per_char_delay_ms,
                            &mut total_delay_ms,
                        )?;
                    }
                    continue;
                }

                let upper_name = name_part.to_ascii_uppercase();
                if let Some(key) = map_input_key(&upper_name) {
                    if key == InputKey::ClearField && effective_mods != 0 {
                        return Err(SequenceError::MalformedPlaceholder);
                    }
                    pending_mods = 0;
                    for _ in 0..count {
                        push_key(
                            &mut steps,
                            key,
                            effective_mods,
                            per_char_delay_ms,
                            &mut total_delay_ms,
                        )?;
                    }
                    continue;
                }

                if count_explicit && name_part.chars().count() == 1 {
                    let repeat_ch = name_part.chars().next().expect("single char");
                    pending_mods = 0;
                    for _ in 0..count {
                        push_char(
                            &mut steps,
                            repeat_ch,
                            effective_mods,
                            per_char_delay_ms,
                            &mut total_delay_ms,
                        )?;
                    }
                    continue;
                }

                return Err(SequenceError::UnknownPlaceholder);
            }
            _ => {
                let effective_mods = group_stack.last().copied().unwrap_or(0) | pending_mods;
                pending_mods = 0;
                push_char(
                    &mut steps,
                    ch,
                    effective_mods,
                    per_char_delay_ms,
                    &mut total_delay_ms,
                )?;
                pos += ch.len_utf8();
            }
        }
    }

    if pending_mods != 0 || !group_stack.is_empty() {
        return Err(SequenceError::MalformedPlaceholder);
    }
    if steps.is_empty() {
        return Err(SequenceError::EmptySequence);
    }
    Ok(steps)
}
