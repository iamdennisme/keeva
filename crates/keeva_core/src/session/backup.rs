//! Single-target encrypted vault backup coordinator.
//!
//! Each vault may bind at most 1 backup target (local file or remote path on WebDAV/Dropbox/OneDrive).
//! Primary saves publish verified ciphertext to `pending_auto` and emit `Event::BackupQueued`;
//! callers drain pending auto-backup work outside the primary save critical path.

use std::collections::{HashMap, VecDeque};

use zeroize::Zeroizing;

use super::*;
use crate::backup::{
    BackupError, BackupFailureReason, BackupPersistedStatus, BackupStatusKind, BackupTarget,
    VaultBackupRecord, VaultBackupSummary, default_backup_file_name, sha256_hex,
    target_matches_vault_source,
};
use crate::remote::{RemoteError, SourceMode, SourceRead, VaultSource, provider};

#[derive(Clone, Copy, PartialEq, Eq)]
enum BackupOpMode {
    ConfigureLocal,
    ConfigureRemote,
    Manual,
    Auto,
}

impl BackupOpMode {
    fn is_configure(self) -> bool {
        matches!(self, Self::ConfigureLocal | Self::ConfigureRemote)
    }

    fn is_manual(self) -> bool {
        matches!(
            self,
            Self::ConfigureLocal | Self::ConfigureRemote | Self::Manual
        )
    }
}

enum BackupPhase {
    PickingLocal,
    ReadingPrimary {
        staged: StagedTarget,
    },
    WritingLocalNew {
        grant: String,
        directory: String,
        file_name: String,
        sha256: String,
    },
    WritingLocalReplace {
        target: BackupTarget,
        display_directory: String,
        file_name: String,
        sha256: String,
    },
    WritingRemote {
        target: BackupTarget,
        display_directory: String,
        file_name: String,
        sha256: String,
    },
}

#[derive(Clone)]
struct StagedTarget {
    save_grant: Option<String>,
    target: BackupTarget,
    display_directory: String,
    file_name: String,
}

struct ActiveBackup {
    op_token: Token,
    mode: BackupOpMode,
    phase: BackupPhase,
    write_claimed: bool,
    queued_auto: Option<(Zeroizing<Vec<u8>>, String, u64)>,
}

pub(super) struct PendingAutoBackup {
    pub(super) vault_id: String,
    pub(super) bytes: Zeroizing<Vec<u8>>,
    pub(super) sha256: String,
}

#[derive(Default)]
pub(super) struct BackupCoordinator {
    active: HashMap<String, ActiveBackup>,
    tokens: HashMap<Token, String>,
    pending_auto: VecDeque<PendingAutoBackup>,
}

impl BackupCoordinator {
    pub(super) fn is_active_owner(&self, token: Token) -> bool {
        self.tokens
            .get(&token)
            .and_then(|id| self.active.get(id))
            .is_some_and(|active| active.op_token == token)
    }

    pub(super) fn is_running(&self, vault_id: &str) -> bool {
        self.active.contains_key(vault_id)
    }

    pub(super) fn uses_grant(&self, grant: &str) -> bool {
        self.active.values().any(|active| match &active.phase {
            BackupPhase::WritingLocalNew { grant: g, .. } => g == grant,
            BackupPhase::ReadingPrimary { staged } => staged.save_grant.as_deref() == Some(grant),
            _ => false,
        })
    }

    pub(super) fn claim_write(&mut self, token: Token) -> bool {
        let Some(vault_id) = self.tokens.get(&token) else {
            return false;
        };
        let Some(active) = self.active.get_mut(vault_id) else {
            return false;
        };
        if active.op_token != token || active.write_claimed {
            return false;
        }
        if matches!(
            active.phase,
            BackupPhase::WritingLocalNew { .. } | BackupPhase::WritingLocalReplace { .. }
        ) {
            active.write_claimed = true;
            true
        } else {
            false
        }
    }

    fn insert(&mut self, vault_id: String, active: ActiveBackup) {
        self.tokens.insert(active.op_token, vault_id.clone());
        self.active.insert(vault_id, active);
    }

    fn take_by_token(&mut self, token: Token) -> Option<(String, ActiveBackup)> {
        let vault_id = self.tokens.remove(&token)?;
        let active = self.active.remove(&vault_id)?;
        if active.op_token == token {
            Some((vault_id, active))
        } else {
            self.active.insert(vault_id, active);
            None
        }
    }

    fn cancel_vault(
        &mut self,
        vault_id: &str,
        tokens: &mut TokenRegistry,
        remote: &mut remote::RemoteState,
        reply: &mut Reply,
    ) -> Vec<Token> {
        self.pending_auto.retain(|item| item.vault_id != vault_id);
        let Some(active) = self.active.remove(vault_id) else {
            return Vec::new();
        };
        self.tokens.remove(&active.op_token);
        tokens.remove(active.op_token);
        Self::discard_active_grant(&active.phase, reply);
        remote.cancel_backup_owner(active.op_token, tokens)
    }

    pub(super) fn cancel_by_owners(
        &mut self,
        owners: &[Token],
        tokens: &mut TokenRegistry,
        reply: &mut Reply,
    ) {
        for owner in owners {
            if let Some(vault_id) = self.tokens.remove(owner)
                && let Some(active) = self.active.remove(&vault_id)
            {
                tokens.remove(active.op_token);
                Self::discard_active_grant(&active.phase, reply);
            }
        }
    }

    pub(super) fn cancel_all(&mut self, tokens: &mut TokenRegistry, reply: &mut Reply) {
        self.pending_auto.clear();
        for (_, active) in self.active.drain() {
            tokens.remove(active.op_token);
            Self::discard_active_grant(&active.phase, reply);
        }
        self.tokens.clear();
    }

    fn discard_active_grant(phase: &BackupPhase, reply: &mut Reply) {
        let grant = match phase {
            BackupPhase::WritingLocalNew { grant, .. } => Some(grant.clone()),
            BackupPhase::ReadingPrimary { staged } => staged.save_grant.clone(),
            _ => None,
        };
        if let Some(grant) = grant {
            reply.effects.push(Effect::DiscardSaveGrant { grant });
        }
    }
}

impl Core {
    pub(super) fn backups(&self) -> Option<&crate::backup::BackupStore> {
        self.local_data.get().map(|d| &d.backups)
    }

    pub fn list_vault_backups(&self) -> Vec<VaultBackupSummary> {
        let Some(store) = self.backups() else {
            return Vec::new();
        };
        let records = store.list();
        let connections = self.connections();
        self.with(|state| {
            records
                .into_iter()
                .map(|record| {
                    let running = state.backups.is_running(&record.vault_id);
                    let connection_label = record.target.connection_id().and_then(|id| {
                        connections
                            .and_then(|c| c.get(id))
                            .map(|rec| rec.display_name)
                    });
                    project_backup_summary(record, running, connection_label)
                })
                .collect()
        })
    }

    pub fn vault_backup_summary(&self, vault_id: &str) -> Option<VaultBackupSummary> {
        let record = self.backups()?.get(vault_id)?;
        let connection_label = record.target.connection_id().and_then(|id| {
            self.connections()
                .and_then(|c| c.get(id))
                .map(|rec| rec.display_name)
        });
        let running = self.with(|state| state.backups.is_running(vault_id));
        Some(project_backup_summary(record, running, connection_label))
    }

    pub fn begin_backup_configure_local(
        &self,
        vault_id: &str,
        _now_ms: u64,
    ) -> Result<Reply, BackupError> {
        if self.sensitive_settings_locked() {
            return Err(BackupError::VaultUnavailable);
        }
        let vault = self.require_available_vault(vault_id)?;
        let suggested_name = default_backup_file_name(&vault);
        let initial_directory = self.effective_local_vault_dir();
        self.with(|state| {
            if !state.access.started || state.access.stopped {
                return Err(BackupError::NotStarted);
            }
            if state.backups.is_running(vault_id) {
                return Err(BackupError::Busy);
            }
            let token = state.tokens.issue(TokenOwner::Backup);
            state
                .backups
                .pending_auto
                .retain(|p| p.vault_id != vault_id);
            state.backups.insert(
                vault_id.to_owned(),
                ActiveBackup {
                    op_token: token,
                    mode: BackupOpMode::ConfigureLocal,
                    phase: BackupPhase::PickingLocal,
                    write_claimed: false,
                    queued_auto: None,
                },
            );
            Ok(Reply {
                http_tasks: Vec::new(),
                effects: vec![Effect::PickSaveFile {
                    token,
                    suggested_name,
                    extensions: vec!["kdbx".into()],
                    initial_directory,
                }],
                events: vec![Event::BackupChanged],
            })
        })
    }

    pub fn begin_backup_configure_remote(
        &self,
        vault_id: &str,
        connection_id: &str,
        folder_path: &str,
        _now_ms: u64,
    ) -> Result<Reply, BackupError> {
        if self.sensitive_settings_locked() {
            return Err(BackupError::VaultUnavailable);
        }
        let vault = self.require_available_vault(vault_id)?;
        let connection = self
            .connections()
            .and_then(|c| c.get(connection_id))
            .ok_or(BackupError::NotFound)?;
        let remote_provider = provider::provider_for(connection.kind);
        let default_name = default_backup_file_name(&vault);
        let (remote_path, file_name) =
            remote_provider.join_vault_path(&connection, folder_path, &default_name)?;
        let display_directory = match connection.kind {
            ConnectionKind::WebDav => {
                crate::remote::webdav::display_folder_path(&connection, folder_path)
            }
            ConnectionKind::Dropbox | ConnectionKind::OneDrive => {
                let norm = remote_provider.normalize_folder(&connection, folder_path)?;
                if norm.is_empty() {
                    "/".to_owned()
                } else {
                    norm
                }
            }
        };
        let target = match connection.kind {
            ConnectionKind::WebDav => BackupTarget::WebDav {
                connection_id: connection.connection_id.clone(),
                remote_path,
            },
            ConnectionKind::Dropbox => BackupTarget::Dropbox {
                connection_id: connection.connection_id.clone(),
                path_display: remote_path,
            },
            ConnectionKind::OneDrive => BackupTarget::OneDrive {
                connection_id: connection.connection_id.clone(),
                drive_id: connection
                    .onedrive_drive_id()
                    .ok_or(BackupError::Remote(RemoteError::InvalidConnection))?
                    .to_owned(),
                path_display: remote_path,
            },
        };
        let vaults_to_check: Vec<RecentVault> = self
            .recent()
            .map(|r| r.list())
            .filter(|list| !list.is_empty())
            .unwrap_or_else(|| vec![vault.clone()]);
        let collides_with_any = vaults_to_check
            .iter()
            .chain(std::iter::once(&vault))
            .any(|v| {
                target_matches_vault_source(
                    &target,
                    &display_directory,
                    &file_name,
                    None,
                    &v.source,
                    &v.directory,
                    v.file_name.as_deref(),
                    v.identity.as_ref(),
                )
            });
        if collides_with_any {
            return Err(BackupError::SameLocation);
        }
        let staged = StagedTarget {
            save_grant: None,
            target,
            display_directory,
            file_name,
        };
        self.start_backup_primary_read(vault, BackupOpMode::ConfigureRemote, staged)
    }

    pub fn run_vault_backup_now(&self, vault_id: &str, _now_ms: u64) -> Result<Reply, BackupError> {
        if self.sensitive_settings_locked() {
            return Err(BackupError::VaultUnavailable);
        }
        let vault = self.require_available_vault(vault_id)?;
        let record = self
            .backups()
            .and_then(|s| s.get(vault_id))
            .ok_or(BackupError::NotFound)?;
        let staged = StagedTarget {
            save_grant: None,
            target: record.target,
            display_directory: record.display_directory,
            file_name: record.file_name,
        };
        self.start_backup_primary_read(vault, BackupOpMode::Manual, staged)
    }

    pub fn remove_vault_backup(&self, vault_id: &str) -> Result<Reply, BackupError> {
        if self.sensitive_settings_locked() {
            return Err(BackupError::VaultUnavailable);
        }
        let store = self.backups().ok_or(BackupError::NotStarted)?;
        let mut reply = self.with(|state| {
            let mut reply = Reply::default();
            let removed_http = state.backups.cancel_vault(
                vault_id,
                &mut state.tokens,
                &mut state.connections.remote,
                &mut reply,
            );
            for http_token in removed_http {
                state.connections.active_http_tasks.remove(&http_token);
            }
            reply
        });
        let removed = store
            .remove(vault_id)
            .map_err(|_| BackupError::StorageFailed)?;
        if let Some(record) = removed {
            if let Some(reference) = record.target.local_reference() {
                reply.effects.push(Effect::ReleaseReference {
                    reference: reference.to_owned(),
                });
            }
            reply.events.push(Event::BackupChanged);
        }
        Ok(reply)
    }

    pub fn reveal_vault_backup(&self, vault_id: &str) -> Result<Reply, BackupError> {
        if self.sensitive_settings_locked() {
            return Err(BackupError::VaultUnavailable);
        }
        let record = self
            .backups()
            .and_then(|s| s.get(vault_id))
            .ok_or(BackupError::NotFound)?;
        let Some(reference) = record.target.local_reference() else {
            return Err(BackupError::InvalidPath);
        };
        Ok(Reply {
            effects: vec![Effect::RevealInFileManager {
                reference: reference.to_owned(),
            }],
            ..Default::default()
        })
    }

    /// Hook called after a verified primary save commits. Never emits backup I/O on the save reply.
    pub(in crate::session) fn enqueue_auto_backup_after_save(
        &self,
        vault_id: &str,
        ciphertext: &[u8],
        updated_at_ms: u64,
        reply: &mut Reply,
    ) {
        let Some(store) = self.backups() else {
            return;
        };
        let Some(mut record) = store.get(vault_id) else {
            return;
        };
        let sha = sha256_hex(ciphertext);
        if record.status == BackupPersistedStatus::Synced
            && record.last_backed_up_sha256.as_deref() == Some(sha.as_str())
        {
            return;
        }
        record.pending_primary_sha256 = Some(sha.clone());
        if record.status == BackupPersistedStatus::Synced {
            record.status = BackupPersistedStatus::Pending;
        }
        let _ = store.upsert(record);
        self.with(|state| {
            if let Some(active) = state.backups.active.get_mut(vault_id) {
                active.queued_auto =
                    Some((Zeroizing::new(ciphertext.to_vec()), sha, updated_at_ms));
                reply.events.push(Event::BackupChanged);
            } else {
                state
                    .backups
                    .pending_auto
                    .retain(|p| p.vault_id != vault_id);
                state.backups.pending_auto.push_back(PendingAutoBackup {
                    vault_id: vault_id.to_owned(),
                    bytes: Zeroizing::new(ciphertext.to_vec()),
                    sha256: sha,
                });
                reply.events.push(Event::BackupQueued);
                reply.events.push(Event::BackupChanged);
            }
        });
    }

    /// Drain queued automatic backup jobs into a standalone Reply for background execution.
    pub fn drain_pending_backup_work(&self, _now_ms: u64) -> Reply {
        let mut combined = Reply::default();
        loop {
            let next = self.with(|state| {
                if state.access.stopped {
                    state.backups.pending_auto.clear();
                    return None;
                }
                state.backups.pending_auto.pop_front()
            });
            let Some(item) = next else {
                break;
            };
            let Some(record) = self.backups().and_then(|s| s.get(&item.vault_id)) else {
                continue;
            };
            if record.status == BackupPersistedStatus::Synced
                && record.last_backed_up_sha256.as_deref() == Some(item.sha256.as_str())
            {
                continue;
            }
            let reply = self.launch_backup_write_for_record(
                record,
                BackupOpMode::Auto,
                item.bytes,
                item.sha256,
            );
            combined.append(reply);
        }
        combined
    }

    pub(super) fn report_backup_receipt(
        &self,
        token: Token,
        outcome: Outcome,
        now_ms: u64,
    ) -> Reply {
        match outcome {
            Outcome::SaveFilePicked { result, .. } => {
                self.finish_backup_local_pick(token, result, now_ms)
            }
            Outcome::FileRead { result, .. } => {
                self.finish_backup_primary_local_read(token, result, now_ms)
            }
            Outcome::NewFileWritten { result, .. } => {
                self.finish_backup_local_new_write(token, result, now_ms)
            }
            Outcome::FileReplaced { result, .. } => {
                self.finish_backup_local_replace(token, result, now_ms)
            }
            _ => Reply::default(),
        }
    }

    pub(in crate::session) fn report_remote_backup_read(
        &self,
        owner_token: Token,
        result: Result<SourceRead, RemoteError>,
        now_ms: u64,
    ) -> Reply {
        let taken = self.with(|state| {
            let pair = state.backups.take_by_token(owner_token);
            if pair.is_some() {
                state.tokens.remove(owner_token);
            }
            pair
        });
        let Some((vault_id, active)) = taken else {
            return Reply::default();
        };
        let BackupPhase::ReadingPrimary { staged } = active.phase else {
            return Reply::default();
        };
        match result {
            Ok(read) => self.continue_after_primary_read(
                vault_id,
                active.mode,
                staged,
                read.file.bytes,
                active.queued_auto,
                now_ms,
            ),
            Err(error) => {
                let reason = BackupFailureReason::from_remote_error(error);
                self.fail_backup_op(
                    &vault_id,
                    active.mode,
                    staged.save_grant,
                    BackupError::Remote(error),
                    reason,
                    active.queued_auto,
                )
            }
        }
    }

    pub(in crate::session) fn report_remote_backup_write(
        &self,
        owner_token: Token,
        result: Result<(), RemoteError>,
        now_ms: u64,
    ) -> Reply {
        let taken = self.with(|state| {
            let pair = state.backups.take_by_token(owner_token);
            if pair.is_some() {
                state.tokens.remove(owner_token);
            }
            pair
        });
        let Some((vault_id, active)) = taken else {
            return Reply::default();
        };
        let BackupPhase::WritingRemote {
            target,
            display_directory,
            file_name,
            sha256,
        } = active.phase
        else {
            return Reply::default();
        };
        match result {
            Ok(()) => self.complete_backup_write_success(
                vault_id,
                active.mode,
                target,
                display_directory,
                file_name,
                sha256,
                now_ms,
                active.queued_auto,
            ),
            Err(error) => {
                let reason = BackupFailureReason::from_remote_error(error);
                self.fail_backup_op(
                    &vault_id,
                    active.mode,
                    None,
                    BackupError::Remote(error),
                    reason,
                    active.queued_auto,
                )
            }
        }
    }

    pub(super) fn cancel_backups_for_deleted_connection(
        &self,
        state: &mut State,
        connection_id: &str,
        reply: &mut Reply,
    ) {
        let (removed_http, owners) = state
            .connections
            .remote
            .cancel_backups_for_connection(connection_id, &mut state.tokens);
        for http_token in removed_http {
            state.connections.active_http_tasks.remove(&http_token);
        }
        state
            .backups
            .cancel_by_owners(&owners, &mut state.tokens, reply);
        if let Some(store) = self.backups() {
            for vault_id in store.vault_ids_for_connection(connection_id) {
                let more_http = state.backups.cancel_vault(
                    &vault_id,
                    &mut state.tokens,
                    &mut state.connections.remote,
                    reply,
                );
                for http_token in more_http {
                    state.connections.active_http_tasks.remove(&http_token);
                }
            }
        }
    }

    pub(super) fn cancel_backup_for_vault(
        &self,
        state: &mut State,
        vault_id: &str,
        reply: &mut Reply,
    ) {
        let removed_http = state.backups.cancel_vault(
            vault_id,
            &mut state.tokens,
            &mut state.connections.remote,
            reply,
        );
        for http_token in removed_http {
            state.connections.active_http_tasks.remove(&http_token);
        }
    }

    fn require_available_vault(&self, vault_id: &str) -> Result<RecentVault, BackupError> {
        let vault = self
            .recent()
            .and_then(|r| r.all_entries().into_iter().find(|v| v.id == vault_id))
            .ok_or(BackupError::NotFound)?;
        if vault.unavailable_reason.is_some() {
            return Err(BackupError::VaultUnavailable);
        }
        Ok(vault)
    }

    fn start_backup_primary_read(
        &self,
        vault: RecentVault,
        mode: BackupOpMode,
        staged: StagedTarget,
    ) -> Result<Reply, BackupError> {
        let cached_bytes = self.with(|state| {
            let is_current_unlocked = state
                .access
                .target
                .as_ref()
                .is_some_and(|t| t.id == vault.id)
                && state.unlocked.is_some();
            if !is_current_unlocked {
                return Ok(None);
            }
            if state.access.source_mode == Some(SourceMode::OfflineCache) {
                return Err(BackupError::VaultUnavailable);
            }
            Ok(state
                .unlocked
                .as_ref()
                .and_then(|u| u.raw_ciphertext.clone())
                .map(|arc| Zeroizing::new(arc.as_slice().to_vec())))
        })?;
        if let Some(bytes) = cached_bytes {
            let mut started = false;
            let guard = self.with(|state| {
                if !state.access.started || state.access.stopped {
                    return Err(BackupError::NotStarted);
                }
                if state.backups.is_running(&vault.id) {
                    return Err(BackupError::Busy);
                }
                state
                    .backups
                    .pending_auto
                    .retain(|p| p.vault_id != vault.id);
                started = true;
                Ok(())
            });
            guard?;
            return Ok(self.continue_after_primary_read(
                vault.id,
                mode,
                staged,
                bytes,
                None,
                self.clock.wall_ms(),
            ));
        }
        let vault_id = vault.id.clone();
        self.with(|state| {
            if !state.access.started || state.access.stopped {
                return Err(BackupError::NotStarted);
            }
            if state.backups.is_running(&vault_id) {
                return Err(BackupError::Busy);
            }
            state
                .backups
                .pending_auto
                .retain(|p| p.vault_id != vault_id);
            let token = state.tokens.issue(TokenOwner::Backup);
            match &vault.source {
                VaultSource::Local { reference } => {
                    state.backups.insert(
                        vault_id,
                        ActiveBackup {
                            op_token: token,
                            mode,
                            phase: BackupPhase::ReadingPrimary { staged },
                            write_claimed: false,
                            queued_auto: None,
                        },
                    );
                    Ok(Reply {
                        effects: vec![Effect::ReadFile {
                            token,
                            reference: reference.clone(),
                            max_bytes: crate::kdbx::MAX_DATABASE_BYTES as u64,
                        }],
                        events: vec![Event::BackupChanged],
                        ..Default::default()
                    })
                }
                remote_source => {
                    let mut reply = self
                        .queue_remote_backup_read(state, token, remote_source.clone())
                        .map_err(|err| {
                            state.tokens.remove(token);
                            BackupError::Remote(err)
                        })?;
                    state.backups.insert(
                        vault_id,
                        ActiveBackup {
                            op_token: token,
                            mode,
                            phase: BackupPhase::ReadingPrimary { staged },
                            write_claimed: false,
                            queued_auto: None,
                        },
                    );
                    reply.events.push(Event::BackupChanged);
                    Ok(reply)
                }
            }
        })
    }

    fn finish_backup_local_pick(
        &self,
        token: Token,
        result: Result<Option<SaveGrant>, FileError>,
        _now_ms: u64,
    ) -> Reply {
        let taken = self.with(|state| {
            let pair = state.backups.take_by_token(token);
            if pair.is_some() {
                state.tokens.remove(token);
            }
            pair
        });
        let Some((vault_id, _active)) = taken else {
            if let Ok(Some(grant)) = result {
                return Reply {
                    effects: vec![Effect::DiscardSaveGrant { grant: grant.token }],
                    ..Default::default()
                };
            }
            return Reply::default();
        };
        let grant = match result {
            Ok(Some(grant)) => grant,
            Ok(None) => {
                return Reply {
                    events: vec![
                        Event::BackupChanged,
                        Event::BackupConfigureCancelled { vault_id },
                    ],
                    ..Default::default()
                };
            }
            Err(err) => {
                let error = if err == FileError::PermissionDenied {
                    BackupError::NotWritable
                } else {
                    BackupError::WriteFailed
                };
                return Reply {
                    events: vec![
                        Event::BackupChanged,
                        Event::BackupConfigureFailed { vault_id, error },
                    ],
                    ..Default::default()
                };
            }
        };
        let Ok(vault) = self.require_available_vault(&vault_id) else {
            return Reply {
                effects: vec![Effect::DiscardSaveGrant { grant: grant.token }],
                events: vec![
                    Event::BackupChanged,
                    Event::BackupConfigureFailed {
                        vault_id,
                        error: BackupError::VaultUnavailable,
                    },
                ],
                ..Default::default()
            };
        };
        let target_dir = grant.directory.clone().unwrap_or_default();
        let file_name = grant
            .display_name
            .clone()
            .filter(|n| !n.trim().is_empty())
            .unwrap_or_else(|| default_backup_file_name(&vault));
        if let Some(dir) = grant.directory.as_deref()
            && let Err(err) =
                crate::remote::validate_local_vault_dir(dir, self.forbidden_vault_dirs())
        {
            return Reply {
                effects: vec![Effect::DiscardSaveGrant { grant: grant.token }],
                events: vec![
                    Event::BackupChanged,
                    Event::BackupConfigureFailed {
                        vault_id,
                        error: err.into(),
                    },
                ],
                ..Default::default()
            };
        }
        let target = BackupTarget::Local {
            reference: "pending".into(),
            identity: grant.destination_identity.clone(),
        };
        if target_matches_vault_source(
            &target,
            &target_dir,
            &file_name,
            grant.destination_identity.as_ref(),
            &vault.source,
            &vault.directory,
            vault.file_name.as_deref(),
            vault.identity.as_ref(),
        ) {
            return Reply {
                effects: vec![Effect::DiscardSaveGrant { grant: grant.token }],
                events: vec![
                    Event::BackupChanged,
                    Event::BackupConfigureFailed {
                        vault_id,
                        error: BackupError::SameLocation,
                    },
                ],
                ..Default::default()
            };
        }
        let grant_token = grant.token;
        let staged = StagedTarget {
            save_grant: Some(grant_token.clone()),
            target,
            display_directory: target_dir,
            file_name,
        };
        match self.start_backup_primary_read(vault, BackupOpMode::ConfigureLocal, staged) {
            Ok(reply) => reply,
            Err(error) => Reply {
                effects: vec![Effect::DiscardSaveGrant { grant: grant_token }],
                events: vec![
                    Event::BackupChanged,
                    Event::BackupConfigureFailed { vault_id, error },
                ],
                ..Default::default()
            },
        }
    }

    fn finish_backup_primary_local_read(
        &self,
        token: Token,
        result: Result<FileRead, FileError>,
        now_ms: u64,
    ) -> Reply {
        let taken = self.with(|state| {
            let pair = state.backups.take_by_token(token);
            if pair.is_some() {
                state.tokens.remove(token);
            }
            pair
        });
        let Some((vault_id, active)) = taken else {
            return Reply::default();
        };
        let BackupPhase::ReadingPrimary { staged } = active.phase else {
            return Reply::default();
        };
        match result {
            Ok(read) => self.continue_after_primary_read(
                vault_id,
                active.mode,
                staged,
                read.bytes,
                active.queued_auto,
                now_ms,
            ),
            Err(error) => {
                let reason = BackupFailureReason::from_file_error(error);
                self.fail_backup_op(
                    &vault_id,
                    active.mode,
                    staged.save_grant,
                    BackupError::ReadFailed,
                    reason,
                    active.queued_auto,
                )
            }
        }
    }

    fn continue_after_primary_read(
        &self,
        vault_id: String,
        mode: BackupOpMode,
        staged: StagedTarget,
        bytes: Zeroizing<Vec<u8>>,
        queued_auto: Option<(Zeroizing<Vec<u8>>, String, u64)>,
        _now_ms: u64,
    ) -> Reply {
        if bytes.is_empty() || crate::kdbx::inspect_header(&bytes).is_err() {
            return self.fail_backup_op(
                &vault_id,
                mode,
                staged.save_grant,
                BackupError::ReadFailed,
                BackupFailureReason::WriteFailed,
                queued_auto,
            );
        }
        let sha256 = sha256_hex(&bytes);
        if mode == BackupOpMode::ConfigureLocal {
            let Some(grant) = staged.save_grant else {
                return self.fail_backup_op(
                    &vault_id,
                    mode,
                    None,
                    BackupError::WriteFailed,
                    BackupFailureReason::WriteFailed,
                    queued_auto,
                );
            };
            return self.with(|state| {
                if state.access.stopped {
                    return Reply {
                        effects: vec![Effect::DiscardSaveGrant { grant }],
                        ..Default::default()
                    };
                }
                let token = state.tokens.issue(TokenOwner::Backup);
                state.backups.insert(
                    vault_id,
                    ActiveBackup {
                        op_token: token,
                        mode,
                        phase: BackupPhase::WritingLocalNew {
                            grant: grant.clone(),
                            directory: staged.display_directory,
                            file_name: staged.file_name,
                            sha256,
                        },
                        write_claimed: false,
                        queued_auto,
                    },
                );
                Reply {
                    effects: vec![Effect::WriteNewFile {
                        token,
                        grant,
                        bytes,
                    }],
                    events: vec![Event::BackupChanged],
                    ..Default::default()
                }
            });
        }
        self.start_write_phase(
            vault_id,
            mode,
            staged.target,
            staged.display_directory,
            staged.file_name,
            bytes,
            sha256,
            queued_auto,
        )
    }

    fn launch_backup_write_for_record(
        &self,
        record: VaultBackupRecord,
        mode: BackupOpMode,
        bytes: Zeroizing<Vec<u8>>,
        sha256: String,
    ) -> Reply {
        self.start_write_phase(
            record.vault_id,
            mode,
            record.target,
            record.display_directory,
            record.file_name,
            bytes,
            sha256,
            None,
        )
    }

    #[allow(clippy::too_many_arguments)]
    fn start_write_phase(
        &self,
        vault_id: String,
        mode: BackupOpMode,
        target: BackupTarget,
        display_directory: String,
        file_name: String,
        bytes: Zeroizing<Vec<u8>>,
        sha256: String,
        queued_auto: Option<(Zeroizing<Vec<u8>>, String, u64)>,
    ) -> Reply {
        let mut remote_err: Option<RemoteError> = None;
        let mut busy_rejected = false;
        let reply = self.with(|state| {
            if state.access.stopped {
                return None;
            }
            if state.backups.is_running(&vault_id) {
                if mode == BackupOpMode::Auto {
                    if let Some(active) = state.backups.active.get_mut(&vault_id) {
                        let same = active
                            .queued_auto
                            .as_ref()
                            .is_some_and(|(_, existing_sha, _)| existing_sha == &sha256);
                        if !same {
                            active.queued_auto = Some((bytes, sha256, 0));
                            return Some(Reply {
                                events: vec![Event::BackupChanged],
                                ..Default::default()
                            });
                        }
                    }
                    return Some(Reply::default());
                }
                busy_rejected = true;
                return None;
            }
            let token = state.tokens.issue(TokenOwner::Backup);
            match &target {
                BackupTarget::Local { reference, .. } => {
                    let reference = reference.clone();
                    state.backups.insert(
                        vault_id.clone(),
                        ActiveBackup {
                            op_token: token,
                            mode,
                            phase: BackupPhase::WritingLocalReplace {
                                target,
                                display_directory,
                                file_name,
                                sha256,
                            },
                            write_claimed: false,
                            queued_auto: queued_auto.clone(),
                        },
                    );
                    Some(Reply {
                        effects: vec![Effect::AtomicReplace {
                            token,
                            reference,
                            bytes,
                        }],
                        events: vec![Event::BackupChanged],
                        ..Default::default()
                    })
                }
                BackupTarget::WebDav {
                    connection_id,
                    remote_path,
                } => {
                    match self.queue_remote_backup_write(
                        state,
                        token,
                        connection_id,
                        remote_path.clone(),
                        bytes,
                    ) {
                        Ok(mut reply) => {
                            state.backups.insert(
                                vault_id.clone(),
                                ActiveBackup {
                                    op_token: token,
                                    mode,
                                    phase: BackupPhase::WritingRemote {
                                        target,
                                        display_directory,
                                        file_name,
                                        sha256,
                                    },
                                    write_claimed: false,
                                    queued_auto: queued_auto.clone(),
                                },
                            );
                            reply.events.push(Event::BackupChanged);
                            Some(reply)
                        }
                        Err(err) => {
                            state.tokens.remove(token);
                            remote_err = Some(err);
                            None
                        }
                    }
                }
                BackupTarget::Dropbox {
                    connection_id,
                    path_display,
                }
                | BackupTarget::OneDrive {
                    connection_id,
                    path_display,
                    ..
                } => {
                    match self.queue_remote_backup_write(
                        state,
                        token,
                        connection_id,
                        path_display.clone(),
                        bytes,
                    ) {
                        Ok(mut reply) => {
                            state.backups.insert(
                                vault_id.clone(),
                                ActiveBackup {
                                    op_token: token,
                                    mode,
                                    phase: BackupPhase::WritingRemote {
                                        target,
                                        display_directory,
                                        file_name,
                                        sha256,
                                    },
                                    write_claimed: false,
                                    queued_auto: queued_auto.clone(),
                                },
                            );
                            reply.events.push(Event::BackupChanged);
                            Some(reply)
                        }
                        Err(err) => {
                            state.tokens.remove(token);
                            remote_err = Some(err);
                            None
                        }
                    }
                }
            }
        });
        if let Some(reply) = reply {
            reply
        } else if busy_rejected {
            self.fail_backup_op(
                &vault_id,
                mode,
                None,
                BackupError::Busy,
                BackupFailureReason::WriteFailed,
                queued_auto,
            )
        } else if let Some(err) = remote_err {
            self.fail_backup_op(
                &vault_id,
                mode,
                None,
                BackupError::Remote(err),
                BackupFailureReason::from_remote_error(err),
                queued_auto,
            )
        } else {
            Reply::default()
        }
    }

    fn finish_backup_local_new_write(
        &self,
        token: Token,
        result: Result<CreatedFile, FileError>,
        now_ms: u64,
    ) -> Reply {
        let taken = self.with(|state| {
            let pair = state.backups.take_by_token(token);
            if pair.is_some() {
                state.tokens.remove(token);
            }
            pair
        });
        let Some((vault_id, active)) = taken else {
            if let Ok(created) = result {
                return Reply {
                    effects: vec![Effect::ReleaseReference {
                        reference: created.reference,
                    }],
                    ..Default::default()
                };
            }
            return Reply::default();
        };
        let BackupPhase::WritingLocalNew {
            directory,
            file_name,
            sha256,
            ..
        } = active.phase
        else {
            return Reply::default();
        };
        let created = match result {
            Ok(file) => file,
            Err(error) => {
                return self.fail_backup_op(
                    &vault_id,
                    active.mode,
                    None,
                    BackupError::WriteFailed,
                    BackupFailureReason::from_file_error(error),
                    active.queued_auto,
                );
            }
        };
        let display_directory = created.directory.unwrap_or(directory);
        let final_name = created.display_name.unwrap_or(file_name);
        let target = BackupTarget::Local {
            reference: created.reference,
            identity: created.identity,
        };
        self.complete_backup_write_success(
            vault_id,
            active.mode,
            target,
            display_directory,
            final_name,
            sha256,
            now_ms,
            active.queued_auto,
        )
    }

    fn finish_backup_local_replace(
        &self,
        token: Token,
        result: Result<Option<FileIdentity>, FileError>,
        now_ms: u64,
    ) -> Reply {
        let taken = self.with(|state| {
            let pair = state.backups.take_by_token(token);
            if pair.is_some() {
                state.tokens.remove(token);
            }
            pair
        });
        let Some((vault_id, active)) = taken else {
            return Reply::default();
        };
        let BackupPhase::WritingLocalReplace {
            mut target,
            display_directory,
            file_name,
            sha256,
        } = active.phase
        else {
            return Reply::default();
        };
        match result {
            Ok(identity) => {
                if let (BackupTarget::Local { identity: slot, .. }, Some(new_id)) =
                    (&mut target, identity)
                {
                    *slot = Some(new_id);
                }
                self.complete_backup_write_success(
                    vault_id,
                    active.mode,
                    target,
                    display_directory,
                    file_name,
                    sha256,
                    now_ms,
                    active.queued_auto,
                )
            }
            Err(error) => self.fail_backup_op(
                &vault_id,
                active.mode,
                None,
                BackupError::WriteFailed,
                BackupFailureReason::from_file_error(error),
                active.queued_auto,
            ),
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn complete_backup_write_success(
        &self,
        vault_id: String,
        mode: BackupOpMode,
        target: BackupTarget,
        display_directory: String,
        file_name: String,
        sha256: String,
        now_ms: u64,
        queued_auto: Option<(Zeroizing<Vec<u8>>, String, u64)>,
    ) -> Reply {
        let mut reply = Reply::default();
        let next_pending_sha = queued_auto
            .as_ref()
            .filter(|(_, next_sha, _)| next_sha != &sha256)
            .map(|(_, next_sha, _)| next_sha.clone());
        let record = VaultBackupRecord {
            vault_id: vault_id.clone(),
            target: target.clone(),
            display_directory: display_directory.clone(),
            file_name: file_name.clone(),
            status: if next_pending_sha.is_some() {
                BackupPersistedStatus::Pending
            } else {
                BackupPersistedStatus::Synced
            },
            last_backed_up_ms: Some(now_ms),
            last_backed_up_sha256: Some(sha256.clone()),
            pending_primary_sha256: next_pending_sha,
        };
        if let Some(store) = self.backups() {
            let persist_res = if mode.is_configure() {
                store.upsert(record).map(|prev| (true, prev))
            } else {
                store.update_existing(record).map(|updated| (updated, None))
            };
            match persist_res {
                Ok((false, _)) => {
                    // Backup was removed concurrently; do not resurrect or run queued auto work.
                    reply.events.push(Event::BackupChanged);
                    return reply;
                }
                Ok((true, Some(prev))) if mode.is_configure() => {
                    if let Some(old_ref) = prev.target.local_reference()
                        && target.local_reference() != Some(old_ref)
                    {
                        reply.effects.push(Effect::ReleaseReference {
                            reference: old_ref.to_owned(),
                        });
                    }
                }
                Ok((true, _)) => {}
                Err(_) => {
                    if mode.is_configure()
                        && let Some(new_ref) = target.local_reference()
                    {
                        reply.effects.push(Effect::ReleaseReference {
                            reference: new_ref.to_owned(),
                        });
                    }
                    reply.events.push(Event::BackupChanged);
                    reply.events.push(if mode.is_configure() {
                        Event::BackupConfigureFailed {
                            vault_id,
                            error: BackupError::StorageFailed,
                        }
                    } else {
                        Event::BackupFailed {
                            vault_id,
                            reason: BackupFailureReason::WriteFailed,
                            manual: mode.is_manual(),
                            newly_failed: true,
                        }
                    });
                    return reply;
                }
            }
        }
        reply.events.push(Event::BackupChanged);
        if mode.is_configure() {
            reply.events.push(Event::BackupConfigured {
                vault_id: vault_id.clone(),
            });
        }
        reply.events.push(Event::BackupCompleted {
            vault_id: vault_id.clone(),
            manual: matches!(mode, BackupOpMode::Manual),
        });
        if let Some((next_bytes, next_sha, _)) = queued_auto
            && next_sha != sha256
        {
            reply.append(self.start_write_phase(
                vault_id,
                BackupOpMode::Auto,
                target,
                display_directory,
                file_name,
                next_bytes,
                next_sha,
                None,
            ));
        }
        reply
    }

    fn fail_backup_op(
        &self,
        vault_id: &str,
        mode: BackupOpMode,
        discard_grant: Option<String>,
        error: BackupError,
        reason: BackupFailureReason,
        queued_auto: Option<(Zeroizing<Vec<u8>>, String, u64)>,
    ) -> Reply {
        let mut reply = Reply::default();
        if let Some(grant) = discard_grant {
            reply.effects.push(Effect::DiscardSaveGrant { grant });
        }
        if mode.is_configure() {
            reply.events.push(Event::BackupChanged);
            reply.events.push(Event::BackupConfigureFailed {
                vault_id: vault_id.to_owned(),
                error,
            });
            return reply;
        }
        let mut newly_failed = true;
        if let Some(store) = self.backups()
            && let Some(mut record) = store.get(vault_id)
        {
            newly_failed = !matches!(record.status, BackupPersistedStatus::Failed(_));
            record.status = BackupPersistedStatus::Failed(reason);
            if let Some((_, next_sha, _)) = queued_auto {
                record.pending_primary_sha256 = Some(next_sha);
            }
            if matches!(store.update_existing(record), Ok(false)) {
                reply.events.push(Event::BackupChanged);
                return reply;
            }
        }
        reply.events.push(Event::BackupChanged);
        reply.events.push(Event::BackupFailed {
            vault_id: vault_id.to_owned(),
            reason,
            manual: mode.is_manual(),
            newly_failed,
        });
        reply
    }
}

fn project_backup_summary(
    record: VaultBackupRecord,
    running: bool,
    connection_label: Option<String>,
) -> VaultBackupSummary {
    let (status, failure_reason) = if running {
        (BackupStatusKind::Running, None)
    } else {
        match record.status {
            BackupPersistedStatus::Synced => (BackupStatusKind::Synced, None),
            BackupPersistedStatus::Pending => (BackupStatusKind::Pending, None),
            BackupPersistedStatus::Failed(reason) => (BackupStatusKind::Failed, Some(reason)),
        }
    };
    let can_reveal_in_file_manager = matches!(record.target, BackupTarget::Local { .. });
    VaultBackupSummary {
        vault_id: record.vault_id,
        target_kind: record.target.kind(),
        connection_id: record.target.connection_id().map(str::to_owned),
        connection_label,
        display_directory: record.display_directory,
        file_name: record.file_name,
        status,
        failure_reason,
        last_backed_up_ms: record.last_backed_up_ms,
        can_reveal_in_file_manager,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::http::{
        HttpError, HttpResponse, HttpTransport, HttpWireBody, HttpWireFailure, HttpWireRequest,
        HttpWireResponse,
    };
    use crate::session::tests::fixture;

    struct VecBody {
        bytes: Vec<u8>,
        offset: usize,
    }

    impl HttpWireBody for VecBody {
        fn read(&mut self, buf: &mut [u8]) -> Result<usize, HttpWireFailure> {
            if buf.is_empty() || self.offset >= self.bytes.len() {
                return Ok(0);
            }
            let count = (self.bytes.len() - self.offset).min(buf.len());
            buf[..count].copy_from_slice(&self.bytes[self.offset..self.offset + count]);
            self.offset += count;
            Ok(count)
        }
    }

    struct ScriptedTransport {
        responses: std::sync::Mutex<VecDeque<Result<HttpResponse, HttpError>>>,
        seen_urls: std::sync::Mutex<Vec<String>>,
    }

    impl HttpTransport for ScriptedTransport {
        fn send_once(
            &self,
            req: &HttpWireRequest<'_>,
        ) -> Result<HttpWireResponse, HttpWireFailure> {
            self.seen_urls.lock().unwrap().push(req.url.to_owned());
            match self
                .responses
                .lock()
                .unwrap()
                .pop_front()
                .unwrap_or(Err(HttpError::Network))
            {
                Ok(resp) => Ok(HttpWireResponse {
                    status: resp.status,
                    headers: resp
                        .headers
                        .into_iter()
                        .map(|h| (h.name, Zeroizing::new(h.value.as_bytes().to_vec())))
                        .collect(),
                    body: Box::new(VecBody {
                        bytes: resp.body.to_vec(),
                        offset: 0,
                    }),
                }),
                Err(kind) => Err(HttpWireFailure::BeforeSend { kind, detail: None }),
            }
        }
    }

    fn seed_local_vault(core: &Core, id: &str, dir: &str, name: &str) -> RecentVault {
        let vault = RecentVault {
            id: id.into(),
            identity: Some(FileIdentity {
                scope: "vol".into(),
                value: format!("id-{id}"),
            }),
            key_file: None,
            source: VaultSource::Local {
                reference: format!("ref-{id}"),
            },
            remote_version: None,
            display_name: Some("Synthetic".into()),
            file_name: Some(name.into()),
            directory: dir.into(),
            kdbx_minor: Some(1),
            kdf: Some(crate::KdfKind::AesKdf),
            unavailable_reason: None,
            last_opened_ms: Some(1),
            read_only: false,
            quick_unlock: None,
        };
        core.recent()
            .unwrap()
            .store_entry(vault.clone(), true)
            .unwrap();
        vault
    }

    fn start_core() -> Core {
        let storage = Arc::new(keeva_platform::MemoryAppStorage::default());
        let core = Core::with_config(crate::CoreConfig {
            dropbox_client_id: Some("synthetic-dropbox-key".into()),
            ..crate::CoreConfig::default()
        });
        let _ = core.start(storage);
        core
    }

    fn unlock_session_for_test(core: &Core) {
        let dir = tempfile::tempdir().unwrap();
        crate::session::tests::unlock_fixture(
            core,
            dir.path(),
            &fixture(),
            crate::session::tests::PASSWORD,
            1,
        );
        assert_eq!(core.access_view().phase, AccessPhase::Unlocked);
    }

    #[test]
    fn local_configure_sha_dedup_coalescing_and_relocate_conflict() {
        let core = start_core();
        let bytes_v1 = fixture();
        let bytes_v2 = fixture();
        unlock_session_for_test(&core);
        let vault = seed_local_vault(&core, "v1", "/tmp/primary", "Personal.kdbx");

        // Configure local backup for a locked vault (reads ciphertext directly).
        let pick_reply = core.begin_backup_configure_local("v1", 100).unwrap();
        let pick_token = pick_reply
            .effects
            .iter()
            .find_map(|e| match e {
                Effect::PickSaveFile { token, .. } => Some(*token),
                _ => None,
            })
            .unwrap();
        let read_reply = core.report(
            Outcome::SaveFilePicked {
                token: pick_token,
                result: Ok(Some(SaveGrant {
                    token: "grant-1".into(),
                    directory: Some("/tmp/backups".into()),
                    display_name: Some("Personal.backup.kdbx".into()),
                    destination_identity: None,
                })),
            },
            101,
        );
        let read_token = read_reply
            .effects
            .iter()
            .find_map(|e| match e {
                Effect::ReadFile { token, .. } => Some(*token),
                _ => None,
            })
            .unwrap();
        let write_reply = core.report(
            Outcome::FileRead {
                token: read_token,
                result: Ok(FileRead {
                    bytes: Zeroizing::new(bytes_v1.clone()),
                    identity: vault.identity.clone(),
                    writable: Some(true),
                }),
            },
            102,
        );
        let write_token = write_reply
            .effects
            .iter()
            .find_map(|e| match e {
                Effect::WriteNewFile { token, .. } => Some(*token),
                _ => None,
            })
            .unwrap();
        assert!(core.claim_effect(write_token));
        let done = core.report(
            Outcome::NewFileWritten {
                token: write_token,
                result: Ok(CreatedFile {
                    reference: "backup-ref-1".into(),
                    directory: Some("/tmp/backups".into()),
                    display_name: Some("Personal.backup.kdbx".into()),
                    identity: Some(FileIdentity {
                        scope: "vol".into(),
                        value: "backup-ino".into(),
                    }),
                }),
            },
            103,
        );
        assert!(
            done.events
                .iter()
                .any(|e| matches!(e, Event::BackupConfigured { vault_id } if vault_id == "v1"))
        );

        // Identical sha256 auto-save is skipped idempotently.
        let mut save_reply = Reply::default();
        core.enqueue_auto_backup_after_save("v1", &bytes_v1, 200, &mut save_reply);
        assert!(!save_reply.events.contains(&Event::BackupQueued));

        // Relocating onto the configured backup fails with BackupConflict.
        let err = core
            .check_relocate_backup_conflict(
                "v1",
                &VaultSource::Local {
                    reference: "other".into(),
                },
                "/tmp/backups",
                Some("Personal.backup.kdbx"),
                None,
            )
            .unwrap_err();
        assert_eq!(err, crate::RelocateError::BackupConflict);

        // Changed bytes queue auto-backup outside save reply and coalesce while running.
        let mut changed = bytes_v2;
        changed.push(0xAB);
        let mut save_reply2 = Reply::default();
        core.enqueue_auto_backup_after_save("v1", &changed, 300, &mut save_reply2);
        assert!(save_reply2.effects.is_empty());
        assert!(save_reply2.events.contains(&Event::BackupQueued));

        let drained = core.drain_pending_backup_work(301);
        let rep_token = drained
            .effects
            .iter()
            .find_map(|e| match e {
                Effect::AtomicReplace { token, .. } => Some(*token),
                _ => None,
            })
            .unwrap();
        assert!(core.claim_effect(rep_token));

        let mut latest = changed.clone();
        latest.push(0xCD);
        let mut coalesced = Reply::default();
        core.enqueue_auto_backup_after_save("v1", &latest, 302, &mut coalesced);
        assert!(!coalesced.events.contains(&Event::BackupQueued));

        let next_reply = core.report(
            Outcome::FileReplaced {
                token: rep_token,
                result: Ok(None),
            },
            303,
        );
        // Immediately launches coalesced latest write after first finishes.
        assert!(
            next_reply
                .effects
                .iter()
                .any(|e| matches!(e, Effect::AtomicReplace { .. }))
        );
    }

    #[test]
    fn remote_backup_survives_lock_and_oauth_refresh_and_cleans_on_delete_connection() {
        let core = start_core();
        unlock_session_for_test(&core);
        let conn = ConnectionRecord::dropbox(
            "conn-dbx".into(),
            "Dropbox".into(),
            "acct-1".into(),
            Some("user@example.invalid".into()),
            "remote-connection-v1:conn-dbx".into(),
        );
        core.connections().unwrap().upsert(conn.clone()).unwrap();
        let vault = seed_local_vault(&core, "v1", "/tmp/primary", "Personal.kdbx");
        core.backups()
            .unwrap()
            .upsert(VaultBackupRecord {
                vault_id: "v1".into(),
                target: BackupTarget::Dropbox {
                    connection_id: "conn-dbx".into(),
                    path_display: "/Backups/Personal.backup.kdbx".into(),
                },
                display_directory: "/Backups".into(),
                file_name: "Personal.backup.kdbx".into(),
                status: BackupPersistedStatus::Synced,
                last_backed_up_ms: Some(1),
                last_backed_up_sha256: None,
                pending_primary_sha256: None,
            })
            .unwrap();

        let bytes = Zeroizing::new(fixture());
        let sha = sha256_hex(&bytes);
        let start_reply = core.run_vault_backup_now("v1", 10).unwrap();
        let read_tok = start_reply
            .effects
            .iter()
            .find_map(|e| match e {
                Effect::ReadFile { token, .. } => Some(*token),
                _ => None,
            })
            .unwrap();
        let kc_reply = core.report(
            Outcome::FileRead {
                token: read_tok,
                result: Ok(FileRead {
                    bytes,
                    identity: vault.identity,
                    writable: Some(true),
                }),
            },
            11,
        );
        let kc_tok = kc_reply
            .effects
            .iter()
            .find_map(|e| match e {
                Effect::KeychainGet { token, .. } => Some(*token),
                _ => None,
            })
            .unwrap();
        let secret_bytes = Zeroizing::new(
            serde_json::to_vec(&crate::remote::OAuthSecret {
                access_token: Zeroizing::new("old-token".into()),
                refresh_token: Zeroizing::new("refresh-token".into()),
                expires_at_ms: 1000,
            })
            .unwrap(),
        );
        let upload_reply = core.report(
            Outcome::KeychainRead {
                token: kc_tok,
                result: Ok(secret_bytes),
            },
            12,
        );
        let upload_spec = upload_reply.http_tasks[0];
        assert!(core.claim_effect(upload_spec.token));

        // Locking the session must NOT cancel the remote backup HTTP task.
        let _ = core.lock();
        let transport = ScriptedTransport {
            responses: std::sync::Mutex::new(VecDeque::from([Ok(HttpResponse {
                status: 401,
                headers: Vec::new(),
                body: Zeroizing::new(Vec::new()),
            })])),
            seen_urls: std::sync::Mutex::new(Vec::new()),
        };
        let refresh_reply = core.run_http_task(upload_spec.token, &transport, 13);
        assert_eq!(refresh_reply.http_tasks.len(), 1);
        let refresh_spec = refresh_reply.http_tasks[0];
        let refresh_transport = ScriptedTransport {
            responses: std::sync::Mutex::new(VecDeque::from([Ok(HttpResponse {
                status: 200,
                headers: Vec::new(),
                body: Zeroizing::new(
                    br#"{"access_token":"new-token","token_type":"bearer","expires_in":3600,"account_id":"acct-1"}"#
                        .to_vec(),
                ),
            })])),
            seen_urls: std::sync::Mutex::new(Vec::new()),
        };
        let store_reply = core.run_http_task(refresh_spec.token, &refresh_transport, 14);
        let store_tok = store_reply
            .effects
            .iter()
            .find_map(|e| match e {
                Effect::KeychainPut { token, .. } => Some(*token),
                _ => None,
            })
            .unwrap();
        assert!(core.claim_effect(store_tok));
        let retry_reply = core.report(
            Outcome::KeychainStored {
                token: store_tok,
                result: Ok(()),
            },
            15,
        );
        assert_eq!(retry_reply.http_tasks.len(), 1);
        let retry_spec = retry_reply.http_tasks[0];
        assert!(core.claim_effect(retry_spec.token));
        let ok_transport = ScriptedTransport {
            responses: std::sync::Mutex::new(VecDeque::from([Ok(HttpResponse {
                status: 200,
                headers: Vec::new(),
                body: Zeroizing::new(br#"{"id":"id:1"}"#.to_vec()),
            })])),
            seen_urls: std::sync::Mutex::new(Vec::new()),
        };
        let finished = core.run_http_task(retry_spec.token, &ok_transport, 16);
        assert!(finished.events.iter().any(
            |e| matches!(e, Event::BackupCompleted { vault_id, manual: true } if vault_id == "v1")
        ));
        let rec = core.backups().unwrap().get("v1").unwrap();
        assert_eq!(rec.status, BackupPersistedStatus::Synced);
        assert_eq!(rec.last_backed_up_sha256.as_deref(), Some(sha.as_str()));

        // Deleting the connection unbinds the backup record but keeps the local primary vault.
        // Re-unlock first because connection deletion requires an unlocked session.
        unlock_session_for_test(&core);
        let del_reply = core.delete_connection("conn-dbx").unwrap();
        assert!(del_reply.events.contains(&Event::BackupChanged));
        assert!(core.backups().unwrap().get("v1").is_none());
        assert!(
            core.recent()
                .unwrap()
                .all_entries()
                .iter()
                .any(|v| v.id == "v1")
        );
    }

    #[test]
    fn android_saf_save_grant_with_none_directory_succeeds() {
        let core = start_core();
        unlock_session_for_test(&core);
        let bytes = fixture();
        let vault = seed_local_vault(&core, "v-saf", "", "Personal.kdbx");
        let pick_reply = core.begin_backup_configure_local("v-saf", 10).unwrap();
        let pick_token = pick_reply
            .effects
            .iter()
            .find_map(|e| match e {
                Effect::PickSaveFile { token, .. } => Some(*token),
                _ => None,
            })
            .unwrap();
        let read_reply = core.report(
            Outcome::SaveFilePicked {
                token: pick_token,
                result: Ok(Some(SaveGrant {
                    token: "saf-grant-1".into(),
                    directory: None,
                    display_name: Some("Personal.backup.kdbx".into()),
                    destination_identity: None,
                })),
            },
            11,
        );
        let read_token = read_reply
            .effects
            .iter()
            .find_map(|e| match e {
                Effect::ReadFile { token, .. } => Some(*token),
                _ => None,
            })
            .unwrap();
        let write_reply = core.report(
            Outcome::FileRead {
                token: read_token,
                result: Ok(FileRead {
                    bytes: Zeroizing::new(bytes),
                    identity: vault.identity,
                    writable: Some(true),
                }),
            },
            12,
        );
        let write_token = write_reply
            .effects
            .iter()
            .find_map(|e| match e {
                Effect::WriteNewFile { token, .. } => Some(*token),
                _ => None,
            })
            .unwrap();
        assert!(core.claim_effect(write_token));
        let done = core.report(
            Outcome::NewFileWritten {
                token: write_token,
                result: Ok(CreatedFile {
                    reference: "content://com.android.externalstorage/document/backup".into(),
                    directory: None,
                    display_name: Some("Personal.backup.kdbx".into()),
                    identity: None,
                }),
            },
            13,
        );
        assert!(
            done.events
                .iter()
                .any(|e| matches!(e, Event::BackupConfigured { vault_id } if vault_id == "v-saf"))
        );
        assert!(core.backups().unwrap().get("v-saf").is_some());
    }

    #[test]
    fn forget_recent_removes_backup_and_releases_local_backup_ref() {
        let core = start_core();
        seed_local_vault(&core, "v1", "/tmp/primary", "Personal.kdbx");
        core.backups()
            .unwrap()
            .upsert(VaultBackupRecord {
                vault_id: "v1".into(),
                target: BackupTarget::Local {
                    reference: "backup-ref-forget".into(),
                    identity: None,
                },
                display_directory: "/tmp/backups".into(),
                file_name: "Personal.backup.kdbx".into(),
                status: BackupPersistedStatus::Synced,
                last_backed_up_ms: Some(1),
                last_backed_up_sha256: None,
                pending_primary_sha256: None,
            })
            .unwrap();
        let reply = core.submit_access_at(AccessIntent::ForgetRecent("v1".into()), 20);
        assert!(reply.events.contains(&Event::BackupChanged));
        assert!(core.backups().unwrap().get("v1").is_none());
        assert!(reply.effects.iter().any(|e| matches!(
            e,
            Effect::ReleaseReference { reference } if reference == "backup-ref-forget"
        )));
    }

    #[test]
    fn remote_backup_configure_rejects_collision_with_other_vault_primary_file() {
        let core = start_core();
        unlock_session_for_test(&core);
        core.local_data
            .get()
            .unwrap()
            .connections
            .upsert(ConnectionRecord::webdav(
                "conn-dav".into(),
                "DAV".into(),
                "https://dav.example.test/dav/".into(),
                "remote-connection-v1:conn-dav".into(),
            ))
            .unwrap();
        seed_local_vault(&core, "v-source", "/tmp/primary", "Personal.kdbx");
        core.recent()
            .unwrap()
            .store_entry(
                RecentVault {
                    id: "v-other".into(),
                    identity: None,
                    key_file: None,
                    source: VaultSource::WebDav {
                        connection_id: "conn-dav".into(),
                        remote_path: "/dav/backups/Personal.backup.kdbx".into(),
                    },
                    remote_version: None,
                    display_name: Some("Other".into()),
                    file_name: Some("Personal.backup.kdbx".into()),
                    directory: "/dav/backups".into(),
                    kdbx_minor: Some(1),
                    kdf: None,
                    unavailable_reason: None,
                    last_opened_ms: Some(1),
                    read_only: false,
                    quick_unlock: None,
                },
                true,
            )
            .unwrap();
        let err = core.begin_backup_configure_remote("v-source", "conn-dav", "/dav/backups", 10);
        assert!(matches!(err, Err(BackupError::SameLocation)));
    }

    #[test]
    fn concurrent_remove_during_manual_backup_write_does_not_resurrect_record() {
        let core = start_core();
        unlock_session_for_test(&core);
        let vault = seed_local_vault(&core, "v1", "/tmp/primary", "Personal.kdbx");
        let bytes = Zeroizing::new(fixture());
        core.backups()
            .unwrap()
            .upsert(VaultBackupRecord {
                vault_id: "v1".into(),
                target: BackupTarget::Local {
                    reference: "backup-ref-1".into(),
                    identity: None,
                },
                display_directory: "/tmp/backups".into(),
                file_name: "Personal.backup.kdbx".into(),
                status: BackupPersistedStatus::Synced,
                last_backed_up_ms: Some(1),
                last_backed_up_sha256: None,
                pending_primary_sha256: None,
            })
            .unwrap();
        let reply = core.run_vault_backup_now("v1", 10).unwrap();
        let read_token = reply
            .effects
            .iter()
            .find_map(|e| match e {
                Effect::ReadFile { token, .. } => Some(*token),
                _ => None,
            })
            .unwrap();
        let write_reply = core.report(
            Outcome::FileRead {
                token: read_token,
                result: Ok(FileRead {
                    bytes: bytes.clone(),
                    identity: vault.identity,
                    writable: Some(true),
                }),
            },
            11,
        );
        let replace_token = write_reply
            .effects
            .iter()
            .find_map(|e| match e {
                Effect::AtomicReplace { token, .. } => Some(*token),
                _ => None,
            })
            .unwrap();
        // Simulate concurrent record removal before write completion arrives.
        core.backups().unwrap().remove("v1").unwrap();
        let _ = core.report(
            Outcome::FileReplaced {
                token: replace_token,
                result: Ok(None),
            },
            12,
        );
        assert!(core.backups().unwrap().get("v1").is_none());
    }

    #[test]
    fn delete_connection_cancels_active_local_backup_of_removed_vault() {
        let core = start_core();
        unlock_session_for_test(&core);
        core.local_data
            .get()
            .unwrap()
            .connections
            .upsert(ConnectionRecord::webdav(
                "conn-dav".into(),
                "DAV".into(),
                "https://dav.example.test/dav/".into(),
                "remote-connection-v1:conn-dav".into(),
            ))
            .unwrap();
        core.recent()
            .unwrap()
            .store_entry(
                RecentVault {
                    id: "v-remote".into(),
                    identity: None,
                    key_file: None,
                    source: VaultSource::WebDav {
                        connection_id: "conn-dav".into(),
                        remote_path: "/dav/Team.kdbx".into(),
                    },
                    remote_version: None,
                    display_name: Some("Team".into()),
                    file_name: Some("Team.kdbx".into()),
                    directory: "/dav".into(),
                    kdbx_minor: Some(1),
                    kdf: None,
                    unavailable_reason: None,
                    last_opened_ms: Some(1),
                    read_only: false,
                    quick_unlock: None,
                },
                true,
            )
            .unwrap();
        core.backups()
            .unwrap()
            .upsert(VaultBackupRecord {
                vault_id: "v-remote".into(),
                target: BackupTarget::Local {
                    reference: "backup-local-ref".into(),
                    identity: None,
                },
                display_directory: "/tmp/backups".into(),
                file_name: "Team.backup.kdbx".into(),
                status: BackupPersistedStatus::Synced,
                last_backed_up_ms: Some(1),
                last_backed_up_sha256: None,
                pending_primary_sha256: None,
            })
            .unwrap();
        // Start an active local backup write phase for the remote vault.
        let active_token = core.with(|s| {
            let token = s.tokens.issue(TokenOwner::Backup);
            s.backups.insert(
                "v-remote".into(),
                ActiveBackup {
                    op_token: token,
                    mode: BackupOpMode::Auto,
                    phase: BackupPhase::WritingLocalReplace {
                        target: BackupTarget::Local {
                            reference: "backup-local-ref".into(),
                            identity: None,
                        },
                        display_directory: "/tmp/backups".into(),
                        file_name: "Team.backup.kdbx".into(),
                        sha256: "abc".into(),
                    },
                    write_claimed: false,
                    queued_auto: None,
                },
            );
            token
        });
        assert!(core.with(|s| s.backups.is_running("v-remote")));
        let reply = core.delete_connection("conn-dav").unwrap();
        assert!(!core.with(|s| s.backups.is_running("v-remote")));
        assert!(!core.with(|s| s.backups.is_active_owner(active_token)));
        assert!(core.backups().unwrap().get("v-remote").is_none());
        assert!(reply.effects.iter().any(|e| matches!(
            e,
            Effect::ReleaseReference { reference } if reference == "backup-local-ref"
        )));
    }
}
