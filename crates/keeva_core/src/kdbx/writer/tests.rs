use super::*;
use hmac::{Hmac, KeyInit, Mac};
use keepass::{
    config::{DatabaseVersion, KdfConfig},
    db::{CustomDataItem, CustomDataValue, Times, Value, fields},
};
use sha2::Sha512;
use zeroize::Zeroizing;

pub(super) const PASSWORD: &str = "synthetic candidate password";

pub(super) fn digest() -> [u8; 32] {
    Sha256::digest(PASSWORD.as_bytes()).into()
}

pub(super) fn save(database: &Database, key: DatabaseKey) -> Vec<u8> {
    let mut encrypted = Vec::new();
    database.save(&mut encrypted, key).unwrap();
    encrypted
}

#[test]
fn candidate_keeps_version_and_applies_edit_with_the_original_factors() {
    for minor in [0, 1] {
        let mut source = Database::new();
        source.config.version = DatabaseVersion::KDB4(minor);
        source.config.kdf_config = KdfConfig::Aes { rounds: 10 };
        source.meta.database_name = Some("synthetic source".to_owned());
        let encrypted = save(&source, DatabaseKey::new().with_password(PASSWORD));

        let certified = CertifiedSource::open(&encrypted, &digest(), None).unwrap();
        let candidate = certified
            .prepare(|database| {
                database.meta.database_description = Some("synthetic edit".to_owned());
                Ok(())
            })
            .unwrap();
        let read_back = super::super::read(candidate.encrypted_bytes(), PASSWORD).unwrap();
        source.meta.database_description = Some("synthetic edit".to_owned());
        assert!(read_back == source);
        assert_eq!(candidate.source_sha256(), &Sha256::digest(&encrypted)[..]);
    }
}

#[test]
fn compound_factors_and_rich_metadata_survive_an_entry_edit() {
    for minor in [0, 1] {
        let mut source = Database::new();
        source.config.version = DatabaseVersion::KDB4(minor);
        source.config.kdf_config = KdfConfig::Aes { rounds: 10 };
        let canonical = super::super::canonical_keyfile(&[42; 32]).unwrap();
        let key = key_with_factors(&digest(), Some(&canonical)).unwrap();
        let timestamp = Times::epoch();
        source.meta.database_name_changed = Some(timestamp);
        source.meta.generator = Some("synthetic independent writer".to_owned());
        source.meta.history_max_items = Some(7);
        source.meta.custom_data.insert(
            "example.extension".to_owned(),
            CustomDataItem {
                value: Some(CustomDataValue::String("opaque data".to_owned())),
                last_modification_time: (minor == 1).then_some(timestamp),
            },
        );
        source
            .deleted_objects
            .insert(uuid::Uuid::new_v4(), Some(timestamp));
        let entry_id = {
            let mut root = source.root_mut();
            let mut group = root.add_group();
            group.name = "synthetic group".to_owned();
            if minor == 1 {
                group.tags.push("synthetic group tag".to_owned());
            }
            let mut entry = group.add_entry();
            entry
                .set_icon_custom_new(vec![1, 2, 3])
                .last_modification_time = (minor == 1).then_some(timestamp);
            entry.set_unprotected(fields::TITLE, "synthetic title");
            entry.set_protected(fields::PASSWORD, "synthetic protected value");
            entry.set_protected("otp", "synthetic otp");
            entry.add_attachment("sample.txt", Value::protected(vec![4, 5, 6]));
            let previous = (*entry).clone();
            entry.history.get_or_insert_default().append_entry(previous);
            entry.id()
        };
        let encrypted = save(&source, key.clone());
        let mut expected = super::super::read_with_key(&encrypted, key.clone()).unwrap();
        assert!(expected.meta == source.meta);
        assert!(expected.deleted_objects == source.deleted_objects);
        let baseline = expected.entry(entry_id).unwrap();
        assert_eq!(baseline.history.as_ref().unwrap().get_entries().len(), 1);
        assert!(baseline.attachments_named().any(|(name, attachment)| {
            name == "sample.txt" && attachment.data == Value::protected(vec![4, 5, 6])
        }));
        assert!(baseline.fields[fields::PASSWORD].is_protected());
        assert!(baseline.fields["otp"].is_protected());
        assert_eq!(
            CertifiedSource::open(&encrypted, &digest(), None).err(),
            Some(WriteError::Read(ReadError::WrongPassword))
        );
        let certified = CertifiedSource::open(&encrypted, &digest(), Some(&canonical)).unwrap();
        let candidate = certified
            .prepare(|database| {
                database
                    .entry_mut(entry_id)
                    .unwrap()
                    .set_unprotected(fields::TITLE, "synthetic revised title");
                Ok(())
            })
            .unwrap();
        expected
            .entry_mut(entry_id)
            .unwrap()
            .set_unprotected(fields::TITLE, "synthetic revised title");
        let read_back = super::super::read_with_key(candidate.encrypted_bytes(), key).unwrap();
        assert!(read_back == expected);
        assert!(
            super::super::read(candidate.encrypted_bytes(), PASSWORD)
                .is_err_and(|error| error == ReadError::WrongPassword)
        );
    }
}

#[test]
fn candidate_preserves_dangling_navigation_ids_but_rejects_dangling_recycle_id() {
    let dangling = uuid::Uuid::from_u128(0x96);
    let mut source = Database::new();
    source.config.kdf_config = KdfConfig::Aes { rounds: 10 };
    source.meta.last_selected_group = Some(dangling);
    source.meta.last_top_visible_group = Some(dangling);
    let encrypted = save(&source, DatabaseKey::new().with_password(PASSWORD));
    let candidate = CertifiedSource::open(&encrypted, &digest(), None)
        .unwrap()
        .prepare(|database| {
            database.meta.database_description = Some("synthetic edit".to_owned());
            Ok(())
        })
        .unwrap();
    let output = super::super::read(candidate.encrypted_bytes(), PASSWORD).unwrap();
    assert_eq!(output.meta.last_selected_group, Some(dangling));
    assert_eq!(output.meta.last_top_visible_group, Some(dangling));

    source.meta.recyclebin_uuid = Some(dangling);
    let encrypted = save(&source, DatabaseKey::new().with_password(PASSWORD));
    assert_eq!(
        CertifiedSource::open(&encrypted, &digest(), None).err(),
        Some(WriteError::Restricted(
            WriteRestriction::UnresolvedReferences
        ))
    );
}

#[test]
fn changed_format_is_refused() {
    let mut source = Database::new();
    source.config.kdf_config = KdfConfig::Aes { rounds: 10 };
    let encrypted = save(&source, DatabaseKey::new().with_password(PASSWORD));
    let source = CertifiedSource::open(&encrypted, &digest(), None).unwrap();
    let result = source.prepare(|edited| {
        edited.config.kdf_config = KdfConfig::Aes { rounds: 11 };
        Ok(())
    });
    assert_eq!(result.err(), Some(WriteError::SourceChanged));
}

#[test]
fn sparse_attachment_ids_keep_current_and_historical_bytes() {
    let mut database = Database::new();
    database.config.kdf_config = KdfConfig::Aes { rounds: 10 };
    let removed = {
        let mut root = database.root_mut();
        let mut entry = root.add_entry();
        entry.add_attachment("first", Value::protected(vec![1]));
        entry.add_attachment("second", Value::protected(vec![2]));
        entry.id()
    };
    let surviving = {
        let mut root = database.root_mut();
        let mut entry = root.add_entry();
        entry.set_unprotected(fields::TITLE, "synthetic surviving entry");
        entry.add_attachment("same.txt", Value::unprotected(vec![3]));
        entry.id()
    };
    let original = save(&database, DatabaseKey::new().with_password(PASSWORD));
    let source = CertifiedSource::open(&original, &digest(), None).unwrap();
    let candidate = source
        .prepare(|edited| {
            assert!(edited.delete_entry_permanently(removed));
            let mut surviving_entry = edited.entry_mut(surviving).unwrap();
            let previous = (*surviving_entry).clone();
            surviving_entry
                .history
                .get_or_insert_default()
                .append_entry(previous);
            assert!(edited.edit_entry_attachments_without_history(
                surviving,
                &["same.txt"],
                &[("same.txt", &[4])],
            ));
            Ok(())
        })
        .unwrap();
    let reopened = super::super::read(candidate.encrypted_bytes(), PASSWORD).unwrap();
    assert!(reopened.entry(removed).is_none());
    let current = reopened.entry(surviving).unwrap();
    let historic = current.historical(0).unwrap();
    assert!(
        current.attachments_named().any(|(name, binary)| {
            name == "same.txt" && binary.data == Value::protected(vec![4])
        })
    );
    assert!(historic.attachments_named().any(|(name, binary)| {
        name == "same.txt" && binary.data == Value::unprotected(vec![3])
    }));
}

#[test]
fn authenticated_unmodeled_header_is_readable_but_cannot_produce_a_candidate() {
    let mut source = Database::new();
    source.config.kdf_config = KdfConfig::Argon2id {
        iterations: 1,
        memory: 8 * 1024,
        parallelism: 1,
        version: argon2::Version::V0x13,
    };
    let original = save(&source, DatabaseKey::new().with_password(PASSWORD));
    let mut master_seed = &[][..];
    let mut salt = &[][..];
    let mut offset = 12;
    loop {
        let size = u32::from_le_bytes(original[offset + 1..offset + 5].try_into().unwrap());
        let next = offset + 5 + size as usize;
        let value = &original[offset + 5..next];
        match original[offset] {
            0 => break,
            4 => master_seed = value,
            11 => salt = dictionary_value(value, b"S"),
            _ => {}
        }
        offset = next;
    }
    let mut header = original[..offset].to_vec();
    header.extend_from_slice(&[1, 4, 0, 0, 0]);
    header.extend_from_slice(b"note");
    let footer = offset
        + 5
        + u32::from_le_bytes(original[offset + 1..offset + 5].try_into().unwrap()) as usize;
    header.extend_from_slice(&original[offset..footer]);
    let composite = Zeroizing::new(Sha256::digest(digest()).to_vec());
    let transformed = {
        let params = argon2::Params::new(8, 1, 1, Some(32)).unwrap();
        let mut blocks = vec![argon2::Block::default(); params.block_count()];
        let mut out = Zeroizing::new([0_u8; 32]);
        argon2::Argon2::new(argon2::Algorithm::Argon2id, argon2::Version::V0x13, params)
            .hash_password_into_with_memory(&composite, salt, &mut *out, &mut blocks)
            .unwrap();
        out
    };
    // The payload stays authenticated under the original block key.
    // Only the outer header digest and HMAC cover the added comment.
    let mut block_key = Sha512::new();
    block_key.update(master_seed);
    block_key.update(*transformed);
    block_key.update([1]);
    let mut header_key = Sha512::new();
    header_key.update(u64::MAX.to_le_bytes());
    header_key.update(block_key.finalize());
    let mut mac = Hmac::<Sha256>::new_from_slice(&header_key.finalize()).unwrap();
    mac.update(&header);
    header.extend(Sha256::digest(&header));
    header.extend(mac.finalize().into_bytes());
    header.extend_from_slice(&original[footer + 64..]);

    assert!(super::super::read(&header, PASSWORD).is_ok());
    assert_eq!(
        CertifiedSource::open(&header, &digest(), None).err(),
        Some(WriteError::Restricted(WriteRestriction::UnmodeledData))
    );
}

fn dictionary_value<'a>(data: &'a [u8], wanted: &[u8]) -> &'a [u8] {
    let mut rest = &data[2..];
    while rest[0] != 0 {
        let (name, next) = size_prefixed(&rest[1..]);
        let (value, next_pair) = size_prefixed(next);
        if name == wanted {
            return value;
        }
        rest = next_pair;
    }
    panic!("synthetic KDF parameter missing");
}

fn size_prefixed(data: &[u8]) -> (&[u8], &[u8]) {
    let length = u32::from_le_bytes(data[..4].try_into().unwrap()) as usize;
    data[4..].split_at(length)
}

#[test]
fn candidate_does_not_retain_cloned_verified_database() {
    let mut source = Database::new();
    source.config.version = DatabaseVersion::KDB4(1);
    source.config.kdf_config = KdfConfig::Aes { rounds: 10 };
    source.meta.database_name = Some("synthetic source".to_owned());
    let encrypted = save(&source, DatabaseKey::new().with_password(PASSWORD));

    let certified = CertifiedSource::open(&encrypted, &digest(), None).unwrap();
    let candidate = certified
        .prepare(|database| {
            database.meta.database_description = Some("synthetic edit".to_owned());
            Ok(())
        })
        .unwrap();
    let read_back = super::super::read(candidate.encrypted_bytes(), PASSWORD).unwrap();
    assert_eq!(
        read_back.meta.database_description.as_deref(),
        Some("synthetic edit")
    );
}

#[test]
fn prepare_enforces_protocol_history_limit() {
    let mut source = Database::new();
    source.config.version = DatabaseVersion::KDB4(1);
    source.config.kdf_config = KdfConfig::Aes { rounds: 10 };
    source.meta.database_name = Some("synthetic limit source".to_owned());
    let entry_id = source.root_mut().add_entry().id();
    let encrypted = save(&source, DatabaseKey::new().with_password(PASSWORD));

    let rejected = CertifiedSource::open(&encrypted, &digest(), None)
        .unwrap()
        .prepare(|database| {
            let snapshot = database.entry(entry_id).unwrap().to_owned();
            let mut entry = database.entry_mut(entry_id).unwrap();
            let history = entry.history.get_or_insert_default();
            for _ in 0..=super::super::MAX_HISTORY_PER_ENTRY {
                history.append_entry(snapshot.clone());
            }
            Ok(())
        });
    assert_eq!(rejected.err(), Some(WriteError::ResourceLimit));
}

fn outer_end_of_header(data: &[u8]) -> &[u8] {
    let mut offset = 12;
    loop {
        let kind = data[offset];
        let size = u32::from_le_bytes(data[offset + 1..offset + 5].try_into().unwrap()) as usize;
        let value = &data[offset + 5..offset + 5 + size];
        if kind == 0 {
            return value;
        }
        offset += 5 + size;
    }
}

#[test]
fn non_standard_end_of_header_opens_and_saves_with_standard_marker() {
    use keepass::config::{CompressionConfig, OuterCipherConfig};

    let mut source = Database::new();
    source.config.version = DatabaseVersion::KDB4(0);
    source.config.outer_cipher_config = OuterCipherConfig::AES256;
    source.config.compression_config = CompressionConfig::GZip;
    source.config.kdf_config = KdfConfig::Argon2 {
        iterations: 2,
        memory: 1024 * 1024,
        parallelism: 1,
        version: argon2::Version::V0x13,
    };
    {
        let mut root = source.root_mut();
        let mut entry = root.add_entry();
        entry.set_unprotected(fields::TITLE, "Synthetic entry");
        entry.set_protected(fields::PASSWORD, "SYNTHETIC_SECRET");
    }
    let original = save(&source, DatabaseKey::new().with_password(PASSWORD));

    let mut master_seed = &[][..];
    let mut salt = &[][..];
    let mut offset = 12;
    loop {
        let size = u32::from_le_bytes(original[offset + 1..offset + 5].try_into().unwrap());
        let next = offset + 5 + size as usize;
        let value = &original[offset + 5..next];
        match original[offset] {
            0 => break,
            4 => master_seed = value,
            11 => salt = dictionary_value(value, b"S"),
            _ => {}
        }
        offset = next;
    }
    let old_end_len = u32::from_le_bytes(original[offset + 1..offset + 5].try_into().unwrap());
    let footer = offset + 5 + old_end_len as usize;

    let non_standard = [0x00, 0xd0, 0xad, 0x0a];
    let mut rewritten = original[..offset].to_vec();
    rewritten.push(0);
    rewritten.extend_from_slice(&(non_standard.len() as u32).to_le_bytes());
    rewritten.extend_from_slice(&non_standard);

    let composite = Zeroizing::new(Sha256::digest(digest()).to_vec());
    let transformed = {
        let params = argon2::Params::new(1024, 2, 1, Some(32)).unwrap();
        let mut blocks = vec![argon2::Block::default(); params.block_count()];
        let mut out = Zeroizing::new([0_u8; 32]);
        argon2::Argon2::new(argon2::Algorithm::Argon2d, argon2::Version::V0x13, params)
            .hash_password_into_with_memory(&composite, salt, &mut *out, &mut blocks)
            .unwrap();
        out
    };
    let mut block_key = Sha512::new();
    block_key.update(master_seed);
    block_key.update(*transformed);
    block_key.update([1]);
    let mut header_key = Sha512::new();
    header_key.update(u64::MAX.to_le_bytes());
    header_key.update(block_key.finalize());
    let mut mac = Hmac::<Sha256>::new_from_slice(&header_key.finalize()).unwrap();
    mac.update(&rewritten);
    rewritten.extend(Sha256::digest(&rewritten));
    rewritten.extend(mac.finalize().into_bytes());
    rewritten.extend_from_slice(&original[footer + 64..]);

    assert_eq!(outer_end_of_header(&rewritten), &non_standard);
    assert_eq!(super::super::inspect_header(&rewritten), Ok(0));
    assert_eq!(
        super::super::inspect_kdf(&rewritten),
        Ok(super::super::KdfKind::Argon2d)
    );
    let opened = super::super::read(&rewritten, PASSWORD).unwrap();
    assert_eq!(
        opened
            .root()
            .entry_by_name("Synthetic entry")
            .unwrap()
            .get_password(),
        Some("SYNTHETIC_SECRET")
    );

    let candidate = CertifiedSource::open(&rewritten, &digest(), None)
        .unwrap()
        .prepare(|database| {
            database.meta.database_description = Some("synthetic resave".to_owned());
            Ok(())
        })
        .unwrap();
    assert_eq!(
        outer_end_of_header(candidate.encrypted_bytes()),
        &[0x0d, 0x0a, 0x0d, 0x0a]
    );
    let resaved = super::super::read(candidate.encrypted_bytes(), PASSWORD).unwrap();
    assert_eq!(
        resaved.meta.database_description.as_deref(),
        Some("synthetic resave")
    );
    assert_eq!(
        resaved
            .root()
            .entry_by_name("Synthetic entry")
            .unwrap()
            .get_password(),
        Some("SYNTHETIC_SECRET")
    );
}

fn chacha20_apply(key: &[u8; 32], nonce: &[u8; 12], data: &[u8]) -> Vec<u8> {
    fn quarter_round(s: &mut [u32; 16], a: usize, b: usize, c: usize, d: usize) {
        s[a] = s[a].wrapping_add(s[b]);
        s[d] = (s[d] ^ s[a]).rotate_left(16);
        s[c] = s[c].wrapping_add(s[d]);
        s[b] = (s[b] ^ s[c]).rotate_left(12);
        s[a] = s[a].wrapping_add(s[b]);
        s[d] = (s[d] ^ s[a]).rotate_left(8);
        s[c] = s[c].wrapping_add(s[d]);
        s[b] = (s[b] ^ s[c]).rotate_left(7);
    }

    let mut base = [0u32; 16];
    base[0..4].copy_from_slice(&[0x6170_7865, 0x3320_646e, 0x7962_2d32, 0x6b20_6574]);
    for i in 0..8 {
        base[4 + i] = u32::from_le_bytes(key[i * 4..(i + 1) * 4].try_into().unwrap());
    }
    for i in 0..3 {
        base[13 + i] = u32::from_le_bytes(nonce[i * 4..(i + 1) * 4].try_into().unwrap());
    }

    let mut out = Vec::with_capacity(data.len());
    for (block_idx, chunk) in data.chunks(64).enumerate() {
        let mut init = base;
        init[12] = u32::try_from(block_idx).unwrap();
        let mut work = init;
        for _ in 0..10 {
            quarter_round(&mut work, 0, 4, 8, 12);
            quarter_round(&mut work, 1, 5, 9, 13);
            quarter_round(&mut work, 2, 6, 10, 14);
            quarter_round(&mut work, 3, 7, 11, 15);
            quarter_round(&mut work, 0, 5, 10, 15);
            quarter_round(&mut work, 1, 6, 11, 12);
            quarter_round(&mut work, 2, 7, 8, 13);
            quarter_round(&mut work, 3, 4, 9, 14);
        }
        let mut stream = [0u8; 64];
        for i in 0..16 {
            let word = work[i].wrapping_add(init[i]).to_le_bytes();
            stream[i * 4..(i + 1) * 4].copy_from_slice(&word);
        }
        for (byte, mask) in chunk.iter().zip(stream.iter()) {
            out.push(byte ^ mask);
        }
    }
    out
}

fn kdbx4_argon2d_keys(data: &[u8]) -> ([u8; 32], [u8; 12], [u8; 64], usize, usize) {
    let mut master_seed = &[][..];
    let mut outer_iv = &[][..];
    let mut salt = &[][..];
    let mut offset = 12;
    loop {
        let size = u32::from_le_bytes(data[offset + 1..offset + 5].try_into().unwrap()) as usize;
        let next = offset + 5 + size;
        let value = &data[offset + 5..next];
        match data[offset] {
            0 => {
                let composite = Zeroizing::new(Sha256::digest(digest()).to_vec());
                let params = argon2::Params::new(1024, 2, 1, Some(32)).unwrap();
                let mut blocks = vec![argon2::Block::default(); params.block_count()];
                let mut transformed = Zeroizing::new([0_u8; 32]);
                argon2::Argon2::new(argon2::Algorithm::Argon2d, argon2::Version::V0x13, params)
                    .hash_password_into_with_memory(
                        &composite,
                        salt,
                        &mut *transformed,
                        &mut blocks,
                    )
                    .unwrap();
                let mut master_hash = Sha256::new();
                master_hash.update(master_seed);
                master_hash.update(*transformed);
                let master_key: [u8; 32] = master_hash.finalize().into();

                let mut hmac_hash = Sha512::new();
                hmac_hash.update(master_seed);
                hmac_hash.update(*transformed);
                hmac_hash.update([1]);
                let hmac_key: [u8; 64] = hmac_hash.finalize().into();

                return (
                    master_key,
                    outer_iv.try_into().unwrap(),
                    hmac_key,
                    offset,
                    next,
                );
            }
            4 => master_seed = value,
            7 => outer_iv = value,
            11 => salt = dictionary_value(value, b"S"),
            _ => {}
        }
        offset = next;
    }
}

fn decrypt_uncompressed_chacha20_payload(data: &[u8]) -> Vec<u8> {
    let (master_key, outer_iv, _, _, footer) = kdbx4_argon2d_keys(data);
    let mut stream = &data[footer + 64..];
    let mut ciphertext = Vec::new();
    loop {
        let size = u32::from_le_bytes(stream[32..36].try_into().unwrap()) as usize;
        stream = &stream[36..];
        if size == 0 {
            break;
        }
        ciphertext.extend_from_slice(&stream[..size]);
        stream = &stream[size..];
    }
    chacha20_apply(&master_key, &outer_iv, &ciphertext)
}

fn inner_end_of_header(payload: &[u8]) -> (usize, &[u8], usize) {
    let mut offset = 0;
    loop {
        let kind = payload[offset];
        let size = u32::from_le_bytes(payload[offset + 1..offset + 5].try_into().unwrap()) as usize;
        let next = offset + 5 + size;
        if kind == 0 {
            return (offset, &payload[offset + 5..next], next);
        }
        offset = next;
    }
}

#[test]
fn non_standard_outer_and_inner_end_of_header_open_and_save_with_standard_markers() {
    use keepass::config::{CompressionConfig, OuterCipherConfig};

    let mut source = Database::new();
    source.config.version = DatabaseVersion::KDB4(0);
    source.config.outer_cipher_config = OuterCipherConfig::ChaCha20;
    source.config.compression_config = CompressionConfig::None;
    source.config.kdf_config = KdfConfig::Argon2 {
        iterations: 2,
        memory: 1024 * 1024,
        parallelism: 1,
        version: argon2::Version::V0x13,
    };
    {
        let mut root = source.root_mut();
        let mut entry = root.add_entry();
        entry.set_unprotected(fields::TITLE, "Synthetic dual marker entry");
        entry.set_protected(fields::PASSWORD, "SYNTHETIC_DUAL_SECRET");
    }
    let original = save(&source, DatabaseKey::new().with_password(PASSWORD));
    let (master_key, outer_iv, hmac_key, outer_end_offset, _) = kdbx4_argon2d_keys(&original);
    let original_payload = decrypt_uncompressed_chacha20_payload(&original);
    let (inner_end_offset, original_inner_marker, xml_start) =
        inner_end_of_header(&original_payload);
    assert!(original_inner_marker.is_empty());

    let non_standard_outer = [0x00, 0xd0, 0xad, 0x0a];
    let non_standard_inner = [0x0d, 0x0a, 0x0d, 0x0a];

    let mut rewritten_payload = original_payload[..inner_end_offset].to_vec();
    rewritten_payload.push(0);
    rewritten_payload.extend_from_slice(&(non_standard_inner.len() as u32).to_le_bytes());
    rewritten_payload.extend_from_slice(&non_standard_inner);
    rewritten_payload.extend_from_slice(&original_payload[xml_start..]);
    let encrypted_payload = chacha20_apply(&master_key, &outer_iv, &rewritten_payload);

    let mut rewritten = original[..outer_end_offset].to_vec();
    rewritten.push(0);
    rewritten.extend_from_slice(&(non_standard_outer.len() as u32).to_le_bytes());
    rewritten.extend_from_slice(&non_standard_outer);

    let mut header_key = Sha512::new();
    header_key.update(u64::MAX.to_le_bytes());
    header_key.update(hmac_key);
    let mut header_mac = Hmac::<Sha256>::new_from_slice(&header_key.finalize()).unwrap();
    header_mac.update(&rewritten);
    rewritten.extend(Sha256::digest(&rewritten));
    rewritten.extend(header_mac.finalize().into_bytes());

    let append_hmac_block = |out: &mut Vec<u8>, index: u64, block: &[u8]| {
        let mut block_key = Sha512::new();
        block_key.update(index.to_le_bytes());
        block_key.update(hmac_key);
        let size_bytes = u32::try_from(block.len()).unwrap().to_le_bytes();
        let mut mac = Hmac::<Sha256>::new_from_slice(&block_key.finalize()).unwrap();
        mac.update(&index.to_le_bytes());
        mac.update(&size_bytes);
        mac.update(block);
        out.extend(mac.finalize().into_bytes());
        out.extend_from_slice(&size_bytes);
        out.extend_from_slice(block);
    };
    append_hmac_block(&mut rewritten, 0, &encrypted_payload);
    append_hmac_block(&mut rewritten, 1, &[]);

    assert_eq!(outer_end_of_header(&rewritten), &non_standard_outer);
    assert_eq!(
        inner_end_of_header(&decrypt_uncompressed_chacha20_payload(&rewritten)).1,
        &non_standard_inner
    );
    assert_eq!(super::super::inspect_header(&rewritten), Ok(0));
    assert_eq!(
        super::super::inspect_kdf(&rewritten),
        Ok(super::super::KdfKind::Argon2d)
    );

    let opened = super::super::read(&rewritten, PASSWORD).unwrap();
    assert_eq!(
        opened
            .root()
            .entry_by_name("Synthetic dual marker entry")
            .unwrap()
            .get_password(),
        Some("SYNTHETIC_DUAL_SECRET")
    );

    let candidate = CertifiedSource::open(&rewritten, &digest(), None)
        .unwrap()
        .prepare(|database| {
            database.meta.database_description = Some("synthetic dual resave".to_owned());
            Ok(())
        })
        .unwrap();
    assert_eq!(
        outer_end_of_header(candidate.encrypted_bytes()),
        &[0x0d, 0x0a, 0x0d, 0x0a]
    );
    let resaved_payload = decrypt_uncompressed_chacha20_payload(candidate.encrypted_bytes());
    assert!(inner_end_of_header(&resaved_payload).1.is_empty());

    let resaved = super::super::read(candidate.encrypted_bytes(), PASSWORD).unwrap();
    assert_eq!(
        resaved.meta.database_description.as_deref(),
        Some("synthetic dual resave")
    );
    assert_eq!(
        resaved
            .root()
            .entry_by_name("Synthetic dual marker entry")
            .unwrap()
            .get_password(),
        Some("SYNTHETIC_DUAL_SECRET")
    );
}
