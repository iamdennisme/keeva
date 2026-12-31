//! Unified SecureStore orchestration over `AppStorage` (`KVSE\x01`) and OS key store (32B DEK).

use std::collections::{BTreeMap, HashSet};
use std::sync::Mutex;

use keeva_core::secure_envelope::{self, DEK_LEN, INDEX_KEY, MAX_ENVELOPE_BYTES};
use keeva_platform::{
    AppStorage, KeychainError, KeychainPolicy, KeychainPromptKind, Platform, PlatformFailure,
    PlatformResult, SystemErrorDetail, SystemErrorDomain,
};
use serde::{Deserialize, Serialize};
use zeroize::Zeroizing;

const MAX_INDEX_BYTES: usize = 256 * 1024;
static INDEX_LOCK: Mutex<()> = Mutex::new(());

#[derive(Debug, Clone, Serialize, Deserialize)]
struct IndexEntry {
    policy: String,
    key: String,
}

#[derive(Debug, Default, Clone, Serialize, Deserialize)]
struct SecureStoreIndex {
    accounts: BTreeMap<String, IndexEntry>,
}

fn load_index(storage: &dyn AppStorage) -> SecureStoreIndex {
    let Ok(Some(bytes)) = storage.read_bounded(INDEX_KEY, MAX_INDEX_BYTES) else {
        return SecureStoreIndex::default();
    };
    serde_json::from_slice(&bytes).unwrap_or_else(|_| {
        // Corrupt metadata index recovers cleanly without blocking list/put/delete.
        SecureStoreIndex::default()
    })
}

fn io_system_error(err: &std::io::Error) -> Option<SystemErrorDetail> {
    let code = err.raw_os_error()?;
    #[cfg(windows)]
    let domain = SystemErrorDomain::Win32;
    #[cfg(not(windows))]
    let domain = SystemErrorDomain::Posix;
    Some(SystemErrorDetail::new(domain, code))
}

fn save_index(
    storage: &dyn AppStorage,
    index: &SecureStoreIndex,
) -> PlatformResult<(), KeychainError> {
    let json =
        serde_json::to_vec(index).map_err(|_| PlatformFailure::new(KeychainError::Failed))?;
    storage.write_atomic(INDEX_KEY, &json).map_err(|err| {
        PlatformFailure::with_system_error(KeychainError::Failed, io_system_error(&err.into_io()))
    })
}

pub(crate) fn keychain_put(
    storage: &dyn AppStorage,
    platform: &dyn Platform,
    account: &str,
    bytes: &[u8],
    policy: KeychainPolicy,
    prompt: Option<KeychainPromptKind>,
) -> PlatformResult<(), KeychainError> {
    let key = secure_envelope::storage_key(account)
        .map_err(|_| PlatformFailure::new(KeychainError::Failed))?;
    let dek = secure_envelope::generate_dek()
        .map_err(|_| PlatformFailure::new(KeychainError::Unavailable))?;
    let envelope = secure_envelope::seal(&dek, account, policy, bytes)
        .map_err(|_| PlatformFailure::new(KeychainError::Failed))?;

    // Store DEK in OS credential store first so biometric cancellation leaves local disk untouched.
    platform.keychain_put(account, &dek[..], policy, prompt)?;

    if let Err(err) = storage.write_atomic(&key, &envelope) {
        if matches!(
            err,
            keeva_platform::AppStorageWriteError::PublishedUnsynced(_)
        ) {
            let _ = storage.remove_file(&key);
        }
        let _ = platform.keychain_delete(account);
        return Err(PlatformFailure::with_system_error(
            KeychainError::Failed,
            io_system_error(&err.into_io()),
        ));
    }
    let save_result = {
        let _guard = INDEX_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let mut index = load_index(storage);
        index.accounts.insert(
            account.to_owned(),
            IndexEntry {
                policy: policy.as_str().to_owned(),
                key: key.clone(),
            },
        );
        save_index(storage, &index)
    };
    if let Err(failure) = save_result {
        let _ = storage.remove_file(&key);
        let _ = platform.keychain_delete(account);
        return Err(failure);
    }
    Ok(())
}

pub(crate) fn keychain_get(
    storage: &dyn AppStorage,
    platform: &dyn Platform,
    account: &str,
    interaction: keeva_platform::KeychainInteraction,
    prompt: Option<KeychainPromptKind>,
) -> PlatformResult<Zeroizing<Vec<u8>>, KeychainError> {
    let key = secure_envelope::storage_key(account)
        .map_err(|_| PlatformFailure::new(KeychainError::Failed))?;
    let Some(envelope) = storage
        .read_private(&key, MAX_ENVELOPE_BYTES)
        .map_err(|_| PlatformFailure::new(KeychainError::Failed))?
    else {
        return Err(PlatformFailure::new(KeychainError::NotFound));
    };
    let header = secure_envelope::peek_header(&envelope)
        .map_err(|_| PlatformFailure::new(KeychainError::Failed))?;
    if !interaction.is_interactive() && header.policy == KeychainPolicy::BiometricProtected {
        return Err(PlatformFailure::new(KeychainError::Unavailable));
    }
    let dek_bytes = match platform.keychain_get(account, interaction, prompt) {
        Ok(bytes) => bytes,
        Err(failure) if failure.error == KeychainError::NotFound => {
            let _guard = INDEX_LOCK.lock().unwrap_or_else(|e| e.into_inner());
            let _ = storage.remove_file(&key);
            let mut index = load_index(storage);
            if index.accounts.remove(account).is_some() {
                let _ = save_index(storage, &index);
            }
            return Err(failure);
        }
        Err(failure) => return Err(failure),
    };
    let dek: [u8; DEK_LEN] = dek_bytes
        .as_slice()
        .try_into()
        .map_err(|_| PlatformFailure::new(KeychainError::Failed))?;
    let dek = Zeroizing::new(dek);
    let (_policy, plaintext) = secure_envelope::open(&dek, account, &envelope)
        .map_err(|_| PlatformFailure::new(KeychainError::Failed))?;
    Ok(plaintext)
}

pub(crate) fn keychain_delete(
    storage: &dyn AppStorage,
    platform: &dyn Platform,
    account: &str,
) -> PlatformResult<(), KeychainError> {
    match platform.keychain_delete(account) {
        Ok(()) => {}
        Err(failure) if failure.error == KeychainError::NotFound => {}
        Err(failure) => return Err(failure),
    }
    let key = secure_envelope::storage_key(account)
        .map_err(|_| PlatformFailure::new(KeychainError::Failed))?;
    let _guard = INDEX_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let _ = storage.remove_file(&key);
    let mut index = load_index(storage);
    if index.accounts.remove(account).is_some() {
        save_index(storage, &index)?;
    }
    Ok(())
}

pub(crate) fn keychain_list(
    storage: &dyn AppStorage,
    platform: &dyn Platform,
) -> PlatformResult<Vec<String>, KeychainError> {
    let index = load_index(storage);
    let mut local = Vec::with_capacity(index.accounts.len());
    for (account, entry) in index.accounts {
        if storage
            .check_private_file(&entry.key, MAX_ENVELOPE_BYTES)
            .unwrap_or(false)
        {
            local.push(account);
        }
    }
    if local.is_empty() {
        return Ok(Vec::new());
    }
    let native: HashSet<String> = platform.keychain_list()?.into_iter().collect();
    local.retain(|account| native.contains(account));
    Ok(local)
}

#[cfg(test)]
mod tests {
    use super::*;
    use keeva_platform::{
        BiometricMethod, ClipboardClearResult, CreatedFile, FileError, FileRead, FileSelection,
        ImageReadError, MemoryAppStorage, SaveGrant, SystemErrorDetail, WebAuthError,
    };
    use std::collections::HashMap;
    use std::sync::Mutex;
    use std::sync::atomic::{AtomicUsize, Ordering};
    use std::time::Instant;

    #[derive(Default)]
    struct DekStore {
        items: Mutex<HashMap<String, Zeroizing<Vec<u8>>>>,
        get_calls: AtomicUsize,
        put_calls: AtomicUsize,
        list_calls: AtomicUsize,
        fail_put: Mutex<Option<KeychainError>>,
        fail_list: Mutex<Option<KeychainError>>,
    }

    impl Platform for DekStore {
        fn pick_open_file(&self, _: &[String]) -> PlatformResult<Option<FileSelection>, FileError> {
            Ok(None)
        }
        fn pick_save_file(
            &self,
            _: &str,
            _: &[String],
            _: Option<&str>,
        ) -> PlatformResult<Option<SaveGrant>, FileError> {
            Ok(None)
        }
        fn application_support_directory(&self) -> PlatformResult<String, FileError> {
            Err(PlatformFailure::new(FileError::Unsupported))
        }
        fn create_reference(&self, _: &str) -> PlatformResult<FileSelection, FileError> {
            Err(PlatformFailure::new(FileError::Unsupported))
        }
        fn read_file(&self, _: &str, _: u64) -> PlatformResult<FileRead, FileError> {
            Err(PlatformFailure::new(FileError::Unsupported))
        }
        fn atomic_replace(
            &self,
            _: &str,
            _: &[u8],
        ) -> PlatformResult<Option<keeva_platform::FileIdentity>, FileError> {
            Err(PlatformFailure::new(FileError::Unsupported))
        }
        fn write_new_file(&self, _: &str, _: &[u8]) -> PlatformResult<CreatedFile, FileError> {
            Err(PlatformFailure::new(FileError::Unsupported))
        }
        fn release_reference(&self, _: &str) {}
        fn discard_handle(&self, _: &str) {}
        fn discard_save_grant(&self, _: &str) {}
        fn reveal_in_file_manager(&self, _: &str) {}
        fn keychain_put(
            &self,
            account: &str,
            bytes: &[u8],
            _: KeychainPolicy,
            _: Option<KeychainPromptKind>,
        ) -> PlatformResult<(), KeychainError> {
            self.put_calls.fetch_add(1, Ordering::Relaxed);
            assert_eq!(
                bytes.len(),
                DEK_LEN,
                "native host must receive only 32B DEK"
            );
            if let Some(err) = self.fail_put.lock().unwrap().take() {
                return Err(PlatformFailure::new(err));
            }
            self.items
                .lock()
                .unwrap()
                .insert(account.to_owned(), Zeroizing::new(bytes.to_vec()));
            Ok(())
        }
        fn keychain_get(
            &self,
            account: &str,
            _: keeva_platform::KeychainInteraction,
            _: Option<KeychainPromptKind>,
        ) -> PlatformResult<Zeroizing<Vec<u8>>, KeychainError> {
            self.get_calls.fetch_add(1, Ordering::Relaxed);
            self.items
                .lock()
                .unwrap()
                .get(account)
                .cloned()
                .ok_or_else(|| PlatformFailure::new(KeychainError::NotFound))
        }
        fn keychain_delete(&self, account: &str) -> PlatformResult<(), KeychainError> {
            self.items.lock().unwrap().remove(account);
            Ok(())
        }
        fn keychain_list(&self) -> PlatformResult<Vec<String>, KeychainError> {
            self.list_calls.fetch_add(1, Ordering::Relaxed);
            if let Some(err) = *self.fail_list.lock().unwrap() {
                return Err(PlatformFailure::new(err));
            }
            Ok(self.items.lock().unwrap().keys().cloned().collect())
        }
        fn biometric_capability(&self) -> Option<BiometricMethod> {
            Some(BiometricMethod::TouchId)
        }
        fn clipboard_write(&self, _: &str, _: bool) -> Option<String> {
            None
        }
        fn clipboard_clear_if_token(
            &self,
            _: &str,
        ) -> (ClipboardClearResult, Option<SystemErrorDetail>) {
            (ClipboardClearResult::Failed, None)
        }
        fn clipboard_read_image(
            &self,
            _: u32,
            _: u64,
        ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
            Err(PlatformFailure::new(ImageReadError::Unavailable))
        }
        fn capture_screen_image(
            &self,
            _: Option<u32>,
            _: bool,
            _: u32,
            _: u64,
        ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
            Err(PlatformFailure::new(ImageReadError::Unavailable))
        }
        fn pick_photo_image(
            &self,
            _: u32,
            _: u64,
        ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
            Err(PlatformFailure::new(ImageReadError::Unavailable))
        }
        fn capture_camera_image(
            &self,
            _: u32,
            _: u64,
        ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
            Err(PlatformFailure::new(ImageReadError::Unavailable))
        }
        fn open_url(&self, _: &str) -> bool {
            false
        }
        fn open_web_auth(
            &self,
            _: &str,
            _: &str,
        ) -> PlatformResult<Zeroizing<String>, WebAuthError> {
            Err(PlatformFailure::new(WebAuthError::Unsupported))
        }
        fn set_status_item(&self, _: Option<&keeva_platform::StatusItem>) {}
        fn activate_window(&self) {}
        fn hide_window(&self) {}
        fn request_application_termination(&self) {}
    }

    #[test]
    fn round_trips_policies_blocks_silent_biometric_and_cleans_stale_envelopes() {
        let storage = MemoryAppStorage::new();
        let platform = DekStore::default();

        keychain_put(
            &storage,
            &platform,
            "bio-acct",
            b"synthetic-bio-secret",
            KeychainPolicy::BiometricProtected,
            Some(KeychainPromptKind::Enroll),
        )
        .unwrap();
        keychain_put(
            &storage,
            &platform,
            "dev-acct",
            b"synthetic-device-secret",
            KeychainPolicy::DeviceUnlocked,
            None,
        )
        .unwrap();

        assert_eq!(
            keychain_list(&storage, &platform).unwrap(),
            ["bio-acct", "dev-acct"]
        );
        assert_eq!(platform.list_calls.load(Ordering::Relaxed), 1);

        // Non-interactive biometric read must fail before touching OS keychain.
        let before = platform.get_calls.load(Ordering::Relaxed);
        assert_eq!(
            keychain_get(
                &storage,
                &platform,
                "bio-acct",
                keeva_platform::KeychainInteraction::Silent,
                None
            )
            .unwrap_err()
            .error,
            KeychainError::Unavailable
        );
        assert_eq!(platform.get_calls.load(Ordering::Relaxed), before);

        assert_eq!(
            keychain_get(
                &storage,
                &platform,
                "bio-acct",
                keeva_platform::KeychainInteraction::ForegroundInteractive,
                Some(KeychainPromptKind::Access)
            )
            .unwrap()
            .as_slice(),
            b"synthetic-bio-secret"
        );
        assert_eq!(
            keychain_get(
                &storage,
                &platform,
                "dev-acct",
                keeva_platform::KeychainInteraction::Silent,
                None
            )
            .unwrap()
            .as_slice(),
            b"synthetic-device-secret"
        );

        // Missing OS DEK prunes stale .kvse and index entry.
        platform.items.lock().unwrap().remove("bio-acct");
        assert_eq!(
            keychain_get(
                &storage,
                &platform,
                "bio-acct",
                keeva_platform::KeychainInteraction::ForegroundInteractive,
                Some(KeychainPromptKind::Access)
            )
            .unwrap_err()
            .error,
            KeychainError::NotFound
        );
        assert_eq!(keychain_list(&storage, &platform).unwrap(), ["dev-acct"]);

        // Idempotent delete.
        keychain_delete(&storage, &platform, "dev-acct").unwrap();
        keychain_delete(&storage, &platform, "dev-acct").unwrap();
        assert!(keychain_list(&storage, &platform).unwrap().is_empty());

        // Failed OS put leaves storage clean.
        *platform.fail_put.lock().unwrap() = Some(KeychainError::Cancelled);
        assert_eq!(
            keychain_put(
                &storage,
                &platform,
                "cancelled-acct",
                b"secret",
                KeychainPolicy::BiometricProtected,
                Some(KeychainPromptKind::Enroll),
            )
            .unwrap_err()
            .error,
            KeychainError::Cancelled
        );
        assert!(keychain_list(&storage, &platform).unwrap().is_empty());
    }

    #[test]
    fn corrupt_index_recovers_and_list_never_touches_os_keychain() {
        let storage = MemoryAppStorage::new();
        let platform = DekStore::default();
        storage.write_atomic(INDEX_KEY, b"{corrupt").unwrap();
        assert!(keychain_list(&storage, &platform).unwrap().is_empty());
        assert_eq!(platform.list_calls.load(Ordering::Relaxed), 0);

        let payload = vec![0xABu8; 64 * 1024];
        for idx in 0..50 {
            keychain_put(
                &storage,
                &platform,
                &format!("acct-{idx:02}"),
                &payload,
                KeychainPolicy::DeviceUnlocked,
                None,
            )
            .unwrap();
        }
        let get_before = platform.get_calls.load(Ordering::Relaxed);
        let list_before = platform.list_calls.load(Ordering::Relaxed);
        let start = Instant::now();
        let listed = keychain_list(&storage, &platform).unwrap();
        let elapsed = start.elapsed();
        assert_eq!(listed.len(), 50);
        assert_eq!(platform.get_calls.load(Ordering::Relaxed), get_before);
        assert_eq!(platform.list_calls.load(Ordering::Relaxed), list_before + 1);
        assert!(elapsed.as_millis() < 50, "keychain_list took {elapsed:?}");
    }

    #[test]
    fn keychain_list_excludes_envelopes_missing_from_os_keychain() {
        let storage = MemoryAppStorage::new();
        let platform = DekStore::default();
        keychain_put(
            &storage,
            &platform,
            "bio-acct",
            b"synthetic-bio-secret",
            KeychainPolicy::BiometricProtected,
            Some(KeychainPromptKind::Enroll),
        )
        .unwrap();
        keychain_put(
            &storage,
            &platform,
            "dev-acct",
            b"synthetic-device-secret",
            KeychainPolicy::DeviceUnlocked,
            None,
        )
        .unwrap();

        // Simulate restart where RAM biometric DEK disappeared while .kvse remains on disk.
        platform.items.lock().unwrap().remove("bio-acct");
        let bio_key = secure_envelope::storage_key("bio-acct").unwrap();
        assert_eq!(keychain_list(&storage, &platform).unwrap(), ["dev-acct"]);
        assert!(storage.exists(&bio_key).unwrap());
    }

    #[test]
    fn keychain_list_propagates_os_keychain_error() {
        let storage = MemoryAppStorage::new();
        let platform = DekStore::default();
        keychain_put(
            &storage,
            &platform,
            "dev-acct",
            b"synthetic-device-secret",
            KeychainPolicy::DeviceUnlocked,
            None,
        )
        .unwrap();
        let dev_key = secure_envelope::storage_key("dev-acct").unwrap();

        *platform.fail_list.lock().unwrap() = Some(KeychainError::Unavailable);
        let err = keychain_list(&storage, &platform).unwrap_err();
        assert_eq!(err.error, KeychainError::Unavailable);
        assert!(storage.exists(&dev_key).unwrap());

        *platform.fail_list.lock().unwrap() = None;
        assert_eq!(keychain_list(&storage, &platform).unwrap(), ["dev-acct"]);
    }

    #[test]
    fn rejects_tampered_header_policy_downgrade_wrong_account_and_truncated_envelope() {
        let storage = MemoryAppStorage::new();
        let platform = DekStore::default();

        keychain_put(
            &storage,
            &platform,
            "acct-bio",
            b"synthetic-secret",
            KeychainPolicy::BiometricProtected,
            Some(KeychainPromptKind::Enroll),
        )
        .unwrap();
        let bio_key = secure_envelope::storage_key("acct-bio").unwrap();
        let original = storage
            .read_private(&bio_key, MAX_ENVELOPE_BYTES)
            .unwrap()
            .unwrap();

        // Policy downgrade (BiometricProtected -> DeviceUnlocked) fails AAD check even non-interactively.
        let mut downgraded = original.to_vec();
        downgraded[5] = 1;
        storage.write_atomic(&bio_key, &downgraded).unwrap();
        assert_eq!(
            keychain_get(
                &storage,
                &platform,
                "acct-bio",
                keeva_platform::KeychainInteraction::Silent,
                None
            )
            .unwrap_err()
            .error,
            KeychainError::Failed
        );

        // Tampered magic byte fails header check before OS keychain lookup.
        let before = platform.get_calls.load(Ordering::Relaxed);
        let mut bad_magic = original.to_vec();
        bad_magic[0] ^= 0xFF;
        storage.write_atomic(&bio_key, &bad_magic).unwrap();
        assert_eq!(
            keychain_get(
                &storage,
                &platform,
                "acct-bio",
                keeva_platform::KeychainInteraction::ForegroundInteractive,
                None
            )
            .unwrap_err()
            .error,
            KeychainError::Failed
        );
        assert_eq!(platform.get_calls.load(Ordering::Relaxed), before);

        // Wrong-account AAD fails even when OS DEK matches.
        let dek = platform
            .items
            .lock()
            .unwrap()
            .get("acct-bio")
            .unwrap()
            .clone();
        platform
            .items
            .lock()
            .unwrap()
            .insert("acct-other".into(), dek);
        let other_key = secure_envelope::storage_key("acct-other").unwrap();
        storage.write_atomic(&other_key, &original).unwrap();
        assert_eq!(
            keychain_get(
                &storage,
                &platform,
                "acct-other",
                keeva_platform::KeychainInteraction::ForegroundInteractive,
                None
            )
            .unwrap_err()
            .error,
            KeychainError::Failed
        );

        // Truncated envelope fails header validation.
        let trunc_key = secure_envelope::storage_key("acct-trunc").unwrap();
        storage
            .write_atomic(&trunc_key, &original[..secure_envelope::HEADER_LEN])
            .unwrap();
        assert_eq!(
            keychain_get(
                &storage,
                &platform,
                "acct-trunc",
                keeva_platform::KeychainInteraction::ForegroundInteractive,
                None
            )
            .unwrap_err()
            .error,
            KeychainError::Failed
        );
    }

    #[test]
    fn concurrent_put_and_delete_preserve_index_consistency() {
        use std::sync::Arc;
        use std::thread;

        let storage = Arc::new(MemoryAppStorage::new());
        let platform = Arc::new(DekStore::default());

        // Pre-populate accounts that will be deleted concurrently with puts.
        for i in 0..20 {
            keychain_put(
                &*storage,
                &*platform,
                &format!("del-{i:02}"),
                b"old",
                KeychainPolicy::DeviceUnlocked,
                None,
            )
            .unwrap();
        }

        let mut handles = Vec::new();
        for t in 0..6 {
            let s = Arc::clone(&storage);
            let p = Arc::clone(&platform);
            handles.push(thread::spawn(move || {
                for i in 0..20 {
                    keychain_put(
                        &*s,
                        &*p,
                        &format!("keep-{t}-{i:02}"),
                        b"val",
                        KeychainPolicy::DeviceUnlocked,
                        None,
                    )
                    .unwrap();
                }
            }));
        }
        for t in 0..2 {
            let s = Arc::clone(&storage);
            let p = Arc::clone(&platform);
            handles.push(thread::spawn(move || {
                for i in (t * 10)..((t + 1) * 10) {
                    keychain_delete(&*s, &*p, &format!("del-{i:02}")).unwrap();
                }
            }));
        }
        for h in handles {
            h.join().unwrap();
        }

        let listed = keychain_list(&*storage, &*platform).unwrap();
        assert_eq!(listed.len(), 120);
        for t in 0..6 {
            for i in 0..20 {
                assert!(listed.contains(&format!("keep-{t}-{i:02}")));
            }
        }
    }

    #[test]
    fn keychain_put_rolls_back_dek_and_envelope_when_save_index_fails() {
        use keeva_platform::{AppStorageWriteError, LogSlotStamp};
        use std::io;

        struct FailIndexWriteStorage {
            inner: MemoryAppStorage,
            fail_index: std::sync::atomic::AtomicBool,
        }

        impl AppStorage for FailIndexWriteStorage {
            fn read_private(
                &self,
                key: &str,
                max_bytes: usize,
            ) -> io::Result<Option<Zeroizing<Vec<u8>>>> {
                self.inner.read_private(key, max_bytes)
            }
            fn read_bytes(&self, key: &str) -> io::Result<Option<Vec<u8>>> {
                self.inner.read_bytes(key)
            }
            fn read_bounded(&self, key: &str, max_bytes: usize) -> io::Result<Option<Vec<u8>>> {
                self.inner.read_bounded(key, max_bytes)
            }
            fn write_atomic(&self, key: &str, data: &[u8]) -> Result<(), AppStorageWriteError> {
                if key == INDEX_KEY && self.fail_index.load(Ordering::Acquire) {
                    return Err(AppStorageWriteError::NotPublished(io::Error::other(
                        "synthetic index failure",
                    )));
                }
                self.inner.write_atomic(key, data)
            }
            fn write_new_private(&self, key: &str, data: &[u8]) -> io::Result<()> {
                self.inner.write_new_private(key, data)
            }
            fn prepare_private_dir(&self, dir_key: &str) -> io::Result<()> {
                self.inner.prepare_private_dir(dir_key)
            }
            fn check_private_dir(&self, dir_key: &str) -> io::Result<()> {
                self.inner.check_private_dir(dir_key)
            }
            fn check_private_file(&self, key: &str, max_bytes: usize) -> io::Result<bool> {
                self.inner.check_private_file(key, max_bytes)
            }
            fn private_file_len(&self, key: &str, max_bytes: usize) -> io::Result<Option<u64>> {
                self.inner.private_file_len(key, max_bytes)
            }
            fn exists(&self, key: &str) -> io::Result<bool> {
                self.inner.exists(key)
            }
            fn remove_file(&self, key: &str) -> io::Result<()> {
                self.inner.remove_file(key)
            }
            fn append_log_line(
                &self,
                dir_key: &str,
                file_name: &str,
                max_bytes: usize,
                max_files: usize,
                line_bytes: &[u8],
            ) -> io::Result<()> {
                self.inner
                    .append_log_line(dir_key, file_name, max_bytes, max_files, line_bytes)
            }
            fn read_log_slots(
                &self,
                dir_key: &str,
                file_name: &str,
                max_files: usize,
            ) -> io::Result<Vec<Vec<u8>>> {
                self.inner.read_log_slots(dir_key, file_name, max_files)
            }
            fn log_stamp(
                &self,
                dir_key: &str,
                file_name: &str,
                max_files: usize,
            ) -> Vec<LogSlotStamp> {
                self.inner.log_stamp(dir_key, file_name, max_files)
            }
            fn clear_log_slots(
                &self,
                dir_key: &str,
                file_name: &str,
                max_files: usize,
            ) -> io::Result<()> {
                self.inner.clear_log_slots(dir_key, file_name, max_files)
            }
        }

        let storage = FailIndexWriteStorage {
            inner: MemoryAppStorage::new(),
            fail_index: std::sync::atomic::AtomicBool::new(true),
        };
        let platform = DekStore::default();
        let err = keychain_put(
            &storage,
            &platform,
            "rollback-acct",
            b"secret",
            KeychainPolicy::DeviceUnlocked,
            None,
        )
        .unwrap_err();
        assert_eq!(err.error, KeychainError::Failed);
        assert!(!platform.items.lock().unwrap().contains_key("rollback-acct"));
        let env_key = secure_envelope::storage_key("rollback-acct").unwrap();
        assert!(!storage.exists(&env_key).unwrap());
        assert!(keychain_list(&storage, &platform).unwrap().is_empty());
        assert_eq!(platform.list_calls.load(Ordering::Relaxed), 0);
    }

    #[test]
    fn keychain_put_preserves_raw_os_error_on_storage_write_failure() {
        use keeva_platform::AppStorageWriteError;
        use std::io;

        #[cfg(windows)]
        let (expected_domain, raw_code) = (SystemErrorDomain::Win32, 5);
        #[cfg(not(windows))]
        let (expected_domain, raw_code) = (SystemErrorDomain::Posix, 13);

        let expected = Some(SystemErrorDetail::new(expected_domain, raw_code));

        // 1. Envelope write failure preserves raw OS error and deletes OS DEK.
        let env_storage = MemoryAppStorage::new();
        env_storage.set_fail_next_write(Some(AppStorageWriteError::NotPublished(
            io::Error::from_raw_os_error(raw_code),
        )));
        let platform = DekStore::default();
        let env_err = keychain_put(
            &env_storage,
            &platform,
            "errno-env-acct",
            b"secret",
            KeychainPolicy::DeviceUnlocked,
            None,
        )
        .unwrap_err();
        assert_eq!(env_err.error, KeychainError::Failed);
        assert_eq!(env_err.system_error, expected);
        assert!(
            !platform
                .items
                .lock()
                .unwrap()
                .contains_key("errno-env-acct")
        );

        // 1b. PublishedUnsynced envelope write failure preserves raw OS error and removes orphan .kvse + DEK.
        env_storage.set_fail_next_write(Some(AppStorageWriteError::PublishedUnsynced(
            io::Error::from_raw_os_error(raw_code),
        )));
        let unsynced_err = keychain_put(
            &env_storage,
            &platform,
            "errno-unsynced-acct",
            b"secret",
            KeychainPolicy::DeviceUnlocked,
            None,
        )
        .unwrap_err();
        assert_eq!(unsynced_err.error, KeychainError::Failed);
        assert_eq!(unsynced_err.system_error, expected);
        assert!(
            !platform
                .items
                .lock()
                .unwrap()
                .contains_key("errno-unsynced-acct")
        );
        let unsynced_key = secure_envelope::storage_key("errno-unsynced-acct").unwrap();
        assert!(!env_storage.exists(&unsynced_key).unwrap());

        // 2. Index write failure preserves raw OS error and rolls back envelope + DEK.
        struct FailIndexErrnoStorage {
            inner: MemoryAppStorage,
            raw_code: i32,
        }

        impl AppStorage for FailIndexErrnoStorage {
            fn read_private(
                &self,
                key: &str,
                max_bytes: usize,
            ) -> io::Result<Option<Zeroizing<Vec<u8>>>> {
                self.inner.read_private(key, max_bytes)
            }
            fn read_bytes(&self, key: &str) -> io::Result<Option<Vec<u8>>> {
                self.inner.read_bytes(key)
            }
            fn read_bounded(&self, key: &str, max_bytes: usize) -> io::Result<Option<Vec<u8>>> {
                self.inner.read_bounded(key, max_bytes)
            }
            fn write_atomic(&self, key: &str, data: &[u8]) -> Result<(), AppStorageWriteError> {
                if key == INDEX_KEY {
                    return Err(AppStorageWriteError::NotPublished(
                        io::Error::from_raw_os_error(self.raw_code),
                    ));
                }
                self.inner.write_atomic(key, data)
            }
            fn write_new_private(&self, key: &str, data: &[u8]) -> io::Result<()> {
                self.inner.write_new_private(key, data)
            }
            fn prepare_private_dir(&self, dir_key: &str) -> io::Result<()> {
                self.inner.prepare_private_dir(dir_key)
            }
            fn check_private_dir(&self, dir_key: &str) -> io::Result<()> {
                self.inner.check_private_dir(dir_key)
            }
            fn check_private_file(&self, key: &str, max_bytes: usize) -> io::Result<bool> {
                self.inner.check_private_file(key, max_bytes)
            }
            fn private_file_len(&self, key: &str, max_bytes: usize) -> io::Result<Option<u64>> {
                self.inner.private_file_len(key, max_bytes)
            }
            fn exists(&self, key: &str) -> io::Result<bool> {
                self.inner.exists(key)
            }
            fn remove_file(&self, key: &str) -> io::Result<()> {
                self.inner.remove_file(key)
            }
            fn append_log_line(
                &self,
                dir_key: &str,
                file_name: &str,
                max_bytes: usize,
                max_files: usize,
                line_bytes: &[u8],
            ) -> io::Result<()> {
                self.inner
                    .append_log_line(dir_key, file_name, max_bytes, max_files, line_bytes)
            }
            fn read_log_slots(
                &self,
                dir_key: &str,
                file_name: &str,
                max_files: usize,
            ) -> io::Result<Vec<Vec<u8>>> {
                self.inner.read_log_slots(dir_key, file_name, max_files)
            }
            fn log_stamp(
                &self,
                dir_key: &str,
                file_name: &str,
                max_files: usize,
            ) -> Vec<keeva_platform::LogSlotStamp> {
                self.inner.log_stamp(dir_key, file_name, max_files)
            }
            fn clear_log_slots(
                &self,
                dir_key: &str,
                file_name: &str,
                max_files: usize,
            ) -> io::Result<()> {
                self.inner.clear_log_slots(dir_key, file_name, max_files)
            }
        }

        let idx_storage = FailIndexErrnoStorage {
            inner: MemoryAppStorage::new(),
            raw_code,
        };
        let idx_err = keychain_put(
            &idx_storage,
            &platform,
            "errno-idx-acct",
            b"secret",
            KeychainPolicy::DeviceUnlocked,
            None,
        )
        .unwrap_err();
        assert_eq!(idx_err.error, KeychainError::Failed);
        assert_eq!(idx_err.system_error, expected);
        assert!(
            !platform
                .items
                .lock()
                .unwrap()
                .contains_key("errno-idx-acct")
        );
        let env_key = secure_envelope::storage_key("errno-idx-acct").unwrap();
        assert!(!idx_storage.exists(&env_key).unwrap());
    }
}
