//! Device-local remote connection metadata. Secrets remain in Keychain.

use std::collections::HashSet;
use std::fmt;
use std::io;
use std::sync::{Arc, Mutex, MutexGuard};

use keeva_platform::AppStorage;
use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ConnectionKind {
    WebDav,
    Dropbox,
    OneDrive,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum OAuthProviderKind {
    Dropbox,
    OneDrive,
}

impl OAuthProviderKind {
    pub const ALL: [Self; 2] = [Self::Dropbox, Self::OneDrive];

    pub const fn connection_kind(self) -> ConnectionKind {
        match self {
            Self::Dropbox => ConnectionKind::Dropbox,
            Self::OneDrive => ConnectionKind::OneDrive,
        }
    }
}

impl ConnectionKind {
    pub const fn oauth_provider(self) -> Option<OAuthProviderKind> {
        match self {
            Self::WebDav => None,
            Self::Dropbox => Some(OAuthProviderKind::Dropbox),
            Self::OneDrive => Some(OAuthProviderKind::OneDrive),
        }
    }
}

#[derive(Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case", deny_unknown_fields)]
pub enum ConnectionMeta {
    WebDav {
        base_url: String,
    },
    Dropbox {
        account_id: String,
        #[serde(default)]
        email: Option<String>,
    },
    OneDrive {
        account_id: String,
        drive_id: String,
        #[serde(default)]
        email: Option<String>,
    },
}

impl ConnectionMeta {
    pub fn kind(&self) -> ConnectionKind {
        match self {
            Self::WebDav { .. } => ConnectionKind::WebDav,
            Self::Dropbox { .. } => ConnectionKind::Dropbox,
            Self::OneDrive { .. } => ConnectionKind::OneDrive,
        }
    }
}

impl fmt::Debug for ConnectionMeta {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("ConnectionMeta")
            .field("kind", &self.kind())
            .finish_non_exhaustive()
    }
}

#[derive(Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ConnectionRecord {
    pub connection_id: String,
    pub kind: ConnectionKind,
    pub display_name: String,
    pub meta: ConnectionMeta,
    pub keychain_account: String,
}

impl ConnectionRecord {
    pub fn webdav(
        connection_id: String,
        display_name: String,
        base_url: String,
        keychain_account: String,
    ) -> Self {
        Self {
            connection_id,
            kind: ConnectionKind::WebDav,
            display_name,
            meta: ConnectionMeta::WebDav { base_url },
            keychain_account,
        }
    }

    pub fn dropbox(
        connection_id: String,
        display_name: String,
        account_id: String,
        email: Option<String>,
        keychain_account: String,
    ) -> Self {
        Self {
            connection_id,
            kind: ConnectionKind::Dropbox,
            display_name,
            meta: ConnectionMeta::Dropbox { account_id, email },
            keychain_account,
        }
    }

    pub fn onedrive(
        connection_id: String,
        display_name: String,
        account_id: String,
        drive_id: String,
        email: Option<String>,
        keychain_account: String,
    ) -> Self {
        Self {
            connection_id,
            kind: ConnectionKind::OneDrive,
            display_name,
            meta: ConnectionMeta::OneDrive {
                account_id,
                drive_id,
                email,
            },
            keychain_account,
        }
    }

    pub fn webdav_base_url(&self) -> Option<&str> {
        match &self.meta {
            ConnectionMeta::WebDav { base_url } => Some(base_url.as_str()),
            ConnectionMeta::Dropbox { .. } | ConnectionMeta::OneDrive { .. } => None,
        }
    }

    pub fn is_lan_http(&self) -> bool {
        self.webdav_base_url()
            .is_some_and(crate::http::is_allowed_lan_http_url)
    }

    pub fn oauth_account_id(&self) -> Option<&str> {
        match &self.meta {
            ConnectionMeta::Dropbox { account_id, .. }
            | ConnectionMeta::OneDrive { account_id, .. } => Some(account_id.as_str()),
            ConnectionMeta::WebDav { .. } => None,
        }
    }

    pub fn dropbox_account_id(&self) -> Option<&str> {
        match &self.meta {
            ConnectionMeta::Dropbox { account_id, .. } => Some(account_id.as_str()),
            ConnectionMeta::WebDav { .. } | ConnectionMeta::OneDrive { .. } => None,
        }
    }

    pub fn dropbox_email(&self) -> Option<&str> {
        match &self.meta {
            ConnectionMeta::Dropbox { email, .. } => email.as_deref(),
            ConnectionMeta::WebDav { .. } | ConnectionMeta::OneDrive { .. } => None,
        }
    }

    pub fn onedrive_account_id(&self) -> Option<&str> {
        match &self.meta {
            ConnectionMeta::OneDrive { account_id, .. } => Some(account_id.as_str()),
            ConnectionMeta::WebDav { .. } | ConnectionMeta::Dropbox { .. } => None,
        }
    }

    pub fn onedrive_drive_id(&self) -> Option<&str> {
        match &self.meta {
            ConnectionMeta::OneDrive { drive_id, .. } => Some(drive_id.as_str()),
            ConnectionMeta::WebDav { .. } | ConnectionMeta::Dropbox { .. } => None,
        }
    }

    pub fn onedrive_email(&self) -> Option<&str> {
        match &self.meta {
            ConnectionMeta::OneDrive { email, .. } => email.as_deref(),
            ConnectionMeta::WebDav { .. } | ConnectionMeta::Dropbox { .. } => None,
        }
    }

    /// Safe UI subtitle: WebDAV host or OAuth account email. Never includes URL paths or credentials.
    pub fn subtitle(&self) -> Option<String> {
        match &self.meta {
            ConnectionMeta::WebDav { base_url } => url::Url::parse(base_url)
                .ok()
                .and_then(|u| u.host_str().map(str::to_owned)),
            ConnectionMeta::Dropbox { email, .. } | ConnectionMeta::OneDrive { email, .. } => email
                .as_deref()
                .map(str::trim)
                .filter(|value| !value.is_empty() && !value.chars().any(char::is_control))
                .map(str::to_owned),
        }
    }

    fn valid(&self) -> bool {
        !self.connection_id.is_empty()
            && self.connection_id.trim() == self.connection_id
            && !self.connection_id.chars().any(char::is_control)
            && !self.display_name.trim().is_empty()
            && self.keychain_account == format!("remote-connection-v1:{}", self.connection_id)
            && self.kind == self.meta.kind()
            && match &self.meta {
                ConnectionMeta::WebDav { base_url } => {
                    crate::remote::normalize_webdav_base_url(base_url).is_ok()
                }
                ConnectionMeta::Dropbox { account_id, email } => {
                    !account_id.trim().is_empty()
                        && !account_id.chars().any(char::is_control)
                        && email.as_deref().is_none_or(|value| {
                            !value.trim().is_empty() && !value.chars().any(char::is_control)
                        })
                }
                ConnectionMeta::OneDrive {
                    account_id,
                    drive_id,
                    email,
                } => {
                    !account_id.trim().is_empty()
                        && !account_id.chars().any(char::is_control)
                        && crate::remote::onedrive::valid_graph_id(drive_id)
                        && email.as_deref().is_none_or(|value| {
                            !value.trim().is_empty() && !value.chars().any(char::is_control)
                        })
                }
            }
    }
}

impl fmt::Debug for ConnectionRecord {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("ConnectionRecord").finish_non_exhaustive()
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ConnectionStoreError {
    InvalidConnection,
    IncompleteCatalog,
    TooLarge,
    Storage,
}

impl fmt::Display for ConnectionStoreError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(match self {
            Self::InvalidConnection => "invalid connection metadata",
            Self::IncompleteCatalog => "connection catalog is incomplete",
            Self::TooLarge => "connection catalog exceeds the size limit",
            Self::Storage => "connection catalog storage failed",
        })
    }
}

impl std::error::Error for ConnectionStoreError {}

const FILE_NAME: &str = "connections-v2.json";
const LEGACY_FILE_NAME: &str = "connections-v1.json";
const MAX_CATALOG_BYTES: usize = 4 * 1024 * 1024;

#[derive(Clone, Deserialize)]
#[serde(deny_unknown_fields)]
struct StoredV1 {
    version: u32,
    connections: Vec<ConnectionRecordV1>,
}

#[derive(Clone, Deserialize)]
#[serde(deny_unknown_fields)]
struct ConnectionRecordV1 {
    connection_id: String,
    kind: ConnectionKind,
    display_name: String,
    webdav_base_url: Option<String>,
    dropbox_account_id: Option<String>,
    keychain_account: String,
}

impl StoredV1 {
    fn into_v2(self) -> Option<Stored> {
        if self.version != 1 {
            return None;
        }
        let connections = self
            .connections
            .into_iter()
            .map(|old| match old.kind {
                ConnectionKind::WebDav => {
                    if old.dropbox_account_id.is_some() {
                        return None;
                    }
                    let base_url = old.webdav_base_url?;
                    Some(ConnectionRecord::webdav(
                        old.connection_id,
                        old.display_name,
                        base_url,
                        old.keychain_account,
                    ))
                }
                ConnectionKind::Dropbox => {
                    if old.webdav_base_url.is_some() {
                        return None;
                    }
                    let account_id = old.dropbox_account_id?;
                    Some(ConnectionRecord::dropbox(
                        old.connection_id,
                        old.display_name,
                        account_id,
                        None,
                        old.keychain_account,
                    ))
                }
                ConnectionKind::OneDrive => None,
            })
            .collect::<Option<Vec<_>>>()?;
        let stored = Stored {
            version: 2,
            connections,
        };
        stored.valid().then_some(stored)
    }
}

#[derive(Clone, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Stored {
    version: u32,
    connections: Vec<ConnectionRecord>,
}

impl Stored {
    fn valid(&self) -> bool {
        let mut ids = HashSet::new();
        self.version == 2
            && self
                .connections
                .iter()
                .all(|record| record.valid() && ids.insert(&record.connection_id))
    }
}

struct State {
    stored: Stored,
    complete: bool,
}

struct BoundedCatalogBuffer {
    bytes: Vec<u8>,
    overflowed: bool,
}

impl BoundedCatalogBuffer {
    fn encode(stored: &Stored) -> Result<Vec<u8>, ConnectionStoreError> {
        let mut buffer = Self {
            bytes: Vec::with_capacity(256),
            overflowed: false,
        };
        match serde_json::to_writer_pretty(&mut buffer, stored) {
            Ok(()) => Ok(buffer.bytes),
            Err(_) if buffer.overflowed => Err(ConnectionStoreError::TooLarge),
            Err(_) => Err(ConnectionStoreError::Storage),
        }
    }
}

impl io::Write for BoundedCatalogBuffer {
    fn write(&mut self, chunk: &[u8]) -> io::Result<usize> {
        let next_len = self
            .bytes
            .len()
            .checked_add(chunk.len())
            .filter(|&len| len <= MAX_CATALOG_BYTES);
        if next_len.is_none() {
            self.overflowed = true;
            return Err(io::Error::new(
                io::ErrorKind::FileTooLarge,
                "connection catalog exceeds size limit",
            ));
        }
        self.bytes.extend_from_slice(chunk);
        Ok(chunk.len())
    }

    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

/// Thread-safe catalog. Each mutation is published after its disk commit.
pub struct ConnectionsStore {
    storage: Arc<dyn AppStorage>,
    state: Mutex<State>,
}

impl ConnectionsStore {
    /// The second value reports catalog corruption or an unreadable catalog.
    pub fn load(storage: Arc<dyn AppStorage>) -> (Self, bool) {
        let empty = || Stored {
            version: 2,
            connections: Vec::new(),
        };
        let (stored, complete) = match storage.read_bounded(FILE_NAME, MAX_CATALOG_BYTES) {
            Ok(Some(bytes)) => match serde_json::from_slice::<Stored>(&bytes) {
                Ok(stored) if stored.valid() => (stored, true),
                _ => (empty(), false),
            },
            Ok(None) => match storage.read_bounded(LEGACY_FILE_NAME, MAX_CATALOG_BYTES) {
                Ok(Some(bytes)) => match serde_json::from_slice::<StoredV1>(&bytes)
                    .ok()
                    .and_then(StoredV1::into_v2)
                {
                    Some(migrated) => match BoundedCatalogBuffer::encode(&migrated)
                        .ok()
                        .and_then(|encoded| storage.write_atomic(FILE_NAME, &encoded).ok())
                    {
                        Some(()) => (migrated, true),
                        None => (empty(), false),
                    },
                    None => (empty(), false),
                },
                Ok(None) => (empty(), true),
                Err(_) => (empty(), false),
            },
            Err(_) => (empty(), false),
        };
        (
            Self {
                storage,
                state: Mutex::new(State { stored, complete }),
            },
            !complete,
        )
    }

    /// Only a complete catalog can authorize a Keychain cleanup.
    pub fn is_complete(&self) -> bool {
        self.lock().complete
    }

    pub fn list(&self) -> Vec<ConnectionRecord> {
        self.lock().stored.connections.clone()
    }

    pub fn get(&self, connection_id: &str) -> Option<ConnectionRecord> {
        self.lock()
            .stored
            .connections
            .iter()
            .find(|record| record.connection_id == connection_id)
            .cloned()
    }

    pub fn keychain_accounts(&self) -> Vec<String> {
        self.lock()
            .stored
            .connections
            .iter()
            .map(|record| record.keychain_account.clone())
            .collect()
    }

    pub fn upsert(&self, record: ConnectionRecord) -> Result<(), ConnectionStoreError> {
        self.update(|stored| {
            if let Some(existing) = stored
                .connections
                .iter_mut()
                .find(|existing| existing.connection_id == record.connection_id)
            {
                *existing = record;
            } else {
                stored.connections.push(record);
            }
        })
    }

    pub fn remove(
        &self,
        connection_id: &str,
    ) -> Result<Option<ConnectionRecord>, ConnectionStoreError> {
        self.update(|stored| {
            stored
                .connections
                .iter()
                .position(|record| record.connection_id == connection_id)
                .map(|index| stored.connections.remove(index))
        })
    }

    fn update<T>(&self, change: impl FnOnce(&mut Stored) -> T) -> Result<T, ConnectionStoreError> {
        let mut state = self.lock();
        if !state.complete {
            return Err(ConnectionStoreError::IncompleteCatalog);
        }
        let mut candidate = state.stored.clone();
        let result = change(&mut candidate);
        if !candidate.valid() {
            return Err(ConnectionStoreError::InvalidConnection);
        }
        let encoded = BoundedCatalogBuffer::encode(&candidate)?;
        self.storage
            .write_atomic(FILE_NAME, &encoded)
            .map_err(|_| ConnectionStoreError::Storage)?;
        state.stored = candidate;
        Ok(result)
    }

    fn lock(&self) -> MutexGuard<'_, State> {
        // The live state changes only after a completed disk commit.
        self.state.lock().unwrap_or_else(|error| error.into_inner())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use keeva_platform::MemoryAppStorage;

    fn synthetic_record() -> ConnectionRecord {
        ConnectionRecord::webdav(
            "synthetic-connection".into(),
            "Synthetic connection".into(),
            "https://synthetic.example/dav/".into(),
            "remote-connection-v1:synthetic-connection".into(),
        )
    }

    #[test]
    fn connection_debug_redacts_all_metadata() {
        let record = synthetic_record();
        assert!(
            format!("{record:?}") == "ConnectionRecord { .. }",
            "Debug must not disclose connection metadata"
        );
        assert!(
            !format!("{:?}", record.meta).contains("synthetic"),
            "ConnectionMeta Debug must not disclose URL, email, or account_id"
        );
    }

    #[test]
    fn failed_catalog_commits_do_not_publish_updates_or_removals() {
        let storage = Arc::new(MemoryAppStorage::new());
        let (store, _) = ConnectionsStore::load(storage.clone());
        let original = synthetic_record();
        assert!(
            store.upsert(original.clone()).is_ok(),
            "valid catalog must persist"
        );
        storage.set_file_is_dir(FILE_NAME, true);
        let mut updated = original.clone();
        updated.display_name = "Synthetic updated connection".into();
        assert!(
            store.upsert(updated) == Err(ConnectionStoreError::Storage),
            "failed commit must report storage failure"
        );
        assert!(
            store.get(&original.connection_id) == Some(original.clone()),
            "failed update must retain committed state"
        );
        assert!(
            store.remove(&original.connection_id) == Err(ConnectionStoreError::Storage),
            "failed removal must report storage failure"
        );
        assert!(
            store.get(&original.connection_id) == Some(original),
            "failed removal must retain committed state"
        );
        let (reloaded, corrupted) = ConnectionsStore::load(storage);
        assert!(
            corrupted && !reloaded.is_complete(),
            "catalog directory must not authorize credential cleanup"
        );
        assert!(
            reloaded.list().is_empty(),
            "catalog directory must expose no records"
        );
    }

    #[test]
    fn malformed_or_unknown_fields_fail_closed() {
        for bytes in [
            b"{".as_slice(),
            br#"{"version":2,"connections":[],"password":"synthetic-secret"}"#.as_slice(),
            br#"{"version":2,"connections":[{"connection_id":"synthetic-id","kind":"dropbox","display_name":"Synthetic","meta":{"kind":"dropbox","account_id":"synthetic-account"},"keychain_account":"remote-connection-v1:synthetic-id","access_token":"synthetic-token"}]}"#.as_slice(),
        ] {
            let storage = Arc::new(MemoryAppStorage::new());
            storage.seed_bytes(FILE_NAME, bytes);
            let (store, corrupted) = ConnectionsStore::load(storage.clone());
            assert!(corrupted && !store.is_complete(), "malformed or credential-bearing metadata must fail closed");
            assert!(store.list().is_empty(), "untrusted metadata must expose no records");
            assert!(storage.read_raw(FILE_NAME).as_deref() == Some(bytes), "corrupt metadata must remain unchanged");
        }
    }

    #[test]
    fn dropbox_metadata_updates_and_removal_persist() {
        let storage = Arc::new(MemoryAppStorage::new());
        let (store, _) = ConnectionsStore::load(storage.clone());
        let mut record = ConnectionRecord::dropbox(
            "synthetic-connection".into(),
            "Synthetic connection".into(),
            "synthetic-dropbox-account".into(),
            Some("synthetic@example.invalid".into()),
            "remote-connection-v1:synthetic-connection".into(),
        );
        assert!(
            store.upsert(record.clone()).is_ok(),
            "Dropbox metadata must persist"
        );
        record.display_name = "Synthetic renamed connection".into();
        assert!(
            store.upsert(record.clone()).is_ok(),
            "existing metadata must update"
        );
        let (reloaded, corrupted) = ConnectionsStore::load(storage.clone());
        assert!(
            !corrupted && reloaded.list() == [record.clone()],
            "update must preserve one record per ID"
        );
        assert!(
            reloaded.remove(&record.connection_id) == Ok(Some(record)),
            "successful removal must return committed metadata"
        );
        let (removed, corrupted) = ConnectionsStore::load(storage);
        assert!(
            !corrupted && removed.is_complete(),
            "empty committed catalog must remain complete"
        );
        assert!(
            removed.list().is_empty() && removed.keychain_accounts().is_empty(),
            "removed metadata and accounts must stay removed"
        );
        assert!(
            removed.remove("synthetic-missing") == Ok(None),
            "missing removal must return no record"
        );
    }

    #[test]
    fn unreadable_catalog_does_not_authorize_credential_cleanup() {
        let storage = Arc::new(MemoryAppStorage::new());
        storage.seed_bytes(FILE_NAME, br#"{"version":2,"connections":[]}"#);
        storage.set_file_mode(FILE_NAME, 0o000);
        let (store, corrupted) = ConnectionsStore::load(storage);
        assert!(corrupted, "an unreadable catalog is not a missing catalog");
        assert!(
            !store.is_complete(),
            "unreadable catalog cannot authorize credential cleanup"
        );
        assert!(
            store.remove("synthetic-connection") == Err(ConnectionStoreError::IncompleteCatalog),
            "unreadable catalog must reject writes"
        );
    }

    #[test]
    fn catalog_size_limit_rejects_reads_and_writes() {
        let storage = Arc::new(MemoryAppStorage::new());
        let (store, _) = ConnectionsStore::load(storage.clone());
        let record = ConnectionRecord::dropbox(
            "synthetic-large".into(),
            "x".repeat(4 * 1024 * 1024),
            "synthetic-account".into(),
            None,
            "remote-connection-v1:synthetic-large".into(),
        );
        assert!(
            store.upsert(record) == Err(ConnectionStoreError::TooLarge),
            "catalog over 4 MiB must reject persistence"
        );
        assert!(
            store.list().is_empty(),
            "oversized metadata must not publish"
        );
        assert!(
            !storage.exists(FILE_NAME).unwrap(),
            "oversized metadata must not create a catalog"
        );
        let prefix = br#"{"version":2,"connections":[]}"#;
        let mut bytes = vec![b' '; 4 * 1024 * 1024 + 1];
        bytes[..prefix.len()].copy_from_slice(prefix);
        storage.seed_bytes(FILE_NAME, bytes);
        let (reloaded, corrupted) = ConnectionsStore::load(storage.clone());
        assert!(corrupted, "catalog over 4 MiB must fail closed on load");
        assert!(
            !reloaded.is_complete(),
            "oversized catalog cannot authorize credential cleanup"
        );
        assert!(
            reloaded.list().is_empty(),
            "oversized catalog must not expose records"
        );
        assert!(
            storage.read_raw(FILE_NAME).unwrap().len() == 4 * 1024 * 1024 + 1,
            "oversized evidence must remain unchanged"
        );
    }

    #[test]
    fn invalid_connection_metadata_cannot_load_or_persist() {
        let valid = ConnectionRecord::webdav(
            "synthetic-validated".into(),
            "Synthetic connection".into(),
            "https://synthetic.example/dav/".into(),
            "remote-connection-v1:synthetic-validated".into(),
        );
        let mut invalid = valid.clone();
        invalid.keychain_account = "unrelated-keychain-account".into();
        let mut cases = vec![invalid];
        for url in [
            "http://synthetic.example/dav/",
            "https://synthetic-user:synthetic-secret@synthetic.example/dav/",
            "https://synthetic.example/dav/?token=synthetic-token",
            "https://synthetic.example/dav/#synthetic-fragment",
        ] {
            let mut invalid = valid.clone();
            invalid.meta = ConnectionMeta::WebDav {
                base_url: url.into(),
            };
            cases.push(invalid);
        }
        let mut invalid = valid.clone();
        invalid.connection_id.clear();
        cases.push(invalid);
        let mut invalid = valid.clone();
        invalid.meta = ConnectionMeta::Dropbox {
            account_id: "synthetic-account".into(),
            email: None,
        };
        cases.push(invalid);
        let mut invalid = valid;
        invalid.kind = ConnectionKind::Dropbox;
        cases.push(invalid);
        let mut bad_onedrive = ConnectionRecord::onedrive(
            "synthetic-onedrive".into(),
            "Synthetic OneDrive".into(),
            "synthetic-account".into(),
            "invalid/drive".into(),
            Some("synthetic@example.invalid".into()),
            "remote-connection-v1:synthetic-onedrive".into(),
        );
        cases.push(bad_onedrive.clone());
        bad_onedrive.meta = ConnectionMeta::OneDrive {
            account_id: "   ".into(),
            drive_id: "b!valid-drive".into(),
            email: None,
        };
        cases.push(bad_onedrive);
        for (index, record) in cases.into_iter().enumerate() {
            let storage = Arc::new(MemoryAppStorage::new());
            let (store, _) = ConnectionsStore::load(storage.clone());
            assert!(
                store.upsert(record.clone()) == Err(ConnectionStoreError::InvalidConnection),
                "case {index}: invalid metadata must reject persistence"
            );
            assert!(
                store.list().is_empty(),
                "case {index}: rejected metadata must not publish"
            );
            assert!(
                !storage.exists(FILE_NAME).unwrap(),
                "case {index}: rejected metadata must not create a catalog"
            );
            let catalog = serde_json::json!({"version": 2, "connections": [record]});
            storage.seed_bytes(FILE_NAME, serde_json::to_vec(&catalog).unwrap());
            let (reloaded, corrupted) = ConnectionsStore::load(storage);
            assert!(
                corrupted,
                "case {index}: invalid metadata must fail closed on load"
            );
            assert!(
                !reloaded.is_complete(),
                "case {index}: invalid metadata cannot authorize credential cleanup"
            );
            assert!(
                reloaded.list().is_empty(),
                "case {index}: invalid metadata must not be exposed"
            );
        }
    }

    #[test]
    fn duplicate_connection_ids_fail_closed() {
        let storage = Arc::new(MemoryAppStorage::new());
        let record = serde_json::json!({
            "connection_id": "synthetic-duplicate",
            "kind": "web_dav",
            "display_name": "Synthetic connection",
            "meta": {
                "kind": "web_dav",
                "base_url": "https://synthetic.example/dav/"
            },
            "keychain_account": "remote-connection-v1:synthetic-duplicate"
        });
        let catalog = serde_json::json!({
            "version": 2,
            "connections": [record.clone(), record]
        });
        storage.seed_bytes(FILE_NAME, serde_json::to_vec(&catalog).unwrap());
        let (store, corrupted) = ConnectionsStore::load(storage);
        assert!(corrupted, "duplicate IDs must invalidate the whole catalog");
        assert!(
            !store.is_complete(),
            "duplicate IDs cannot authorize credential cleanup"
        );
        assert!(
            store.list().is_empty(),
            "duplicate records must not be exposed"
        );
    }

    #[test]
    fn unknown_catalog_version_fails_closed_and_preserves_evidence() {
        let storage = Arc::new(MemoryAppStorage::new());
        let bytes = br#"{"version":3,"connections":[]}"#;
        storage.seed_bytes(FILE_NAME, bytes);
        let (store, corrupted) = ConnectionsStore::load(storage.clone());
        assert!(corrupted, "unknown schema version must report corruption");
        assert!(
            !store.is_complete(),
            "unknown schema cannot authorize credential cleanup"
        );
        assert!(
            store.list().is_empty(),
            "untrusted records must not be exposed"
        );
        assert!(
            store.keychain_accounts().is_empty(),
            "untrusted accounts must not be exposed"
        );
        let record = ConnectionRecord::webdav(
            "synthetic-new".into(),
            "Synthetic connection".into(),
            "https://synthetic.example/dav/".into(),
            "remote-connection-v1:synthetic-new".into(),
        );
        assert!(
            store.upsert(record) == Err(ConnectionStoreError::IncompleteCatalog),
            "incomplete catalog must reject writes"
        );
        assert!(
            store.remove("synthetic-new") == Err(ConnectionStoreError::IncompleteCatalog),
            "incomplete catalog must reject removal"
        );
        assert!(
            storage.read_raw(FILE_NAME).as_deref() == Some(bytes.as_slice()),
            "failed mutations must preserve corruption evidence"
        );
    }

    #[test]
    fn valid_connections_persist_and_reload() {
        let storage = Arc::new(MemoryAppStorage::new());
        let (store, corrupted) = ConnectionsStore::load(storage.clone());
        assert!(!corrupted, "missing catalog must not report corruption");
        assert!(store.is_complete(), "missing catalog must be complete");
        let record = ConnectionRecord::webdav(
            "synthetic-connection".into(),
            "Synthetic connection".into(),
            "https://synthetic.example/dav/".into(),
            "remote-connection-v1:synthetic-connection".into(),
        );
        assert!(
            store.upsert(record.clone()).is_ok(),
            "valid metadata must persist"
        );
        let (reloaded, corrupted) = ConnectionsStore::load(storage);
        assert!(!corrupted, "valid catalog must reload");
        assert!(reloaded.is_complete(), "valid catalog must be complete");
        assert!(
            reloaded.get("synthetic-connection") == Some(record),
            "reload must preserve metadata"
        );
        assert!(
            reloaded.keychain_accounts() == ["remote-connection-v1:synthetic-connection"],
            "account must preserve the connection namespace"
        );
    }

    #[test]
    fn exact_max_catalog_bytes_persists_pretty_and_one_byte_over_rejects_too_large() {
        let storage = Arc::new(MemoryAppStorage::new());
        let (store, _) = ConnectionsStore::load(storage.clone());
        let mut record = ConnectionRecord::dropbox(
            "synthetic-connection".into(),
            String::new(),
            "synthetic-account".into(),
            None,
            "remote-connection-v1:synthetic-connection".into(),
        );
        let overhead = serde_json::to_vec_pretty(&Stored {
            version: 2,
            connections: vec![record.clone()],
        })
        .unwrap()
        .len();
        let exact_fill = MAX_CATALOG_BYTES - overhead;
        record.display_name = "a".repeat(exact_fill);
        store
            .upsert(record.clone())
            .expect("catalog at exact MAX_CATALOG_BYTES must persist");
        let persisted = storage.read_raw(FILE_NAME).unwrap();
        assert_eq!(persisted.len(), MAX_CATALOG_BYTES);

        let mut too_big = record.clone();
        too_big.display_name.push('b');
        assert_eq!(
            store.upsert(too_big),
            Err(ConnectionStoreError::TooLarge),
            "catalog one byte over MAX_CATALOG_BYTES must reject without modifying disk"
        );
        assert_eq!(storage.read_raw(FILE_NAME).unwrap(), persisted);
        let (reloaded, corrupted) = ConnectionsStore::load(storage);
        assert!(!corrupted && reloaded.list() == [record]);
    }

    #[test]
    fn migrates_v1_catalog_to_v2_and_preserves_backup() {
        let storage = Arc::new(MemoryAppStorage::new());
        let v1 = serde_json::to_vec(&serde_json::json!({
            "version": 1,
            "connections": [
                {
                    "connection_id": "dav-1",
                    "kind": "web_dav",
                    "display_name": "Synthetic DAV",
                    "webdav_base_url": "https://dav.example.invalid/keeva/",
                    "dropbox_account_id": null,
                    "keychain_account": "remote-connection-v1:dav-1"
                },
                {
                    "connection_id": "dbx-1",
                    "kind": "dropbox",
                    "display_name": "Synthetic Dropbox",
                    "webdav_base_url": null,
                    "dropbox_account_id": "acct-1",
                    "keychain_account": "remote-connection-v1:dbx-1"
                }
            ]
        }))
        .unwrap();
        storage.seed_bytes(LEGACY_FILE_NAME, v1.clone());
        let (store, corrupted) = ConnectionsStore::load(storage.clone());
        assert!(!corrupted && store.is_complete());
        let list = store.list();
        assert_eq!(list.len(), 2);
        assert_eq!(list[0].subtitle().as_deref(), Some("dav.example.invalid"));
        assert_eq!(list[1].dropbox_account_id(), Some("acct-1"));
        assert_eq!(
            storage.read_raw(LEGACY_FILE_NAME).as_deref(),
            Some(v1.as_slice())
        );
        let persisted_v2: Stored =
            serde_json::from_slice(&storage.read_raw(FILE_NAME).unwrap()).unwrap();
        assert_eq!(persisted_v2.version, 2);
        assert_eq!(persisted_v2.connections, list);
    }

    #[test]
    fn corrupt_v1_or_failed_v2_write_fails_closed() {
        let storage = Arc::new(MemoryAppStorage::new());
        storage.seed_bytes(LEGACY_FILE_NAME, br#"{"version":1,"connections":[{}]}"#);
        let (store, corrupted) = ConnectionsStore::load(storage);
        assert!(corrupted && !store.is_complete() && store.list().is_empty());

        let storage = Arc::new(MemoryAppStorage::new());
        let v1 = br#"{"version":1,"connections":[]}"#;
        storage.seed_bytes(LEGACY_FILE_NAME, v1);
        storage.set_fail_next_write(Some(keeva_platform::AppStorageWriteError::NotPublished(
            io::Error::new(io::ErrorKind::PermissionDenied, "injected"),
        )));
        let (store, corrupted) = ConnectionsStore::load(storage.clone());
        assert!(corrupted && !store.is_complete());
        assert_eq!(
            storage.read_raw(LEGACY_FILE_NAME).as_deref(),
            Some(v1.as_slice())
        );
        assert!(!storage.exists(FILE_NAME).unwrap());
    }

    #[test]
    fn v2_catalog_takes_precedence_over_legacy_v1_backup() {
        let storage = Arc::new(MemoryAppStorage::new());
        storage.seed_bytes(LEGACY_FILE_NAME, b"{broken-backup");
        let record = synthetic_record();
        let v2 = serde_json::to_vec(&Stored {
            version: 2,
            connections: vec![record.clone()],
        })
        .unwrap();
        storage.seed_bytes(FILE_NAME, v2);
        let (store, corrupted) = ConnectionsStore::load(storage);
        assert!(!corrupted && store.is_complete());
        assert_eq!(store.list(), [record]);
    }
}
