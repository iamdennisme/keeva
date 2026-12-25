//! Parse and calculate time-based one-time passwords (RFC 6238).
pub mod qr;
use hmac::{Hmac, KeyInit, Mac};
use sha1::Sha1;
use sha2::{Sha256, Sha512};
use zeroize::Zeroizing;

const MAX_URI_BYTES: usize = 4096;
const MAX_SEED_BYTES: usize = 1024;
const MAX_BASE32_BYTES: usize = 2048;

enum Algorithm {
    Sha1,
    Sha256,
    Sha512,
}

struct Config {
    algorithm: Algorithm,
    digits: u8,
    period: u32,
    seed: Zeroizing<Vec<u8>>,
}

pub struct Code {
    pub code: Zeroizing<String>,
    pub valid_until_ms: i64,
    pub period: u32,
    pub digits: u8,
}

fn strip_ascii_prefix<'a>(text: &'a str, prefix: &str) -> Option<&'a str> {
    let head = text.get(..prefix.len())?;
    head.eq_ignore_ascii_case(prefix)
        .then(|| &text[prefix.len()..])
}

pub(crate) fn is_otpauth_uri(text: &str) -> bool {
    strip_ascii_prefix(text, "otpauth://").is_some()
}

pub(crate) fn is_hotp_uri(text: &str) -> bool {
    strip_ascii_prefix(text, "otpauth://hotp/").is_some()
}

pub(crate) fn normalize_totp_uri(uri: &str) -> Option<Zeroizing<String>> {
    const PREFIX: &str = "otpauth://totp/";
    let rest = strip_ascii_prefix(uri, PREFIX)?;
    let mut normalized = Zeroizing::new(String::with_capacity(uri.len()));
    normalized.push_str(PREFIX);
    normalized.push_str(rest);
    Some(normalized)
}

impl Config {
    fn parse(uri: &str) -> Option<Self> {
        if uri.len() > MAX_URI_BYTES {
            return None;
        }
        let rest = strip_ascii_prefix(uri, "otpauth://totp/")?;
        let (label, query) = rest.split_once('?')?;
        if percent_decode(label, false)?.is_empty() {
            return None;
        }

        let mut algorithm = None;
        let mut digits = None;
        let mut period = None;
        let mut seed = None;
        for pair in query.split('&') {
            let (key, value) = pair.split_once('=').unwrap_or((pair, ""));
            match key {
                "secret" if seed.is_none() => seed = Some(base32(&percent_decode(value, true)?)?),
                "algorithm" if algorithm.is_none() => {
                    let decoded = percent_decode(value, true)?;
                    let normalized = std::str::from_utf8(&decoded)
                        .ok()?
                        .trim()
                        .to_ascii_uppercase()
                        .replace('-', "");
                    algorithm = Some(match normalized.as_str() {
                        "SHA1" => Algorithm::Sha1,
                        "SHA256" => Algorithm::Sha256,
                        "SHA512" => Algorithm::Sha512,
                        _ => return None,
                    });
                }
                "digits" if digits.is_none() => {
                    digits = Some(
                        std::str::from_utf8(&percent_decode(value, true)?)
                            .ok()?
                            .parse()
                            .ok()?,
                    )
                }
                "period" if period.is_none() => {
                    period = Some(
                        std::str::from_utf8(&percent_decode(value, true)?)
                            .ok()?
                            .parse()
                            .ok()?,
                    )
                }
                "secret" | "algorithm" | "digits" | "period" | "counter" => return None,
                _ => {}
            }
        }
        let digits = digits.unwrap_or(6);
        let period = period.unwrap_or(30);
        if !matches!(digits, 6 | 8) || !(1..=300).contains(&period) {
            return None;
        }
        Some(Self {
            algorithm: algorithm.unwrap_or(Algorithm::Sha1),
            digits,
            period,
            seed: seed?,
        })
    }

    fn code_for_counter(&self, counter: u64) -> Option<Zeroizing<String>> {
        let message = counter.to_be_bytes();
        let truncated = match self.algorithm {
            Algorithm::Sha1 => truncate(Hmac::<Sha1>::new_from_slice(&self.seed).ok()?, &message),
            Algorithm::Sha256 => {
                truncate(Hmac::<Sha256>::new_from_slice(&self.seed).ok()?, &message)
            }
            Algorithm::Sha512 => {
                truncate(Hmac::<Sha512>::new_from_slice(&self.seed).ok()?, &message)
            }
        };
        let digits = usize::from(self.digits);
        let number = truncated % 10_u32.pow(u32::from(self.digits));
        Some(Zeroizing::new(format!("{number:0digits$}")))
    }

    fn code_at(&self, now_ms: i64) -> Option<Code> {
        let time = u64::try_from(now_ms).ok()?;
        let period_ms = u64::from(self.period) * 1000;
        let counter = time / period_ms;
        let valid_until_ms = i64::try_from(time + (period_ms - time % period_ms)).ok()?;
        Some(Code {
            code: self.code_for_counter(counter)?,
            valid_until_ms,
            period: self.period,
            digits: self.digits,
        })
    }
}

fn truncate(mut mac: impl Mac, message: &[u8; 8]) -> u32 {
    mac.update(message);
    let digest = mac.finalize().into_bytes();
    let offset = usize::from(digest[digest.len() - 1] & 0x0f);
    let block = [
        digest[offset] & 0x7f,
        digest[offset + 1],
        digest[offset + 2],
        digest[offset + 3],
    ];
    u32::from_be_bytes(block)
}

fn percent_decode(value: &str, plus_as_space: bool) -> Option<Zeroizing<Vec<u8>>> {
    let mut decoded = Zeroizing::new(Vec::with_capacity(value.len()));
    let mut bytes = value.bytes();
    while let Some(byte) = bytes.next() {
        decoded.push(if byte == b'%' {
            let high = char::from(bytes.next()?).to_digit(16)? as u8;
            let low = char::from(bytes.next()?).to_digit(16)? as u8;
            (high << 4) | low
        } else if plus_as_space && byte == b'+' {
            b' '
        } else {
            byte
        });
    }
    std::str::from_utf8(&decoded).ok()?;
    Some(decoded)
}

fn base32(encoded: &[u8]) -> Option<Zeroizing<Vec<u8>>> {
    if encoded.len() > MAX_BASE32_BYTES {
        return None;
    }
    let mut seed = Zeroizing::new(Vec::with_capacity(encoded.len() * 5 / 8));
    let mut bits = 0;
    let mut pending = 0_u16;
    let mut padded = false;
    for byte in encoded.iter().copied() {
        if byte.is_ascii_whitespace() || byte == b'-' {
            continue;
        }
        if byte == b'=' {
            padded = true;
            continue;
        }
        if padded {
            return None;
        }
        let value = match byte.to_ascii_uppercase() {
            letter @ b'A'..=b'Z' => letter - b'A',
            digit @ b'2'..=b'7' => digit - b'2' + 26,
            _ => return None,
        };
        pending = (pending << 5) | u16::from(value);
        bits += 5;
        if bits >= 8 {
            bits -= 8;
            if seed.len() == MAX_SEED_BYTES {
                return None;
            }
            seed.push((pending >> bits) as u8);
            pending &= (1 << bits) - 1;
        }
    }
    (!seed.is_empty() && bits <= 4 && pending == 0).then_some(seed)
}

/// Extract preview fields only after the shared configuration rules accept the URI.
pub(crate) fn preview_metadata(uri: &str) -> Option<(Option<String>, String, u8, u32)> {
    let config = Config::parse(uri)?;
    let (label, query) = strip_ascii_prefix(uri, "otpauth://totp/")?.split_once('?')?;
    let label = percent_decode(label, false)?;
    let label = std::str::from_utf8(&label).ok()?;
    let (label_issuer, account) = match label.split_once(':') {
        Some((issuer, account)) => (Some(issuer.to_owned()), account.to_owned()),
        None => (None, label.to_owned()),
    };
    let query_issuer = query.split('&').find_map(|pair| {
        let (key, value) = pair.split_once('=')?;
        (key == "issuer").then_some(value)
    });
    let issuer = match query_issuer {
        Some(value) => {
            let value = percent_decode(value, true)?;
            Some(std::str::from_utf8(&value).ok()?.to_owned())
        }
        None => label_issuer,
    };
    Some((issuer, account, config.digits, config.period))
}

pub(super) fn accepts_configuration(uri: &str) -> bool {
    Config::parse(uri).is_some()
}

pub(super) fn prepare_configuration(input: &str) -> Option<Zeroizing<String>> {
    const PREFIX: &str = "otpauth://totp/Keeva?secret=";
    let input = input.trim();
    if input.len() > MAX_URI_BYTES {
        return None;
    }
    if let Some(normalized) = normalize_totp_uri(input) {
        return accepts_configuration(&normalized).then_some(normalized);
    }
    if is_otpauth_uri(input) {
        return None;
    }
    let mut uri = Zeroizing::new(String::with_capacity(PREFIX.len() + input.len()));
    uri.push_str(PREFIX);
    for character in input
        .chars()
        .filter(|character| !character.is_whitespace() && *character != '-')
    {
        let character = character.to_ascii_uppercase();
        if !matches!(character, 'A'..='Z' | '2'..='7' | '=') {
            return None;
        }
        uri.push(character);
    }
    accepts_configuration(&uri).then_some(uri)
}

pub(super) fn code_at(uri: &str, now_ms: i64) -> Option<Code> {
    Config::parse(uri)?.code_at(now_ms)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rfc6238_vectors_cover_all_supported_algorithms() {
        let cases = [
            ("SHA1", "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ", "94287082"),
            (
                "SHA256",
                "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZA====",
                "46119246",
            ),
            (
                "SHA512",
                "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNA=",
                "90693936",
            ),
        ];
        for (algorithm, seed, expected) in cases {
            let uri =
                format!("otpauth://totp/Synthetic?secret={seed}&algorithm={algorithm}&digits=8");
            let value = code_at(&uri, 59_999).unwrap();
            assert!(value.code.as_str() == expected, "synthetic vector mismatch");
            assert_eq!(value.valid_until_ms, 60_000);
        }
    }

    #[test]
    fn duplicate_configuration_parameters_are_rejected() {
        let valid = "otpauth://totp/Synthetic?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ";
        for (key, values) in [
            ("algorithm", "&algorithm=SHA1&algorithm=SHA256"),
            ("digits", "&digits=7&digits=8"),
            ("period", "&period=0&period=30"),
        ] {
            let uri = Zeroizing::new(format!("{valid}{values}"));
            assert!(
                !accepts_configuration(uri.as_str()),
                "accepted duplicate {key}"
            );
            assert!(prepare_configuration(uri.as_str()).is_none());
        }
    }

    #[test]
    fn standard_defaults_and_otp_configuration_bounds_are_preserved() {
        let valid = "otpauth://totp/Synthetic?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ";
        assert!(code_at(valid, 59_999).unwrap().code.as_str() == "287082");
        let nonstandard = format!("{valid}&period=45&algorithm=sha-1");
        assert_eq!(
            code_at(&nonstandard, 59_999).unwrap().valid_until_ms,
            90_000
        );
        for suffix in [
            "&digits=7",
            "&period=0",
            "&period=301",
            "&counter=1",
            "&algorithm=SHA3",
            "&secret=AA",
        ] {
            assert!(!accepts_configuration(&format!("{valid}{suffix}")));
        }
        for invalid in [
            "https://example.invalid/totp",
            "otpauth://hotp/Synthetic?secret=AAAA",
            "otpauth://totp/Synthetic?secret=A%XY",
            "otpauth://totp/?secret=AAAA",
        ] {
            assert!(!accepts_configuration(invalid));
        }
    }

    #[test]
    fn code_includes_period_and_digits_for_nonstandard_configs() {
        let seed = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ";
        for (period, digits, now_ms) in
            [(10_u32, 6_u8, 17_000_i64), (45, 8, 59_999), (60, 6, 1_000)]
        {
            let uri =
                format!("otpauth://totp/Synthetic?secret={seed}&period={period}&digits={digits}");
            let current = code_at(&uri, now_ms).unwrap();
            assert_eq!(current.period, period);
            assert_eq!(current.digits, digits);
            assert_eq!(current.code.len(), usize::from(digits));
        }
    }

    #[test]
    fn scheme_and_host_are_case_insensitive_while_preserving_label_and_query_case() {
        let seed = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ";
        for uri in [
            format!("OTPAUTH://TOTP/Acme:Alice@Example.com?secret={seed}&issuer=AcmeCorp"),
            format!("OtpAuth://Totp/Acme:Alice@Example.com?secret={seed}&issuer=AcmeCorp"),
        ] {
            assert!(accepts_configuration(&uri));
            assert_eq!(code_at(&uri, 59_999).unwrap().code.as_str(), "287082");
            let (issuer, account, digits, period) = preview_metadata(&uri).unwrap();
            assert_eq!(issuer.as_deref(), Some("AcmeCorp"));
            assert_eq!(account, "Alice@Example.com");
            assert_eq!((digits, period), (6, 30));

            let prepared = prepare_configuration(&uri).unwrap();
            assert_eq!(
                prepared.as_str(),
                format!("otpauth://totp/Acme:Alice@Example.com?secret={seed}&issuer=AcmeCorp")
            );
        }

        assert!(!accepts_configuration(
            "OTPAUTH://HOTP/Synthetic?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"
        ));
        assert!(
            prepare_configuration(
                "OTPAUTH://HOTP/Synthetic?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"
            )
            .is_none()
        );
        assert!(is_hotp_uri("OTPAUTH://HOTP/Synthetic?secret=AAAA"));
        assert!(is_hotp_uri("OtpAuth://Hotp/Synthetic?secret=AAAA"));
    }

    #[test]
    fn hyphen_grouped_base32_keys_and_query_secrets_are_normalized() {
        let expected_uri = "otpauth://totp/Keeva?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ";
        for raw in [
            "GEZD-GNBV-GY3T-QOJQ-GEZD-GNBV-GY3T-QOJQ",
            " gezd-gnbv gy3t-qojq-gezd gnbv-gy3t-qojq ",
        ] {
            let prepared = prepare_configuration(raw).unwrap();
            assert_eq!(prepared.as_str(), expected_uri);
            assert_eq!(code_at(&prepared, 59_999).unwrap().code.as_str(), "287082");
        }

        let uri_with_hyphens =
            "otpauth://totp/Synthetic?secret=GEZD-GNBV-GY3T-QOJQ-GEZD-GNBV-GY3T-QOJQ";
        assert!(accepts_configuration(uri_with_hyphens));
        assert_eq!(
            code_at(uri_with_hyphens, 59_999).unwrap().code.as_str(),
            "287082"
        );

        for invalid in [
            "---",
            " - - ",
            "JBSW-1234-!!!!",
            "GEZD=-GNBV",
            "otpauth://totp/Synthetic?secret=---",
            "otpauth://totp/Synthetic?secret=JBSW-1234",
        ] {
            assert!(prepare_configuration(invalid).is_none());
            assert!(!accepts_configuration(invalid));
        }

        let oversized = format!(
            "otpauth://totp/Synthetic?secret={}",
            "-".repeat(MAX_BASE32_BYTES + 1)
        );
        assert!(!accepts_configuration(&oversized));
    }

    #[test]
    fn query_decodes_plus_as_space_while_path_label_preserves_literal_plus() {
        let seed = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ";
        let uri =
            format!("otpauth://totp/Acme:alice+work@example.com?secret={seed}&issuer=My+Company");
        let (issuer, account, digits, period) = preview_metadata(&uri).unwrap();
        assert_eq!(issuer.as_deref(), Some("My Company"));
        assert_eq!(account, "alice+work@example.com");
        assert_eq!((digits, period), (6, 30));

        let encoded_plus =
            format!("otpauth://totp/A+B:alice+work@example.com?secret={seed}&issuer=A%2BB");
        let (issuer, account, _, _) = preview_metadata(&encoded_plus).unwrap();
        assert_eq!(issuer.as_deref(), Some("A+B"));
        assert_eq!(account, "alice+work@example.com");

        let label_issuer_plus =
            format!("otpauth://totp/C++%20Club:bob+tag@example.com?secret={seed}");
        let (issuer, account, _, _) = preview_metadata(&label_issuer_plus).unwrap();
        assert_eq!(issuer.as_deref(), Some("C++ Club"));
        assert_eq!(account, "bob+tag@example.com");

        let plus_spaced_secret =
            "otpauth://totp/Synthetic?secret=GEZD+GNBV+GY3T+QOJQ+GEZD+GNBV+GY3T+QOJQ";
        assert_eq!(
            code_at(plus_spaced_secret, 59_999).unwrap().code.as_str(),
            "287082"
        );
    }
}
