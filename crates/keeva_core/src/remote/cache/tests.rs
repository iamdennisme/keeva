use std::sync::Arc;

use keeva_platform::{AppStorageWriteError, MemoryAppStorage};

use super::{
    CACHE_DIR, CacheMetadata, INDEX_KEY, RemoteCacheStore, sha256_hex, source_fingerprint,
};
use crate::remote::{RemoteError, RemoteVersion, VaultSource};

fn ciphertext_key(storage: &MemoryAppStorage) -> String {
    storage
        .list_dir(CACHE_DIR)
        .into_iter()
        .find(|key| key.ends_with(".kdbx"))
        .unwrap()
}

fn metadata(vault_id: &str, connection_id: &str) -> CacheMetadata {
    CacheMetadata {
        vault_id: vault_id.into(),
        source: VaultSource::WebDav {
            connection_id: connection_id.into(),
            remote_path: "/synthetic.kdbx".into(),
        },
        remote_version: Some(RemoteVersion("synthetic-version".into())),
        updated_at_ms: 42,
    }
}

#[test]
fn cached_version_metadata_requires_version_and_matching_ciphertext_file() {
    let storage = Arc::new(MemoryAppStorage::new());
    let cache = RemoteCacheStore::load(storage.clone());
    let mut metadata = metadata("synthetic-vault", "synthetic-connection");
    cache.put(&metadata, b"synthetic ciphertext").unwrap();
    let hint = cache
        .cached_version_meta(&metadata.vault_id, &metadata.source)
        .unwrap();
    assert_eq!(Some(hint.remote_version), metadata.remote_version);
    assert_eq!(hint.byte_len, b"synthetic ciphertext".len() as u64);
    let key = ciphertext_key(&storage);
    storage.seed_bytes(&key, b"short");
    assert!(
        cache
            .cached_version_meta(&metadata.vault_id, &metadata.source)
            .is_none()
    );
    keeva_platform::AppStorage::remove_file(&*storage, &key).unwrap();
    assert!(
        cache
            .cached_version_meta(&metadata.vault_id, &metadata.source)
            .is_none()
    );
    metadata.remote_version = None;
    cache.put(&metadata, b"synthetic ciphertext").unwrap();
    assert!(
        cache
            .cached_version_meta(&metadata.vault_id, &metadata.source)
            .is_none()
    );
}

#[test]
fn changed_source_identity_cannot_reuse_cached_ciphertext() {
    let storage = Arc::new(MemoryAppStorage::new());
    let cache = RemoteCacheStore::load(storage);
    let metadata = metadata("synthetic-vault", "synthetic-connection");
    cache.put(&metadata, b"synthetic ciphertext").unwrap();
    for source in [
        VaultSource::WebDav {
            connection_id: "synthetic-connection".into(),
            remote_path: "/changed.kdbx".into(),
        },
        VaultSource::WebDav {
            connection_id: "changed-connection".into(),
            remote_path: "/synthetic.kdbx".into(),
        },
        VaultSource::Dropbox {
            connection_id: "synthetic-connection".into(),
            file_id: "synthetic-id".into(),
            path_display: "/synthetic.kdbx".into(),
        },
        VaultSource::Local {
            reference: "/synthetic.kdbx".into(),
        },
    ] {
        assert!(!cache.has_valid_entry(&metadata.vault_id, &source));
        assert!(cache.read_verified(&metadata.vault_id, &source).is_none());
    }
}

#[test]
fn dropbox_ciphertext_round_trips_without_persisting_source_paths() {
    let storage = Arc::new(MemoryAppStorage::new());
    let mut metadata = metadata("synthetic-dropbox-vault", "synthetic-connection");
    metadata.source = VaultSource::Dropbox {
        connection_id: "synthetic-connection".into(),
        file_id: "synthetic-sensitive-file-id".into(),
        path_display: "/synthetic-sensitive-path.kdbx".into(),
    };
    let cache = RemoteCacheStore::load(storage.clone());
    cache.put(&metadata, b"synthetic ciphertext").unwrap();
    let reloaded = RemoteCacheStore::load(storage.clone());
    assert!(
        reloaded
            .read_verified(&metadata.vault_id, &metadata.source)
            .is_some()
    );
    let index = String::from_utf8(storage.read_raw(INDEX_KEY).unwrap()).unwrap();
    assert!(!index.contains("synthetic-sensitive-file-id"));
    assert!(!index.contains("synthetic-sensitive-path"));
    assert!(!index.contains("synthetic ciphertext"));
}

#[test]
fn invalid_index_schema_and_entries_fail_closed() {
    for corruption in [
        "version",
        "unknown_index_field",
        "unknown_entry_field",
        "duplicate",
        "traversal",
        "empty_connection",
        "invalid_hash",
        "invalid_fingerprint",
        "invalid_size",
        "empty_version",
    ] {
        let storage = Arc::new(MemoryAppStorage::new());
        let cache = RemoteCacheStore::load(storage.clone());
        let metadata = metadata("synthetic-vault", "synthetic-connection");
        cache.put(&metadata, b"synthetic ciphertext").unwrap();
        let mut index: serde_json::Value =
            serde_json::from_slice(&storage.read_raw(INDEX_KEY).unwrap()).unwrap();
        match corruption {
            "version" => index["version"] = 2.into(),
            "unknown_index_field" => index["unexpected"] = true.into(),
            "unknown_entry_field" => index["entries"][0]["unexpected"] = true.into(),
            "duplicate" => {
                let duplicate = index["entries"][0].clone();
                index["entries"].as_array_mut().unwrap().push(duplicate);
            }
            "traversal" => index["entries"][0]["file_name"] = "../../synthetic-outside.kdbx".into(),
            "empty_connection" => index["entries"][0]["connection_id"] = "".into(),
            "invalid_hash" => index["entries"][0]["sha256_hex"] = "not-a-hash".into(),
            "invalid_fingerprint" => {
                index["entries"][0]["source_fingerprint"] = "not-a-hash".into()
            }
            "invalid_size" => index["entries"][0]["byte_len"] = (32 * 1024 * 1024 + 1_u64).into(),
            "empty_version" => index["entries"][0]["remote_version"] = "".into(),
            _ => unreachable!(),
        }
        let corrupt_bytes = serde_json::to_vec(&index).unwrap();
        storage.seed_bytes(INDEX_KEY, corrupt_bytes.clone());
        let reloaded = RemoteCacheStore::load(storage.clone());
        assert!(
            !reloaded.has_valid_entry(&metadata.vault_id, &metadata.source),
            "{corruption}"
        );
        assert!(
            reloaded
                .read_verified(&metadata.vault_id, &metadata.source)
                .is_none(),
            "{corruption}"
        );
        assert_eq!(
            reloaded.put(&metadata, b"synthetic ciphertext"),
            Err(RemoteError::Storage),
            "{corruption}"
        );
        assert_eq!(
            reloaded.remove_vault(&metadata.vault_id),
            Err(RemoteError::Storage),
            "{corruption}"
        );
        assert_eq!(storage.read_raw(INDEX_KEY).unwrap(), corrupt_bytes);
    }
}

#[test]
fn oversized_index_is_not_read_or_replaced() {
    let storage = Arc::new(MemoryAppStorage::new());
    let cache = RemoteCacheStore::load(storage.clone());
    let metadata = metadata("synthetic-vault", "synthetic-connection");
    cache.put(&metadata, b"synthetic ciphertext").unwrap();
    storage.set_len(INDEX_KEY, 4 * 1024 * 1024 + 1);
    let reloaded = RemoteCacheStore::load(storage.clone());
    assert!(
        reloaded
            .read_verified(&metadata.vault_id, &metadata.source)
            .is_none()
    );
    assert_eq!(
        reloaded.put(&metadata, b"synthetic ciphertext"),
        Err(RemoteError::Storage)
    );
    assert_eq!(
        storage.read_raw(INDEX_KEY).unwrap().len(),
        4 * 1024 * 1024 + 1
    );
}

#[test]
fn oversized_metadata_cannot_replace_a_committed_entry() {
    let storage = Arc::new(MemoryAppStorage::new());
    let cache = RemoteCacheStore::load(storage);
    let mut metadata = metadata("synthetic-vault", "synthetic-connection");
    cache.put(&metadata, b"synthetic ciphertext").unwrap();
    metadata.remote_version = Some(RemoteVersion("x".repeat(4 * 1024 * 1024)));
    assert_eq!(
        cache.put(&metadata, b"synthetic replacement"),
        Err(RemoteError::Storage)
    );
    let cached = cache
        .read_verified(&metadata.vault_id, &metadata.source)
        .unwrap();
    assert_eq!(cached.bytes.as_slice(), b"synthetic ciphertext");
}

#[test]
fn oversized_and_truncated_ciphertext_are_unavailable() {
    for length in [1, 32 * 1024 * 1024 + 1] {
        let storage = Arc::new(MemoryAppStorage::new());
        let cache = RemoteCacheStore::load(storage.clone());
        let metadata = metadata("synthetic-vault", "synthetic-connection");
        cache.put(&metadata, b"synthetic ciphertext").unwrap();
        let key = ciphertext_key(&storage);
        storage.set_len(&key, length);
        assert!(!cache.has_valid_entry(&metadata.vault_id, &metadata.source));
        assert!(
            cache
                .read_verified(&metadata.vault_id, &metadata.source)
                .is_none()
        );
    }
}

#[test]
fn unsafe_dir_and_file_modes_fail_closed() {
    let storage = Arc::new(MemoryAppStorage::new());
    let cache = RemoteCacheStore::load(storage.clone());
    let metadata = metadata("synthetic-vault", "synthetic-connection");
    cache.put(&metadata, b"synthetic ciphertext").unwrap();
    let key = ciphertext_key(&storage);
    storage.set_file_mode(&key, 0o644);
    assert!(!cache.has_valid_entry(&metadata.vault_id, &metadata.source));
    assert!(
        cache
            .read_verified(&metadata.vault_id, &metadata.source)
            .is_none()
    );
    assert_eq!(
        cache.put(&metadata, b"synthetic replacement"),
        Err(RemoteError::Storage)
    );

    let storage_dir = Arc::new(MemoryAppStorage::new());
    storage_dir.set_dir_invalid(CACHE_DIR, true);
    let reloaded = RemoteCacheStore::load(storage_dir);
    assert!(!reloaded.has_valid_entry(&metadata.vault_id, &metadata.source));
    assert!(
        reloaded
            .read_verified(&metadata.vault_id, &metadata.source)
            .is_none()
    );
    assert_eq!(
        reloaded.put(&metadata, b"synthetic ciphertext"),
        Err(RemoteError::Storage)
    );
}

#[test]
fn vault_identifiers_cannot_escape_the_cache_directory() {
    let storage = Arc::new(MemoryAppStorage::new());
    let metadata = metadata("../../synthetic-outside.kdbx", "synthetic-connection");
    storage.seed_bytes("synthetic-outside.kdbx", b"synthetic sentinel");
    let cache = RemoteCacheStore::load(storage.clone());
    cache.put(&metadata, b"synthetic ciphertext").unwrap();
    let key = ciphertext_key(&storage);
    let name = key.rsplit('/').next().unwrap();
    assert_eq!(name.len(), 69);
    assert!(
        name[..64]
            .bytes()
            .all(|byte| byte.is_ascii_digit() || (b'a'..=b'f').contains(&byte))
    );
    assert!(
        cache
            .read_verified(&metadata.vault_id, &metadata.source)
            .is_some()
    );
    cache.remove_vault(&metadata.vault_id).unwrap();
    assert_eq!(
        storage.read_raw("synthetic-outside.kdbx").as_deref(),
        Some(b"synthetic sentinel".as_slice())
    );
}

#[test]
fn ciphertext_updates_replace_the_file_atomically() {
    let storage = Arc::new(MemoryAppStorage::new());
    let cache = RemoteCacheStore::load(storage.clone());
    let metadata = metadata("synthetic-vault", "synthetic-connection");
    cache.put(&metadata, b"synthetic ciphertext").unwrap();
    let old_key = ciphertext_key(&storage);
    cache.put(&metadata, b"synthetic replacement").unwrap();
    let new_key = ciphertext_key(&storage);
    assert_ne!(old_key, new_key);
    assert!(storage.read_raw(&old_key).is_none());
    assert_eq!(
        cache
            .read_verified(&metadata.vault_id, &metadata.source)
            .unwrap()
            .bytes
            .as_slice(),
        b"synthetic replacement"
    );
}

#[test]
fn failed_index_commit_preserves_cache_state() {
    let storage = Arc::new(MemoryAppStorage::new());
    let cache = RemoteCacheStore::load(storage.clone());
    let metadata = metadata("synthetic-vault", "synthetic-connection");
    cache.put(&metadata, b"synthetic ciphertext").unwrap();
    storage.set_file_is_dir(INDEX_KEY, true);
    assert_eq!(
        cache.put(&metadata, b"synthetic replacement"),
        Err(RemoteError::Storage)
    );
    assert_eq!(
        cache.remove_vault(&metadata.vault_id),
        Err(RemoteError::Storage)
    );
    assert!(cache.has_valid_entry(&metadata.vault_id, &metadata.source));
    assert_eq!(
        cache
            .read_verified(&metadata.vault_id, &metadata.source)
            .unwrap()
            .bytes
            .as_slice(),
        b"synthetic ciphertext"
    );
}

#[test]
fn cleanup_errors_are_reported_after_revocation_without_rollback() {
    let storage = Arc::new(MemoryAppStorage::new());
    let cache = RemoteCacheStore::load(storage.clone());
    let metadata = metadata("synthetic-vault", "synthetic-connection");
    cache.put(&metadata, b"synthetic ciphertext").unwrap();
    let key = ciphertext_key(&storage);
    storage.set_file_is_dir(&key, true);
    assert_eq!(
        cache.remove_vault(&metadata.vault_id),
        Err(RemoteError::Storage)
    );
    assert!(!cache.has_valid_entry(&metadata.vault_id, &metadata.source));
    let reloaded = RemoteCacheStore::load(storage);
    assert!(
        reloaded
            .read_verified(&metadata.vault_id, &metadata.source)
            .is_none()
    );
}

#[test]
fn missing_ciphertext_is_already_cleaned_up() {
    let storage = Arc::new(MemoryAppStorage::new());
    let cache = RemoteCacheStore::load(storage.clone());
    let metadata = metadata("synthetic-vault", "synthetic-connection");
    cache.put(&metadata, b"synthetic ciphertext").unwrap();
    let key = ciphertext_key(&storage);
    keeva_platform::AppStorage::remove_file(&*storage, &key).unwrap();
    cache.remove_vault(&metadata.vault_id).unwrap();
    assert!(!cache.has_valid_entry(&metadata.vault_id, &metadata.source));
}

#[test]
fn connection_cleanup_continues_after_a_file_delete_error() {
    let storage = Arc::new(MemoryAppStorage::new());
    let cache = RemoteCacheStore::load(storage.clone());
    let blocked = metadata("synthetic-blocked", "synthetic-target-connection");
    let cleaned = metadata("synthetic-cleaned", "synthetic-target-connection");
    let retained = metadata("synthetic-retained", "synthetic-other-connection");
    for metadata in [&blocked, &cleaned, &retained] {
        cache.put(metadata, b"synthetic ciphertext").unwrap();
    }
    let index: serde_json::Value =
        serde_json::from_slice(&storage.read_raw(INDEX_KEY).unwrap()).unwrap();
    let key_for = |vault_id: &str| {
        let entry = index["entries"]
            .as_array()
            .unwrap()
            .iter()
            .find(|entry| entry["vault_id"] == vault_id)
            .unwrap();
        format!("{CACHE_DIR}/{}", entry["file_name"].as_str().unwrap())
    };
    let blocked_key = key_for(&blocked.vault_id);
    let cleaned_key = key_for(&cleaned.vault_id);
    storage.set_file_is_dir(&blocked_key, true);
    assert_eq!(
        cache.remove_by_connection("synthetic-target-connection"),
        Err(RemoteError::Storage)
    );
    assert!(storage.read_raw(&cleaned_key).is_none());
    assert!(!cache.has_valid_entry(&blocked.vault_id, &blocked.source));
    assert!(!cache.has_valid_entry(&cleaned.vault_id, &cleaned.source));
    assert!(cache.has_valid_entry(&retained.vault_id, &retained.source));
    let reloaded = RemoteCacheStore::load(storage);
    assert!(
        reloaded
            .read_verified(&blocked.vault_id, &blocked.source)
            .is_none()
    );
    assert!(reloaded.has_valid_entry(&retained.vault_id, &retained.source));
}

#[test]
fn ciphertext_size_limit_is_inclusive_and_kdbx_agnostic() {
    let storage = Arc::new(MemoryAppStorage::new());
    let cache = RemoteCacheStore::load(storage.clone());
    let metadata = metadata("synthetic-vault", "synthetic-connection");
    let bytes = vec![1; 32 * 1024 * 1024];
    cache.put(&metadata, &bytes).unwrap();
    let reloaded = RemoteCacheStore::load(storage);
    assert_eq!(
        reloaded
            .read_verified(&metadata.vault_id, &metadata.source)
            .unwrap()
            .bytes
            .len(),
        32 * 1024 * 1024
    );
}

#[test]
fn empty_ciphertext_and_local_sources_are_not_cached() {
    let storage = Arc::new(MemoryAppStorage::new());
    let cache = RemoteCacheStore::load(storage);
    let mut metadata = metadata("synthetic-vault", "synthetic-connection");
    assert_eq!(cache.put(&metadata, b""), Err(RemoteError::Storage));
    metadata.source = VaultSource::Local {
        reference: "synthetic-local-reference".into(),
    };
    assert_eq!(
        cache.put(&metadata, b"synthetic ciphertext"),
        Err(RemoteError::Unsupported)
    );
    assert!(!cache.has_valid_entry(&metadata.vault_id, &metadata.source));
}

#[test]
fn cache_debug_does_not_disclose_identifiers_versions_or_ciphertext() {
    let storage = Arc::new(MemoryAppStorage::new());
    let cache = RemoteCacheStore::load(storage);
    let metadata = metadata(
        "synthetic-sensitive-vault",
        "synthetic-sensitive-connection",
    );
    cache.put(&metadata, b"synthetic ciphertext").unwrap();
    let cached = cache
        .read_verified(&metadata.vault_id, &metadata.source)
        .unwrap();
    let debug = format!("{metadata:?} {cached:?} {cache:?}");
    for sensitive in [
        "synthetic-sensitive-vault",
        "synthetic-sensitive-connection",
        "synthetic-version",
        "synthetic ciphertext",
    ] {
        assert!(!debug.contains(sensitive));
    }
}

#[test]
fn a_corrupt_index_is_not_overwritten_by_cache_mutations() {
    let storage = Arc::new(MemoryAppStorage::new());
    let cache = RemoteCacheStore::load(storage.clone());
    let metadata = metadata("synthetic-vault", "synthetic-connection");
    cache.put(&metadata, b"synthetic ciphertext").unwrap();
    storage.seed_bytes(INDEX_KEY, b"synthetic corrupt index");
    let reloaded = RemoteCacheStore::load(storage.clone());
    assert!(!reloaded.has_valid_entry(&metadata.vault_id, &metadata.source));
    assert!(
        reloaded
            .read_verified(&metadata.vault_id, &metadata.source)
            .is_none()
    );
    assert_eq!(
        reloaded.put(&metadata, b"synthetic replacement"),
        Err(RemoteError::Storage)
    );
    assert_eq!(
        reloaded.remove_vault(&metadata.vault_id),
        Err(RemoteError::Storage)
    );
    assert_eq!(
        reloaded.remove_by_connection("synthetic-connection"),
        Err(RemoteError::Storage)
    );
    assert_eq!(
        storage.read_raw(INDEX_KEY).as_deref(),
        Some(b"synthetic corrupt index".as_slice())
    );
}

#[test]
fn removing_a_connection_cannot_revoke_another_connections_cache() {
    let storage = Arc::new(MemoryAppStorage::new());
    let cache = RemoteCacheStore::load(storage.clone());
    let removed_first = metadata("synthetic-first", "synthetic-removed-connection");
    let removed_second = metadata("synthetic-second", "synthetic-removed-connection");
    let retained = metadata("synthetic-retained", "synthetic-other-connection");
    for metadata in [&removed_first, &removed_second, &retained] {
        cache.put(metadata, b"synthetic ciphertext").unwrap();
    }
    cache
        .remove_by_connection("synthetic-removed-connection")
        .unwrap();
    let reloaded = RemoteCacheStore::load(storage);
    for removed in [&removed_first, &removed_second] {
        assert!(!reloaded.has_valid_entry(&removed.vault_id, &removed.source));
        assert!(
            reloaded
                .read_verified(&removed.vault_id, &removed.source)
                .is_none()
        );
    }
    assert!(reloaded.has_valid_entry(&retained.vault_id, &retained.source));
}

#[test]
fn removing_a_vault_revokes_only_its_cached_ciphertext() {
    let storage = Arc::new(MemoryAppStorage::new());
    let cache = RemoteCacheStore::load(storage.clone());
    let removed = metadata("synthetic-removed", "synthetic-connection");
    let retained = metadata("synthetic-retained", "synthetic-connection");
    cache.put(&removed, b"synthetic ciphertext").unwrap();
    cache.put(&retained, b"synthetic ciphertext").unwrap();
    cache.remove_vault(&removed.vault_id).unwrap();
    let reloaded = RemoteCacheStore::load(storage);
    assert!(!reloaded.has_valid_entry(&removed.vault_id, &removed.source));
    assert!(
        reloaded
            .read_verified(&removed.vault_id, &removed.source)
            .is_none()
    );
    assert!(reloaded.has_valid_entry(&retained.vault_id, &retained.source));
}

#[test]
fn same_length_tampering_is_rejected_only_when_ciphertext_is_read() {
    let storage = Arc::new(MemoryAppStorage::new());
    let cache = RemoteCacheStore::load(storage.clone());
    let metadata = metadata("synthetic-vault", "synthetic-connection");
    cache.put(&metadata, b"synthetic ciphertext").unwrap();
    let key = ciphertext_key(&storage);
    storage.seed_bytes(&key, b"modified! ciphertext");
    assert!(cache.has_valid_entry(&metadata.vault_id, &metadata.source));
    assert!(
        cache
            .read_verified(&metadata.vault_id, &metadata.source)
            .is_none()
    );
}

#[test]
fn oversized_ciphertext_cannot_replace_a_valid_cache_entry() {
    let storage = Arc::new(MemoryAppStorage::new());
    let cache = RemoteCacheStore::load(storage.clone());
    let metadata = metadata("synthetic-vault", "synthetic-connection");
    cache.put(&metadata, b"synthetic ciphertext").unwrap();
    let oversized = vec![0; 32 * 1024 * 1024 + 1];
    assert_eq!(cache.put(&metadata, &oversized), Err(RemoteError::Storage));
    let reloaded = RemoteCacheStore::load(storage);
    assert!(reloaded.has_valid_entry(&metadata.vault_id, &metadata.source));
}

#[test]
fn persists_ciphertext_for_matching_remote_source() {
    let storage = Arc::new(MemoryAppStorage::new());
    let metadata = CacheMetadata {
        vault_id: "synthetic-vault".into(),
        source: VaultSource::WebDav {
            connection_id: "synthetic-connection".into(),
            remote_path: "/synthetic.kdbx".into(),
        },
        remote_version: Some(RemoteVersion("synthetic-version".into())),
        updated_at_ms: 42,
    };
    let cache = RemoteCacheStore::load(storage.clone());
    cache.put(&metadata, b"synthetic ciphertext").unwrap();
    let reloaded = RemoteCacheStore::load(storage);
    let cached = reloaded
        .read_verified(&metadata.vault_id, &metadata.source)
        .expect("committed ciphertext must be available after reload");
    assert_eq!(cached.bytes.as_slice(), b"synthetic ciphertext");
    assert_eq!(cached.remote_version, metadata.remote_version);
    assert_eq!(cached.updated_at_ms, 42);
}

#[test]
fn failed_index_write_keeps_previous_verified_ciphertext_readable() {
    let storage = Arc::new(MemoryAppStorage::new());
    let cache = RemoteCacheStore::load(storage.clone());
    let metadata = metadata("synthetic-vault", "synthetic-connection");
    cache.put(&metadata, b"synthetic v1").unwrap();
    let old_key = ciphertext_key(&storage);

    storage.set_fail_next_write(Some(AppStorageWriteError::NotPublished(
        std::io::Error::other("synthetic pre-rename index write fault"),
    )));
    assert_eq!(
        cache.put(&metadata, b"synthetic v2"),
        Err(RemoteError::Storage)
    );

    let kdbx_keys: Vec<_> = storage
        .list_dir(CACHE_DIR)
        .into_iter()
        .filter(|key| key.ends_with(".kdbx"))
        .collect();
    assert_eq!(kdbx_keys, vec![old_key]);
    assert_eq!(
        cache
            .read_verified(&metadata.vault_id, &metadata.source)
            .expect("in-memory state must keep previous verified ciphertext")
            .bytes
            .as_slice(),
        b"synthetic v1"
    );
    let reloaded = RemoteCacheStore::load(storage);
    assert_eq!(
        reloaded
            .read_verified(&metadata.vault_id, &metadata.source)
            .expect("reloaded store must keep previous verified ciphertext")
            .bytes
            .as_slice(),
        b"synthetic v1"
    );
}

#[test]
fn post_rename_fsync_fault_preserves_both_ciphertexts_and_matches_renamed_index() {
    let storage = Arc::new(MemoryAppStorage::new());
    let cache = RemoteCacheStore::load(storage.clone());
    let metadata = metadata("synthetic-vault", "synthetic-connection");
    cache.put(&metadata, b"synthetic v1").unwrap();
    let old_key = ciphertext_key(&storage);

    storage.set_fail_next_write(Some(AppStorageWriteError::PublishedUnsynced(
        std::io::Error::other("synthetic post-rename fsync fault"),
    )));
    assert_eq!(
        cache.put(&metadata, b"synthetic v2"),
        Err(RemoteError::Storage)
    );

    let kdbx_keys: Vec<_> = storage
        .list_dir(CACHE_DIR)
        .into_iter()
        .filter(|key| key.ends_with(".kdbx"))
        .collect();
    assert_eq!(kdbx_keys.len(), 2, "must keep both old and new ciphertexts");
    assert!(storage.read_raw(&old_key).is_some());
    assert_eq!(
        cache
            .read_verified(&metadata.vault_id, &metadata.source)
            .expect("in-memory state must match already-renamed disk index")
            .bytes
            .as_slice(),
        b"synthetic v2"
    );
    let reloaded = RemoteCacheStore::load(storage);
    assert_eq!(
        reloaded
            .read_verified(&metadata.vault_id, &metadata.source)
            .expect("reloaded store must read verified ciphertext for renamed index")
            .bytes
            .as_slice(),
        b"synthetic v2"
    );
}

#[test]
fn legacy_vault_id_named_index_loads_compatibly_and_retains_other_legacy_vaults() {
    let storage = Arc::new(MemoryAppStorage::new());
    let meta_a = metadata("synthetic-legacy-a", "synthetic-connection");
    let meta_b = metadata("synthetic-legacy-b", "synthetic-connection");
    let bytes_a = b"synthetic legacy ciphertext a";
    let bytes_b = b"synthetic legacy ciphertext b";

    let legacy_name = |vault_id: &str| format!("{}.kdbx", sha256_hex(vault_id.as_bytes()));
    let file_a = legacy_name(&meta_a.vault_id);
    let file_b = legacy_name(&meta_b.vault_id);
    let key_a = format!("{CACHE_DIR}/{file_a}");
    let key_b = format!("{CACHE_DIR}/{file_b}");
    storage.seed_bytes(&key_a, bytes_a.as_slice());
    storage.seed_bytes(&key_b, bytes_b.as_slice());
    let legacy_index = serde_json::json!({
        "version": 1,
        "entries": [
            {
                "vault_id": meta_a.vault_id,
                "connection_id": "synthetic-connection",
                "source_fingerprint": source_fingerprint(&meta_a.source).unwrap(),
                "remote_version": "synthetic-version",
                "sha256_hex": sha256_hex(bytes_a),
                "byte_len": bytes_a.len(),
                "updated_at_ms": 42,
                "file_name": file_a,
            },
            {
                "vault_id": meta_b.vault_id,
                "connection_id": "synthetic-connection",
                "source_fingerprint": source_fingerprint(&meta_b.source).unwrap(),
                "remote_version": "synthetic-version",
                "sha256_hex": sha256_hex(bytes_b),
                "byte_len": bytes_b.len(),
                "updated_at_ms": 42,
                "file_name": file_b,
            }
        ]
    });
    storage.seed_bytes(INDEX_KEY, serde_json::to_vec_pretty(&legacy_index).unwrap());

    let cache = RemoteCacheStore::load(storage.clone());
    assert_eq!(
        cache
            .read_verified(&meta_a.vault_id, &meta_a.source)
            .expect("legacy vault A must load and verify")
            .bytes
            .as_slice(),
        bytes_a
    );
    assert_eq!(
        cache
            .read_verified(&meta_b.vault_id, &meta_b.source)
            .expect("legacy vault B must load and verify")
            .bytes
            .as_slice(),
        bytes_b
    );

    cache.put(&meta_a, bytes_a).unwrap();
    assert!(storage.read_raw(&key_a).is_none());
    assert!(storage.read_raw(&key_b).is_some());
    assert_eq!(
        cache
            .read_verified(&meta_a.vault_id, &meta_a.source)
            .unwrap()
            .bytes
            .as_slice(),
        bytes_a
    );
    assert_eq!(
        cache
            .read_verified(&meta_b.vault_id, &meta_b.source)
            .unwrap()
            .bytes
            .as_slice(),
        bytes_b
    );
}

#[test]
fn unchanged_put_skips_rewrite_and_recovers_when_file_is_compromised() {
    let storage = Arc::new(MemoryAppStorage::new());
    let cache = RemoteCacheStore::load(storage.clone());
    let meta = metadata("synthetic-vault", "synthetic-connection");
    let payload = b"synthetic unchanged ciphertext";
    cache.put(&meta, payload).unwrap();
    let first_key = ciphertext_key(&storage);

    cache.put(&meta, payload).unwrap();
    assert_eq!(ciphertext_key(&storage), first_key);

    let mut corrupted = payload.to_vec();
    corrupted[0] ^= 1;
    storage.seed_bytes(&first_key, corrupted);
    assert!(cache.read_verified(&meta.vault_id, &meta.source).is_none());
    cache.put(&meta, payload).unwrap();
    assert_eq!(
        cache
            .read_verified(&meta.vault_id, &meta.source)
            .unwrap()
            .bytes
            .as_slice(),
        payload
    );
    let recovered_key = ciphertext_key(&storage);

    keeva_platform::AppStorage::remove_file(&*storage, &recovered_key).unwrap();
    cache.put(&meta, payload).unwrap();
    let new_key = ciphertext_key(&storage);
    assert!(storage.read_raw(&new_key).is_some());

    storage.set_file_mode(&new_key, 0o644);
    assert_eq!(cache.put(&meta, payload), Err(RemoteError::Storage));
}
