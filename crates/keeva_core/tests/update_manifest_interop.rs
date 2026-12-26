use std::fs;
use std::path::PathBuf;
use std::process::Command;

use base64::Engine as _;
use keeva_core::update::manifest::{ManifestEnvelope, ManifestError, verify_manifest_with_keys};
use keeva_core::update::{TrustedKey, UpdateTarget};
use sha2::{Digest as _, Sha256};

fn repo_root() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .and_then(|p| p.parent())
        .expect("keeva workspace root")
        .to_path_buf()
}

fn run_ok(cmd: &mut Command, label: &str) {
    let output = cmd
        .output()
        .unwrap_or_else(|e| panic!("failed to spawn {label}: {e}"));
    assert!(
        output.status.success(),
        "{label} failed ({:?}):\nstdout: {}\nstderr: {}",
        output.status.code(),
        String::from_utf8_lossy(&output.stdout),
        String::from_utf8_lossy(&output.stderr),
    );
}

#[test]
fn python_signed_manifest_verifies_in_rust_and_rejects_tampering() {
    let temp = tempfile::tempdir().expect("tempdir");
    let priv_key = temp.path().join("ephemeral-priv.pem");
    let pub_key = temp.path().join("ephemeral-pub.pem");
    let assets_dir = temp.path().join("assets");
    let manifest_path = temp.path().join("update-manifest.json");
    fs::create_dir_all(&assets_dir).expect("create assets dir");

    run_ok(
        Command::new("openssl")
            .args([
                "ecparam",
                "-name",
                "prime256v1",
                "-genkey",
                "-noout",
                "-out",
            ])
            .arg(&priv_key),
        "openssl ecparam",
    );
    run_ok(
        Command::new("openssl")
            .args(["pkey", "-in"])
            .arg(&priv_key)
            .args(["-pubout", "-out"])
            .arg(&pub_key),
        "openssl pkey -pubout",
    );

    let version = "1.4.2";
    let build_number = 12u64;
    let key_id = "interop-test-01";
    let release_url = "https://github.com/iamdennisme/keeva/releases/tag/v1.4.2";
    let notes = "Cross-language P-256 interop verification.";

    let mut expected_hashes = Vec::new();
    for target in UpdateTarget::ALL {
        let filename = target.expected_filename(version);
        let bytes = format!("synthetic-asset-{}-{version}", target.artifact_key()).into_bytes();
        let digest = hex::encode(Sha256::digest(&bytes));
        fs::write(assets_dir.join(&filename), &bytes).expect("write synthetic asset");
        expected_hashes.push((target, filename, bytes.len() as u64, digest));
    }

    let script = repo_root().join("tools").join("update_manifest.py");
    run_ok(
        Command::new("python3")
            .args(["-B"])
            .arg(&script)
            .args([
                "generate",
                "--version",
                version,
                "--build-number",
                &build_number.to_string(),
                "--assets-dir",
            ])
            .arg(&assets_dir)
            .arg("--output")
            .arg(&manifest_path)
            .args([
                "--release-url",
                release_url,
                "--notes",
                notes,
                "--key-id",
                key_id,
                "--published-at",
                "2026-12-25T19:00:00Z",
                "--private-key-file",
            ])
            .arg(&priv_key),
        "python3 tools/update_manifest.py generate",
    );

    let pub_pem = fs::read_to_string(&pub_key).expect("read public key pem");
    let raw = fs::read(&manifest_path).expect("read generated manifest");
    let keys = [TrustedKey {
        key_id,
        spki_pem: &pub_pem,
    }];

    let payload = verify_manifest_with_keys(&raw, &keys).expect("manifest must verify in Rust");
    assert_eq!(payload.schema_version, 1);
    assert_eq!(payload.channel, "stable");
    assert_eq!(payload.version, version);
    assert_eq!(payload.build_number, build_number);
    assert_eq!(payload.published_at, "2026-12-25T19:00:00Z");
    assert_eq!(payload.release_url, release_url);
    assert_eq!(payload.notes, notes);
    assert_eq!(payload.artifacts.len(), UpdateTarget::ALL.len());

    for (target, filename, size, digest) in &expected_hashes {
        let entry = payload
            .artifacts
            .get(target.artifact_key())
            .expect("artifact present");
        assert_eq!(&entry.filename, filename);
        assert_eq!(entry.size, *size);
        assert_eq!(&entry.sha256, digest);
        assert_eq!(
            entry.url,
            format!("https://github.com/iamdennisme/keeva/releases/download/v{version}/{filename}")
        );
    }

    let original: ManifestEnvelope = serde_json::from_slice(&raw).expect("parse envelope");

    // Tamper with payload version.
    let mut bad_payload = original.clone();
    bad_payload.payload = bad_payload.payload.replace("1.4.2", "1.4.3");
    let bad_payload_raw = serde_json::to_vec(&bad_payload).expect("serialize bad payload");
    assert_eq!(
        verify_manifest_with_keys(&bad_payload_raw, &keys),
        Err(ManifestError::SignatureInvalid)
    );

    // Tamper with artifact SHA-256 inside payload.
    let mut bad_sha = original.clone();
    let (_, _, _, first_digest) = &expected_hashes[0];
    let flipped = if let Some(rest) = first_digest.strip_prefix('0') {
        format!("1{rest}")
    } else {
        format!("0{}", &first_digest[1..])
    };
    bad_sha.payload = bad_sha.payload.replacen(first_digest, &flipped, 1);
    let bad_sha_raw = serde_json::to_vec(&bad_sha).expect("serialize bad sha");
    assert_eq!(
        verify_manifest_with_keys(&bad_sha_raw, &keys),
        Err(ManifestError::SignatureInvalid)
    );

    // Tamper with signature byte.
    let mut bad_sig = original.clone();
    let mut sig_bytes = base64::engine::general_purpose::STANDARD
        .decode(&bad_sig.signature)
        .expect("decode sig");
    let last = sig_bytes.len() - 1;
    sig_bytes[last] ^= 0x01;
    bad_sig.signature = base64::engine::general_purpose::STANDARD.encode(&sig_bytes);
    let bad_sig_raw = serde_json::to_vec(&bad_sig).expect("serialize bad sig");
    assert!(matches!(
        verify_manifest_with_keys(&bad_sig_raw, &keys),
        Err(ManifestError::SignatureInvalid | ManifestError::InvalidSignatureEncoding)
    ));

    // Tamper with key_id: unknown key returns UntrustedKey; trusted alternate key_id fails signature domain check.
    let mut swapped_key = original;
    swapped_key.key_id = "swapped-key-02".to_owned();
    let swapped_raw = serde_json::to_vec(&swapped_key).expect("serialize swapped key");
    assert_eq!(
        verify_manifest_with_keys(&swapped_raw, &keys),
        Err(ManifestError::UntrustedKey)
    );
    let alternate_keys = [TrustedKey {
        key_id: "swapped-key-02",
        spki_pem: &pub_pem,
    }];
    assert_eq!(
        verify_manifest_with_keys(&swapped_raw, &alternate_keys),
        Err(ManifestError::SignatureInvalid)
    );
}
