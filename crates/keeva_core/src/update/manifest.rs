//! Signed static update manifest parsing and ECDSA P-256 verification.

use std::collections::BTreeMap;

use base64::Engine as _;
use p256::ecdsa::{DerSignature, VerifyingKey, signature::Verifier as _};
use p256::pkcs8::DecodePublicKey as _;
use serde::{Deserialize, Serialize};

use super::keys::{PRODUCTION_KEYS, TrustedKey};
use super::{SemVer, UpdateTarget};

pub const MANIFEST_ENVELOPE_VERSION: u32 = 1;
pub const MANIFEST_PAYLOAD_VERSION: u32 = 1;
pub const MANIFEST_DOMAIN_PREFIX: &[u8] = b"keeva-update-manifest-v1\n";
pub const MAX_MANIFEST_BYTES: usize = 512 * 1024;
pub const MAX_NOTES_BYTES: usize = 16 * 1024;
pub const MAX_ARTIFACTS: usize = 16;
pub const GITHUB_RELEASE_HOST: &str = "github.com";
pub const GITHUB_RELEASE_REPO: &str = "iamdennisme/keeva";

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ManifestEnvelope {
    pub schema_version: u32,
    pub key_id: String,
    pub payload: String,
    pub signature: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ManifestPayload {
    pub schema_version: u32,
    pub channel: String,
    pub version: String,
    pub build_number: u64,
    pub published_at: String,
    pub release_url: String,
    pub notes: String,
    #[serde(deserialize_with = "deserialize_no_dup_map")]
    pub artifacts: BTreeMap<String, ArtifactEntry>,
}

fn deserialize_no_dup_map<'de, D>(
    deserializer: D,
) -> Result<BTreeMap<String, ArtifactEntry>, D::Error>
where
    D: serde::Deserializer<'de>,
{
    struct NoDupMapVisitor;

    impl<'de> serde::de::Visitor<'de> for NoDupMapVisitor {
        type Value = BTreeMap<String, ArtifactEntry>;

        fn expecting(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
            f.write_str("a map of unique artifact keys")
        }

        fn visit_map<A>(self, mut map: A) -> Result<Self::Value, A::Error>
        where
            A: serde::de::MapAccess<'de>,
        {
            let mut out = BTreeMap::new();
            while let Some((key, value)) = map.next_entry::<String, ArtifactEntry>()? {
                if out.contains_key(&key) {
                    return Err(serde::de::Error::custom("duplicate artifact key"));
                }
                out.insert(key, value);
            }
            Ok(out)
        }
    }

    deserializer.deserialize_map(NoDupMapVisitor)
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ArtifactEntry {
    pub url: String,
    pub filename: String,
    pub size: u64,
    pub sha256: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ManifestError {
    TooLarge,
    InvalidEnvelope,
    UnsupportedSchema,
    UntrustedKey,
    KeyNotConfigured,
    InvalidPublicKey,
    InvalidSignatureEncoding,
    SignatureInvalid,
    InvalidPayload,
    UnsupportedChannel,
    InvalidVersion,
    InvalidReleaseUrl,
    InvalidArtifact,
}

/// Builds the exact domain-separated byte sequence signed by `tools/update_manifest.py`.
pub fn signing_message(key_id: &str, payload: &str) -> Vec<u8> {
    let mut msg =
        Vec::with_capacity(MANIFEST_DOMAIN_PREFIX.len() + key_id.len() + 1 + payload.len());
    msg.extend_from_slice(MANIFEST_DOMAIN_PREFIX);
    msg.extend_from_slice(key_id.as_bytes());
    msg.push(b'\n');
    msg.extend_from_slice(payload.as_bytes());
    msg
}

/// Verifies a raw `update-manifest.json` against [`PRODUCTION_KEYS`].
pub fn verify_manifest(raw: &[u8]) -> Result<ManifestPayload, ManifestError> {
    verify_manifest_with_keys(raw, PRODUCTION_KEYS)
}

/// Verifies a raw `update-manifest.json` against an explicit trusted key table.
pub fn verify_manifest_with_keys(
    raw: &[u8],
    keys: &[TrustedKey<'_>],
) -> Result<ManifestPayload, ManifestError> {
    if raw.len() > MAX_MANIFEST_BYTES {
        return Err(ManifestError::TooLarge);
    }
    let envelope: ManifestEnvelope =
        serde_json::from_slice(raw).map_err(|_| ManifestError::InvalidEnvelope)?;
    if envelope.schema_version != MANIFEST_ENVELOPE_VERSION {
        return Err(ManifestError::UnsupportedSchema);
    }
    if envelope.key_id.is_empty()
        || envelope.key_id.len() > 64
        || envelope.key_id.chars().any(|c| !c.is_ascii_graphic())
    {
        return Err(ManifestError::InvalidEnvelope);
    }

    let trusted = keys
        .iter()
        .find(|entry| entry.key_id == envelope.key_id)
        .ok_or(ManifestError::UntrustedKey)?;
    if trusted.spki_pem.trim().is_empty() {
        return Err(ManifestError::KeyNotConfigured);
    }

    let verifying_key = VerifyingKey::from_public_key_pem(trusted.spki_pem)
        .map_err(|_| ManifestError::InvalidPublicKey)?;

    let sig_bytes = base64::engine::general_purpose::STANDARD
        .decode(envelope.signature.trim())
        .map_err(|_| ManifestError::InvalidSignatureEncoding)?;
    let signature = DerSignature::from_bytes(&sig_bytes)
        .map_err(|_| ManifestError::InvalidSignatureEncoding)?;

    let message = signing_message(&envelope.key_id, &envelope.payload);
    verifying_key
        .verify(&message, &signature)
        .map_err(|_| ManifestError::SignatureInvalid)?;

    let payload: ManifestPayload =
        serde_json::from_str(&envelope.payload).map_err(|_| ManifestError::InvalidPayload)?;
    validate_payload(&payload)?;
    Ok(payload)
}

fn validate_payload(payload: &ManifestPayload) -> Result<(), ManifestError> {
    if payload.schema_version != MANIFEST_PAYLOAD_VERSION {
        return Err(ManifestError::UnsupportedSchema);
    }
    if payload.channel != "stable" {
        return Err(ManifestError::UnsupportedChannel);
    }
    let version = SemVer::parse(&payload.version).ok_or(ManifestError::InvalidVersion)?;
    if payload.build_number == 0 {
        return Err(ManifestError::InvalidVersion);
    }
    if payload.published_at.is_empty()
        || payload.published_at.len() > 64
        || payload.published_at.chars().any(char::is_control)
    {
        return Err(ManifestError::InvalidPayload);
    }
    if payload.notes.len() > MAX_NOTES_BYTES {
        return Err(ManifestError::InvalidPayload);
    }
    if !is_valid_release_url(&payload.release_url, &version) {
        return Err(ManifestError::InvalidReleaseUrl);
    }
    if payload.artifacts.is_empty() || payload.artifacts.len() > MAX_ARTIFACTS {
        return Err(ManifestError::InvalidArtifact);
    }
    for (key, artifact) in &payload.artifacts {
        validate_artifact(key, artifact, &version)?;
    }
    Ok(())
}

fn validate_artifact(
    key: &str,
    artifact: &ArtifactEntry,
    version: &SemVer,
) -> Result<(), ManifestError> {
    if !is_safe_filename(&artifact.filename) {
        return Err(ManifestError::InvalidArtifact);
    }
    let expected_filename = if let Some(target) = UpdateTarget::from_artifact_key(key) {
        let expected = target.expected_filename(&version.to_string());
        if artifact.filename != expected {
            return Err(ManifestError::InvalidArtifact);
        }
        expected
    } else {
        artifact.filename.clone()
    };
    if !is_valid_artifact_url(&artifact.url, version, &expected_filename) {
        return Err(ManifestError::InvalidArtifact);
    }
    if artifact.size == 0 || artifact.size > crate::http::DEFAULT_UPDATE_MAX_BYTES {
        return Err(ManifestError::InvalidArtifact);
    }
    if artifact.sha256.len() != 64
        || !artifact
            .sha256
            .bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
    {
        return Err(ManifestError::InvalidArtifact);
    }
    Ok(())
}

fn is_valid_github_https_url(raw: &str) -> Option<url::Url> {
    if raw.is_empty() || raw.len() > 1024 || raw.chars().any(char::is_control) {
        return None;
    }
    let parsed = url::Url::parse(raw).ok()?;
    if parsed.scheme() != "https"
        || !parsed.username().is_empty()
        || parsed.password().is_some()
        || parsed.port().is_some()
        || parsed.query().is_some()
        || parsed.fragment().is_some()
    {
        return None;
    }
    parsed
        .host_str()
        .is_some_and(|host| host.eq_ignore_ascii_case(GITHUB_RELEASE_HOST))
        .then_some(parsed)
}

fn is_valid_release_url(raw: &str, version: &SemVer) -> bool {
    let Some(parsed) = is_valid_github_https_url(raw) else {
        return false;
    };
    let expected_path = format!("/{GITHUB_RELEASE_REPO}/releases/tag/v{version}");
    parsed.path() == expected_path
}

fn is_valid_artifact_url(raw: &str, version: &SemVer, filename: &str) -> bool {
    let Some(parsed) = is_valid_github_https_url(raw) else {
        return false;
    };
    let expected_path = format!("/{GITHUB_RELEASE_REPO}/releases/download/v{version}/{filename}");
    parsed.path() == expected_path
}

fn is_safe_filename(name: &str) -> bool {
    !name.is_empty()
        && name.len() <= 160
        && !name.contains('/')
        && !name.contains('\\')
        && !name.contains('\0')
        && name != "."
        && name != ".."
        && !name.contains("..")
        && name
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'-' | b'_'))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::update::keys::test_keys::{TEST_KEY_ID, ephemeral_keypair};
    use p256::ecdsa::{Signature, SigningKey, signature::Signer as _};

    fn sample_payload() -> ManifestPayload {
        let mut artifacts = BTreeMap::new();
        for target in UpdateTarget::ALL {
            let filename = target.expected_filename("1.2.0");
            artifacts.insert(
                target.artifact_key().to_owned(),
                ArtifactEntry {
                    url: format!(
                        "https://github.com/iamdennisme/keeva/releases/download/v1.2.0/{filename}"
                    ),
                    filename,
                    size: 42 * 1024 * 1024,
                    sha256: "a".repeat(64),
                },
            );
        }
        ManifestPayload {
            schema_version: MANIFEST_PAYLOAD_VERSION,
            channel: "stable".to_owned(),
            version: "1.2.0".to_owned(),
            build_number: 5,
            published_at: "2026-12-26T00:00:00Z".to_owned(),
            release_url: "https://github.com/iamdennisme/keeva/releases/tag/v1.2.0".to_owned(),
            notes: "Bug fixes and improvements.".to_owned(),
            artifacts,
        }
    }

    fn sign_envelope(key_id: &str, signing: &SigningKey, payload_json: &str) -> Vec<u8> {
        let msg = signing_message(key_id, payload_json);
        let sig: Signature = signing.sign(&msg);
        let der = sig.to_der();
        let envelope = ManifestEnvelope {
            schema_version: MANIFEST_ENVELOPE_VERSION,
            key_id: key_id.to_owned(),
            payload: payload_json.to_owned(),
            signature: base64::engine::general_purpose::STANDARD.encode(der.as_bytes()),
        };
        serde_json::to_vec(&envelope).unwrap()
    }

    #[test]
    fn production_keys_parse_and_reject_untrusted_signatures() {
        assert!(crate::update::keys::has_configured_production_keys());
        for key in PRODUCTION_KEYS {
            assert!(
                VerifyingKey::from_public_key_pem(key.spki_pem).is_ok(),
                "production key {} must be a valid P-256 SPKI PEM",
                key.key_id
            );
        }

        let (signing, _pem) = ephemeral_keypair();
        let payload_json = serde_json::to_string(&sample_payload()).unwrap();
        let raw = sign_envelope(PRODUCTION_KEYS[0].key_id, &signing, &payload_json);
        assert_eq!(verify_manifest(&raw), Err(ManifestError::SignatureInvalid));

        let unknown = sign_envelope("other-key", &signing, &payload_json);
        assert_eq!(verify_manifest(&unknown), Err(ManifestError::UntrustedKey));

        let empty_keys = [TrustedKey {
            key_id: "unconfigured",
            spki_pem: "",
        }];
        let unconfigured = sign_envelope("unconfigured", &signing, &payload_json);
        assert_eq!(
            verify_manifest_with_keys(&unconfigured, &empty_keys),
            Err(ManifestError::KeyNotConfigured)
        );
    }

    #[test]
    fn valid_ephemeral_signature_verifies_and_tampering_is_rejected() {
        let (signing, pem) = ephemeral_keypair();
        let keys = [TrustedKey {
            key_id: TEST_KEY_ID,
            spki_pem: &pem,
        }];
        let payload = sample_payload();
        let payload_json = serde_json::to_string(&payload).unwrap();
        let raw = sign_envelope(TEST_KEY_ID, &signing, &payload_json);
        assert_eq!(verify_manifest_with_keys(&raw, &keys), Ok(payload));

        // Tamper with payload byte.
        let mut tampered: ManifestEnvelope = serde_json::from_slice(&raw).unwrap();
        tampered.payload = tampered.payload.replace("1.2.0", "1.2.1");
        let tampered_raw = serde_json::to_vec(&tampered).unwrap();
        assert_eq!(
            verify_manifest_with_keys(&tampered_raw, &keys),
            Err(ManifestError::SignatureInvalid)
        );

        // Tamper with key_id.
        let mut swapped_key: ManifestEnvelope = serde_json::from_slice(&raw).unwrap();
        swapped_key.key_id = "different-key".to_owned();
        let swapped_raw = serde_json::to_vec(&swapped_key).unwrap();
        assert_eq!(
            verify_manifest_with_keys(&swapped_raw, &keys),
            Err(ManifestError::UntrustedKey)
        );

        // Tamper with signature byte.
        let mut bad_sig: ManifestEnvelope = serde_json::from_slice(&raw).unwrap();
        let mut sig_bytes = base64::engine::general_purpose::STANDARD
            .decode(&bad_sig.signature)
            .unwrap();
        let last = sig_bytes.len() - 1;
        sig_bytes[last] ^= 0x01;
        bad_sig.signature = base64::engine::general_purpose::STANDARD.encode(&sig_bytes);
        let bad_sig_raw = serde_json::to_vec(&bad_sig).unwrap();
        assert!(matches!(
            verify_manifest_with_keys(&bad_sig_raw, &keys),
            Err(ManifestError::SignatureInvalid | ManifestError::InvalidSignatureEncoding)
        ));
    }

    #[test]
    fn signed_invalid_payloads_are_rejected() {
        let (signing, pem) = ephemeral_keypair();
        let keys = [TrustedKey {
            key_id: TEST_KEY_ID,
            spki_pem: &pem,
        }];

        type Mutation = fn(&mut ManifestPayload);
        let cases: Vec<(Mutation, ManifestError)> = vec![
            (
                |p| p.channel = "beta".to_owned(),
                ManifestError::UnsupportedChannel,
            ),
            (
                |p| p.release_url = "https://evil.example/release".to_owned(),
                ManifestError::InvalidReleaseUrl,
            ),
            (
                |p| {
                    p.artifacts.get_mut("macos-arm64").unwrap().url =
                        "http://github.com/iamdennisme/keeva/a.dmg".to_owned();
                },
                ManifestError::InvalidArtifact,
            ),
            (
                |p| {
                    p.artifacts.get_mut("macos-arm64").unwrap().sha256 = "ABCD".to_owned();
                },
                ManifestError::InvalidArtifact,
            ),
            (
                |p| {
                    p.artifacts.get_mut("macos-arm64").unwrap().size =
                        crate::http::DEFAULT_UPDATE_MAX_BYTES + 1;
                },
                ManifestError::InvalidArtifact,
            ),
            (
                |p| {
                    p.artifacts.get_mut("macos-arm64").unwrap().filename = "../evil.dmg".to_owned();
                },
                ManifestError::InvalidArtifact,
            ),
            (
                |p| {
                    p.artifacts.get_mut("linux-x64-tar").unwrap().filename =
                        "Keeva-1.2.0-linux-x64.deb".to_owned();
                },
                ManifestError::InvalidArtifact,
            ),
            (|p| p.build_number = 0, ManifestError::InvalidVersion),
        ];

        for (mutate, expected_err) in cases {
            let mut payload = sample_payload();
            mutate(&mut payload);
            let raw = sign_envelope(
                TEST_KEY_ID,
                &signing,
                &serde_json::to_string(&payload).unwrap(),
            );
            assert_eq!(verify_manifest_with_keys(&raw, &keys), Err(expected_err));
        }
    }

    #[test]
    fn rejects_foreign_repo_mismatched_filename_and_duplicate_artifact_keys() {
        let (signing, pem) = ephemeral_keypair();
        let keys = [TrustedKey {
            key_id: TEST_KEY_ID,
            spki_pem: &pem,
        }];

        let mut foreign_release = sample_payload();
        foreign_release.release_url = "https://github.com/evil/repo/releases/tag/v1.2.0".to_owned();
        let raw = sign_envelope(
            TEST_KEY_ID,
            &signing,
            &serde_json::to_string(&foreign_release).unwrap(),
        );
        assert_eq!(
            verify_manifest_with_keys(&raw, &keys),
            Err(ManifestError::InvalidReleaseUrl)
        );

        let mut bad_url = sample_payload();
        bad_url.artifacts.get_mut("macos-arm64").unwrap().url =
            "https://github.com/iamdennisme/keeva/releases/download/v1.2.0/other.dmg".to_owned();
        let raw = sign_envelope(
            TEST_KEY_ID,
            &signing,
            &serde_json::to_string(&bad_url).unwrap(),
        );
        assert_eq!(
            verify_manifest_with_keys(&raw, &keys),
            Err(ManifestError::InvalidArtifact)
        );

        let entry =
            serde_json::to_string(sample_payload().artifacts.get("macos-arm64").unwrap()).unwrap();
        let dup_json = format!(
            r#"{{"schema_version":1,"channel":"stable","version":"1.2.0","build_number":5,"published_at":"2026-12-26T00:00:00Z","release_url":"https://github.com/iamdennisme/keeva/releases/tag/v1.2.0","notes":"","artifacts":{{"macos-arm64":{entry},"macos-arm64":{entry}}}}}"#
        );
        let raw = sign_envelope(TEST_KEY_ID, &signing, &dup_json);
        assert_eq!(
            verify_manifest_with_keys(&raw, &keys),
            Err(ManifestError::InvalidPayload)
        );
    }
}
