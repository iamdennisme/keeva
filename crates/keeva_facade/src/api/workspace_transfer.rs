//! Vault import and export commands, previews, and transfer status projections.
use keeva_core::{
    ExportFormat, ExportPhase, ImportFormat, ImportPhase, ImportPreview, ImportSourceHint,
    TransferApiError, TransferError, TransferFailure, TransferStatus, Zeroizing,
};

use super::session::{FileErrorView, core};
use super::ui::{dispatch_reply_events, dispatch_reply_wait_events};
use super::workspace_save::{DraftSaveIssueView, last_save_event, save_issue_from_event};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ImportStepOutcomeView {
    Changed,
    Failed { error: TransferFailureView },
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ImportCommitOutcomeView {
    Saved {
        imported_entries: u64,
        target_group_name: String,
    },
    Failed {
        issue: DraftSaveIssueView,
    },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum VaultExportOutcomeView {
    Exported { format: ExportFormatView },
    Cancelled,
    Failed { error: TransferFailureView },
}

fn import_step_outcome_from_events(events: Vec<keeva_core::Event>) -> ImportStepOutcomeView {
    events
        .into_iter()
        .find_map(|event| match event {
            keeva_core::Event::ImportFailed(error) => Some(ImportStepOutcomeView::Failed {
                error: error.into(),
            }),
            _ => None,
        })
        .unwrap_or(ImportStepOutcomeView::Changed)
}

fn import_commit_outcome_from_events(events: Vec<keeva_core::Event>) -> ImportCommitOutcomeView {
    match last_save_event(events) {
        Some(keeva_core::save::Event::ImportSaved {
            imported_entries,
            target_group_name,
            ..
        }) => ImportCommitOutcomeView::Saved {
            imported_entries,
            target_group_name,
        },
        other => ImportCommitOutcomeView::Failed {
            issue: save_issue_from_event(other),
        },
    }
}

fn vault_export_outcome_from_events(events: Vec<keeva_core::Event>) -> VaultExportOutcomeView {
    events
        .into_iter()
        .find_map(|event| match event {
            keeva_core::Event::VaultExported(format) => Some(VaultExportOutcomeView::Exported {
                format: format.into(),
            }),
            keeva_core::Event::VaultExportFailed(error) => Some(VaultExportOutcomeView::Failed {
                error: error.into(),
            }),
            _ => None,
        })
        .unwrap_or(VaultExportOutcomeView::Cancelled)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ImportFormatView {
    Csv,
    BitwardenJson,
    Kdbx,
}

impl From<ImportFormat> for ImportFormatView {
    fn from(value: ImportFormat) -> Self {
        match value {
            ImportFormat::Csv => Self::Csv,
            ImportFormat::BitwardenJson => Self::BitwardenJson,
            ImportFormat::Kdbx => Self::Kdbx,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ImportSourceHintView {
    Generic,
    KeePassXc,
    Bitwarden,
    OnePassword,
    Safari,
    Chrome,
    Firefox,
    Kdbx,
}

impl From<ImportSourceHint> for ImportSourceHintView {
    fn from(value: ImportSourceHint) -> Self {
        match value {
            ImportSourceHint::Generic => Self::Generic,
            ImportSourceHint::KeePassXc => Self::KeePassXc,
            ImportSourceHint::Bitwarden => Self::Bitwarden,
            ImportSourceHint::OnePassword => Self::OnePassword,
            ImportSourceHint::Safari => Self::Safari,
            ImportSourceHint::Chrome => Self::Chrome,
            ImportSourceHint::Firefox => Self::Firefox,
            ImportSourceHint::Kdbx => Self::Kdbx,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ExportFormatView {
    Kdbx,
    Csv,
}

impl From<ExportFormat> for ExportFormatView {
    fn from(value: ExportFormat) -> Self {
        match value {
            ExportFormat::Kdbx => Self::Kdbx,
            ExportFormat::Csv => Self::Csv,
        }
    }
}

impl From<ExportFormatView> for ExportFormat {
    fn from(value: ExportFormatView) -> Self {
        match value {
            ExportFormatView::Kdbx => Self::Kdbx,
            ExportFormatView::Csv => Self::Csv,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TransferErrorView {
    UnrecognizedFormat,
    EmptySource,
    EncryptedJsonUnsupported,
    TooLarge,
    TooManyItems,
    Corrupted,
    NotUtf8,
    WrongPassword,
    InvalidKeyFile,
    UnsupportedVersion,
    ResourceLimit,
    EncodeFailed,
}

impl From<TransferError> for TransferErrorView {
    fn from(value: TransferError) -> Self {
        match value {
            TransferError::UnrecognizedFormat => Self::UnrecognizedFormat,
            TransferError::EmptySource => Self::EmptySource,
            TransferError::EncryptedJsonUnsupported => Self::EncryptedJsonUnsupported,
            TransferError::TooLarge => Self::TooLarge,
            TransferError::TooManyItems => Self::TooManyItems,
            TransferError::Corrupted => Self::Corrupted,
            TransferError::NotUtf8 => Self::NotUtf8,
            TransferError::WrongPassword => Self::WrongPassword,
            TransferError::InvalidKeyFile => Self::InvalidKeyFile,
            TransferError::UnsupportedVersion => Self::UnsupportedVersion,
            TransferError::ResourceLimit => Self::ResourceLimit,
            TransferError::EncodeFailed => Self::EncodeFailed,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TransferFailureView {
    Transfer(TransferErrorView),
    File(FileErrorView),
}

impl From<TransferFailure> for TransferFailureView {
    fn from(value: TransferFailure) -> Self {
        match value {
            TransferFailure::Transfer(err) => Self::Transfer(err.into()),
            TransferFailure::File(err) => Self::File(err.into()),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TransferApiErrorView {
    Stale,
    Busy,
    ReadOnly,
    SaveBlocked,
    NotReady,
    WrongPassword,
    Unsupported,
}

impl From<TransferApiError> for TransferApiErrorView {
    fn from(value: TransferApiError) -> Self {
        match value {
            TransferApiError::Stale => Self::Stale,
            TransferApiError::Busy => Self::Busy,
            TransferApiError::ReadOnly => Self::ReadOnly,
            TransferApiError::SaveBlocked => Self::SaveBlocked,
            TransferApiError::NotReady => Self::NotReady,
            TransferApiError::WrongPassword => Self::WrongPassword,
            TransferApiError::Unsupported => Self::Unsupported,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ImportPreviewView {
    pub format: ImportFormatView,
    pub hint: ImportSourceHintView,
    pub entry_count: u64,
    pub group_count: u64,
    pub attachment_count: u64,
    pub skipped_rows: u64,
}

impl From<ImportPreview> for ImportPreviewView {
    fn from(value: ImportPreview) -> Self {
        Self {
            format: value.format.into(),
            hint: value.hint.into(),
            entry_count: value.entry_count as u64,
            group_count: value.group_count as u64,
            attachment_count: value.attachment_count as u64,
            skipped_rows: value.skipped_rows as u64,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ImportPhaseView {
    Idle,
    Choosing,
    Reading,
    NeedsCredentials {
        file_name: Option<String>,
        has_key_file: bool,
        key_file_name: Option<String>,
        error: Option<TransferFailureView>,
    },
    Ready {
        file_name: Option<String>,
        preview: ImportPreviewView,
        target_group_name: String,
    },
    Saving,
}

impl From<ImportPhase> for ImportPhaseView {
    fn from(value: ImportPhase) -> Self {
        match value {
            ImportPhase::Idle => Self::Idle,
            ImportPhase::Choosing => Self::Choosing,
            ImportPhase::Reading => Self::Reading,
            ImportPhase::NeedsCredentials {
                file_name,
                has_key_file,
                key_file_name,
                error,
            } => Self::NeedsCredentials {
                file_name,
                has_key_file,
                key_file_name,
                error: error.map(Into::into),
            },
            ImportPhase::Ready {
                file_name,
                preview,
                target_group_name,
            } => Self::Ready {
                file_name,
                preview: preview.into(),
                target_group_name,
            },
            ImportPhase::Saving => Self::Saving,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ExportPhaseView {
    Idle,
    Choosing,
    Preparing,
    Writing,
}

impl From<ExportPhase> for ExportPhaseView {
    fn from(value: ExportPhase) -> Self {
        match value {
            ExportPhase::Idle => Self::Idle,
            ExportPhase::Choosing => Self::Choosing,
            ExportPhase::Preparing => Self::Preparing,
            ExportPhase::Writing => Self::Writing,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TransferStatusView {
    pub import_phase: ImportPhaseView,
    pub export_phase: ExportPhaseView,
    pub can_import: bool,
    pub can_export: bool,
    pub export_busy: bool,
}

impl From<TransferStatus> for TransferStatusView {
    fn from(value: TransferStatus) -> Self {
        Self {
            import_phase: value.import_phase.into(),
            export_phase: value.export_phase.into(),
            can_import: value.can_import,
            can_export: value.can_export,
            export_busy: value.export_busy,
        }
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn workspace_transfer_status(
    session: String,
) -> Result<TransferStatusView, TransferApiErrorView> {
    Ok(core().workspace_transfer_status(&session)?.into())
}

pub fn workspace_import_pick_file(
    session: String,
) -> Result<ImportStepOutcomeView, TransferApiErrorView> {
    Ok(import_step_outcome_from_events(dispatch_reply_wait_events(
        core().workspace_import_pick_file(&session)?,
    )))
}

pub fn workspace_import_pick_key_file(
    session: String,
) -> Result<ImportStepOutcomeView, TransferApiErrorView> {
    Ok(import_step_outcome_from_events(dispatch_reply_wait_events(
        core().workspace_import_pick_key_file(&session)?,
    )))
}

#[flutter_rust_bridge::frb(sync)]
pub fn workspace_import_clear_key_file(session: String) -> Result<(), TransferApiErrorView> {
    dispatch_reply_events(core().workspace_import_clear_key_file(&session)?);
    Ok(())
}

pub fn workspace_import_unlock_kdbx(
    session: String,
    password: String,
) -> Result<ImportStepOutcomeView, TransferApiErrorView> {
    let password = Zeroizing::new(password);
    Ok(import_step_outcome_from_events(dispatch_reply_wait_events(
        core().workspace_import_unlock_kdbx(&session, password)?,
    )))
}

#[flutter_rust_bridge::frb(sync)]
pub fn workspace_import_cancel(session: String) -> Result<(), TransferApiErrorView> {
    dispatch_reply_events(core().workspace_import_cancel(&session)?);
    Ok(())
}

pub fn workspace_commit_import(
    session: String,
) -> Result<ImportCommitOutcomeView, TransferApiErrorView> {
    Ok(import_commit_outcome_from_events(
        dispatch_reply_wait_events(core().workspace_commit_import(&session)?),
    ))
}

pub fn workspace_export_vault(
    session: String,
    format: ExportFormatView,
    current_password: Option<String>,
) -> Result<VaultExportOutcomeView, TransferApiErrorView> {
    let current_password = current_password.map(Zeroizing::new);
    Ok(vault_export_outcome_from_events(
        dispatch_reply_wait_events(core().workspace_export_vault(
            &session,
            format.into(),
            current_password,
        )?),
    ))
}

#[cfg(test)]
mod tests {
    use super::*;
    use keeva_core::FileError;

    #[test]
    fn transfer_views_map_all_variants_and_errors_without_loss() {
        let preview = ImportPreviewView::from(ImportPreview {
            format: ImportFormat::BitwardenJson,
            hint: ImportSourceHint::Bitwarden,
            entry_count: 12,
            group_count: 3,
            attachment_count: 1,
            skipped_rows: 2,
        });
        assert_eq!(preview.format, ImportFormatView::BitwardenJson);
        assert_eq!(preview.hint, ImportSourceHintView::Bitwarden);
        assert_eq!(preview.entry_count, 12);
        assert_eq!(preview.group_count, 3);
        assert_eq!(preview.attachment_count, 1);
        assert_eq!(preview.skipped_rows, 2);

        let failure = TransferFailureView::from(TransferFailure::Transfer(
            TransferError::EncryptedJsonUnsupported,
        ));
        assert_eq!(
            failure,
            TransferFailureView::Transfer(TransferErrorView::EncryptedJsonUnsupported)
        );
        let file_failure =
            TransferFailureView::from(TransferFailure::File(FileError::OutcomeUncertain));
        assert_eq!(
            file_failure,
            TransferFailureView::File(FileErrorView::OutcomeUncertain)
        );

        assert_eq!(
            workspace_transfer_status("missing-session".into()).err(),
            Some(TransferApiErrorView::Stale)
        );
        assert_eq!(
            workspace_export_vault("missing-session".into(), ExportFormatView::Kdbx, None).err(),
            Some(TransferApiErrorView::Stale)
        );
    }

    #[test]
    fn transfer_outcome_helpers_fold_events_cleanly() {
        use keeva_core::{Event, save};

        assert_eq!(
            import_step_outcome_from_events(vec![Event::ImportChanged]),
            ImportStepOutcomeView::Changed
        );
        assert_eq!(
            import_step_outcome_from_events(vec![]),
            ImportStepOutcomeView::Changed
        );
        assert_eq!(
            import_step_outcome_from_events(vec![
                Event::ImportFailed(TransferFailure::Transfer(TransferError::WrongPassword)),
                Event::ImportChanged,
            ]),
            ImportStepOutcomeView::Failed {
                error: TransferFailureView::Transfer(TransferErrorView::WrongPassword),
            }
        );

        assert_eq!(
            import_commit_outcome_from_events(vec![
                Event::Save(save::Event::ImportSaved {
                    reference: 5,
                    imported_entries: 12,
                    imported_groups: 2,
                    target_group_id: "g-import".into(),
                    target_group_name: "Imported".into(),
                }),
                Event::ImportChanged,
                Event::Save(save::Event::RecentSaveFailed),
            ]),
            ImportCommitOutcomeView::Saved {
                imported_entries: 12,
                target_group_name: "Imported".into(),
            }
        );
        assert_eq!(
            import_commit_outcome_from_events(vec![Event::Save(save::Event::Failed(
                save::Error::Conflict
            ))]),
            ImportCommitOutcomeView::Failed {
                issue: DraftSaveIssueView::Conflict,
            }
        );
        assert_eq!(
            import_commit_outcome_from_events(vec![Event::ImportChanged]),
            ImportCommitOutcomeView::Failed {
                issue: DraftSaveIssueView::ReadbackUnavailable,
            }
        );

        assert_eq!(
            vault_export_outcome_from_events(vec![Event::VaultExported(ExportFormat::Csv)]),
            VaultExportOutcomeView::Exported {
                format: ExportFormatView::Csv,
            }
        );
        assert_eq!(
            vault_export_outcome_from_events(vec![Event::VaultExportFailed(
                TransferFailure::File(FileError::PermissionDenied)
            )]),
            VaultExportOutcomeView::Failed {
                error: TransferFailureView::File(FileErrorView::PermissionDenied),
            }
        );
        assert_eq!(
            vault_export_outcome_from_events(vec![]),
            VaultExportOutcomeView::Cancelled
        );
    }
}
