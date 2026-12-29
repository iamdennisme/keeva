//! Vault backup configuration, status projection, and manual execution endpoints.

use super::session::core;
use super::ui::{dispatch_reply_events, dispatch_reply_wait_events};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BackupTargetKindView {
    Local,
    WebDav,
    Dropbox,
    OneDrive,
}

impl From<keeva_core::BackupTargetKind> for BackupTargetKindView {
    fn from(value: keeva_core::BackupTargetKind) -> Self {
        match value {
            keeva_core::BackupTargetKind::Local => Self::Local,
            keeva_core::BackupTargetKind::WebDav => Self::WebDav,
            keeva_core::BackupTargetKind::Dropbox => Self::Dropbox,
            keeva_core::BackupTargetKind::OneDrive => Self::OneDrive,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BackupStatusKindView {
    Synced,
    Running,
    Pending,
    Failed,
}

impl From<keeva_core::BackupStatusKind> for BackupStatusKindView {
    fn from(value: keeva_core::BackupStatusKind) -> Self {
        match value {
            keeva_core::BackupStatusKind::Synced => Self::Synced,
            keeva_core::BackupStatusKind::Running => Self::Running,
            keeva_core::BackupStatusKind::Pending => Self::Pending,
            keeva_core::BackupStatusKind::Failed => Self::Failed,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BackupFailureReasonView {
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

impl From<keeva_core::BackupFailureReason> for BackupFailureReasonView {
    fn from(value: keeva_core::BackupFailureReason) -> Self {
        match value {
            keeva_core::BackupFailureReason::NotFound => Self::NotFound,
            keeva_core::BackupFailureReason::PermissionDenied => Self::PermissionDenied,
            keeva_core::BackupFailureReason::AuthExpired => Self::AuthExpired,
            keeva_core::BackupFailureReason::NetworkUnavailable => Self::NetworkUnavailable,
            keeva_core::BackupFailureReason::TooLarge => Self::TooLarge,
            keeva_core::BackupFailureReason::TargetConflict => Self::TargetConflict,
            keeva_core::BackupFailureReason::InvalidPath => Self::InvalidPath,
            keeva_core::BackupFailureReason::WriteFailed => Self::WriteFailed,
            keeva_core::BackupFailureReason::RemoteUnavailable => Self::RemoteUnavailable,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BackupErrorView {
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
    Remote,
}

impl From<keeva_core::BackupError> for BackupErrorView {
    fn from(value: keeva_core::BackupError) -> Self {
        match value {
            keeva_core::BackupError::NotStarted => Self::NotStarted,
            keeva_core::BackupError::NotFound => Self::NotFound,
            keeva_core::BackupError::VaultUnavailable => Self::VaultUnavailable,
            keeva_core::BackupError::Busy => Self::Busy,
            keeva_core::BackupError::InstallDirectory => Self::InstallDirectory,
            keeva_core::BackupError::SameLocation => Self::SameLocation,
            keeva_core::BackupError::InvalidPath => Self::InvalidPath,
            keeva_core::BackupError::NotWritable => Self::NotWritable,
            keeva_core::BackupError::StorageFailed => Self::StorageFailed,
            keeva_core::BackupError::WriteFailed => Self::WriteFailed,
            keeva_core::BackupError::ReadFailed => Self::ReadFailed,
            keeva_core::BackupError::Remote(_) => Self::Remote,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct VaultBackupSummaryView {
    pub vault_id: String,
    pub target_kind: BackupTargetKindView,
    pub connection_id: Option<String>,
    pub connection_label: Option<String>,
    pub display_directory: String,
    pub file_name: String,
    pub status: BackupStatusKindView,
    pub failure_reason: Option<BackupFailureReasonView>,
    pub last_backed_up_ms: Option<u64>,
    pub can_reveal_in_file_manager: bool,
}

impl From<keeva_core::VaultBackupSummary> for VaultBackupSummaryView {
    fn from(value: keeva_core::VaultBackupSummary) -> Self {
        Self {
            vault_id: value.vault_id,
            target_kind: value.target_kind.into(),
            connection_id: value.connection_id,
            connection_label: value.connection_label,
            display_directory: value.display_directory,
            file_name: value.file_name,
            status: value.status.into(),
            failure_reason: value.failure_reason.map(Into::into),
            last_backed_up_ms: value.last_backed_up_ms,
            can_reveal_in_file_manager: value.can_reveal_in_file_manager,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum BackupConfigureOutcomeView {
    Configured,
    Cancelled,
    Failed { error: BackupErrorView },
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum BackupRunOutcomeView {
    Completed,
    Failed { reason: BackupFailureReasonView },
}

#[flutter_rust_bridge::frb(sync)]
pub fn list_vault_backups() -> Vec<VaultBackupSummaryView> {
    core()
        .list_vault_backups()
        .into_iter()
        .map(Into::into)
        .collect()
}

fn configure_outcome_from_events(
    events: Vec<keeva_core::Event>,
    vault_id: &str,
) -> BackupConfigureOutcomeView {
    for event in events.into_iter().rev() {
        match event {
            keeva_core::Event::BackupConfigured { vault_id: id } if id == vault_id => {
                return BackupConfigureOutcomeView::Configured;
            }
            keeva_core::Event::BackupConfigureCancelled { vault_id: id } if id == vault_id => {
                return BackupConfigureOutcomeView::Cancelled;
            }
            keeva_core::Event::BackupConfigureFailed {
                vault_id: id,
                error,
            } if id == vault_id => {
                return BackupConfigureOutcomeView::Failed {
                    error: error.into(),
                };
            }
            _ => {}
        }
    }
    BackupConfigureOutcomeView::Cancelled
}

pub fn configure_vault_backup_local(vault_id: String) -> BackupConfigureOutcomeView {
    let now_ms = crate::runtime::wake::now_wall_ms();
    let reply = match core().begin_backup_configure_local(&vault_id, now_ms) {
        Ok(reply) => reply,
        Err(error) => {
            return BackupConfigureOutcomeView::Failed {
                error: error.into(),
            };
        }
    };
    let events = dispatch_reply_wait_events(reply);
    configure_outcome_from_events(events, &vault_id)
}

pub fn configure_vault_backup_remote(
    vault_id: String,
    connection_id: String,
    folder_path: String,
) -> BackupConfigureOutcomeView {
    let now_ms = crate::runtime::wake::now_wall_ms();
    let reply =
        match core().begin_backup_configure_remote(&vault_id, &connection_id, &folder_path, now_ms)
        {
            Ok(reply) => reply,
            Err(error) => {
                return BackupConfigureOutcomeView::Failed {
                    error: error.into(),
                };
            }
        };
    let events = dispatch_reply_wait_events(reply);
    configure_outcome_from_events(events, &vault_id)
}

pub fn run_vault_backup_now(vault_id: String) -> BackupRunOutcomeView {
    let now_ms = crate::runtime::wake::now_wall_ms();
    let reply = match core().run_vault_backup_now(&vault_id, now_ms) {
        Ok(reply) => reply,
        Err(error) => {
            let reason = match error {
                keeva_core::BackupError::NotFound => BackupFailureReasonView::NotFound,
                keeva_core::BackupError::NotWritable => BackupFailureReasonView::PermissionDenied,
                keeva_core::BackupError::InvalidPath | keeva_core::BackupError::SameLocation => {
                    BackupFailureReasonView::InvalidPath
                }
                keeva_core::BackupError::Remote(err) => {
                    keeva_core::BackupFailureReason::from_remote_error(err).into()
                }
                _ => BackupFailureReasonView::WriteFailed,
            };
            return BackupRunOutcomeView::Failed { reason };
        }
    };
    let events = dispatch_reply_wait_events(reply);
    for event in events.into_iter().rev() {
        match event {
            keeva_core::Event::BackupCompleted { vault_id: id, .. } if id == vault_id => {
                return BackupRunOutcomeView::Completed;
            }
            keeva_core::Event::BackupFailed {
                vault_id: id,
                reason,
                ..
            } if id == vault_id => {
                return BackupRunOutcomeView::Failed {
                    reason: reason.into(),
                };
            }
            _ => {}
        }
    }
    BackupRunOutcomeView::Failed {
        reason: BackupFailureReasonView::WriteFailed,
    }
}

pub fn remove_vault_backup(vault_id: String) -> Result<(), BackupErrorView> {
    let reply = core().remove_vault_backup(&vault_id)?;
    let _ = dispatch_reply_events(reply);
    Ok(())
}

pub fn reveal_vault_backup(vault_id: String) -> Result<(), BackupErrorView> {
    let reply = core().reveal_vault_backup(&vault_id)?;
    let _ = dispatch_reply_events(reply);
    Ok(())
}
