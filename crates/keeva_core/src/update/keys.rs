//! Trusted ECDSA P-256 public keys for update manifest verification.
//!
//! Production keys are fail-closed placeholders until the operator generates an
//! offline keypair and pastes the SPKI PEM public key here. Never commit private
//! keys or `.pem`/`.key` files to Git.

/// Public key entry pinned in the binary for verifying `update-manifest.json`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct TrustedKey<'a> {
    pub key_id: &'a str,
    pub spki_pem: &'a str,
}

/// Fail-closed production key table.
///
/// Replace `spki_pem` with the public SPKI PEM matching `KEEVA_UPDATE_SIGNING_KEY`
/// before cutting a release with auto-update enabled.
pub const PRODUCTION_KEYS: &[TrustedKey<'static>] = &[TrustedKey {
    key_id: "prod-2026-01",
    spki_pem: "",
}];

pub fn has_configured_production_keys() -> bool {
    PRODUCTION_KEYS
        .iter()
        .any(|k| !k.spki_pem.trim().is_empty())
}

#[cfg(test)]
pub(crate) mod test_keys {
    use p256::ecdsa::SigningKey;
    use p256::pkcs8::{EncodePublicKey, LineEnding};

    pub(crate) const TEST_KEY_ID: &str = "test-ephemeral-01";

    pub(crate) fn ephemeral_keypair() -> (SigningKey, String) {
        let mut scalar = [0u8; 32];
        getrandom::fill(&mut scalar).expect("os csprng must succeed for ephemeral test key");
        // Ensure a valid non-zero scalar below the P-256 curve order.
        let signing = loop {
            if let Ok(key) = SigningKey::from_slice(&scalar) {
                break key;
            }
            getrandom::fill(&mut scalar).expect("os csprng must succeed for ephemeral test key");
        };
        let spki_pem = signing
            .verifying_key()
            .to_public_key_pem(LineEnding::LF)
            .expect("export SPKI PEM");
        (signing, spki_pem)
    }
}
