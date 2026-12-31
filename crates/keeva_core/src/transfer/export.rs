use keepass::{
    Database,
    config::DatabaseVersion,
    db::{EntryRef, GroupId, GroupRef, fields},
};
use zeroize::Zeroizing;

use crate::kdbx::{
    KdbxVersion, KdfUpgradePolicy, MigrationError, MigrationOptions, check_database_limits,
    migrate::migrate_with_factors,
    save_kdbx4_limited_bytes,
    writer::{WriteError, WriteRestriction},
};

use super::types::{ExportAudit, ExportFormat, TransferError};

const CSV_HEADER: &[u8] =
    b"\"Group\",\"Title\",\"Username\",\"Password\",\"URL\",\"Notes\",\"TOTP\",\"Tags\"\r\n";
const DEFAULT_EXPORT_STEM: &str = "keeva-export";
const MAX_EXPORT_STEM_BYTES: usize = 180;

pub fn is_kdbx_magic(bytes: &[u8]) -> bool {
    bytes.len() >= 8
        && bytes[..4] == [0x03, 0xd9, 0xa2, 0x9a]
        && matches!(bytes[4..8], [0x65..=0x67, 0xfb, 0x4b, 0xb5])
}

pub fn constant_time_eq_32(a: &[u8; 32], b: &[u8; 32]) -> bool {
    let mut diff = 0u8;
    for idx in 0..32 {
        diff |= a[idx] ^ b[idx];
    }
    diff == 0
}

pub fn format_utc_date(wall_ms: u64) -> String {
    let days = (wall_ms / 86_400_000) as i64;
    let z = days + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = (z - era * 146_097) as u64;
    let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365;
    let y = (yoe as i64) + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let day = doy - (153 * mp + 2) / 5 + 1;
    let month = if mp < 10 { mp + 3 } else { mp - 9 };
    let year = if month <= 2 { y + 1 } else { y };
    format!("{year:04}-{month:02}-{day:02}")
}

pub fn unique_import_group_name(db: &Database, wall_ms: u64) -> String {
    let base = format!("导入 · {}", format_utc_date(wall_ms));
    let root = db.root();
    if !root.groups().any(|group| group.name == base) {
        return base;
    }
    let mut suffix = 2_u64;
    loop {
        let candidate = format!("{base} ({suffix})");
        if !root.groups().any(|group| group.name == candidate) {
            return candidate;
        }
        suffix += 1;
    }
}

pub fn suggested_export_file_name(
    vault_display_name: Option<&str>,
    wall_ms: u64,
    format: ExportFormat,
) -> String {
    let ext = match format {
        ExportFormat::Kdbx => "kdbx",
        ExportFormat::Csv => "csv",
    };
    let stem = sanitize_export_stem(vault_display_name.unwrap_or(""));
    let date = format_utc_date(wall_ms);
    format!("{stem}-{date}.{ext}")
}

fn sanitize_export_stem(raw: &str) -> String {
    let trimmed = strip_known_vault_ext(raw.trim());
    let mut collapsed = String::with_capacity(trimmed.len().min(MAX_EXPORT_STEM_BYTES));
    let mut prev_space = false;
    for ch in trimmed.chars() {
        let mapped = if ch.is_control()
            || matches!(ch, '/' | '\\' | ':' | '*' | '?' | '"' | '<' | '>' | '|')
            || ch.is_whitespace()
        {
            ' '
        } else {
            ch
        };
        if mapped == ' ' {
            if !prev_space && !collapsed.is_empty() {
                collapsed.push(' ');
                prev_space = true;
            }
        } else {
            collapsed.push(mapped);
            prev_space = false;
        }
    }
    let cleaned = truncate_utf8_boundary(
        collapsed.trim_matches(|ch: char| ch == ' ' || ch == '.'),
        MAX_EXPORT_STEM_BYTES,
    )
    .trim_matches(|ch: char| ch == ' ' || ch == '.');
    if cleaned.is_empty() {
        DEFAULT_EXPORT_STEM.to_owned()
    } else {
        cleaned.to_owned()
    }
}

fn strip_known_vault_ext(raw: &str) -> &str {
    for suffix in [".kdbx", ".csv"] {
        if let Some(at) = raw.len().checked_sub(suffix.len())
            && raw.is_char_boundary(at)
            && raw[at..].eq_ignore_ascii_case(suffix)
        {
            return &raw[..at];
        }
    }
    raw
}

fn truncate_utf8_boundary(s: &str, max_bytes: usize) -> &str {
    if s.len() <= max_bytes {
        return s;
    }
    let mut end = max_bytes;
    while !s.is_char_boundary(end) {
        end -= 1;
    }
    &s[..end]
}

const STANDARD_CSV_KEYS: [&str; 6] = [
    fields::TITLE,
    fields::USERNAME,
    fields::PASSWORD,
    fields::URL,
    fields::NOTES,
    fields::OTP,
];

fn selected_csv_field<'a>(
    entry: &'a EntryRef<'_>,
    canonical_key: &str,
) -> Option<(&'a str, &'a str)> {
    if let Some((key, val)) = entry.fields.get_key_value(canonical_key) {
        return Some((key.as_str(), val.as_str()));
    }
    entry
        .fields
        .iter()
        .find(|(key, _)| key.eq_ignore_ascii_case(canonical_key))
        .map(|(key, val)| (key.as_str(), val.as_str()))
}

fn entry_field_ci<'a>(entry: &'a EntryRef<'_>, canonical_key: &str) -> &'a str {
    selected_csv_field(entry, canonical_key).map_or("", |(_, val)| val)
}

pub fn audit_csv_export(db: &Database) -> ExportAudit {
    let bin_id = crate::view::bin(db);
    let mut audit = ExportAudit::default();
    walk_active_groups(&db.root(), bin_id, &mut Vec::new(), &mut |_, entry| {
        audit.exportable_entries += 1;
        if crate::passkey::schema::read_summary(&entry).is_some()
            || entry
                .fields
                .keys()
                .any(|key| crate::passkey::schema::is_passkey_field(key))
        {
            audit.omitted_passkeys += 1;
        }
        audit.omitted_attachments += entry.attachments_named().count();
        let exported_keys: [Option<&str>; STANDARD_CSV_KEYS.len()] = STANDARD_CSV_KEYS
            .map(|canonical| selected_csv_field(&entry, canonical).map(|(k, _)| k));
        for (key, val) in &entry.fields {
            let is_exported_standard = exported_keys.contains(&Some(key.as_str()));
            let is_meta_or_passkey = key.eq_ignore_ascii_case("Keeva.Type")
                || crate::passkey::schema::is_passkey_field(key);
            if !val.get().trim().is_empty() && !is_exported_standard && !is_meta_or_passkey {
                audit.omitted_extended_entries += 1;
            }
        }
    });
    audit
}

pub fn escape_csv_group_segment(segment: &str) -> String {
    let mut out = String::with_capacity(segment.len());
    for ch in segment.chars() {
        match ch {
            '\\' => out.push_str("\\\\"),
            '/' => out.push_str("\\/"),
            _ => out.push(ch),
        }
    }
    out
}

pub fn export_csv(db: &Database) -> Zeroizing<Vec<u8>> {
    let bin_id = crate::view::bin(db);
    let estimated = CSV_HEADER.len() + db.num_entries().min(4_096) * 128;
    let mut out = Zeroizing::new(Vec::with_capacity(estimated));
    out.extend_from_slice(CSV_HEADER);

    walk_active_groups(
        &db.root(),
        bin_id,
        &mut Vec::new(),
        &mut |path_segments, entry| {
            let group_cell = path_segments.join("/");
            let tags_cell = Zeroizing::new(entry.tags.join(";"));
            let cells = [
                group_cell.as_str(),
                entry_field_ci(&entry, fields::TITLE),
                entry_field_ci(&entry, fields::USERNAME),
                entry_field_ci(&entry, fields::PASSWORD),
                entry_field_ci(&entry, fields::URL),
                entry_field_ci(&entry, fields::NOTES),
                entry_field_ci(&entry, fields::OTP),
                tags_cell.as_str(),
            ];
            for (idx, cell) in cells.iter().enumerate() {
                if idx > 0 {
                    out.push(b',');
                }
                push_csv_cell(&mut out, cell);
            }
            out.extend_from_slice(b"\r\n");
        },
    );

    out
}

fn walk_active_groups(
    group: &GroupRef<'_>,
    bin_id: Option<GroupId>,
    escaped_path: &mut Vec<String>,
    visit: &mut impl FnMut(&[String], EntryRef<'_>),
) {
    if Some(group.id()) == bin_id {
        return;
    }
    for entry in group.entries() {
        visit(escaped_path, entry);
    }
    for child in group.groups() {
        if Some(child.id()) == bin_id {
            continue;
        }
        escaped_path.push(escape_csv_group_segment(&child.name));
        walk_active_groups(&child, bin_id, escaped_path, visit);
        escaped_path.pop();
    }
}

fn push_csv_cell(out: &mut Vec<u8>, cell: &str) {
    out.push(b'"');
    for &byte in cell.as_bytes() {
        if byte == b'"' {
            out.push(b'"');
        }
        out.push(byte);
    }
    out.push(b'"');
}

pub fn export_kdbx4(
    db: &Database,
    digest: &[u8; 32],
    canonical_keyfile: Option<&str>,
) -> Result<Zeroizing<Vec<u8>>, TransferError> {
    export_kdbx4_with_certified_source(db, None, digest, canonical_keyfile)
}

pub fn export_kdbx4_with_certified_source(
    db: &Database,
    certified_ciphertext: Option<&[u8]>,
    digest: &[u8; 32],
    canonical_keyfile: Option<&str>,
) -> Result<Zeroizing<Vec<u8>>, TransferError> {
    if let Some(kf) = canonical_keyfile
        && (kf.len() != 64 || !kf.bytes().all(|byte| byte.is_ascii_hexdigit()))
    {
        return Err(TransferError::InvalidKeyFile);
    }
    check_database_limits(db).map_err(|_| TransferError::ResourceLimit)?;
    if let Some(raw) = certified_ciphertext {
        if db.config.version == DatabaseVersion::KDB4(1) && is_kdbx_magic(raw) {
            return Ok(Zeroizing::new(raw.to_vec()));
        }
        if db.config.version == DatabaseVersion::KDB4(0) {
            let options = MigrationOptions {
                target: KdbxVersion::LATEST,
                kdf_policy: KdfUpgradePolicy::KeepExisting,
            };
            let migrated = migrate_with_factors(raw, digest, canonical_keyfile, None, &options)
                .map_err(|err| match err {
                    MigrationError::TooLarge => TransferError::TooLarge,
                    MigrationError::WrongPassword => TransferError::WrongPassword,
                    MigrationError::InvalidKeyFile => TransferError::InvalidKeyFile,
                    MigrationError::ResourceLimit => TransferError::ResourceLimit,
                    MigrationError::Corrupted | MigrationError::NotKdbx => TransferError::Corrupted,
                    MigrationError::UnsupportedSource(_)
                    | MigrationError::UnsupportedTarget(_)
                    | MigrationError::AlreadyAtOrAboveTarget { .. }
                    | MigrationError::UnmodeledData
                    | MigrationError::AmbiguousKeys
                    | MigrationError::UnresolvedReferences => TransferError::UnsupportedVersion,
                    MigrationError::PasswordTooLong
                    | MigrationError::Encode
                    | MigrationError::Verification => TransferError::EncodeFailed,
                })?;
            return Ok(migrated.bytes);
        }
        crate::kdbx::writer::CertifiedSource::open_cached(raw, digest, canonical_keyfile, None)
            .map_err(|err| match err {
                WriteError::Read(read_err) => TransferError::from(read_err),
                WriteError::ResourceLimit => TransferError::ResourceLimit,
                WriteError::Restricted(_) => TransferError::UnsupportedVersion,
                _ => TransferError::EncodeFailed,
            })?;
    }
    let mut cloned = db.clone();
    cloned.config.version = DatabaseVersion::KDB4(1);
    save_kdbx4_limited_bytes(&cloned, digest, canonical_keyfile).map_err(|err| match err {
        WriteError::Read(read_err) => TransferError::from(read_err),
        WriteError::ResourceLimit => TransferError::ResourceLimit,
        WriteError::Restricted(WriteRestriction::UnsupportedModel) => {
            TransferError::UnsupportedVersion
        }
        _ => TransferError::EncodeFailed,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        passkey::{PasskeyRecord, crypto::generate_p256_keypair, schema::write_record},
        template::Template,
        transfer::unescape_csv_group_path,
    };
    use base64::{Engine as _, engine::general_purpose::URL_SAFE_NO_PAD};
    use keepass::{
        config::KdfConfig,
        db::{Value, fields},
    };
    use sha2::{Digest, Sha256};

    const SYNTHETIC_WALL_MS: u64 = 1_776_384_000_000;

    fn fast_db() -> Database {
        let mut db = Database::new();
        db.config.version = DatabaseVersion::KDB4(1);
        db.config.kdf_config = KdfConfig::Aes { rounds: 10 };
        db
    }

    fn synthetic_passkey() -> PasskeyRecord {
        let kp = generate_p256_keypair().expect("synthetic p256 key");
        let cred = vec![0x11, 0x22, 0x33, 0x44];
        let handle = vec![0xaa, 0xbb, 0xcc];
        PasskeyRecord {
            credential_id_b64: URL_SAFE_NO_PAD.encode(&cred),
            credential_id: cred,
            rp_id: "example.com".to_owned(),
            user_handle_b64: URL_SAFE_NO_PAD.encode(&handle),
            user_handle: handle,
            username: "alice@example.com".to_owned(),
            user_display_name: Some("Alice".to_owned()),
            private_key_pem: kp.private_key_pem,
        }
    }

    #[test]
    fn kdbx_magic_and_constant_time_eq_handle_edge_cases() {
        assert!(is_kdbx_magic(&[
            0x03, 0xd9, 0xa2, 0x9a, 0x67, 0xfb, 0x4b, 0xb5, 0x01
        ]));
        assert!(is_kdbx_magic(&[
            0x03, 0xd9, 0xa2, 0x9a, 0x65, 0xfb, 0x4b, 0xb5
        ]));
        assert!(!is_kdbx_magic(&[0x03, 0xd9, 0xa2, 0x9a, 0x67, 0xfb, 0x4b]));
        assert!(!is_kdbx_magic(b"PK\x03\x04notkdbx"));

        let a = [0x5a_u8; 32];
        let mut b = a;
        assert!(constant_time_eq_32(&a, &b));
        b[31] ^= 1;
        assert!(!constant_time_eq_32(&a, &b));
    }

    #[test]
    fn format_utc_date_and_unique_import_group_name_disambiguate_chinese_base() {
        assert_eq!(format_utc_date(0), "1970-01-01");
        assert_eq!(format_utc_date(1_709_164_800_000), "2024-02-29");
        assert_eq!(format_utc_date(1_709_251_200_000), "2024-03-01");
        assert_eq!(format_utc_date(SYNTHETIC_WALL_MS), "2026-04-17");

        let mut db = fast_db();
        assert_eq!(
            unique_import_group_name(&db, SYNTHETIC_WALL_MS),
            "导入 · 2026-04-17"
        );

        db.root_mut().add_group().name = "导入 · 2026-04-17".to_owned();
        assert_eq!(
            unique_import_group_name(&db, SYNTHETIC_WALL_MS),
            "导入 · 2026-04-17 (2)"
        );

        db.root_mut().add_group().name = "导入 · 2026-04-17 (2)".to_owned();
        assert_eq!(
            unique_import_group_name(&db, SYNTHETIC_WALL_MS),
            "导入 · 2026-04-17 (3)"
        );
    }

    #[test]
    fn suggested_export_file_name_strips_extensions_and_unsafe_chars() {
        assert_eq!(
            suggested_export_file_name(
                Some("  个人密码库.KDBX "),
                SYNTHETIC_WALL_MS,
                ExportFormat::Kdbx
            ),
            "个人密码库-2026-04-17.kdbx"
        );
        assert_eq!(
            suggested_export_file_name(
                Some("Work/Ops:Prod*Backup?.csv"),
                SYNTHETIC_WALL_MS,
                ExportFormat::Csv
            ),
            "Work Ops Prod Backup-2026-04-17.csv"
        );
        assert_eq!(
            suggested_export_file_name(Some(".../.kdbx"), SYNTHETIC_WALL_MS, ExportFormat::Kdbx),
            "keeva-export-2026-04-17.kdbx"
        );
        assert_eq!(
            suggested_export_file_name(None, SYNTHETIC_WALL_MS, ExportFormat::Csv),
            "keeva-export-2026-04-17.csv"
        );
    }

    #[test]
    fn audit_csv_export_counts_omissions_and_skips_recycle_bin() {
        let mut db = fast_db();
        let empty_audit = audit_csv_export(&db);
        assert_eq!(
            empty_audit.format_csv_warning_zh(),
            "所有密码将以明文保存。"
        );

        let bin_uuid = {
            let mut root = db.root_mut();
            let mut login = root.add_entry();
            login.set_unprotected(fields::TITLE, "Acme");
            login.set_unprotected(fields::USERNAME, "alice");
            login.set_protected(fields::PASSWORD, "synthetic-pass-1");
            login.set_unprotected("Keeva.Type", Template::Login.key());
            write_record(&mut login, &synthetic_passkey());
            login.add_attachment("recovery.txt", Value::protected(b"codes".to_vec()));

            let mut card = root.add_entry();
            card.set_unprotected(fields::TITLE, "Corp Card");
            card.set_unprotected("Keeva.Type", Template::BankCard.key());
            card.set_unprotected("Cardholder", "Alice");
            card.set_protected("CardNumber", "4111000011112222");
            card.set_unprotected("BlankExtra", "   ");
            card.add_attachment("front.png", Value::protected(vec![1, 2, 3]));
            card.add_attachment("back.png", Value::protected(vec![4, 5, 6]));

            let mut trash = root.add_group();
            trash.name = "Recycle Bin".to_owned();
            let mut deleted = trash.add_entry();
            deleted.set_unprotected(fields::TITLE, "Trashed");
            deleted.set_unprotected("IgnoredCustom", "secret");
            write_record(&mut deleted, &synthetic_passkey());
            deleted.add_attachment("trashed.bin", Value::protected(vec![9]));
            trash.id().uuid()
        };
        db.meta.recyclebin_uuid = Some(bin_uuid);

        let audit = audit_csv_export(&db);
        assert_eq!(
            audit,
            ExportAudit {
                exportable_entries: 2,
                omitted_passkeys: 1,
                omitted_attachments: 3,
                omitted_extended_entries: 2,
            }
        );
        assert!(audit.has_omissions());
        assert_eq!(
            audit.format_csv_warning_zh(),
            "所有密码将以明文保存，不含 1 个通行密钥、3 个附件与 2 项扩展字段。"
        );
    }

    #[test]
    fn csv_group_segment_escaping_and_export_csv_round_trip_slashes_and_quotes() {
        let mut db = fast_db();
        let bin_uuid = {
            let mut root = db.root_mut();
            let mut root_entry = root.add_entry();
            root_entry.set_unprotected(fields::TITLE, "Root \"Quoted\"");
            root_entry.set_unprotected(fields::USERNAME, "bob");
            root_entry.set_protected(fields::PASSWORD, "synthetic-\"pw\"");
            root_entry.set_unprotected(fields::URL, "https://example.invalid");
            root_entry.set_unprotected(fields::NOTES, "line1\nline2");
            root_entry.set_protected(
                fields::OTP,
                "otpauth://totp/Keeva?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ",
            );
            root_entry.tags = vec!["prod".to_owned(), "ops".to_owned()];

            let mut work = root.add_group();
            work.name = "Work\\Ops".to_owned();
            let mut cicd = work.add_group();
            cicd.name = "CI/CD".to_owned();
            let mut sub_entry = cicd.add_entry();
            sub_entry.set_unprotected(fields::TITLE, "Deploy Key");

            let mut trash = root.add_group();
            trash.name = "Trash".to_owned();
            trash.add_entry().set_unprotected(fields::TITLE, "Recycled");
            trash.id().uuid()
        };
        db.meta.recyclebin_uuid = Some(bin_uuid);

        let csv_bytes = export_csv(&db);
        let text = std::str::from_utf8(&csv_bytes).expect("utf-8 csv");
        let lines: Vec<&str> = text.split("\r\n").filter(|line| !line.is_empty()).collect();
        assert_eq!(
            lines[0],
            "\"Group\",\"Title\",\"Username\",\"Password\",\"URL\",\"Notes\",\"TOTP\",\"Tags\""
        );
        assert!(text.contains("\"\",\"Root \"\"Quoted\"\"\",\"bob\",\"synthetic-\"\"pw\"\"\",\"https://example.invalid\",\"line1\nline2\",\"otpauth://totp/Keeva?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ\",\"prod;ops\"\r\n"));
        assert!(!text.contains("Recycled"));

        let escaped_group = format!(
            "{}/{}",
            escape_csv_group_segment("Work\\Ops"),
            escape_csv_group_segment("CI/CD")
        );
        assert_eq!(escaped_group, "Work\\\\Ops/CI\\/CD");
        assert!(text.contains(&format!("\"{escaped_group}\",\"Deploy Key\"")));
        assert_eq!(
            unescape_csv_group_path(&escaped_group),
            vec!["Work\\Ops".to_owned(), "CI/CD".to_owned()]
        );
    }

    #[test]
    fn export_kdbx4_enforces_keyfile_format_and_upgrades_to_kdbx_4_1_losslessly() {
        let mut db = fast_db();
        db.config.version = DatabaseVersion::KDB4(0);
        db.meta.database_name = Some("Synthetic Export Vault".to_owned());
        {
            let mut root = db.root_mut();
            let mut entry = root.add_entry();
            entry.set_unprotected(fields::TITLE, "Server SSH");
            entry.set_unprotected("Keeva.Type", Template::Server.key());
            entry.set_unprotected("Host", "10.0.0.1");
            entry.set_protected("PrivateKey", "synthetic-ed25519-key");
            write_record(&mut entry, &synthetic_passkey());
            entry.add_attachment("cert.der", Value::protected(vec![0xde, 0xad, 0xbe, 0xef]));
        }

        let password = "synthetic-master-password";
        let digest: [u8; 32] = Sha256::digest(password.as_bytes()).into();

        assert_eq!(
            export_kdbx4(&db, &digest, Some("not-64-hex")),
            Err(TransferError::InvalidKeyFile)
        );
        assert_eq!(
            export_kdbx4(&db, &digest, Some(&"zz".repeat(32))),
            Err(TransferError::InvalidKeyFile)
        );

        let canonical_kf = "0123456789abcdef".repeat(4);
        let encrypted = export_kdbx4(&db, &digest, Some(&canonical_kf)).expect("export kdbx 4.1");
        assert!(is_kdbx_magic(&encrypted));
        assert_eq!(crate::kdbx::inspect_header(&encrypted), Ok(1));

        let reopened = crate::kdbx::read_with_canonical_factors_cached(
            &encrypted,
            &digest,
            Some(&canonical_kf),
            None,
        )
        .expect("reopen exported kdbx 4.1")
        .0;
        assert_eq!(
            reopened.meta.database_name.as_deref(),
            Some("Synthetic Export Vault")
        );
        let reopened_root = reopened.root();
        let entry = reopened_root.entries().next().expect("exported entry");
        assert_eq!(entry.get_title(), Some("Server SSH"));
        assert_eq!(Template::from_entry(&entry), Some(Template::Server));
        assert_eq!(entry.get("Host"), Some("10.0.0.1"));
        assert!(crate::passkey::schema::read_summary(&entry).is_some());
        let (att_name, att_ref) = entry
            .attachments_named()
            .next()
            .expect("exported attachment");
        assert_eq!(att_name, "cert.der");
        assert_eq!(att_ref.data.get().as_slice(), &[0xde, 0xad, 0xbe, 0xef]);
    }

    #[test]
    fn export_audit_warning_variants_cover_single_and_double_categories() {
        let one = ExportAudit {
            exportable_entries: 3,
            omitted_passkeys: 0,
            omitted_attachments: 2,
            omitted_extended_entries: 0,
        };
        assert_eq!(
            one.format_csv_warning_zh(),
            "所有密码将以明文保存，不含 2 个附件。"
        );

        let two = ExportAudit {
            exportable_entries: 5,
            omitted_passkeys: 4,
            omitted_attachments: 0,
            omitted_extended_entries: 11,
        };
        assert_eq!(
            two.format_csv_warning_zh(),
            "所有密码将以明文保存，不含 4 个通行密钥与 11 项扩展字段。"
        );
    }
}
