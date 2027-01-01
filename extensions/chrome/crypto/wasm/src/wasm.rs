use super::form_classifier::{self, WebFormFieldInput};
use super::protocol_constants::{self, EXTENSION_ORIGIN, MAX_NOISE_BYTES};
use snow::params::{DHChoice, HashChoice};
use snow::resolvers::CryptoResolver;
use snow::{HandshakeState, TransportState};
use std::cell::RefCell;
use std::fmt::Write as _;
use zeroize::Zeroize;

const PROTOCOL: &str = "Noise_XX_25519_AESGCM_SHA256";
const CLIENT_FINGERPRINT_DOMAIN: &[u8] = b"Keeva/ClientFingerprint/v1\n";
const MAX_PACKET: usize = MAX_NOISE_BYTES;
const MAX_QR_EDGE: usize = 320;
const MAX_QR_LUMA: usize = MAX_QR_EDGE * MAX_QR_EDGE;
const MAX_WEB_GROUPS: usize = 64;
const MAX_WEB_FIELDS: usize = 128;
const ERROR: i32 = -1;

enum Session {
    Handshake(Box<HandshakeState>),
    Transport(TransportState),
}

thread_local! {
    static SESSION: RefCell<Option<Session>> = const { RefCell::new(None) };
    static INPUT: RefCell<[u8; MAX_PACKET]> = const { RefCell::new([0; MAX_PACKET]) };
    static OUTPUT: RefCell<[u8; MAX_PACKET]> = const { RefCell::new([0; MAX_PACKET]) };
    static QR_INPUT: RefCell<[u8; MAX_QR_LUMA]> = const { RefCell::new([0; MAX_QR_LUMA]) };
}

#[link(wasm_import_module = "webcrypto")]
unsafe extern "C" {
    fn fill_random(dest: *mut u8, len: usize) -> i32;
}

#[unsafe(no_mangle)]
unsafe extern "Rust" fn __getrandom_v03_custom(
    dest: *mut u8,
    len: usize,
) -> Result<(), getrandom::Error> {
    // SAFETY: getrandom supplies a writable buffer. The host initializes all len bytes on success.
    if unsafe { fill_random(dest, len) } == 0 {
        Ok(())
    } else {
        Err(getrandom::Error::UNEXPECTED)
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn noise_input() -> *mut u8 {
    INPUT.with_borrow_mut(|buf| buf.as_mut_ptr())
}

#[unsafe(no_mangle)]
pub extern "C" fn noise_output() -> *mut u8 {
    OUTPUT.with_borrow_mut(|buf| buf.as_mut_ptr())
}

#[unsafe(no_mangle)]
pub extern "C" fn noise_open(len: usize) -> i32 {
    if len != 32 {
        return ERROR;
    }
    let handshake = INPUT.with_borrow(|buf| {
        let prologue = format!("Keeva/Chrome/v1\n{EXTENSION_ORIGIN}");
        snow::Builder::with_resolver(
            PROTOCOL.parse()?,
            Box::new(super::provider::ContributoryResolver),
        )
        .prologue(prologue.as_bytes())?
        .local_private_key(&buf[..len])?
        .build_initiator()
    });
    match handshake {
        Ok(state) => {
            SESSION.set(Some(Session::Handshake(Box::new(state))));
            0
        }
        Err(_) => ERROR,
    }
}

fn message(len: usize, write: bool) -> i32 {
    if len > MAX_PACKET {
        return ERROR;
    }
    SESSION.with_borrow_mut(|session| {
        INPUT.with_borrow(|input| {
            let input = &input[..len];
            OUTPUT.with_borrow_mut(|output| {
                let result = match (session.as_mut(), write) {
                    (Some(Session::Handshake(s)), true) => s.write_message(input, output),
                    (Some(Session::Handshake(s)), false) => s.read_message(input, output),
                    (Some(Session::Transport(s)), true) => s.write_message(input, output),
                    (Some(Session::Transport(s)), false) => s.read_message(input, output),
                    (None, _) => return ERROR,
                };
                match result {
                    Ok(n) => n as i32,
                    Err(_) => {
                        *session = None;
                        ERROR
                    }
                }
            })
        })
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn noise_write(len: usize) -> i32 {
    message(len, true)
}

#[unsafe(no_mangle)]
pub extern "C" fn noise_read(len: usize) -> i32 {
    message(len, false)
}

#[unsafe(no_mangle)]
pub extern "C" fn noise_peer() -> i32 {
    SESSION.with_borrow(|session| {
        let Some(Session::Handshake(state)) = session else {
            return ERROR;
        };
        let Some(remote) = state.get_remote_static() else {
            return ERROR;
        };
        OUTPUT.with_borrow_mut(|out| out[..32].copy_from_slice(remote));
        32
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn noise_finish() -> i32 {
    let Some(Session::Handshake(state)) = SESSION.take() else {
        return ERROR;
    };
    let Some(remote) = state.get_remote_static() else {
        return ERROR;
    };
    OUTPUT.with_borrow_mut(|out| {
        out[..32].copy_from_slice(remote);
        out[32..64].copy_from_slice(state.get_handshake_hash());
    });
    match state.into_transport_mode() {
        Ok(transport) => {
            SESSION.set(Some(Session::Transport(transport)));
            64
        }
        Err(_) => ERROR,
    }
}

fn read_u16_le(cursor: &mut &[u8]) -> Option<usize> {
    let (bytes, rest) = cursor.split_at_checked(2)?;
    *cursor = rest;
    Some(usize::from(u16::from_le_bytes([bytes[0], bytes[1]])))
}

fn read_i32_le(cursor: &mut &[u8]) -> Option<i32> {
    let (bytes, rest) = cursor.split_at_checked(4)?;
    *cursor = rest;
    Some(i32::from_le_bytes([bytes[0], bytes[1], bytes[2], bytes[3]]))
}

fn read_str_field<'a>(cursor: &mut &'a [u8]) -> Option<&'a str> {
    let field_len = read_u16_le(cursor)?;
    let (raw, tail) = cursor.split_at_checked(field_len)?;
    *cursor = tail;
    std::str::from_utf8(raw).ok()
}

fn read_str_list<'a>(cursor: &mut &'a [u8], max_items: usize) -> Option<Vec<&'a str>> {
    let count = read_u16_le(cursor)?;
    if count > max_items {
        return None;
    }
    let mut items = Vec::with_capacity(count);
    for _ in 0..count {
        items.push(read_str_field(cursor)?);
    }
    Some(items)
}

fn read_web_field<'a>(cursor: &mut &'a [u8]) -> Option<WebFormFieldInput<'a>> {
    let field_type = read_str_field(cursor)?;
    let autocomplete = read_str_field(cursor)?;
    let hints = read_str_field(cursor)?;
    let input_mode = read_str_field(cursor)?;
    let pattern = read_str_field(cursor)?;
    let max_length = read_i32_le(cursor)?;
    Some(WebFormFieldInput {
        field_type,
        autocomplete,
        hints,
        input_mode,
        pattern,
        max_length,
    })
}

fn push_opt_usize(out: &mut String, value: Option<usize>) {
    match value {
        Some(idx) => {
            let _ = write!(out, "{idx}");
        }
        None => out.push_str("null"),
    }
}

fn push_usize_array(out: &mut String, items: &[usize]) {
    out.push('[');
    for (idx, item) in items.iter().enumerate() {
        if idx > 0 {
            out.push(',');
        }
        let _ = write!(out, "{item}");
    }
    out.push(']');
}

#[unsafe(no_mangle)]
pub extern "C" fn inspect_web_forms(len: usize) -> i32 {
    if len > MAX_PACKET {
        return ERROR;
    }
    INPUT.with_borrow(|input| {
        let mut cursor = &input[..len];
        let Some(group_count) = read_u16_le(&mut cursor) else {
            return ERROR;
        };
        if group_count > MAX_WEB_GROUPS {
            return ERROR;
        }
        let mut out = String::with_capacity(256);
        out.push_str("{\"groups\":[");
        for group_idx in 0..group_count {
            let Some(path) = read_str_field(&mut cursor) else {
                return ERROR;
            };
            let Some(control_labels) = read_str_list(&mut cursor, MAX_WEB_FIELDS) else {
                return ERROR;
            };
            let Some(owner_meta) = read_str_list(&mut cursor, MAX_WEB_FIELDS) else {
                return ERROR;
            };
            let Some(field_count) = read_u16_le(&mut cursor) else {
                return ERROR;
            };
            if field_count > MAX_WEB_FIELDS {
                return ERROR;
            }
            let mut fields = Vec::with_capacity(field_count);
            for _ in 0..field_count {
                let Some(field) = read_web_field(&mut cursor) else {
                    return ERROR;
                };
                fields.push(field);
            }
            let description =
                form_classifier::build_form_description(path, &control_labels, &owner_meta);
            let result = form_classifier::inspect_web_form(&fields, &description);
            if group_idx > 0 {
                out.push(',');
            }
            out.push_str("{\"username\":");
            push_opt_usize(&mut out, result.username);
            out.push_str(",\"password\":");
            push_opt_usize(&mut out, result.password);
            out.push_str(",\"totp\":");
            push_opt_usize(&mut out, result.totp);
            out.push_str(",\"totpCells\":");
            if result.totp_cells.is_empty() {
                out.push_str("null");
            } else {
                push_usize_array(&mut out, &result.totp_cells);
            }
            out.push_str(",\"explicitTotp\":");
            push_usize_array(&mut out, &result.explicit_totp);
            out.push('}');
        }
        let Some((&[has_fallback], tail)) = cursor.split_at_checked(1) else {
            return ERROR;
        };
        cursor = tail;
        let fallback_role = match has_fallback {
            0 => None,
            1 => {
                let Some(fallback_field) = read_web_field(&mut cursor) else {
                    return ERROR;
                };
                form_classifier::classify_fallback_role(&fallback_field)
            }
            _ => return ERROR,
        };
        if !cursor.is_empty() {
            return ERROR;
        }
        out.push_str("],\"fallback\":");
        match fallback_role {
            Some(role) => {
                out.push('"');
                out.push_str(role.as_str());
                out.push('"');
            }
            None => out.push_str("null"),
        }
        out.push('}');
        let bytes = out.as_bytes();
        if bytes.len() > MAX_PACKET {
            return ERROR;
        }
        OUTPUT.with_borrow_mut(|dst| dst[..bytes.len()].copy_from_slice(bytes));
        bytes.len() as i32
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn inspect_web_capture_form(len: usize) -> i32 {
    if len > MAX_PACKET {
        return ERROR;
    }
    INPUT.with_borrow(|input| {
        let mut cursor = &input[..len];
        let Some(path) = read_str_field(&mut cursor) else {
            return ERROR;
        };
        let Some(control_labels) = read_str_list(&mut cursor, MAX_WEB_FIELDS) else {
            return ERROR;
        };
        let Some(owner_meta) = read_str_list(&mut cursor, MAX_WEB_FIELDS) else {
            return ERROR;
        };
        let Some(field_count) = read_u16_le(&mut cursor) else {
            return ERROR;
        };
        if field_count > MAX_WEB_FIELDS {
            return ERROR;
        }
        let mut fields = Vec::with_capacity(field_count);
        for _ in 0..field_count {
            let Some(field) = read_web_field(&mut cursor) else {
                return ERROR;
            };
            fields.push(field);
        }
        if !cursor.is_empty() {
            return ERROR;
        }
        let description =
            form_classifier::build_form_description(path, &control_labels, &owner_meta);
        let result = form_classifier::inspect_web_capture_form(&fields, &description);
        let mut out = String::with_capacity(128);
        out.push_str("{\"kind\":\"");
        out.push_str(result.kind.as_str());
        out.push_str("\",\"username\":");
        push_opt_usize(&mut out, result.username);
        out.push_str(",\"currentPassword\":");
        push_opt_usize(&mut out, result.current_password);
        out.push_str(",\"newPassword\":");
        push_opt_usize(&mut out, result.new_password);
        out.push_str(",\"confirmPassword\":");
        push_opt_usize(&mut out, result.confirm_password);
        out.push('}');
        let bytes = out.as_bytes();
        if bytes.len() > MAX_PACKET {
            return ERROR;
        }
        OUTPUT.with_borrow_mut(|dst| dst[..bytes.len()].copy_from_slice(bytes));
        bytes.len() as i32
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn protocol_config() -> i32 {
    let bytes = protocol_constants::protocol_config_json().as_bytes();
    if bytes.len() > MAX_PACKET {
        return ERROR;
    }
    OUTPUT.with_borrow_mut(|out| out[..bytes.len()].copy_from_slice(bytes));
    bytes.len() as i32
}

#[unsafe(no_mangle)]
pub extern "C" fn client_fingerprint(len: usize) -> i32 {
    if len != 32 {
        return ERROR;
    }
    let resolver = super::provider::ContributoryResolver;
    let Some(mut dh) = resolver.resolve_dh(&DHChoice::Curve25519) else {
        return ERROR;
    };
    let Some(mut hash) = resolver.resolve_hash(&HashChoice::SHA256) else {
        return ERROR;
    };
    INPUT.with_borrow_mut(|input| {
        dh.set(&input[..32]);
        input[..32].zeroize();
    });
    let pubkey = dh.pubkey();
    if pubkey.len() != 32 {
        return ERROR;
    }
    hash.reset();
    hash.input(CLIENT_FINGERPRINT_DOMAIN);
    hash.input(pubkey);
    let mut digest = [0u8; 32];
    hash.result(&mut digest);
    let mut out = String::with_capacity(9);
    let _ = write!(
        out,
        "{:02X}{:02X}-{:02X}{:02X}",
        digest[0], digest[1], digest[2], digest[3]
    );
    let bytes = out.as_bytes();
    OUTPUT.with_borrow_mut(|dst| dst[..bytes.len()].copy_from_slice(bytes));
    bytes.len() as i32
}

#[unsafe(no_mangle)]
pub extern "C" fn qr_input() -> *mut u8 {
    QR_INPUT.with_borrow_mut(|buf| buf.as_mut_ptr())
}

#[unsafe(no_mangle)]
pub extern "C" fn probe_totp_qr(width: usize, height: usize) -> i32 {
    if !(16..=MAX_QR_EDGE).contains(&width) || !(16..=MAX_QR_EDGE).contains(&height) {
        return ERROR;
    }
    let len = width * height;
    QR_INPUT.with_borrow_mut(|buf| {
        let mut matched = false;
        let mut prepared =
            rqrr::PreparedImage::prepare_from_greyscale(width, height, |x, y| buf[y * width + x]);
        for grid in prepared.detect_grids() {
            if let Ok((_, text)) = grid.decode() {
                if text.starts_with("otpauth://totp/") {
                    matched = true;
                }
                let mut raw = text.into_bytes();
                raw.zeroize();
            }
        }
        buf[..len].zeroize();
        if matched { 1 } else { 0 }
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn is_non_submit_action(len: usize) -> i32 {
    if len > MAX_PACKET {
        return ERROR;
    }
    INPUT.with_borrow(|input| {
        let Ok(label) = std::str::from_utf8(&input[..len]) else {
            return ERROR;
        };
        i32::from(form_classifier::is_non_submit_action_label(label))
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn pick_hidden_capture_username(len: usize) -> i32 {
    if len > MAX_PACKET {
        return ERROR;
    }
    INPUT.with_borrow(|input| {
        let mut cursor = &input[..len];
        let Some(field_count) = read_u16_le(&mut cursor) else {
            return ERROR;
        };
        if field_count > MAX_WEB_FIELDS {
            return ERROR;
        }
        let mut fields = Vec::with_capacity(field_count);
        for _ in 0..field_count {
            let Some(field) = read_web_field(&mut cursor) else {
                return ERROR;
            };
            fields.push(field);
        }
        if !cursor.is_empty() {
            return ERROR;
        }
        let idx = form_classifier::pick_hidden_capture_username(&fields);
        let mut out = String::with_capacity(24);
        out.push_str("{\"index\":");
        push_opt_usize(&mut out, idx);
        out.push('}');
        let bytes = out.as_bytes();
        if bytes.len() > MAX_PACKET {
            return ERROR;
        }
        OUTPUT.with_borrow_mut(|dst| dst[..bytes.len()].copy_from_slice(bytes));
        bytes.len() as i32
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn registrable_domain(len: usize) -> i32 {
    if len > MAX_PACKET {
        return ERROR;
    }
    INPUT.with_borrow(|input| {
        let Ok(host) = std::str::from_utf8(&input[..len]) else {
            return ERROR;
        };
        let trimmed = host.trim_end_matches('.');
        if trimmed.is_empty()
            || !trimmed.is_ascii()
            || trimmed.bytes().any(|b| b <= 0x20 || b == 0x7f)
            || trimmed.contains([':', '[', ']'])
            || trimmed.eq_ignore_ascii_case("localhost")
            || trimmed.to_ascii_lowercase().ends_with(".localhost")
            || trimmed.bytes().all(|b| b.is_ascii_digit() || b == b'.')
        {
            return 0;
        }
        let Some(domain) = super::psl::domain_str(trimmed) else {
            return 0;
        };
        let lowered = domain.to_ascii_lowercase();
        let bytes = lowered.as_bytes();
        if bytes.len() > MAX_PACKET {
            return ERROR;
        }
        OUTPUT.with_borrow_mut(|dst| dst[..bytes.len()].copy_from_slice(bytes));
        bytes.len() as i32
    })
}
