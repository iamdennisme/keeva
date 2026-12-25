//! Authenticode-safe PE overlay archive (`KVINST01`) shared with `tools/windows/payload.py`.

use std::fmt::Write as _;
use std::fs::{self, File};
use std::io::{self, Read, Write};
use std::path::{Component, Path, PathBuf};

use flate2::Compression;
use flate2::read::GzDecoder;
use flate2::write::GzEncoder;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

pub const PAYLOAD_MAGIC: &[u8; 8] = b"KVINST01";
pub const FOOTER_LEN: usize = 8 + 8 + 32 + 8; // offset + len + sha256 + magic
pub const EMBEDDED_UI_ENTRY: &str = "__keeva_installer_ui__.html";
const MAX_MANIFEST_BYTES: usize = 4 * 1024 * 1024;
const MAX_SINGLE_FILE_BYTES: u64 = 512 * 1024 * 1024;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PayloadFile {
    pub path: String,
    pub size: u64,
    pub sha256: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PayloadManifest {
    pub app_name: String,
    pub app_id: String,
    pub version: String,
    pub build_number: String,
    pub arch: String,
    pub files: Vec<PayloadFile>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum PayloadError {
    MissingPayload,
    CorruptHeader,
    ChecksumMismatch,
    InvalidPath(String),
    Io(String),
}

impl std::fmt::Display for PayloadError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::MissingPayload => write!(f, "missing embedded installer payload"),
            Self::CorruptHeader => write!(f, "corrupt installer payload header"),
            Self::ChecksumMismatch => write!(f, "installer payload checksum mismatch"),
            Self::InvalidPath(p) => write!(f, "invalid payload path: {p}"),
            Self::Io(msg) => write!(f, "payload I/O error: {msg}"),
        }
    }
}

impl From<io::Error> for PayloadError {
    fn from(value: io::Error) -> Self {
        Self::Io(value.to_string())
    }
}

pub fn sha256_hex(bytes: &[u8]) -> String {
    let digest = Sha256::digest(bytes);
    let mut out = String::with_capacity(64);
    for b in digest {
        let _ = write!(&mut out, "{b:02x}");
    }
    out
}

pub fn validate_relative_path(path: &str) -> Result<PathBuf, PayloadError> {
    if path.is_empty()
        || path.starts_with('/')
        || path.starts_with('\\')
        || path.chars().any(char::is_control)
        || path.contains(':')
    {
        return Err(PayloadError::InvalidPath(path.to_owned()));
    }
    let normalized = path.replace('\\', "/");
    let mut out = PathBuf::new();
    for segment in normalized.split('/') {
        if segment.is_empty() || segment == "." || segment == ".." {
            return Err(PayloadError::InvalidPath(path.to_owned()));
        }
        out.push(segment);
    }
    if out.components().any(|c| !matches!(c, Component::Normal(_))) {
        return Err(PayloadError::InvalidPath(path.to_owned()));
    }
    Ok(out)
}

/// Returns the end byte offset of the payload footer before any Authenticode security directory.
pub fn find_overlay_end(exe_bytes: &[u8]) -> Result<usize, PayloadError> {
    let candidate_end = pe_security_table_offset(exe_bytes).unwrap_or(exe_bytes.len());
    if candidate_end < FOOTER_LEN {
        return Err(PayloadError::MissingPayload);
    }
    // Authenticode may append up to 7 zero padding bytes for 8-byte alignment.
    for pad in 0..=7usize {
        if candidate_end < FOOTER_LEN + pad {
            break;
        }
        let end = candidate_end - pad;
        if pad > 0 && exe_bytes[end..candidate_end].iter().any(|&b| b != 0) {
            break;
        }
        if &exe_bytes[end - 8..end] == PAYLOAD_MAGIC {
            return Ok(end);
        }
    }
    Err(PayloadError::MissingPayload)
}

fn pe_security_table_offset(exe_bytes: &[u8]) -> Option<usize> {
    if exe_bytes.len() < 0x40 || &exe_bytes[0..2] != b"MZ" {
        return None;
    }
    let pe_offset = u32::from_le_bytes(exe_bytes[0x3C..0x40].try_into().ok()?) as usize;
    if exe_bytes.len() < pe_offset + 24 || &exe_bytes[pe_offset..pe_offset + 4] != b"PE\0\0" {
        return None;
    }
    let opt_offset = pe_offset + 24;
    if exe_bytes.len() < opt_offset + 2 {
        return None;
    }
    let magic = u16::from_le_bytes(exe_bytes[opt_offset..opt_offset + 2].try_into().ok()?);
    let (num_rva_rel, data_dir_rel) = match magic {
        0x010B => (92usize, 96usize),   // PE32
        0x020B => (108usize, 112usize), // PE32+
        _ => return None,
    };
    if exe_bytes.len() < opt_offset + data_dir_rel + 5 * 8 {
        return None;
    }
    let num_rva = u32::from_le_bytes(
        exe_bytes[opt_offset + num_rva_rel..opt_offset + num_rva_rel + 4]
            .try_into()
            .ok()?,
    );
    if num_rva <= 4 {
        return None;
    }
    let sec_entry = opt_offset + data_dir_rel + 4 * 8;
    let cert_offset =
        u32::from_le_bytes(exe_bytes[sec_entry..sec_entry + 4].try_into().ok()?) as usize;
    let cert_size =
        u32::from_le_bytes(exe_bytes[sec_entry + 4..sec_entry + 8].try_into().ok()?) as usize;
    if cert_offset == 0 || cert_size == 0 || cert_offset > exe_bytes.len() {
        return None;
    }
    Some(cert_offset)
}

fn read_verified_gzip_slice(exe_bytes: &[u8]) -> Result<&[u8], PayloadError> {
    let end = find_overlay_end(exe_bytes)?;
    let footer = &exe_bytes[end - FOOTER_LEN..end];
    let payload_offset = u64::from_le_bytes(footer[0..8].try_into().unwrap()) as usize;
    let payload_len = u64::from_le_bytes(footer[8..16].try_into().unwrap()) as usize;
    let expected_sha = &footer[16..48];
    let payload_end = payload_offset
        .checked_add(payload_len)
        .ok_or(PayloadError::CorruptHeader)?;
    if payload_end != end - FOOTER_LEN || payload_end > exe_bytes.len() {
        return Err(PayloadError::CorruptHeader);
    }
    let gz_slice = &exe_bytes[payload_offset..payload_end];
    let actual_sha = Sha256::digest(gz_slice);
    if actual_sha.as_slice() != expected_sha {
        return Err(PayloadError::ChecksumMismatch);
    }
    Ok(gz_slice)
}

fn read_exact_u32(reader: &mut impl Read) -> Result<u32, PayloadError> {
    let mut buf = [0u8; 4];
    reader.read_exact(&mut buf)?;
    Ok(u32::from_le_bytes(buf))
}

pub fn read_embedded_manifest_and_ui(
    exe_bytes: &[u8],
) -> Result<(PayloadManifest, Option<String>), PayloadError> {
    let gz = read_verified_gzip_slice(exe_bytes)?;
    let mut decoder = GzDecoder::new(gz);
    let manifest_len = read_exact_u32(&mut decoder)? as usize;
    if manifest_len == 0 || manifest_len > MAX_MANIFEST_BYTES {
        return Err(PayloadError::CorruptHeader);
    }
    let mut manifest_bytes = vec![0u8; manifest_len];
    decoder.read_exact(&mut manifest_bytes)?;
    let manifest: PayloadManifest =
        serde_json::from_slice(&manifest_bytes).map_err(|_| PayloadError::CorruptHeader)?;
    let mut ui_html: Option<String> = None;
    for entry in &manifest.files {
        validate_relative_path(&entry.path)?;
        if entry.size > MAX_SINGLE_FILE_BYTES {
            return Err(PayloadError::CorruptHeader);
        }
        let mut buf = vec![0u8; entry.size as usize];
        decoder.read_exact(&mut buf)?;
        if sha256_hex(&buf) != entry.sha256 {
            return Err(PayloadError::ChecksumMismatch);
        }
        if entry.path == EMBEDDED_UI_ENTRY {
            ui_html = Some(String::from_utf8(buf).map_err(|_| PayloadError::CorruptHeader)?);
        }
    }
    Ok((manifest, ui_html))
}

pub fn extract_embedded_payload<F>(
    exe_bytes: &[u8],
    dest_dir: &Path,
    mut on_progress: F,
) -> Result<PayloadManifest, PayloadError>
where
    F: FnMut(usize, usize, &str),
{
    let gz = read_verified_gzip_slice(exe_bytes)?;
    let mut decoder = GzDecoder::new(gz);
    let manifest_len = read_exact_u32(&mut decoder)? as usize;
    if manifest_len == 0 || manifest_len > MAX_MANIFEST_BYTES {
        return Err(PayloadError::CorruptHeader);
    }
    let mut manifest_bytes = vec![0u8; manifest_len];
    decoder.read_exact(&mut manifest_bytes)?;
    let manifest: PayloadManifest =
        serde_json::from_slice(&manifest_bytes).map_err(|_| PayloadError::CorruptHeader)?;

    fs::create_dir_all(dest_dir)?;
    let total = manifest.files.len().max(1);
    for (idx, entry) in manifest.files.iter().enumerate() {
        let rel = validate_relative_path(&entry.path)?;
        if entry.size > MAX_SINGLE_FILE_BYTES {
            return Err(PayloadError::CorruptHeader);
        }
        let mut buf = vec![0u8; entry.size as usize];
        decoder.read_exact(&mut buf)?;
        if sha256_hex(&buf) != entry.sha256 {
            return Err(PayloadError::ChecksumMismatch);
        }
        if entry.path == EMBEDDED_UI_ENTRY {
            on_progress(idx + 1, total, &entry.path);
            continue;
        }
        let out_path = dest_dir.join(rel);
        if let Some(parent) = out_path.parent() {
            fs::create_dir_all(parent)?;
        }
        let mut file = File::create(&out_path)?;
        file.write_all(&buf)?;
        file.sync_all()?;
        on_progress(idx + 1, total, &entry.path);
    }
    Ok(manifest)
}

pub fn pack_payload_onto_stub(
    stub_bytes: &[u8],
    manifest_meta: (&str, &str, &str, &str, &str),
    files: &[(&str, &[u8])],
) -> Result<Vec<u8>, PayloadError> {
    let (app_name, app_id, version, build_number, arch) = manifest_meta;
    let mut entries = Vec::with_capacity(files.len());
    for &(rel_path, data) in files {
        validate_relative_path(rel_path)?;
        entries.push(PayloadFile {
            path: rel_path.to_owned(),
            size: data.len() as u64,
            sha256: sha256_hex(data),
        });
    }
    let manifest = PayloadManifest {
        app_name: app_name.to_owned(),
        app_id: app_id.to_owned(),
        version: version.to_owned(),
        build_number: build_number.to_owned(),
        arch: arch.to_owned(),
        files: entries,
    };
    let manifest_json = serde_json::to_vec(&manifest).map_err(|_| PayloadError::CorruptHeader)?;
    let mut encoder = GzEncoder::new(Vec::new(), Compression::default());
    encoder.write_all(&(manifest_json.len() as u32).to_le_bytes())?;
    encoder.write_all(&manifest_json)?;
    for &(_, data) in files {
        encoder.write_all(data)?;
    }
    let gz_bytes = encoder.finish()?;
    let gz_sha = Sha256::digest(&gz_bytes);
    let payload_offset = stub_bytes.len() as u64;
    let payload_len = gz_bytes.len() as u64;

    let mut out = Vec::with_capacity(stub_bytes.len() + gz_bytes.len() + FOOTER_LEN);
    out.extend_from_slice(stub_bytes);
    out.extend_from_slice(&gz_bytes);
    out.extend_from_slice(&payload_offset.to_le_bytes());
    out.extend_from_slice(&payload_len.to_le_bytes());
    out.extend_from_slice(&gz_sha);
    out.extend_from_slice(PAYLOAD_MAGIC);
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn synthetic_pe32_plus_with_cert_dir(cert_offset: u32, cert_size: u32) -> Vec<u8> {
        let mut buf = vec![0u8; 0x200];
        buf[0..2].copy_from_slice(b"MZ");
        buf[0x3C..0x40].copy_from_slice(&0x80u32.to_le_bytes());
        buf[0x80..0x84].copy_from_slice(b"PE\0\0");
        let opt = 0x80 + 24;
        buf[opt..opt + 2].copy_from_slice(&0x020Bu16.to_le_bytes()); // PE32+
        buf[opt + 108..opt + 112].copy_from_slice(&16u32.to_le_bytes()); // NumberOfRvaAndSizes
        let sec = opt + 112 + 4 * 8;
        buf[sec..sec + 4].copy_from_slice(&cert_offset.to_le_bytes());
        buf[sec + 4..sec + 8].copy_from_slice(&cert_size.to_le_bytes());
        buf
    }

    #[test]
    fn round_trips_payload_and_survives_authenticode_trailing_bytes() {
        let base_stub = synthetic_pe32_plus_with_cert_dir(0, 0);
        let packed = pack_payload_onto_stub(
            &base_stub,
            ("Keeva", "tech.taicheng.keeva", "1.1.2", "10", "x64"),
            &[
                (EMBEDDED_UI_ENTRY, b"<html>ui</html>"),
                ("Keeva.exe", b"binary-app"),
                ("data/app.so", b"aot-data"),
            ],
        )
        .unwrap();

        let (manifest, ui) = read_embedded_manifest_and_ui(&packed).unwrap();
        assert_eq!(manifest.version, "1.1.2");
        assert_eq!(ui.as_deref(), Some("<html>ui</html>"));

        // Simulate Authenticode signature appended with 4 bytes of alignment padding.
        let mut signed = packed.clone();
        signed.extend_from_slice(&[0u8; 4]);
        let cert_offset = signed.len() as u32;
        let fake_cert = b"FAKE_AUTHENTICODE_CERT_BLOB";
        signed.extend_from_slice(fake_cert);
        let sec = 0x80 + 24 + 112 + 4 * 8;
        signed[sec..sec + 4].copy_from_slice(&cert_offset.to_le_bytes());
        signed[sec + 4..sec + 8].copy_from_slice(&(fake_cert.len() as u32).to_le_bytes());

        let temp = tempfile::tempdir().unwrap();
        let mut seen = Vec::new();
        extract_embedded_payload(&signed, temp.path(), |i, n, p| {
            seen.push((i, n, p.to_owned()));
        })
        .unwrap();
        assert_eq!(
            fs::read(temp.path().join("Keeva.exe")).unwrap(),
            b"binary-app"
        );
        assert_eq!(
            fs::read(temp.path().join("data/app.so")).unwrap(),
            b"aot-data"
        );
        assert!(!temp.path().join(EMBEDDED_UI_ENTRY).exists());
        assert_eq!(seen.len(), 3);

        // Tampering fails SHA-256 verification.
        let mut tampered = packed;
        tampered[base_stub.len() + 2] ^= 0xFF;
        assert_eq!(
            read_embedded_manifest_and_ui(&tampered),
            Err(PayloadError::ChecksumMismatch)
        );
    }

    #[test]
    fn rejects_path_traversal_and_absolute_paths() {
        for bad in [
            "",
            "../Keeva.exe",
            "/etc/passwd",
            r"C:\Keeva.exe",
            r"a\..\b",
            "a\0b",
        ] {
            assert!(matches!(
                validate_relative_path(bad),
                Err(PayloadError::InvalidPath(_))
            ));
        }
        assert!(validate_relative_path("data/flutter_assets/AssetManifest.bin").is_ok());
    }
}
