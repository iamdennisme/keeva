//! Unified SecureStore orchestration over `AppStorage` (`KVSE\x01`) and OS key store (32B DEK).

use std::collections::BTreeMap;

use keeva_core::secure_envelope::{self, DEK_LEN, INDEX_KEY, MAX_ENVELOPE_BYTES};
use keeva_platform::{
    AppStorage, KeychainError, KeychainPolicy, KeychainPromptKind, Platform, PlatformFailure,
    PlatformResult,
};
use serde::{Deserialize, Serialize};
use zeroize::Zeroizing;

const MAX_INDEX_BYTES: usize = 256 * 1024;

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

fn save_index(storage: &dyn AppStorage, index: &SecureStoreIndex) -> Result<(), KeychainError> {
    let json = serde_json::to_vec(index).map_err(|_| KeychainError::Failed)?;
    storage
        .write_atomic(INDEX_KEY, &json)
        .map_err(|_| KeychainError::Failed)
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

    if storage.write_atomic(&key, &envelope).is_err() {
        let _ = platform.keychain_delete(account);
        return Err(PlatformFailure::new(KeychainError::Failed));
    }
    let mut index = load_index(storage);
    index.accounts.insert(
        account.to_owned(),
        IndexEntry {
            policy: policy.as_str().to_owned(),
            key,
        },
    );
    save_index(storage, &index).map_err(PlatformFailure::new)?;
    Ok(())
}

pub(crate) fn keychain_get(
    storage: &dyn AppStorage,
    platform: &dyn Platform,
    account: &str,
    interactive: bool,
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
    if !interactive && header.policy == KeychainPolicy::BiometricProtected {
        return Err(PlatformFailure::new(KeychainError::Unavailable));
    }
    let dek_bytes = match platform.keychain_get(account, interactive, prompt) {
        Ok(bytes) => bytes,
        Err(failure) if failure.error == KeychainError::NotFound => {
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
    let _ = storage.remove_file(&key);
    let mut index = load_index(storage);
    if index.accounts.remove(account).is_some() {
        save_index(storage, &index).map_err(PlatformFailure::new)?;
    }
    Ok(())
}

pub(crate) fn keychain_list(
    storage: &dyn AppStorage,
) -> PlatformResult<Vec<String>, KeychainError> {
    let index = load_index(storage);
    let mut out = Vec::with_capacity(index.accounts.len());
    for (account, entry) in index.accounts {
        if storage
            .check_private_file(&entry.key, MAX_ENVELOPE_BYTES)
            .unwrap_or(false)
        {
            out.push(account);
        }
    }
    Ok(out)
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
    }

    impl Platform for DekStore {
        fn pick_open_file(&self, _: &[String]) -> PlatformResult<Option<FileSelection>, FileError> {
            Ok(None)
        }
        fn pick_save_file(
            &self,
            _: &str,
            _: &[String],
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
            _: bool,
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

        assert_eq!(keychain_list(&storage).unwrap(), ["bio-acct", "dev-acct"]);
        assert_eq!(platform.list_calls.load(Ordering::Relaxed), 0);

        // Non-interactive biometric read must fail before touching OS keychain.
        let before = platform.get_calls.load(Ordering::Relaxed);
        assert_eq!(
            keychain_get(&storage, &platform, "bio-acct", false, None)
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
                true,
                Some(KeychainPromptKind::Access)
            )
            .unwrap()
            .as_slice(),
            b"synthetic-bio-secret"
        );
        assert_eq!(
            keychain_get(&storage, &platform, "dev-acct", false, None)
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
                true,
                Some(KeychainPromptKind::Access)
            )
            .unwrap_err()
            .error,
            KeychainError::NotFound
        );
        assert_eq!(keychain_list(&storage).unwrap(), ["dev-acct"]);

        // Idempotent delete.
        keychain_delete(&storage, &platform, "dev-acct").unwrap();
        keychain_delete(&storage, &platform, "dev-acct").unwrap();
        assert!(keychain_list(&storage).unwrap().is_empty());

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
        assert!(keychain_list(&storage).unwrap().is_empty());
    }

    #[test]
    fn corrupt_index_recovers_and_list_never_touches_os_keychain() {
        let storage = MemoryAppStorage::new();
        let platform = DekStore::default();
        storage.write_atomic(INDEX_KEY, b"{corrupt").unwrap();
        assert!(keychain_list(&storage).unwrap().is_empty());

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
        let listed = keychain_list(&storage).unwrap();
        let elapsed = start.elapsed();
        assert_eq!(listed.len(), 50);
        assert_eq!(platform.get_calls.load(Ordering::Relaxed), get_before);
        assert_eq!(platform.list_calls.load(Ordering::Relaxed), list_before);
        assert!(elapsed.as_millis() < 50, "keychain_list took {elapsed:?}");
    }
}
