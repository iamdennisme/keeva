//! Unified `KVSE\x01` encrypted envelope for platform secure storage.
//!
//! Rust owns authenticated encryption and policy binding. Native hosts store
//! only the opaque 32-byte data-encryption key (DEK) protected by OS APIs.

use aes_gcm::aead::{Aead, Payload};
use aes_gcm::{Aes256Gcm, KeyInit, Nonce};
use keeva_platform::KeychainPolicy;
use sha2::{Digest, Sha256};
use zeroize::Zeroizing;

/// Magic header bytes for the unified Rust SecureStore envelope.
pub const ENVELOPE_MAGIC: &[u8; 4] = b"KVSE";
/// Current envelope wire format version.
pub const ENVELOPE_VERSION: u8 = 1;
/// Data-encryption key length in bytes (AES-256).
pub const DEK_LEN: usize = 32;
/// AES-GCM nonce length in bytes (96-bit).
pub const NONCE_LEN: usize = 12;
/// Fixed header length: magic (4) + version (1) + policy (1) + nonce (12).
pub const HEADER_LEN: usize = 4 + 1 + 1 + NONCE_LEN;
/// AES-GCM authentication tag length in bytes (128-bit).
pub const TAG_LEN: usize = 16;
/// Maximum permitted account identifier length in UTF-8 bytes.
pub const MAX_ACCOUNT_BYTES: usize = 512;
/// Maximum permitted serialized envelope size in bytes.
pub const MAX_ENVELOPE_BYTES: usize = 1024 * 1024;
/// Relative `AppStorage` directory holding sealed `.kvse` files and metadata index.
pub const STORAGE_DIR: &str = "secure-store";
/// Relative `AppStorage` key for the non-secret account metadata index.
pub const INDEX_KEY: &str = "secure-store/index.json";

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct EnvelopeHeader {
    pub version: u8,
    pub policy: KeychainPolicy,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum EnvelopeError {
    InvalidAccount,
    PayloadTooLarge,
    Truncated,
    InvalidMagic,
    UnsupportedVersion,
    InvalidPolicy,
    RngFailed,
    CryptoFailed,
}

fn validate_account(account: &str) -> Result<(), EnvelopeError> {
    if account.is_empty() || account.len() > MAX_ACCOUNT_BYTES || account.bytes().any(|b| b == 0) {
        return Err(EnvelopeError::InvalidAccount);
    }
    Ok(())
}

fn encode_policy(policy: KeychainPolicy) -> u8 {
    match policy {
        KeychainPolicy::BiometricProtected => 0,
        KeychainPolicy::DeviceUnlocked => 1,
    }
}

fn decode_policy(byte: u8) -> Result<KeychainPolicy, EnvelopeError> {
    match byte {
        0 => Ok(KeychainPolicy::BiometricProtected),
        1 => Ok(KeychainPolicy::DeviceUnlocked),
        _ => Err(EnvelopeError::InvalidPolicy),
    }
}

fn build_aad(version: u8, policy_byte: u8, account: &str) -> Vec<u8> {
    let mut aad = Vec::with_capacity(ENVELOPE_MAGIC.len() + 2 + 4 + account.len());
    aad.extend_from_slice(ENVELOPE_MAGIC);
    aad.push(version);
    aad.push(policy_byte);
    aad.extend_from_slice(&(account.len() as u32).to_le_bytes());
    aad.extend_from_slice(account.as_bytes());
    aad
}

/// Generates a fresh random 32-byte AES-256 data-encryption key.
pub fn generate_dek() -> Result<Zeroizing<[u8; DEK_LEN]>, EnvelopeError> {
    let mut dek = Zeroizing::new([0u8; DEK_LEN]);
    getrandom::fill(&mut *dek).map_err(|_| EnvelopeError::RngFailed)?;
    Ok(dek)
}

/// Computes the deterministic, traversal-safe `AppStorage` key for an account's `.kvse` blob.
pub fn storage_key(account: &str) -> Result<String, EnvelopeError> {
    validate_account(account)?;
    let digest = Sha256::digest(account.as_bytes());
    Ok(format!("{STORAGE_DIR}/{}.kvse", hex::encode(digest)))
}

/// Parses and validates the unencrypted envelope header without reading or decrypting ciphertext.
pub fn peek_header(envelope: &[u8]) -> Result<EnvelopeHeader, EnvelopeError> {
    if envelope.len() < HEADER_LEN + TAG_LEN {
        return Err(EnvelopeError::Truncated);
    }
    if &envelope[..4] != ENVELOPE_MAGIC {
        return Err(EnvelopeError::InvalidMagic);
    }
    let version = envelope[4];
    if version != ENVELOPE_VERSION {
        return Err(EnvelopeError::UnsupportedVersion);
    }
    let policy = decode_policy(envelope[5])?;
    Ok(EnvelopeHeader { version, policy })
}

/// Seals `plaintext` into a `KVSE\x01` envelope authenticated against `(version, policy, account)`.
pub fn seal(
    dek: &[u8; DEK_LEN],
    account: &str,
    policy: KeychainPolicy,
    plaintext: &[u8],
) -> Result<Vec<u8>, EnvelopeError> {
    validate_account(account)?;
    if plaintext.len() > MAX_ENVELOPE_BYTES - HEADER_LEN - TAG_LEN {
        return Err(EnvelopeError::PayloadTooLarge);
    }
    let mut nonce_bytes = [0u8; NONCE_LEN];
    getrandom::fill(&mut nonce_bytes).map_err(|_| EnvelopeError::RngFailed)?;
    let policy_byte = encode_policy(policy);
    let aad = build_aad(ENVELOPE_VERSION, policy_byte, account);
    let cipher = Aes256Gcm::new(dek.into());
    let nonce = Nonce::from(nonce_bytes);
    let ciphertext = cipher
        .encrypt(
            &nonce,
            Payload {
                msg: plaintext,
                aad: &aad,
            },
        )
        .map_err(|_| EnvelopeError::CryptoFailed)?;
    let mut out = Vec::with_capacity(HEADER_LEN + ciphertext.len());
    out.extend_from_slice(ENVELOPE_MAGIC);
    out.push(ENVELOPE_VERSION);
    out.push(policy_byte);
    out.extend_from_slice(&nonce_bytes);
    out.extend_from_slice(&ciphertext);
    Ok(out)
}

/// Opens and authenticates a `KVSE\x01` envelope, returning its verified policy and zeroized plaintext.
pub fn open(
    dek: &[u8; DEK_LEN],
    account: &str,
    envelope: &[u8],
) -> Result<(KeychainPolicy, Zeroizing<Vec<u8>>), EnvelopeError> {
    validate_account(account)?;
    if envelope.len() > MAX_ENVELOPE_BYTES {
        return Err(EnvelopeError::PayloadTooLarge);
    }
    let header = peek_header(envelope)?;
    let policy_byte = encode_policy(header.policy);
    let nonce_bytes: [u8; NONCE_LEN] = envelope[6..HEADER_LEN]
        .try_into()
        .map_err(|_| EnvelopeError::Truncated)?;
    let ciphertext = &envelope[HEADER_LEN..];
    let aad = build_aad(header.version, policy_byte, account);
    let cipher = Aes256Gcm::new(dek.into());
    let nonce = Nonce::from(nonce_bytes);
    let plaintext = cipher
        .decrypt(
            &nonce,
            Payload {
                msg: ciphertext,
                aad: &aad,
            },
        )
        .map_err(|_| EnvelopeError::CryptoFailed)?;
    Ok((header.policy, Zeroizing::new(plaintext)))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn round_trips_both_policies_and_empty_plaintext() {
        let dek = generate_dek().unwrap();
        for policy in [
            KeychainPolicy::BiometricProtected,
            KeychainPolicy::DeviceUnlocked,
        ] {
            for payload in [b"".as_slice(), b"synthetic-secret-payload".as_slice()] {
                let sealed = seal(&dek, "acct-1", policy, payload).unwrap();
                let header = peek_header(&sealed).unwrap();
                assert_eq!(header.version, ENVELOPE_VERSION);
                assert_eq!(header.policy, policy);

                let (opened_policy, opened) = open(&dek, "acct-1", &sealed).unwrap();
                assert_eq!(opened_policy, policy);
                assert_eq!(&opened[..], payload);
            }
        }
    }

    #[test]
    fn rejects_ciphertext_nonce_policy_and_account_tampering() {
        let dek = generate_dek().unwrap();
        let sealed = seal(
            &dek,
            "acct-a",
            KeychainPolicy::BiometricProtected,
            b"secret-value",
        )
        .unwrap();

        let mut bad_ct = sealed.clone();
        let last = bad_ct.len() - 1;
        bad_ct[last] ^= 0x01;
        assert_eq!(
            open(&dek, "acct-a", &bad_ct),
            Err(EnvelopeError::CryptoFailed)
        );

        let mut bad_nonce = sealed.clone();
        bad_nonce[6] ^= 0x80;
        assert_eq!(
            open(&dek, "acct-a", &bad_nonce),
            Err(EnvelopeError::CryptoFailed)
        );

        let mut downgraded = sealed.clone();
        downgraded[5] = 1; // BiometricProtected -> DeviceUnlocked
        assert_eq!(
            peek_header(&downgraded).unwrap().policy,
            KeychainPolicy::DeviceUnlocked
        );
        assert_eq!(
            open(&dek, "acct-a", &downgraded),
            Err(EnvelopeError::CryptoFailed)
        );

        assert_eq!(
            open(&dek, "acct-b", &sealed),
            Err(EnvelopeError::CryptoFailed)
        );
    }

    #[test]
    fn rejects_invalid_headers_accounts_and_oversized_payloads() {
        let dek = generate_dek().unwrap();
        assert_eq!(
            peek_header(&[0u8; HEADER_LEN]),
            Err(EnvelopeError::Truncated)
        );

        let mut sealed = seal(&dek, "acct", KeychainPolicy::DeviceUnlocked, b"ok").unwrap();
        sealed[0] = b'X';
        assert_eq!(peek_header(&sealed), Err(EnvelopeError::InvalidMagic));

        sealed[0] = b'K';
        sealed[4] = 99;
        assert_eq!(peek_header(&sealed), Err(EnvelopeError::UnsupportedVersion));

        sealed[4] = ENVELOPE_VERSION;
        sealed[5] = 7;
        assert_eq!(peek_header(&sealed), Err(EnvelopeError::InvalidPolicy));

        assert_eq!(storage_key(""), Err(EnvelopeError::InvalidAccount));
        assert_eq!(storage_key("bad\0acct"), Err(EnvelopeError::InvalidAccount));
        assert_eq!(
            storage_key(&"a".repeat(MAX_ACCOUNT_BYTES + 1)),
            Err(EnvelopeError::InvalidAccount)
        );
        let key = storage_key("../escape").unwrap();
        assert!(key.starts_with("secure-store/"));
        assert!(key.ends_with(".kvse"));
        assert!(!key.contains(".."));

        let too_big = vec![0u8; MAX_ENVELOPE_BYTES];
        assert_eq!(
            seal(&dek, "acct", KeychainPolicy::DeviceUnlocked, &too_big),
            Err(EnvelopeError::PayloadTooLarge)
        );
    }

    #[test]
    fn wrong_dek_fails_authentication() {
        let dek1 = generate_dek().unwrap();
        let dek2 = generate_dek().unwrap();
        let sealed = seal(&dek1, "acct", KeychainPolicy::DeviceUnlocked, b"data").unwrap();
        assert_eq!(
            open(&dek2, "acct", &sealed),
            Err(EnvelopeError::CryptoFailed)
        );
    }
}
