//! Zero-dependency protocol constants, error tables, Passkey policy, and pure
//! input validators shared between `keeva_core` and the Chrome extension WASM module.

pub use super::form_classifier::*;
use std::fmt::Write as _;
use std::sync::LazyLock;

pub const MAX_NOISE_BYTES: usize = 65_535;
pub const MAX_NOISE_PLAINTEXT_BYTES: usize = MAX_NOISE_BYTES - 16;
pub const MAX_NOISE_BASE64URL_BYTES: usize = MAX_NOISE_BYTES.div_ceil(3) * 4;
pub const MAX_IPC_BYTES: usize = 96 * 1024;
pub const MAX_CAPTURE_BYTES: usize = 2 * 1024 * 1024;
pub const CHUNK_BYTES: usize = 32_768;
pub const MAX_CHUNKS: u32 = 64;
pub const MAX_URL_BYTES: usize = 2048;
pub const MAX_EDGE_PX: u32 = 2048;
pub const CAPABILITY_MASK: u32 = 63;

pub const CONNECT_TIMEOUT_MS: u64 = 15_000;
pub const ENROLLMENT_TIMEOUT_MS: u64 = 90_000;
pub const REQUEST_LIFETIME_MS: u64 = 60_000;
pub const UPLOAD_TIMEOUT_MS: u64 = 15_000;

pub const TOTP_MIN_DIGITS: usize = 6;
pub const TOTP_MAX_DIGITS: usize = 8;
pub const MAX_PENDING_REQUESTS: usize = 64;

pub const EXTENSION_ORIGIN: &str = "chrome-extension://ilbggiplepcnckedpafmnenhdgjobpab/";
pub const NATIVE_HOST: &str = "tech.taicheng.keeva";

pub const COLOR_STYLES: &[&str] = &["ocean", "violet", "emerald", "terracotta", "amber", "berry"];
pub const APPEARANCE_MODES: &[&str] = &["system", "light", "dark"];
pub const ICON_PACKS: &[&str] = &["mingcute", "solar", "phosphor", "hugeicons"];
pub const SURFACE_MATERIALS: &[&str] = &["liquid", "standard"];

pub const FIELD_SETS: &[(&str, &[&str])] = &[
    ("username", &["username"]),
    ("password", &["password"]),
    ("usernamePassword", &["username", "password"]),
    ("totp", &["totp"]),
];

/// Canonical web TOTP binding error catalog: `(code, title, text, retry, tone)`.
pub const WEB_TOTP_ERRORS: &[(&str, &str, &str, bool, &str)] = &[
    (
        "readbackUncertain",
        "保存结果待确认",
        "无法确认保存结果，未填入验证码",
        false,
        "error",
    ),
    (
        "readOnly",
        "无法保存验证码",
        "密码库为只读，无法保存",
        false,
        "error",
    ),
    (
        "draftActive",
        "无法保存验证码",
        "有未保存的编辑草稿，请先处理",
        false,
        "error",
    ),
    (
        "saveBlocked",
        "无法保存验证码",
        "上次保存尚未恢复，请先处理",
        false,
        "error",
    ),
    (
        "saveFailed",
        "无法保存验证码",
        "保存失败，修改未保存",
        true,
        "error",
    ),
    ("busy", "Keeva 正忙", "正在处理，请稍后重试", true, "error"),
    ("cancelled", "已取消绑定", "", false, "info"),
    (
        "denied",
        "无法绑定验证码",
        "没有权限绑定验证码",
        false,
        "error",
    ),
    (
        "unsupported",
        "无法绑定验证码",
        "当前页面不支持绑定验证码",
        false,
        "error",
    ),
    (
        "timeout",
        "无法绑定验证码",
        "请求已超时，请重新发起绑定",
        true,
        "error",
    ),
    (
        "unavailable",
        "无法绑定验证码",
        "验证码服务暂不可用",
        true,
        "error",
    ),
    (
        "noQrFound",
        "无法识别二维码",
        "未识别到二维码",
        true,
        "error",
    ),
    (
        "notOtpAuth",
        "无法识别二维码",
        "不是验证码二维码",
        true,
        "error",
    ),
    (
        "unsupportedHotp",
        "无法识别二维码",
        "不支持 HOTP 验证码",
        true,
        "error",
    ),
    (
        "multipleQrCodes",
        "无法识别二维码",
        "不支持多个二维码",
        true,
        "error",
    ),
    (
        "invalidConfig",
        "无法识别二维码",
        "验证码配置无效",
        true,
        "error",
    ),
    (
        "tooLarge",
        "无法识别二维码",
        "图片过大，请缩小后重试",
        true,
        "error",
    ),
    (
        "invalidImage",
        "无法识别二维码",
        "无法读取此二维码图片",
        true,
        "error",
    ),
    (
        "invalidUpload",
        "无法识别二维码",
        "无法读取此二维码图片",
        true,
        "error",
    ),
    (
        "unsupportedFormat",
        "无法识别二维码",
        "无法读取此二维码图片",
        true,
        "error",
    ),
];

pub const PASSKEY_RETRYABLE_CREATE_ERRORS: &[&str] =
    &["overwriteConfirmationRequired", "invalidRequest", "busy"];

pub const PASSKEY_FALLBACK_ELIGIBLE_ERRORS: &[&str] = &[
    "unavailable",
    "cancelled",
    "noMatchingCredential",
    "unsupported",
    "unsupportedAlgorithm",
    "unpaired",
    "locked",
    "expired",
    "timeout",
    "busy",
    "invalidRequest",
    "readOnly",
    "offlineCache",
    "draftActive",
];

pub const PASSKEY_EXCEPTION_BY_ERROR: &[(&str, &str)] = &[
    ("excludedCredential", "InvalidStateError"),
    ("invalidOrigin", "SecurityError"),
    ("rpIdMismatch", "SecurityError"),
];

pub const PASSKEY_ALLOWED_CREATE_EXTENSIONS: &[&str] = &["credProps"];

pub fn is_valid_totp_code(code: &str) -> bool {
    let bytes = code.as_bytes();
    (TOTP_MIN_DIGITS..=TOTP_MAX_DIGITS).contains(&bytes.len())
        && bytes.iter().all(u8::is_ascii_digit)
}

pub fn is_valid_page_url(page_url: &str) -> bool {
    if page_url.is_empty()
        || page_url.len() > MAX_URL_BYTES
        || page_url.chars().any(char::is_control)
    {
        return false;
    }
    let trimmed = page_url.trim();
    let Some((scheme, rest)) = trimmed.split_once("://") else {
        return false;
    };
    if !(scheme.eq_ignore_ascii_case("http") || scheme.eq_ignore_ascii_case("https")) {
        return false;
    }
    let authority = rest.split(['/', '?', '#']).next().unwrap_or("");
    !authority.is_empty()
        && !authority.contains(['@', '\\'])
        && !authority.chars().any(char::is_whitespace)
        && valid_authority_host(authority)
}

fn valid_authority_host(authority: &str) -> bool {
    if let Some(after_open) = authority.strip_prefix('[') {
        let Some((host, after_close)) = after_open.split_once(']') else {
            return false;
        };
        if host.is_empty() {
            return false;
        }
        return match after_close {
            "" => true,
            port_part => port_part.strip_prefix(':').is_some_and(valid_optional_port),
        };
    }
    match authority.split_once(':') {
        Some((host, port)) => !host.is_empty() && !port.contains(':') && valid_optional_port(port),
        None => true,
    }
}

fn valid_optional_port(port: &str) -> bool {
    port.is_empty() || port.parse::<u16>().is_ok_and(|value| value != 0)
}

fn push_json_str(out: &mut String, value: &str) {
    out.push('"');
    for ch in value.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => {
                let _ = write!(out, "\\u{:04x}", c as u32);
            }
            c => out.push(c),
        }
    }
    out.push('"');
}

fn push_json_str_array(out: &mut String, items: &[&str]) {
    out.push('[');
    for (idx, item) in items.iter().enumerate() {
        if idx > 0 {
            out.push(',');
        }
        push_json_str(out, item);
    }
    out.push(']');
}

fn build_protocol_config_json() -> String {
    let mut out = String::with_capacity(4096);
    let _ = write!(
        out,
        "{{\"MAX_NOISE_BYTES\":{MAX_NOISE_BYTES},\
        \"MAX_NOISE_PLAINTEXT_BYTES\":{MAX_NOISE_PLAINTEXT_BYTES},\
        \"MAX_NOISE_BASE64URL_BYTES\":{MAX_NOISE_BASE64URL_BYTES},\
        \"MAX_IPC_BYTES\":{MAX_IPC_BYTES},\
        \"MAX_CAPTURE_BYTES\":{MAX_CAPTURE_BYTES},\
        \"CHUNK_BYTES\":{CHUNK_BYTES},\
        \"MAX_CHUNKS\":{MAX_CHUNKS},\
        \"MAX_URL_BYTES\":{MAX_URL_BYTES},\
        \"MAX_EDGE_PX\":{MAX_EDGE_PX},\
        \"CAPABILITY_MASK\":{CAPABILITY_MASK},\
        \"CONNECT_TIMEOUT_MS\":{CONNECT_TIMEOUT_MS},\
        \"ENROLLMENT_TIMEOUT_MS\":{ENROLLMENT_TIMEOUT_MS},\
        \"REQUEST_LIFETIME_MS\":{REQUEST_LIFETIME_MS},\
        \"UPLOAD_TIMEOUT_MS\":{UPLOAD_TIMEOUT_MS},\
        \"TOTP_MIN_DIGITS\":{TOTP_MIN_DIGITS},\
        \"TOTP_MAX_DIGITS\":{TOTP_MAX_DIGITS},\
        \"MAX_PENDING_REQUESTS\":{MAX_PENDING_REQUESTS},\
        \"EXTENSION_ORIGIN\":"
    );
    push_json_str(&mut out, EXTENSION_ORIGIN);
    out.push_str(",\"NATIVE_HOST\":");
    push_json_str(&mut out, NATIVE_HOST);
    out.push_str(",\"APPEARANCE_SETTINGS\":{\"colorStyle\":");
    push_json_str_array(&mut out, COLOR_STYLES);
    out.push_str(",\"appearanceMode\":");
    push_json_str_array(&mut out, APPEARANCE_MODES);
    out.push_str(",\"iconPack\":");
    push_json_str_array(&mut out, ICON_PACKS);
    out.push_str(",\"surfaceMaterial\":");
    push_json_str_array(&mut out, SURFACE_MATERIALS);
    out.push_str("},\"FIELDS_BY_SET\":{");
    for (idx, (set_name, fields)) in FIELD_SETS.iter().enumerate() {
        if idx > 0 {
            out.push(',');
        }
        push_json_str(&mut out, set_name);
        out.push(':');
        push_json_str_array(&mut out, fields);
    }
    out.push_str("},\"WEB_TOTP_ERRORS\":{");
    for (idx, &(code, title, text, retry, tone)) in WEB_TOTP_ERRORS.iter().enumerate() {
        if idx > 0 {
            out.push(',');
        }
        push_json_str(&mut out, code);
        out.push_str(":{\"title\":");
        push_json_str(&mut out, title);
        out.push_str(",\"text\":");
        push_json_str(&mut out, text);
        let _ = write!(out, ",\"retry\":{retry},\"tone\":");
        push_json_str(&mut out, tone);
        out.push('}');
    }
    out.push_str("},\"PASSKEY_POLICY\":{\"maxRequestBytes\":");
    let _ = write!(out, "{MAX_NOISE_PLAINTEXT_BYTES}");
    out.push_str(",\"retryableCreateErrors\":");
    push_json_str_array(&mut out, PASSKEY_RETRYABLE_CREATE_ERRORS);
    out.push_str(",\"fallbackEligibleErrors\":");
    push_json_str_array(&mut out, PASSKEY_FALLBACK_ELIGIBLE_ERRORS);
    out.push_str(",\"exceptionByError\":{");
    for (idx, &(code, exception)) in PASSKEY_EXCEPTION_BY_ERROR.iter().enumerate() {
        if idx > 0 {
            out.push(',');
        }
        push_json_str(&mut out, code);
        out.push(':');
        push_json_str(&mut out, exception);
    }
    out.push_str("},\"allowedCreateExtensions\":");
    push_json_str_array(&mut out, PASSKEY_ALLOWED_CREATE_EXTENSIONS);
    out.push_str("}}");
    out
}

static PROTOCOL_CONFIG_JSON: LazyLock<String> = LazyLock::new(build_protocol_config_json);

pub fn protocol_config_json() -> &'static str {
    &PROTOCOL_CONFIG_JSON
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn constants_satisfy_protocol_invariants() {
        assert_eq!(MAX_NOISE_BYTES, 65_535);
        assert_eq!(MAX_NOISE_PLAINTEXT_BYTES, MAX_NOISE_BYTES - 16);
        assert_eq!(MAX_NOISE_BASE64URL_BYTES, 87_380);
        assert_eq!(MAX_IPC_BYTES, 96 * 1024);
        assert_eq!(MAX_CAPTURE_BYTES, 2 * 1024 * 1024);
        assert_eq!(CHUNK_BYTES, 32_768);
        assert_eq!(MAX_CHUNKS, 64);
        assert_eq!(MAX_CHUNKS as usize * CHUNK_BYTES, MAX_CAPTURE_BYTES);
        assert_eq!(MAX_URL_BYTES, 2048);
        assert_eq!(MAX_EDGE_PX, 2048);
        assert_eq!(CAPABILITY_MASK, 63);
        assert_eq!(CAPABILITY_MASK & 31, 31);
        assert_eq!(CAPABILITY_MASK & 15, 15);
        assert_eq!(CONNECT_TIMEOUT_MS, 15_000);
        assert_eq!(ENROLLMENT_TIMEOUT_MS, 90_000);
        assert_eq!(REQUEST_LIFETIME_MS, 60_000);
        assert_eq!(UPLOAD_TIMEOUT_MS, 15_000);
        assert_eq!(TOTP_MIN_DIGITS, 6);
        assert_eq!(TOTP_MAX_DIGITS, 8);
        assert_eq!(MAX_PENDING_REQUESTS, 64);
        assert!(protocol_config_json().len() <= MAX_NOISE_BYTES);
    }

    #[test]
    fn totp_and_page_url_validators_enforce_bounds_and_syntax() {
        for valid in ["000000", "123456", "1234567", "94287082"] {
            assert!(is_valid_totp_code(valid), "{valid} should be valid");
        }
        for invalid in ["", "12345", "123456789", "12345a", " 123456", "١٢٣٤٥٦"] {
            assert!(!is_valid_totp_code(invalid), "{invalid} should be invalid");
        }

        for valid in [
            "http://localhost:8080/login",
            "https://example.test/auth?next=1#top",
            "https://[::1]:443/path",
        ] {
            assert!(is_valid_page_url(valid), "{valid} should be valid");
        }
        let too_long = format!("https://example.test/{}", "a".repeat(MAX_URL_BYTES));
        let multi_byte_too_long = format!("https://example.test/{}", "é".repeat(1024));
        for invalid in [
            "",
            "file:///synthetic.png",
            "ftp://example.test/",
            "https:///missing-host",
            "https://user@example.test/",
            "https://ex ample.test/",
            "https://example.test/\nlogin",
            "https://example.test/\u{0085}login",
            "https://example.test:0/",
            "https://example.test:70000/",
            too_long.as_str(),
            multi_byte_too_long.as_str(),
        ] {
            assert!(!is_valid_page_url(invalid), "{invalid} should be invalid");
        }
    }
}
