use keepass::{
    Database, DatabaseKey,
    config::{DatabaseVersion, KdfConfig},
    db::fields,
};
use keeva_core::{
    InnerCipherKind, KdbxVersion, KdfKind, KdfUpgradePolicy, MigrationOptions, ReadError, draft,
    inspect_header, inspect_kdf, migrate_with_password,
};
use keeva_keepassxc_interop::{KeePassXc, TempVaultHost, Vault, kdbx3};
use zeroize::Zeroizing;

const VAULT: Vault<'static> = Vault {
    file: "synthetic.kdbx",
    password: "synthetic master password",
    key_file: None,
};
const KEYED_VAULT: Vault<'static> = Vault {
    key_file: Some("synthetic.keyx"),
    ..VAULT
};
const ENTRY: &str = "Login";
const INITIAL: (&str, &str) = ("synthetic initial user", "synthetic initial field");
const EDITED: (&str, &str) = ("synthetic edited user", "synthetic edited field");
const XC_EDITED: (&str, &str) = ("synthetic revised user", "synthetic revised field");
const XC_ADDED: (&str, &str) = ("synthetic added user", "synthetic added field");

fn database_key(client: &KeePassXc, vault: Vault<'_>) -> DatabaseKey {
    let key = DatabaseKey::new().with_password(vault.password);
    match vault.key_file {
        Some(file) => key
            .with_keyfile(&mut client.read(file).as_slice())
            .expect("load synthetic key file"),
        None => key,
    }
}

fn check_xc_fields(client: &KeePassXc, vault: Vault<'_>, path: &str, (user, secret): (&str, &str)) {
    client.check_fields(
        vault,
        path,
        &[(fields::USERNAME, user), (fields::PASSWORD, secret)],
    );
}

fn check_core_fields(
    host: &TempVaultHost<'_>,
    session: &str,
    title: &str,
    (user, secret): (&str, &str),
) -> String {
    let row = host.entry_by_title(session, title);
    assert!(
        host.field(session, &row.id, fields::USERNAME).as_str() == user,
        "Core username mismatch"
    );
    assert!(
        host.field(session, &row.id, fields::PASSWORD).as_str() == secret,
        "Core password mismatch"
    );
    row.id
}

fn edit_and_lock(host: &mut TempVaultHost<'_>, session: &str) {
    let id = check_core_fields(host, session, ENTRY, INITIAL);
    let draft = host.edit(session, &id);
    let draft = host.set_field(&draft.revision, fields::USERNAME, EDITED.0);
    let draft = host.set_field(&draft.revision, fields::PASSWORD, EDITED.1);
    host.save(&draft.revision);
    host.lock();
}

fn xc_edit_and_reopen(client: &KeePassXc, vault: Vault<'_>) {
    check_xc_fields(client, vault, ENTRY, EDITED);
    client.edit(vault, ENTRY, &["-u", XC_EDITED.0], Some(XC_EDITED.1));
    client.add(vault, "Added", &["-u", XC_ADDED.0], Some(XC_ADDED.1));
    let mut host = TempVaultHost::new(client);
    let session = host.open(vault);
    check_core_fields(&host, &session, ENTRY, XC_EDITED);
    check_core_fields(&host, &session, "Added", XC_ADDED);
    host.lock();
}

fn check_key_required(client: &KeePassXc, vault: Vault<'_>) {
    let bytes = client.read(vault.file);
    assert!(
        matches!(
            keeva_core::read(&bytes, vault.password),
            Err(ReadError::WrongPassword)
        ),
        "Core did not reject the missing key file"
    );
    assert!(
        client.db_info_status(vault) == Some(0),
        "KeePassXC rejected both factors"
    );
    assert!(
        client.db_info_status(Vault {
            key_file: None,
            ..vault
        }) == Some(1),
        "KeePassXC did not reject the missing key file"
    );
}

fn round_trip_fixture(minor: u16, vault: Vault<'_>) {
    let argon2id = KdfConfig::Argon2id {
        iterations: 2,
        memory: 1024 * 1024,
        parallelism: 1,
        version: Default::default(),
    };
    for (kind, kdf) in [
        (KdfKind::AesKdf, KdfConfig::Aes { rounds: 1000 }),
        (KdfKind::Argon2id, argon2id),
    ] {
        let client = KeePassXc::require();
        if let Some(file) = vault.key_file {
            let raw_key = Zeroizing::new(uuid::Uuid::new_v4().simple().to_string());
            client.write(file, raw_key.as_bytes());
        }
        let mut db = Database::new();
        db.config.version = DatabaseVersion::KDB4(minor);
        db.config.kdf_config = kdf.clone();
        {
            let mut root = db.root_mut();
            let mut entry = root.add_entry();
            entry.set_unprotected(fields::TITLE, ENTRY);
            entry.set_unprotected(fields::USERNAME, INITIAL.0);
            entry.set_protected(fields::PASSWORD, INITIAL.1);
        }
        let mut encrypted = Zeroizing::new(Vec::new());
        db.save(&mut *encrypted, database_key(&client, vault))
            .expect("encode synthetic vault");
        client.write(vault.file, &encrypted);
        assert_eq!(inspect_header(&encrypted), Ok(minor));
        assert_eq!(inspect_kdf(&encrypted), Ok(kind));
        check_xc_fields(&client, vault, ENTRY, INITIAL);

        let mut host = TempVaultHost::new(&client);
        let session = host.open(vault);
        edit_and_lock(&mut host, &session);
        let saved = client.read(vault.file);
        assert_eq!(inspect_header(&saved), Ok(minor));
        assert_eq!(inspect_kdf(&saved), Ok(kind));
        let reopened = Database::parse(&saved, database_key(&client, vault))
            .unwrap_or_else(|_| panic!("decode saved KDF parameters"));
        assert!(reopened.config.kdf_config == kdf, "KDF parameters changed");
        if vault.key_file.is_some() {
            check_key_required(&client, vault);
        }
        xc_edit_and_reopen(&client, vault);
    }
}

#[test]
fn kdbx_40_preserves_version_and_kdf() {
    round_trip_fixture(0, VAULT);
}

#[test]
fn kdbx_40_with_key_file_preserves_version_and_kdf() {
    round_trip_fixture(0, KEYED_VAULT);
}

#[test]
fn kdbx_41_preserves_version_and_kdf() {
    round_trip_fixture(1, VAULT);
}

#[test]
fn kdbx_41_with_key_file_preserves_version_and_kdf() {
    round_trip_fixture(1, KEYED_VAULT);
}

fn round_trip_created(vault: Vault<'_>) {
    let client = KeePassXc::require();
    let mut host = TempVaultHost::new(&client);
    let session = host.create(vault);
    assert_eq!(inspect_header(&client.read(vault.file)), Ok(1));
    let draft = host.new_entry(&session, draft::Template::Login);
    let draft = host.set_field(&draft.revision, fields::TITLE, ENTRY);
    let draft = host.set_field(&draft.revision, fields::USERNAME, INITIAL.0);
    let draft = host.set_field(&draft.revision, fields::PASSWORD, INITIAL.1);
    host.save(&draft.revision);
    edit_and_lock(&mut host, &session);
    assert_eq!(inspect_header(&client.read(vault.file)), Ok(1));
    if vault.key_file.is_some() {
        check_key_required(&client, vault);
    }
    xc_edit_and_reopen(&client, vault);
}

#[test]
fn keeva_created_kdbx_41_reads_keepassxc_edits_and_additions() {
    round_trip_created(VAULT);
}

#[test]
fn keeva_created_kdbx_41_requires_generated_key_file_in_both_clients() {
    round_trip_created(KEYED_VAULT);
}

#[test]
fn keepassxc_imported_kdbx_41_preserves_group_tags() {
    let client = KeePassXc::require();
    client.import(VAULT, b"<KeePassFile><Meta/><Root><Group><Name>Root</Name><Group><Name>Group</Name><Tags>first;second</Tags></Group></Group></Root></KeePassFile>");
    let path = "Group/Login";
    client.add(VAULT, path, &["-u", INITIAL.0], Some(INITIAL.1));
    let check_tags = || {
        assert_eq!(inspect_header(&client.read(VAULT.file)), Ok(1));
        let db = client.read_vault(VAULT);
        let root = db.root();
        let group = root.group_by_name("Group").expect("missing group");
        assert!(group.tags == ["first", "second"], "group tags differ");
    };
    check_tags();
    let mut host = TempVaultHost::new(&client);
    let session = host.open(VAULT);
    edit_and_lock(&mut host, &session);
    check_tags();
    check_xc_fields(&client, VAULT, path, EDITED);
}

#[test]
fn kdbx_31_migrates_to_41_and_interoperates_with_keepassxc() {
    let client = KeePassXc::require();
    let attachment_bytes = b"synthetic legacy attachment payload for kdbx 3.1 interop";
    let custom_secret = "synthetic custom protected value";
    let source_vault = Vault {
        file: "legacy-31.kdbx",
        ..VAULT
    };
    let migrated_vault = Vault {
        file: "migrated-41.kdbx",
        ..VAULT
    };

    let source_bytes = kdbx3::build_kdbx31(source_vault.password, |header_hash, salsa| {
        // Document order for Salsa20: Meta/Binaries Protected="True" first, then Entry protected strings.
        let att_enc = salsa.encrypt_b64(attachment_bytes);
        let pw_enc = salsa.encrypt_b64(INITIAL.1.as_bytes());
        let custom_enc = salsa.encrypt_b64(custom_secret.as_bytes());
        format!(
            concat!(
                "<?xml version=\"1.0\" encoding=\"utf-8\" standalone=\"yes\"?>",
                "<KeePassFile><Meta>",
                "<Generator>SyntheticKdbx31</Generator>",
                "<HeaderHash>{header_hash}</HeaderHash>",
                "<DatabaseName>Legacy Interop</DatabaseName>",
                "<RecycleBinEnabled>True</RecycleBinEnabled>",
                "<HistoryMaxItems>10</HistoryMaxItems>",
                "<HistoryMaxSize>6291456</HistoryMaxSize>",
                "<Binaries><Binary ID=\"0\" Protected=\"True\">{att_enc}</Binary></Binaries>",
                "</Meta><Root><Group>",
                "<UUID>AgICAgICAgICAgICAgICAg==</UUID>",
                "<Name>Root</Name>",
                "<Entry>",
                "<UUID>AQEBAQEBAQEBAQEBAQEBAQ==</UUID>",
                "<String><Key>Title</Key><Value>{entry}</Value></String>",
                "<String><Key>UserName</Key><Value>{user}</Value></String>",
                "<String><Key>Password</Key><Value Protected=\"True\">{pw_enc}</Value></String>",
                "<String><Key>SecretNote</Key><Value Protected=\"True\">{custom_enc}</Value></String>",
                "<Tags>legacy;interop</Tags>",
                "<Binary><Key>note.txt</Key><Value Ref=\"0\"/></Binary>",
                "</Entry>",
                "</Group></Root></KeePassFile>",
            ),
            header_hash = header_hash,
            att_enc = att_enc,
            entry = ENTRY,
            user = INITIAL.0,
            pw_enc = pw_enc,
            custom_enc = custom_enc,
        )
    });
    client.write(source_vault.file, &source_bytes);

    // Real KeePassXC must read the KDBX 3.1 source before migration.
    check_xc_fields(&client, source_vault, ENTRY, INITIAL);
    client.check_fields(source_vault, ENTRY, &[("SecretNote", custom_secret)]);
    client.check_attachment(source_vault, ENTRY, "note.txt", attachment_bytes);

    // Migrate 3.1 -> 4.1 via Keeva's migration engine (exports new bytes; source untouched).
    let migrated = migrate_with_password(
        &source_bytes,
        source_vault.password,
        &MigrationOptions::default(),
    )
    .expect("migrate KDBX 3.1 -> 4.1");
    assert_eq!(migrated.report.from, KdbxVersion::V3_1);
    assert_eq!(migrated.report.to, KdbxVersion::V4_1);
    assert_eq!(migrated.report.kdf_before, KdfKind::AesKdf);
    assert_eq!(migrated.report.kdf_after, KdfKind::Argon2id);
    assert_eq!(
        migrated.report.inner_cipher_before,
        InnerCipherKind::Salsa20
    );
    assert_eq!(
        migrated.report.inner_cipher_after,
        InnerCipherKind::ChaCha20
    );
    assert_eq!(migrated.report.header_hash_verified, Some(true));
    assert_eq!(migrated.report.entries, 1);
    assert_eq!(migrated.report.attachments, 1);

    client.write(migrated_vault.file, &migrated.bytes);
    assert_eq!(inspect_header(&migrated.bytes), Ok(1));
    assert_eq!(inspect_kdf(&migrated.bytes), Ok(KdfKind::Argon2id));

    // Real KeePassXC verifies every migrated field and attachment on the new KDBX 4.1 file.
    check_xc_fields(&client, migrated_vault, ENTRY, INITIAL);
    client.check_fields(migrated_vault, ENTRY, &[("SecretNote", custom_secret)]);
    client.check_attachment(migrated_vault, ENTRY, "note.txt", attachment_bytes);

    // Keeva opens, edits, and saves the migrated KDBX 4.1 vault; then KeePassXC edits and Keeva reads back.
    let mut host = TempVaultHost::new(&client);
    let session = host.open(migrated_vault);
    edit_and_lock(&mut host, &session);
    xc_edit_and_reopen(&client, migrated_vault);
    client.check_attachment(migrated_vault, ENTRY, "note.txt", attachment_bytes);
}

#[test]
fn kdbx_40_migrates_to_41_with_argon2id_and_interoperates_with_keepassxc() {
    let client = KeePassXc::require();
    let source_vault = Vault {
        file: "legacy-40.kdbx",
        ..VAULT
    };
    let migrated_vault = Vault {
        file: "upgraded-41.kdbx",
        ..VAULT
    };

    let mut db = Database::new();
    db.config.version = DatabaseVersion::KDB4(0);
    db.config.kdf_config = KdfConfig::Aes { rounds: 1000 };
    {
        let mut root = db.root_mut();
        let mut entry = root.add_entry();
        entry.set_unprotected(fields::TITLE, ENTRY);
        entry.set_unprotected(fields::USERNAME, INITIAL.0);
        entry.set_protected(fields::PASSWORD, INITIAL.1);
    }
    let mut source_bytes = Zeroizing::new(Vec::new());
    db.save(&mut *source_bytes, database_key(&client, source_vault))
        .expect("encode KDBX 4.0");
    client.write(source_vault.file, &source_bytes);
    assert_eq!(inspect_header(&source_bytes), Ok(0));
    assert_eq!(inspect_kdf(&source_bytes), Ok(KdfKind::AesKdf));
    check_xc_fields(&client, source_vault, ENTRY, INITIAL);

    let options = MigrationOptions {
        target: KdbxVersion::V4_1,
        kdf_policy: KdfUpgradePolicy::AlwaysRecommendedArgon2id,
    };
    let migrated = migrate_with_password(&source_bytes, source_vault.password, &options)
        .expect("migrate KDBX 4.0 -> 4.1");
    assert_eq!(migrated.report.from, KdbxVersion::V4_0);
    assert_eq!(migrated.report.to, KdbxVersion::V4_1);
    assert_eq!(migrated.report.kdf_before, KdfKind::AesKdf);
    assert_eq!(migrated.report.kdf_after, KdfKind::Argon2id);

    client.write(migrated_vault.file, &migrated.bytes);
    assert_eq!(inspect_header(&migrated.bytes), Ok(1));
    assert_eq!(inspect_kdf(&migrated.bytes), Ok(KdfKind::Argon2id));
    check_xc_fields(&client, migrated_vault, ENTRY, INITIAL);

    let mut host = TempVaultHost::new(&client);
    let session = host.open(migrated_vault);
    edit_and_lock(&mut host, &session);
    xc_edit_and_reopen(&client, migrated_vault);
}
