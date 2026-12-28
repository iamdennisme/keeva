//! Transport-agnostic WebAuthn / FIDO2 syncable passkeys domain.
//! Compatible with community KDBX 4.0/4.1 `KPEX_PASSKEY_*` entry fields.

pub mod cbor;
pub mod crypto;
pub mod schema;
pub mod service;
pub mod types;

#[cfg(test)]
mod tests;

pub use schema::{
    FIELD_CREDENTIAL_ID, FIELD_PREFIX, FIELD_PRIVATE_KEY_PEM, FIELD_RELYING_PARTY,
    FIELD_USER_DISPLAY_NAME, FIELD_USER_HANDLE, FIELD_USERNAME, is_passkey_field, read_record,
    read_summary, remove_passkey_fields, write_record,
};
pub use service::{
    create_passkey_artifact, find_matching_credentials, has_excluded_credential,
    parse_assert_options, parse_assert_options_with_policy, parse_create_options,
    parse_create_options_with_policy, sign_passkey_assertion,
};
pub use types::{
    ParsedAssertOptions, ParsedCreateOptions, PasskeyCallerOrigin, PasskeyError, PasskeyMatch,
    PasskeyParsePolicy, PasskeyRecord, PasskeySummary,
};

/// Strict RFC 4648 URL-safe unpadded base64 decoder for exact 32-byte values (43 chars).
pub fn decode_b64url_32(input: &str) -> Option<[u8; 32]> {
    let bytes = input.as_bytes();
    if bytes.len() != 43 {
        return None;
    }
    let mut vals = [0u8; 43];
    for (dst, &b) in vals.iter_mut().zip(bytes.iter()) {
        *dst = match b {
            b'A'..=b'Z' => b - b'A',
            b'a'..=b'z' => b - b'a' + 26,
            b'0'..=b'9' => b - b'0' + 52,
            b'-' => 62,
            b'_' => 63,
            _ => return None,
        };
    }
    // 43 * 6 = 258 bits; the lowest 2 padding bits must be zero.
    if vals[42] & 0b11 != 0 {
        return None;
    }
    let mut out = [0u8; 32];
    let mut i = 0;
    let mut o = 0;
    while i < 40 {
        out[o] = (vals[i] << 2) | (vals[i + 1] >> 4);
        out[o + 1] = (vals[i + 1] << 4) | (vals[i + 2] >> 2);
        out[o + 2] = (vals[i + 2] << 6) | vals[i + 3];
        i += 4;
        o += 3;
    }
    out[30] = (vals[40] << 2) | (vals[41] >> 4);
    out[31] = (vals[41] << 4) | (vals[42] >> 2);
    Some(out)
}
