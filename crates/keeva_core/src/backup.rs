//! Device-local vault backup configuration, status persistence, and pure target checks.
//!
//! Backups are stored in `backups-v1.json`, isolated from `access-v2.json`.
//! They never participate in opening, switching, syncing, autofill, or offline cache.

use std::fmt;
use std::io;
use std::sync::{Arc, Mutex};

use keeva_platform::{AppStorage, FileIdentity};
use serde::{Deserialize, Serialize};
use sha2::{Digest as _, Sha256};

use crate::recent::RecentVault;
use crate::remote::{RemoteError, VaultSource};

pub const FILE_NAME: &str = "backups-v1.json";
const SCHEMA_VERSION: u32 = 1;
const MAX_CATALOG_BYTES: usize = 1024 * 1024;
const MAX_RECORDS: usize = 512;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum BackupTargetKind {
    Local,
    WebDav,
    Dropbox,
    OneDrive,
}

#[derive(Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case", deny_unknown_fields)]
pub enum BackupTarget {
    Local {
        reference: String,
        #[serde(default)]
        identity: Option<FileIdentity>,
    },
    WebDav {
        connection_id: String,
        remote_path: String,
    },
    Dropbox {
        connection_id: String,
        path_display: String,
    },
    OneDrive {
        connection_id: String,
        drive_id: String,
        path_display: String,
    },
}

impl BackupTarget {
    pub fn kind(&self) -> BackupTargetKind {
        match self {
            Self::Local { .. } => BackupTargetKind::Local,
            Self::WebDav { .. } => BackupTargetKind::WebDav,
            Self::Dropbox { .. } => BackupTargetKind::Dropbox,
            Self::OneDrive { .. } => BackupTargetKind::OneDrive,
        }
    }

    pub fn connection_id(&self) -> Option<&str> {
        match self {
            Self::Local { .. } => None,
            Self::WebDav { connection_id, .. }
            | Self::Dropbox { connection_id, .. }
            | Self::OneDrive { connection_id, .. } => Some(connection_id.as_str()),
        }
    }

    pub fn local_reference(&self) -> Option<&str> {
        match self {
            Self::Local { reference, .. } => Some(reference.as_str()),
            Self::WebDav { .. } | Self::Dropbox { .. } | Self::OneDrive { .. } => None,
        }
    }

    pub fn local_identity(&self) -> Option<&FileIdentity> {
        match self {
            Self::Local { identity, .. } => identity.as_ref(),
            Self::WebDav { .. } | Self::Dropbox { .. } | Self::OneDrive { .. } => None,
        }
    }

    pub fn remote_path(&self) -> Option<&str> {
        match self {
            Self::Local { .. } => None,
            Self::WebDav { remote_path, .. } => Some(remote_path.as_str()),
            Self::Dropbox { path_display, .. } | Self::OneDrive { path_display, .. } => {
                Some(path_display.as_str())
            }
        }
    }

    fn valid(&self) -> bool {
        match self {
            Self::Local { reference, .. } => {
                !reference.is_empty() && !reference.chars().any(char::is_control)
            }
            Self::WebDav {
                connection_id,
                remote_path,
            } => valid_non_empty_id(connection_id) && valid_remote_file_path(remote_path),
            Self::Dropbox {
                connection_id,
                path_display,
            } => valid_non_empty_id(connection_id) && valid_remote_file_path(path_display),
            Self::OneDrive {
                connection_id,
                drive_id,
                path_display,
            } => {
                valid_non_empty_id(connection_id)
                    && crate::remote::onedrive::valid_graph_id(drive_id)
                    && valid_remote_file_path(path_display)
            }
        }
    }
}

impl fmt::Debug for BackupTarget {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("BackupTarget")
            .field("kind", &self.kind())
            .finish_non_exhaustive()
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum BackupFailureReason {
    NotFound,
    PermissionDenied,
    AuthExpired,
    NetworkUnavailable,
    TooLarge,
    TargetConflict,
    InvalidPath,
    WriteFailed,
    RemoteUnavailable,
}

impl BackupFailureReason {
    pub fn from_remote_error(error: RemoteError) -> Self {
        match error {
            RemoteError::NotFound => Self::NotFound,
            RemoteError::AuthExpired => Self::AuthExpired,
            RemoteError::NetworkUnavailable
            | RemoteError::TlsFailed
            | RemoteError::Busy
            | RemoteError::InvalidResponse => Self::NetworkUnavailable,
            RemoteError::TooLarge => Self::TooLarge,
            RemoteError::InvalidPath | RemoteError::InvalidUrl => Self::InvalidPath,
            RemoteError::DropboxNotConfigured
            | RemoteError::OneDriveNotConfigured
            | RemoteError::InvalidConnection
            | RemoteError::Unsupported
            | RemoteError::InsecureTransport
            | RemoteError::Keychain
            | RemoteError::Storage
            | RemoteError::NotStarted => Self::RemoteUnavailable,
        }
    }

    pub fn from_file_error(error: keeva_platform::FileError) -> Self {
        use keeva_platform::FileError;
        match error {
            FileError::NotFound => Self::NotFound,
            FileError::PermissionDenied => Self::PermissionDenied,
            FileError::TooLarge => Self::TooLarge,
            FileError::AlreadyExists => Self::TargetConflict,
            FileError::InvalidReference => Self::InvalidPath,
            FileError::Io
            | FileError::OutcomeUncertain
            | FileError::Unsupported
            | FileError::Unexpected => Self::WriteFailed,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "state", content = "reason", rename_all = "snake_case")]
pub enum BackupPersistedStatus {
    Synced,
    Pending,
    Failed(BackupFailureReason),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BackupStatusKind {
    Synced,
    Running,
    Pending,
    Failed,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BackupError {
    NotStarted,
    NotFound,
    VaultUnavailable,
    Busy,
    InstallDirectory,
    SameLocation,
    InvalidPath,
    NotWritable,
    StorageFailed,
    WriteFailed,
    ReadFailed,
    Remote(RemoteError),
}

impl From<crate::remote::LocalDirError> for BackupError {
    fn from(value: crate::remote::LocalDirError) -> Self {
        match value {
            crate::remote::LocalDirError::InstallDirectory => Self::InstallDirectory,
            crate::remote::LocalDirError::Empty | crate::remote::LocalDirError::ControlChars => {
                Self::InvalidPath
            }
        }
    }
}

impl From<RemoteError> for BackupError {
    fn from(value: RemoteError) -> Self {
        Self::Remote(value)
    }
}

#[derive(Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct VaultBackupRecord {
    pub vault_id: String,
    pub target: BackupTarget,
    pub display_directory: String,
    pub file_name: String,
    pub status: BackupPersistedStatus,
    #[serde(default)]
    pub last_backed_up_ms: Option<u64>,
    #[serde(default)]
    pub last_backed_up_sha256: Option<String>,
    #[serde(default)]
    pub pending_primary_sha256: Option<String>,
}

impl VaultBackupRecord {
    fn valid(&self) -> bool {
        valid_non_empty_id(&self.vault_id)
            && self.target.valid()
            && !self.file_name.trim().is_empty()
            && !self.file_name.chars().any(char::is_control)
            && !self.display_directory.chars().any(char::is_control)
            && self
                .last_backed_up_sha256
                .as_deref()
                .is_none_or(valid_sha256_hex)
            && self
                .pending_primary_sha256
                .as_deref()
                .is_none_or(valid_sha256_hex)
    }
}

impl fmt::Debug for VaultBackupRecord {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("VaultBackupRecord")
            .field("vault_id", &self.vault_id)
            .field("target_kind", &self.target.kind())
            .field("status", &self.status)
            .finish_non_exhaustive()
    }
}

/// Safe UI projection of a vault backup record. Never exposes local OS references or hashes.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct VaultBackupSummary {
    pub vault_id: String,
    pub target_kind: BackupTargetKind,
    pub connection_id: Option<String>,
    pub connection_label: Option<String>,
    pub display_directory: String,
    pub file_name: String,
    pub status: BackupStatusKind,
    pub failure_reason: Option<BackupFailureReason>,
    pub last_backed_up_ms: Option<u64>,
    pub can_reveal_in_file_manager: bool,
}

#[derive(Clone, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Stored {
    version: u32,
    records: Vec<VaultBackupRecord>,
}

impl Stored {
    fn empty() -> Self {
        Self {
            version: SCHEMA_VERSION,
            records: Vec::new(),
        }
    }

    fn valid(&self) -> bool {
        if self.version != SCHEMA_VERSION || self.records.len() > MAX_RECORDS {
            return false;
        }
        let mut seen = std::collections::HashSet::with_capacity(self.records.len());
        self.records
            .iter()
            .all(|record| record.valid() && seen.insert(record.vault_id.as_str()))
    }
}

pub struct BackupStore {
    storage: Arc<dyn AppStorage>,
    stored: Mutex<Stored>,
}

impl BackupStore {
    /// Load `backups-v1.json`. Returns `(store, corrupt)`.
    /// Corruption never blocks startup or touches `access-v2.json`.
    pub fn load(storage: Arc<dyn AppStorage>) -> (Self, bool) {
        let (stored, corrupt) = match storage.read_bounded(FILE_NAME, MAX_CATALOG_BYTES) {
            Ok(Some(bytes)) => match serde_json::from_slice::<Stored>(&bytes) {
                Ok(parsed) if parsed.valid() => (parsed, false),
                _ => (Stored::empty(), true),
            },
            Ok(None) => (Stored::empty(), false),
            Err(_) => (Stored::empty(), true),
        };
        (
            Self {
                storage,
                stored: Mutex::new(stored),
            },
            corrupt,
        )
    }

    pub fn list(&self) -> Vec<VaultBackupRecord> {
        self.stored
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .records
            .clone()
    }

    pub fn get(&self, vault_id: &str) -> Option<VaultBackupRecord> {
        self.stored
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .records
            .iter()
            .find(|r| r.vault_id == vault_id)
            .cloned()
    }

    pub fn vault_ids_for_connection(&self, connection_id: &str) -> Vec<String> {
        self.stored
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .records
            .iter()
            .filter(|r| r.target.connection_id() == Some(connection_id))
            .map(|r| r.vault_id.clone())
            .collect()
    }

    /// Insert or replace a single vault backup record and persist atomically.
    /// Returns the previous record (if any) so callers can release replaced local references.
    pub fn upsert(&self, record: VaultBackupRecord) -> io::Result<Option<VaultBackupRecord>> {
        if !record.valid() {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "invalid backup record",
            ));
        }
        let mut guard = self.stored.lock().unwrap_or_else(|e| e.into_inner());
        let mut next = guard.clone();
        let previous = if let Some(idx) = next
            .records
            .iter()
            .position(|r| r.vault_id == record.vault_id)
        {
            Some(std::mem::replace(&mut next.records[idx], record))
        } else {
            if next.records.len() >= MAX_RECORDS {
                return Err(io::Error::other("backup record limit exceeded"));
            }
            next.records.push(record);
            None
        };
        crate::write_json(self.storage.as_ref(), FILE_NAME, &next)?;
        *guard = next;
        Ok(previous)
    }

    pub fn update_existing(&self, record: VaultBackupRecord) -> io::Result<bool> {
        if !record.target.valid() || record.vault_id.trim().is_empty() {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "invalid backup record",
            ));
        }
        let mut guard = self.stored.lock().unwrap_or_else(|e| e.into_inner());
        let Some(idx) = guard
            .records
            .iter()
            .position(|r| r.vault_id == record.vault_id)
        else {
            return Ok(false);
        };
        let mut next = guard.clone();
        next.records[idx] = record;
        crate::write_json(self.storage.as_ref(), FILE_NAME, &next)?;
        *guard = next;
        Ok(true)
    }

    pub fn remove(&self, vault_id: &str) -> io::Result<Option<VaultBackupRecord>> {
        let mut guard = self.stored.lock().unwrap_or_else(|e| e.into_inner());
        let Some(idx) = guard.records.iter().position(|r| r.vault_id == vault_id) else {
            return Ok(None);
        };
        let mut next = guard.clone();
        let removed = next.records.remove(idx);
        crate::write_json(self.storage.as_ref(), FILE_NAME, &next)?;
        *guard = next;
        Ok(Some(removed))
    }

    pub fn remove_by_connection(&self, connection_id: &str) -> io::Result<Vec<VaultBackupRecord>> {
        let mut guard = self.stored.lock().unwrap_or_else(|e| e.into_inner());
        if !guard
            .records
            .iter()
            .any(|r| r.target.connection_id() == Some(connection_id))
        {
            return Ok(Vec::new());
        }
        let mut next = guard.clone();
        let mut removed = Vec::new();
        next.records.retain(|r| {
            if r.target.connection_id() == Some(connection_id) {
                removed.push(r.clone());
                false
            } else {
                true
            }
        });
        crate::write_json(self.storage.as_ref(), FILE_NAME, &next)?;
        *guard = next;
        Ok(removed)
    }

    pub fn remove_by_vault_ids(&self, vault_ids: &[String]) -> io::Result<Vec<VaultBackupRecord>> {
        if vault_ids.is_empty() {
            return Ok(Vec::new());
        }
        let mut guard = self.stored.lock().unwrap_or_else(|e| e.into_inner());
        if !guard
            .records
            .iter()
            .any(|r| vault_ids.iter().any(|id| id == &r.vault_id))
        {
            return Ok(Vec::new());
        }
        let mut next = guard.clone();
        let mut removed = Vec::new();
        next.records.retain(|r| {
            if vault_ids.iter().any(|id| id == &r.vault_id) {
                removed.push(r.clone());
                false
            } else {
                true
            }
        });
        crate::write_json(self.storage.as_ref(), FILE_NAME, &next)?;
        *guard = next;
        Ok(removed)
    }
}

pub fn sha256_hex(bytes: &[u8]) -> String {
    let digest = Sha256::digest(bytes);
    let mut out = String::with_capacity(64);
    for byte in digest {
        use std::fmt::Write as _;
        let _ = write!(out, "{byte:02x}");
    }
    out
}

pub fn default_backup_file_name(vault: &RecentVault) -> String {
    let raw = vault
        .file_name
        .as_deref()
        .or(vault.display_name.as_deref())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or("Vault");
    let stem = if raw.len() > 5 && raw.as_bytes()[raw.len() - 5..].eq_ignore_ascii_case(b".kdbx") {
        &raw[..raw.len() - 5]
    } else {
        raw
    };
    let stem = stem.trim();
    if stem.is_empty() {
        "Vault.backup.kdbx".to_owned()
    } else {
        format!("{stem}.backup.kdbx")
    }
}

#[allow(clippy::too_many_arguments)]
pub fn target_matches_vault_source(
    target: &BackupTarget,
    target_dir: &str,
    target_file_name: &str,
    target_identity: Option<&FileIdentity>,
    vault_source: &VaultSource,
    vault_dir: &str,
    vault_file_name: Option<&str>,
    vault_identity: Option<&FileIdentity>,
) -> bool {
    match (target, vault_source) {
        (
            BackupTarget::Local {
                reference: target_ref,
                identity: stored_id,
            },
            VaultSource::Local {
                reference: vault_ref,
            },
        ) => {
            if !target_ref.is_empty() && target_ref != "pending" && target_ref == vault_ref {
                return true;
            }
            let effective_id = target_identity.or(stored_id.as_ref());
            if effective_id.is_some() && effective_id == vault_identity {
                return true;
            }
            !vault_dir.is_empty()
                && !target_dir.is_empty()
                && vault_dir.eq_ignore_ascii_case(target_dir)
                && vault_file_name.is_some_and(|name| name.eq_ignore_ascii_case(target_file_name))
        }
        (
            BackupTarget::WebDav {
                connection_id: a_conn,
                remote_path: a_path,
            },
            VaultSource::WebDav {
                connection_id: b_conn,
                remote_path: b_path,
            },
        ) => a_conn == b_conn && a_path == b_path,
        (
            BackupTarget::Dropbox {
                connection_id: a_conn,
                path_display: a_path,
            },
            VaultSource::Dropbox {
                connection_id: b_conn,
                path_display: b_path,
                ..
            },
        )
        | (
            BackupTarget::OneDrive {
                connection_id: a_conn,
                path_display: a_path,
                ..
            },
            VaultSource::OneDrive {
                connection_id: b_conn,
                path_display: b_path,
                ..
            },
        ) => a_conn == b_conn && a_path.eq_ignore_ascii_case(b_path),
        _ => false,
    }
}

fn valid_non_empty_id(value: &str) -> bool {
    !value.is_empty() && value.trim() == value && !value.chars().any(char::is_control)
}

fn valid_remote_file_path(value: &str) -> bool {
    !value.is_empty()
        && value.starts_with('/')
        && !value.ends_with('/')
        && !value.chars().any(char::is_control)
}

fn valid_sha256_hex(value: &str) -> bool {
    value.len() == 64
        && value
            .bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
}

#[cfg(test)]
mod tests {
    use super::*;
    use keeva_platform::MemoryAppStorage;

    fn local_record(vault_id: &str) -> VaultBackupRecord {
        VaultBackupRecord {
            vault_id: vault_id.into(),
            target: BackupTarget::Local {
                reference: "synthetic-ref".into(),
                identity: Some(FileIdentity {
                    scope: "mac".into(),
                    value: "1:2".into(),
                }),
            },
            display_directory: "/tmp/backups".into(),
            file_name: "Personal.backup.kdbx".into(),
            status: BackupPersistedStatus::Synced,
            last_backed_up_ms: Some(1_700_000_000_000),
            last_backed_up_sha256: Some(sha256_hex(b"synthetic")),
            pending_primary_sha256: None,
        }
    }

    #[test]
    fn corrupt_backups_file_reports_corrupt_and_recovers_on_upsert() {
        let storage = Arc::new(MemoryAppStorage::default());
        storage
            .write_atomic(FILE_NAME, b"{not json")
            .expect("seed corrupt");
        let (store, corrupt) = BackupStore::load(Arc::clone(&storage) as Arc<dyn AppStorage>);
        assert!(corrupt);
        assert!(store.list().is_empty());

        store.upsert(local_record("v1")).expect("upsert recovers");
        let (reloaded, corrupt_after) =
            BackupStore::load(Arc::clone(&storage) as Arc<dyn AppStorage>);
        assert!(!corrupt_after);
        assert_eq!(reloaded.list().len(), 1);
        assert_eq!(
            reloaded.get("v1").unwrap().file_name,
            "Personal.backup.kdbx"
        );
    }

    #[test]
    fn store_crud_and_debug_hide_local_references() {
        let storage = Arc::new(MemoryAppStorage::default());
        let (store, corrupt) = BackupStore::load(Arc::clone(&storage) as Arc<dyn AppStorage>);
        assert!(!corrupt);

        let rec = local_record("v1");
        assert!(!format!("{rec:?}").contains("synthetic-ref"));
        assert!(store.upsert(rec).unwrap().is_none());

        let cloud = VaultBackupRecord {
            vault_id: "v2".into(),
            target: BackupTarget::Dropbox {
                connection_id: "conn-1".into(),
                path_display: "/Backups/Work.backup.kdbx".into(),
            },
            display_directory: "/Backups".into(),
            file_name: "Work.backup.kdbx".into(),
            status: BackupPersistedStatus::Pending,
            last_backed_up_ms: None,
            last_backed_up_sha256: None,
            pending_primary_sha256: Some(sha256_hex(b"work")),
        };
        store.upsert(cloud).unwrap();
        assert_eq!(store.vault_ids_for_connection("conn-1"), vec!["v2"]);

        let removed_conn = store.remove_by_connection("conn-1").unwrap();
        assert_eq!(removed_conn.len(), 1);
        assert!(store.get("v2").is_none());
        assert!(store.get("v1").is_some());

        let removed_local = store.remove("v1").unwrap().unwrap();
        assert_eq!(
            removed_local.target.local_reference(),
            Some("synthetic-ref")
        );
        assert!(store.list().is_empty());
    }

    #[test]
    fn default_name_and_same_location_checks_cover_local_and_cloud() {
        let vault = RecentVault {
            id: "v1".into(),
            source: VaultSource::Local {
                reference: "primary-ref".into(),
            },
            display_name: Some("Personal".into()),
            directory: "/Vaults".into(),
            file_name: Some("Personal.KDBX".into()),
            identity: Some(FileIdentity {
                scope: "fs".into(),
                value: "dev:ino".into(),
            }),
            remote_version: None,
            kdbx_minor: Some(1),
            kdf: None,
            key_file: None,
            read_only: false,
            unavailable_reason: None,
            quick_unlock: None,
            last_opened_ms: None,
        };
        assert_eq!(default_backup_file_name(&vault), "Personal.backup.kdbx");

        let same_local_by_id = BackupTarget::Local {
            reference: "other-ref".into(),
            identity: vault.identity.clone(),
        };
        assert!(target_matches_vault_source(
            &same_local_by_id,
            "/Other",
            "Copy.kdbx",
            None,
            &vault.source,
            &vault.directory,
            vault.file_name.as_deref(),
            vault.identity.as_ref(),
        ));

        let same_local_by_path = BackupTarget::Local {
            reference: "other-ref".into(),
            identity: None,
        };
        assert!(target_matches_vault_source(
            &same_local_by_path,
            "/vaults",
            "personal.kdbx",
            None,
            &vault.source,
            &vault.directory,
            vault.file_name.as_deref(),
            vault.identity.as_ref(),
        ));

        let diff_local = BackupTarget::Local {
            reference: "backup-ref".into(),
            identity: Some(FileIdentity {
                scope: "fs".into(),
                value: "dev:other".into(),
            }),
        };
        assert!(!target_matches_vault_source(
            &diff_local,
            "/Backups",
            "Personal.backup.kdbx",
            None,
            &vault.source,
            &vault.directory,
            vault.file_name.as_deref(),
            vault.identity.as_ref(),
        ));

        let dbx_target = BackupTarget::Dropbox {
            connection_id: "c1".into(),
            path_display: "/Team/Vault.kdbx".into(),
        };
        let dbx_vault = VaultSource::Dropbox {
            connection_id: "c1".into(),
            file_id: "id:123".into(),
            path_display: "/team/vault.kdbx".into(),
        };
        assert!(target_matches_vault_source(
            &dbx_target,
            "/Team",
            "Vault.kdbx",
            None,
            &dbx_vault,
            "/team",
            Some("vault.kdbx"),
            None,
        ));
    }

    #[test]
    fn default_backup_file_name_handles_non_ascii_without_panic() {
        for (file_name, expected) in [
            (Some("密码库"), "密码库.backup.kdbx"),
            (Some("个人密码库"), "个人密码库.backup.kdbx"),
            (Some("我的密码.bak"), "我的密码.bak.backup.kdbx"),
            (Some("个人密码库.KDBX"), "个人密码库.backup.kdbx"),
            (Some(".kdbx"), ".kdbx.backup.kdbx"),
        ] {
            let vault = RecentVault {
                id: "v-utf8".into(),
                display_name: Some("默认".into()),
                file_name: file_name.map(str::to_owned),
                directory: "/vaults".into(),
                source: VaultSource::Local {
                    reference: "ref".into(),
                },
                identity: None,
                remote_version: None,
                kdbx_minor: Some(1),
                kdf: None,
                key_file: None,
                read_only: false,
                unavailable_reason: None,
                quick_unlock: None,
                last_opened_ms: None,
            };
            assert_eq!(default_backup_file_name(&vault), expected);
        }
    }

    #[test]
    fn update_existing_never_inserts_removed_record() {
        let storage = Arc::new(keeva_platform::MemoryAppStorage::new());
        let (store, degraded) = BackupStore::load(storage);
        assert!(!degraded);
        let record = VaultBackupRecord {
            vault_id: "v-missing".into(),
            target: BackupTarget::Local {
                reference: "ref-1".into(),
                identity: None,
            },
            display_directory: "/backups".into(),
            file_name: "Missing.backup.kdbx".into(),
            status: BackupPersistedStatus::Synced,
            last_backed_up_ms: Some(10),
            last_backed_up_sha256: None,
            pending_primary_sha256: None,
        };
        assert!(!store.update_existing(record.clone()).unwrap());
        assert!(store.get("v-missing").is_none());
        store.upsert(record.clone()).unwrap();
        let mut updated = record;
        updated.status = BackupPersistedStatus::Pending;
        assert!(store.update_existing(updated).unwrap());
        assert_eq!(
            store.get("v-missing").unwrap().status,
            BackupPersistedStatus::Pending
        );
    }
}
