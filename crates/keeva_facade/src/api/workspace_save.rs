//! Workspace save commands and projections. Core owns publication and verification.
use keeva_core::{draft::Revision, save};

use super::autofill::{WebTotpBindOutcomeView, web_totp_bind_outcome_from_events};
use super::session::core;
use super::ui::{dispatch_reply_events, dispatch_reply_wait_events};
use super::workspace::BrowseScopeView;
use super::workspace_structure::{
    StructureActionView, StructureDecisionView, StructureUndoDirectionView,
};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DraftSaveIssueView {
    Busy,
    Unavailable,
    Expired,
    NoChanges,
    TitleRequired,
    Conflict,
    ExternalModification,
    OutcomeUncertain,
    NotFound,
    PermissionDenied,
    Unsupported,
    Limit,
    Candidate,
    WriteFailed,
    ReadFailed,
    ReadbackUnavailable,
    InvalidLibraryName,
    InvalidHistoryLimit,
    ConfirmationRequired,
    EmptyCredential,
    CurrentCredentialRequired,
    CredentialTooLong,
    CredentialConfirmationMismatch,
    CurrentCredentialRejected,
    CredentialKeyFileFailed,
    CredentialSameFile,
    AlreadyExists,
}

/// 该保存错误是否提供「重试保存」。判定只在 Rust，UI 不按枚举自行推断。
#[flutter_rust_bridge::frb(sync)]
pub fn draft_save_issue_retryable(issue: DraftSaveIssueView) -> bool {
    save::Error::from(issue).is_retryable()
}

#[flutter_rust_bridge::frb(sync)]
pub fn draft_save_issue_blocks_save(issue: DraftSaveIssueView) -> bool {
    save::Error::from(issue).blocks_save()
}

pub enum SaveBlockKindView {
    ExternalModification,
    Conflict,
    OutcomeUncertain,
}

#[flutter_rust_bridge::frb(sync)]
pub fn save_block_kind() -> Option<SaveBlockKindView> {
    core().save_block_kind().map(|kind| match kind {
        save::SaveBlockKind::ExternalModification => SaveBlockKindView::ExternalModification,
        save::SaveBlockKind::Conflict => SaveBlockKindView::Conflict,
        save::SaveBlockKind::OutcomeUncertain => SaveBlockKindView::OutcomeUncertain,
    })
}

pub(crate) fn last_save_event(events: Vec<keeva_core::Event>) -> Option<save::Event> {
    events.into_iter().rev().find_map(|event| match event {
        keeva_core::Event::Save(save_event)
            if !matches!(save_event, save::Event::RecentSaveFailed) =>
        {
            Some(save_event)
        }
        _ => None,
    })
}

pub(crate) fn save_issue_from_event(event: Option<save::Event>) -> DraftSaveIssueView {
    match event {
        Some(save::Event::Failed(issue)) => issue.into(),
        _ => DraftSaveIssueView::ReadbackUnavailable,
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SavedDraftView {
    pub entry_id: String,
    pub group_id: String,
    pub newly_created: bool,
    pub group_changed: bool,
    pub target_scope: BrowseScopeView,
    pub clear_search: bool,
    pub remember_scope: bool,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct StructureSaveReceiptView {
    pub reference: u64,
    pub action: StructureActionView,
    pub entry_id: Option<String>,
    pub group_id: Option<String>,
}

fn saved_draft_from_events(
    events: Vec<keeva_core::Event>,
) -> Result<SavedDraftView, DraftSaveIssueView> {
    match last_save_event(events) {
        Some(save::Event::Saved {
            entry,
            group,
            newly_created,
            group_changed,
            target_scope,
            clear_search,
            remember_scope,
        }) => Ok(SavedDraftView {
            entry_id: entry,
            group_id: group,
            newly_created,
            group_changed,
            target_scope: target_scope.into(),
            clear_search,
            remember_scope,
        }),
        other => Err(save_issue_from_event(other)),
    }
}

fn structure_receipt_from_events(
    events: Vec<keeva_core::Event>,
) -> Result<StructureSaveReceiptView, DraftSaveIssueView> {
    match last_save_event(events) {
        Some(save::Event::StructureSaved {
            reference,
            action,
            entry,
            group,
        }) => Ok(StructureSaveReceiptView {
            reference,
            action: action.into(),
            entry_id: entry,
            group_id: group,
        }),
        other => Err(save_issue_from_event(other)),
    }
}

fn history_deleted_from_events(events: Vec<keeva_core::Event>) -> Result<(), DraftSaveIssueView> {
    match last_save_event(events) {
        Some(save::Event::HistoryDeleted { .. }) => Ok(()),
        other => Err(save_issue_from_event(other)),
    }
}

fn library_settings_saved_from_events(
    events: Vec<keeva_core::Event>,
) -> Result<(), DraftSaveIssueView> {
    match last_save_event(events) {
        Some(save::Event::LibrarySettingsSaved { .. }) => Ok(()),
        other => Err(save_issue_from_event(other)),
    }
}

fn credentials_saved_from_events(events: Vec<keeva_core::Event>) -> Result<(), DraftSaveIssueView> {
    match last_save_event(events) {
        Some(save::Event::CredentialsSaved { .. }) => Ok(()),
        other => Err(save_issue_from_event(other)),
    }
}

fn credential_key_file_from_events(
    events: Vec<keeva_core::Event>,
) -> Result<Option<CredentialKeyFileSelectionView>, DraftSaveIssueView> {
    match last_save_event(events) {
        Some(save::Event::CredentialKeyFilePicked(selection)) => {
            Ok(Some(CredentialKeyFileSelectionView {
                reference: selection.reference,
                display_name: selection.display_name,
            }))
        }
        Some(save::Event::CredentialKeyFileFailed(issue)) => Err(issue.into()),
        _ => Ok(None),
    }
}

pub fn workspace_reload_after_save_block(session: String) -> Result<(), DraftSaveIssueView> {
    dispatch_reply_events(core().reload_after_save_block(&session)?);
    Ok(())
}

/// Retry only the authenticated readback of one unresolved web TOTP bind.
/// Core never writes again. A wrong bind id returns `Expired`.
pub fn workspace_retry_web_totp_readback(
    session: String,
    bind_id: String,
) -> Result<WebTotpBindOutcomeView, DraftSaveIssueView> {
    Ok(web_totp_bind_outcome_from_events(
        dispatch_reply_wait_events(core().retry_web_totp_readback(&session, &bind_id)?),
    ))
}

#[derive(Clone)]
pub struct CredentialKeyFileSelectionView {
    pub reference: u64,
    pub display_name: Option<String>,
}

#[derive(Clone)]
pub enum SaveEventView {
    Failed {
        issue: DraftSaveIssueView,
    },
    Saved {
        entry_id: String,
        group_id: String,
        newly_created: bool,
        group_changed: bool,
        target_scope: BrowseScopeView,
        clear_search: bool,
        remember_scope: bool,
    },
    WebTotpSaved {
        bind_id: String,
        entry_id: String,
        group_id: String,
    },
    PasskeyCreated {
        session_id: String,
        entry_id: String,
        group_id: String,
    },
    StructureSaved {
        reference: u64,
        action: StructureActionView,
        entry_id: Option<String>,
        group_id: Option<String>,
    },
    HistoryDeleted {
        entry_id: String,
        version_id: String,
    },
    LibrarySettingsSaved {
        reference: u64,
    },
    CredentialsSaved {
        reference: u64,
    },
    ImportSaved {
        reference: u64,
        imported_entries: u64,
        imported_groups: u64,
        target_group_id: String,
        target_group_name: String,
    },
    CredentialKeyFilePicked {
        selection: CredentialKeyFileSelectionView,
    },
    CredentialKeyFileFailed {
        issue: DraftSaveIssueView,
    },
    RecentSaveFailed,
}

pub fn workspace_save_draft(
    session: String,
    revision: String,
) -> Result<SavedDraftView, DraftSaveIssueView> {
    let revision = Revision::from_reference(&revision).ok_or(DraftSaveIssueView::Expired)?;
    saved_draft_from_events(dispatch_reply_wait_events(
        core().request_draft_save(&session, &revision)?,
    ))
}

pub fn workspace_commit_structure(
    session: String,
    reference: u64,
    decision: StructureDecisionView,
) -> Result<StructureSaveReceiptView, DraftSaveIssueView> {
    structure_receipt_from_events(dispatch_reply_wait_events(core().request_structure_save(
        &session,
        reference,
        keeva_core::structure::Decision {
            confirmed: decision.confirmed,
            destination: decision.destination.as_deref(),
        },
    )?))
}

pub fn workspace_delete_history(
    session: String,
    entry_id: String,
    version_id: String,
    confirmed: bool,
) -> Result<(), DraftSaveIssueView> {
    history_deleted_from_events(dispatch_reply_wait_events(
        core().request_history_deletion(&session, &entry_id, &version_id, confirmed)?,
    ))
}

pub fn workspace_undo_structure(
    session: String,
    reference: u64,
    direction: StructureUndoDirectionView,
) -> Result<StructureSaveReceiptView, DraftSaveIssueView> {
    structure_receipt_from_events(dispatch_reply_wait_events(core().request_structure_undo(
        &session,
        reference,
        direction.into(),
    )?))
}

pub struct LibrarySettingsView {
    pub name: Option<String>,
    pub history_enabled: bool,
    pub history_max_items: Option<i64>,
    pub history_max_size: Option<i64>,
    pub recycle_enabled: bool,
    pub pending_settings_readback: Option<u64>,
    pub pending_credentials_readback: Option<u64>,
}

pub struct LibrarySettingsEditView {
    pub name: Option<String>,
    pub history_enabled: Option<bool>,
    pub history_max_items: Option<i64>,
    pub history_max_size: Option<i64>,
    pub recycle_enabled: Option<bool>,
}

pub struct LibrarySettingsPreviewView {
    pub reference: u64,
    pub affected_entries: u64,
    pub removed_versions: u64,
}

#[flutter_rust_bridge::frb(sync)]
pub fn workspace_library_settings(
    session: String,
) -> Result<LibrarySettingsView, DraftSaveIssueView> {
    let settings = core().library_settings(&session)?;
    Ok(LibrarySettingsView {
        name: settings.name,
        history_enabled: settings.history_enabled,
        history_max_items: settings.history_max_items,
        history_max_size: settings.history_max_size,
        recycle_enabled: settings.recycle_enabled,
        pending_settings_readback: settings.pending_settings_readback,
        pending_credentials_readback: settings.pending_credentials_readback,
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn workspace_preview_library_settings(
    session: String,
    edit: LibrarySettingsEditView,
) -> Result<LibrarySettingsPreviewView, DraftSaveIssueView> {
    let preview = core().preview_library_settings(
        &session,
        save::LibrarySettingsEdit {
            name: edit.name,
            history_enabled: edit.history_enabled,
            history_max_items: edit.history_max_items,
            history_max_size: edit.history_max_size,
            recycle_enabled: edit.recycle_enabled,
        },
    )?;
    Ok(LibrarySettingsPreviewView {
        reference: preview.reference,
        affected_entries: preview.affected_entries,
        removed_versions: preview.removed_versions,
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn workspace_cancel_library_settings(
    session: String,
    reference: u64,
) -> Result<(), DraftSaveIssueView> {
    Ok(core().cancel_library_settings_preview(&session, reference)?)
}

pub fn workspace_save_library_settings(
    session: String,
    reference: u64,
    confirmed: bool,
) -> Result<(), DraftSaveIssueView> {
    library_settings_saved_from_events(dispatch_reply_wait_events(
        core().request_library_settings_save(&session, reference, confirmed)?,
    ))
}

#[derive(Clone, Copy)]
pub enum CredentialKeyFileChangeView {
    Keep,
    Remove,
    Replace,
}

pub struct CredentialChangeView {
    pub current_password: String,
    pub new_password: String,
    pub confirmation: String,
    pub key_file: CredentialKeyFileChangeView,
    pub picked_reference: Option<u64>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CredentialErrorFieldView {
    Current,
    New,
    Confirmation,
    KeyFile,
    General,
}

impl From<keeva_core::save::CredentialErrorField> for CredentialErrorFieldView {
    fn from(value: keeva_core::save::CredentialErrorField) -> Self {
        match value {
            keeva_core::save::CredentialErrorField::Current => Self::Current,
            keeva_core::save::CredentialErrorField::New => Self::New,
            keeva_core::save::CredentialErrorField::Confirmation => Self::Confirmation,
            keeva_core::save::CredentialErrorField::KeyFile => Self::KeyFile,
            keeva_core::save::CredentialErrorField::General => Self::General,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct CredentialValidationErrorView {
    pub issue: DraftSaveIssueView,
    pub field: CredentialErrorFieldView,
}

#[flutter_rust_bridge::frb(sync)]
pub fn workspace_validate_credentials_detail(
    session: String,
    change: CredentialChangeView,
) -> Result<(), CredentialValidationErrorView> {
    let parsed = change
        .try_into()
        .map_err(|issue| CredentialValidationErrorView {
            issue,
            field: if issue == DraftSaveIssueView::CredentialKeyFileFailed {
                CredentialErrorFieldView::KeyFile
            } else {
                CredentialErrorFieldView::General
            },
        })?;
    core()
        .validate_credentials_change_detail(&session, &parsed)
        .map_err(|(err, field)| CredentialValidationErrorView {
            issue: err.into(),
            field: field.into(),
        })
}

pub fn workspace_change_credentials(
    session: String,
    change: CredentialChangeView,
) -> Result<(), DraftSaveIssueView> {
    let request = core().request_credentials_save(&session, change.try_into()?)?;
    credentials_saved_from_events(dispatch_reply_wait_events(request.reply))
}

pub fn workspace_retry_credentials_readback(
    session: String,
    reference: u64,
) -> Result<(), DraftSaveIssueView> {
    credentials_saved_from_events(dispatch_reply_wait_events(
        core().retry_credentials_readback(&session, reference)?,
    ))
}

pub fn workspace_pick_credential_key_file(
    session: String,
) -> Result<Option<CredentialKeyFileSelectionView>, DraftSaveIssueView> {
    credential_key_file_from_events(dispatch_reply_wait_events(
        core().pick_credential_key_file(&session)?,
    ))
}

pub fn workspace_generate_credential_key_file(
    session: String,
) -> Result<Option<CredentialKeyFileSelectionView>, DraftSaveIssueView> {
    credential_key_file_from_events(dispatch_reply_wait_events(
        core().generate_credential_key_file(&session)?,
    ))
}

#[flutter_rust_bridge::frb(sync)]
pub fn format_history_count(count: Option<i64>) -> String {
    save::LibrarySettings::format_history_count(count)
}

#[flutter_rust_bridge::frb(sync)]
pub fn parse_history_count(input: String) -> Result<i64, DraftSaveIssueView> {
    save::LibrarySettings::parse_history_count(&input).map_err(Into::into)
}

#[flutter_rust_bridge::frb(sync)]
pub fn format_history_size_mib(bytes: i64) -> String {
    keeva_core::format_history_size_mib(bytes)
}

#[flutter_rust_bridge::frb(sync)]
pub fn parse_history_size_mib(text: String) -> Result<i64, DraftSaveIssueView> {
    keeva_core::parse_history_size_mib(&text).ok_or(DraftSaveIssueView::InvalidHistoryLimit)
}

#[flutter_rust_bridge::frb(sync)]
pub fn workspace_clear_credential_key_file(
    session: String,
    reference: u64,
) -> Result<(), DraftSaveIssueView> {
    dispatch_reply_events(core().clear_credential_key_file(&session, reference)?);
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::DraftSaveIssueView as Issue;
    use super::{draft_save_issue_blocks_save, draft_save_issue_retryable};

    const ALL: [Issue; 27] = [
        Issue::Busy,
        Issue::Unavailable,
        Issue::Expired,
        Issue::NoChanges,
        Issue::TitleRequired,
        Issue::Conflict,
        Issue::ExternalModification,
        Issue::OutcomeUncertain,
        Issue::NotFound,
        Issue::PermissionDenied,
        Issue::Unsupported,
        Issue::Limit,
        Issue::Candidate,
        Issue::WriteFailed,
        Issue::ReadFailed,
        Issue::ReadbackUnavailable,
        Issue::InvalidLibraryName,
        Issue::InvalidHistoryLimit,
        Issue::ConfirmationRequired,
        Issue::EmptyCredential,
        Issue::CurrentCredentialRequired,
        Issue::CredentialTooLong,
        Issue::CredentialConfirmationMismatch,
        Issue::CurrentCredentialRejected,
        Issue::CredentialKeyFileFailed,
        Issue::CredentialSameFile,
        Issue::AlreadyExists,
    ];

    #[test]
    fn only_unwritten_or_unconfirmed_failures_offer_a_retry() {
        for issue in [
            Issue::WriteFailed,
            Issue::ReadFailed,
            Issue::ReadbackUnavailable,
        ] {
            assert!(draft_save_issue_retryable(issue));
        }
        let others = ALL.iter().filter(|issue| {
            !matches!(
                issue,
                Issue::WriteFailed | Issue::ReadFailed | Issue::ReadbackUnavailable
            )
        });
        for issue in others {
            assert!(!draft_save_issue_retryable(*issue));
        }
    }

    #[test]
    fn web_totp_saved_event_keeps_bind_identity_and_plain_saved_stays_plain() {
        use super::SaveEventView as View;
        use keeva_core::save::Event;
        let bound = View::from(Event::WebTotpSaved {
            bind_id: "synthetic-bind".into(),
            entry: "synthetic-entry".into(),
            group: "synthetic-group".into(),
        });
        assert!(matches!(
            bound,
            View::WebTotpSaved { bind_id, entry_id, group_id }
                if bind_id == "synthetic-bind"
                    && entry_id == "synthetic-entry"
                    && group_id == "synthetic-group"
        ));
        let passkey_created = View::from(Event::PasskeyCreated {
            session_id: "synthetic-session".into(),
            entry: "synthetic-entry".into(),
            group: "synthetic-group".into(),
        });
        assert!(matches!(
            passkey_created,
            View::PasskeyCreated { session_id, entry_id, group_id }
                if session_id == "synthetic-session"
                    && entry_id == "synthetic-entry"
                    && group_id == "synthetic-group"
        ));
        let plain = View::from(Event::Saved {
            entry: "synthetic-entry".into(),
            group: "synthetic-group".into(),
            newly_created: true,
            group_changed: false,
            target_scope: keeva_core::workspace::Scope::Group("synthetic-group".into()),
            clear_search: true,
            remember_scope: true,
        });
        assert!(matches!(
            plain,
            View::Saved {
                entry_id,
                group_id,
                newly_created: true,
                group_changed: false,
                target_scope,
                clear_search: true,
                remember_scope: true,
            } if entry_id == "synthetic-entry"
                && group_id == "synthetic-group"
                && target_scope.kind == super::super::workspace::ScopeKindView::Group
                && target_scope.value.as_deref() == Some("synthetic-group")
        ));
        let key_picked = View::from(Event::CredentialKeyFilePicked(
            keeva_core::save::CredentialKeyFileSelection {
                reference: 9,
                display_name: None,
            },
        ));
        assert!(matches!(
            key_picked,
            View::CredentialKeyFilePicked {
                selection: super::CredentialKeyFileSelectionView {
                    reference: 9,
                    display_name: None,
                }
            }
        ));
    }

    #[test]
    fn external_change_and_version_conflict_block_saving_and_never_retry() {
        for issue in [
            Issue::ExternalModification,
            Issue::Conflict,
            Issue::OutcomeUncertain,
        ] {
            assert!(draft_save_issue_blocks_save(issue));
            assert!(!draft_save_issue_retryable(issue));
        }
        for issue in ALL.iter().filter(|issue| {
            !matches!(
                issue,
                Issue::ExternalModification | Issue::Conflict | Issue::OutcomeUncertain
            )
        }) {
            assert!(!draft_save_issue_blocks_save(*issue));
        }
    }

    #[test]
    fn history_count_formatting_and_parsing_delegate_to_core() {
        assert_eq!(super::format_history_count(None), "");
        assert_eq!(super::format_history_count(Some(0)), "");
        assert_eq!(super::format_history_count(Some(10)), "10");
        assert_eq!(super::parse_history_count(" 15 ".into()).ok(), Some(15));
        assert!(matches!(
            super::parse_history_count("0".into()),
            Err(Issue::InvalidHistoryLimit)
        ));
    }

    #[test]
    fn credential_change_mapping_and_preflight_delegate_to_core() {
        use super::{
            CredentialChangeView, CredentialErrorFieldView, CredentialKeyFileChangeView,
            CredentialValidationErrorView, workspace_validate_credentials_detail,
        };
        use keeva_core::save::{CredentialChange, CredentialKeyFileChange};

        let keep = CredentialChange::try_from(CredentialChangeView {
            current_password: "synthetic-current".into(),
            new_password: "synthetic-new".into(),
            confirmation: "synthetic-new".into(),
            key_file: CredentialKeyFileChangeView::Keep,
            picked_reference: Some(99),
        })
        .unwrap_or_else(|_| panic!("Keep credential change must convert"));
        assert_eq!(keep.current_password.as_str(), "synthetic-current");
        assert_eq!(keep.new_password.as_str(), "synthetic-new");
        assert_eq!(keep.confirmation.as_str(), "synthetic-new");
        assert!(matches!(keep.key_file, CredentialKeyFileChange::Keep));

        let remove = CredentialChange::try_from(CredentialChangeView {
            current_password: "synthetic-current".into(),
            new_password: String::new(),
            confirmation: String::new(),
            key_file: CredentialKeyFileChangeView::Remove,
            picked_reference: None,
        })
        .unwrap_or_else(|_| panic!("Remove credential change must convert"));
        assert!(matches!(remove.key_file, CredentialKeyFileChange::Remove));

        let replace = CredentialChange::try_from(CredentialChangeView {
            current_password: "synthetic-current".into(),
            new_password: "synthetic-new".into(),
            confirmation: "synthetic-new".into(),
            key_file: CredentialKeyFileChangeView::Replace,
            picked_reference: Some(42),
        })
        .unwrap_or_else(|_| panic!("Replace with reference must convert"));
        assert!(matches!(
            replace.key_file,
            CredentialKeyFileChange::Replace { reference: 42 }
        ));

        let missing_ref = CredentialChange::try_from(CredentialChangeView {
            current_password: "synthetic-current".into(),
            new_password: "synthetic-new".into(),
            confirmation: "synthetic-new".into(),
            key_file: CredentialKeyFileChangeView::Replace,
            picked_reference: None,
        });
        assert!(matches!(missing_ref, Err(Issue::CredentialKeyFileFailed)));

        assert_eq!(
            workspace_validate_credentials_detail(
                "missing-session".into(),
                CredentialChangeView {
                    current_password: "synthetic-current".into(),
                    new_password: "synthetic-new".into(),
                    confirmation: "synthetic-new".into(),
                    key_file: CredentialKeyFileChangeView::Replace,
                    picked_reference: None,
                },
            ),
            Err(CredentialValidationErrorView {
                issue: Issue::CredentialKeyFileFailed,
                field: CredentialErrorFieldView::KeyFile,
            })
        );

        assert_eq!(
            workspace_validate_credentials_detail(
                "missing-session".into(),
                CredentialChangeView {
                    current_password: "synthetic-current".into(),
                    new_password: "synthetic-a".into(),
                    confirmation: "synthetic-b".into(),
                    key_file: CredentialKeyFileChangeView::Keep,
                    picked_reference: None,
                },
            ),
            Err(CredentialValidationErrorView {
                issue: Issue::CredentialConfirmationMismatch,
                field: CredentialErrorFieldView::Confirmation,
            })
        );

        assert_eq!(
            workspace_validate_credentials_detail(
                "missing-session".into(),
                CredentialChangeView {
                    current_password: "synthetic-current".into(),
                    new_password: String::new(),
                    confirmation: String::new(),
                    key_file: CredentialKeyFileChangeView::Keep,
                    picked_reference: None,
                },
            ),
            Err(CredentialValidationErrorView {
                issue: Issue::EmptyCredential,
                field: CredentialErrorFieldView::New,
            })
        );

        assert_eq!(
            workspace_validate_credentials_detail(
                "missing-session".into(),
                CredentialChangeView {
                    current_password: "synthetic-current".into(),
                    new_password: "synthetic-new".into(),
                    confirmation: "synthetic-new".into(),
                    key_file: CredentialKeyFileChangeView::Keep,
                    picked_reference: None,
                },
            ),
            Err(CredentialValidationErrorView {
                issue: Issue::Expired,
                field: CredentialErrorFieldView::General,
            })
        );

        // Multi-byte CJK password stays below MAX_PASSWORD_BYTES in chars but exceeds UTF-8 bytes.
        let cjk_over = "密".repeat((keeva_core::MAX_PASSWORD_BYTES / 3) + 1);
        assert!(cjk_over.chars().count() < keeva_core::MAX_PASSWORD_BYTES);
        assert!(cjk_over.len() > keeva_core::MAX_PASSWORD_BYTES);
        assert_eq!(
            workspace_validate_credentials_detail(
                "missing-session".into(),
                CredentialChangeView {
                    current_password: cjk_over.clone(),
                    new_password: "synthetic-new".into(),
                    confirmation: "synthetic-new".into(),
                    key_file: CredentialKeyFileChangeView::Keep,
                    picked_reference: None,
                },
            ),
            Err(CredentialValidationErrorView {
                issue: Issue::CredentialTooLong,
                field: CredentialErrorFieldView::Current,
            })
        );
        assert_eq!(
            workspace_validate_credentials_detail(
                "missing-session".into(),
                CredentialChangeView {
                    current_password: "synthetic-current".into(),
                    new_password: cjk_over.clone(),
                    confirmation: cjk_over.clone(),
                    key_file: CredentialKeyFileChangeView::Keep,
                    picked_reference: None,
                },
            ),
            Err(CredentialValidationErrorView {
                issue: Issue::CredentialTooLong,
                field: CredentialErrorFieldView::New,
            })
        );
        assert_eq!(
            workspace_validate_credentials_detail(
                "missing-session".into(),
                CredentialChangeView {
                    current_password: "synthetic-current".into(),
                    new_password: "synthetic-new".into(),
                    confirmation: cjk_over,
                    key_file: CredentialKeyFileChangeView::Keep,
                    picked_reference: None,
                },
            ),
            Err(CredentialValidationErrorView {
                issue: Issue::CredentialTooLong,
                field: CredentialErrorFieldView::Confirmation,
            })
        );
    }

    #[test]
    fn save_outcome_helpers_fold_events_and_ignore_trailing_recent_save_failed() {
        use super::super::workspace::{BrowseScopeView, ScopeKindView};
        use super::super::workspace_structure::StructureActionView;
        use super::{
            SavedDraftView, StructureSaveReceiptView, credential_key_file_from_events,
            credentials_saved_from_events, history_deleted_from_events, last_save_event,
            library_settings_saved_from_events, save_issue_from_event, saved_draft_from_events,
            structure_receipt_from_events,
        };
        use keeva_core::{Event, save, structure, workspace};

        assert!(last_save_event(vec![Event::Save(save::Event::RecentSaveFailed)]).is_none());
        assert_eq!(save_issue_from_event(None), Issue::ReadbackUnavailable);
        assert_eq!(
            save_issue_from_event(Some(save::Event::Failed(save::Error::Conflict))),
            Issue::Conflict
        );

        let saved_events = vec![
            Event::Save(save::Event::Saved {
                entry: "e-1".into(),
                group: "g-1".into(),
                newly_created: true,
                group_changed: false,
                target_scope: workspace::Scope::Group("g-1".into()),
                clear_search: true,
                remember_scope: true,
            }),
            Event::Save(save::Event::RecentSaveFailed),
        ];
        assert_eq!(
            saved_draft_from_events(saved_events),
            Ok(SavedDraftView {
                entry_id: "e-1".into(),
                group_id: "g-1".into(),
                newly_created: true,
                group_changed: false,
                target_scope: BrowseScopeView {
                    kind: ScopeKindView::Group,
                    value: Some("g-1".into()),
                },
                clear_search: true,
                remember_scope: true,
            })
        );
        assert_eq!(
            saved_draft_from_events(vec![]),
            Err(Issue::ReadbackUnavailable)
        );
        assert_eq!(
            saved_draft_from_events(vec![Event::Save(save::Event::Failed(save::Error::Busy))]),
            Err(Issue::Busy)
        );

        assert_eq!(
            structure_receipt_from_events(vec![
                Event::Save(save::Event::StructureSaved {
                    reference: 7,
                    action: structure::Action::Move,
                    entry: Some("e-2".into()),
                    group: Some("g-2".into()),
                }),
                Event::Save(save::Event::RecentSaveFailed),
            ]),
            Ok(StructureSaveReceiptView {
                reference: 7,
                action: StructureActionView::Move,
                entry_id: Some("e-2".into()),
                group_id: Some("g-2".into()),
            })
        );
        assert_eq!(
            structure_receipt_from_events(vec![Event::Save(save::Event::Failed(
                save::Error::ExternalModification
            ))]),
            Err(Issue::ExternalModification)
        );

        assert_eq!(
            history_deleted_from_events(vec![
                Event::Save(save::Event::HistoryDeleted {
                    entry: "e-1".into(),
                    version: "v-1".into(),
                }),
                Event::Save(save::Event::RecentSaveFailed),
            ]),
            Ok(())
        );
        assert_eq!(
            history_deleted_from_events(vec![]),
            Err(Issue::ReadbackUnavailable)
        );

        assert_eq!(
            library_settings_saved_from_events(vec![
                Event::Save(save::Event::LibrarySettingsSaved { reference: 11 }),
                Event::Save(save::Event::RecentSaveFailed),
            ]),
            Ok(())
        );
        assert_eq!(
            library_settings_saved_from_events(vec![Event::Save(save::Event::Failed(
                save::Error::ReadbackUnavailable
            ))]),
            Err(Issue::ReadbackUnavailable)
        );

        assert_eq!(
            credentials_saved_from_events(vec![
                Event::Save(save::Event::CredentialsSaved { reference: 19 }),
                Event::Save(save::Event::RecentSaveFailed),
            ]),
            Ok(())
        );
        assert_eq!(
            credentials_saved_from_events(vec![]),
            Err(Issue::ReadbackUnavailable)
        );

        let picked = credential_key_file_from_events(vec![
            Event::Save(save::Event::CredentialKeyFilePicked(
                save::CredentialKeyFileSelection {
                    reference: 42,
                    display_name: Some("synthetic.keyx".into()),
                },
            )),
            Event::Save(save::Event::RecentSaveFailed),
        ])
        .unwrap_or_else(|_| panic!("picked event must succeed"));
        assert!(matches!(
            picked,
            Some(ref sel) if sel.reference == 42 && sel.display_name.as_deref() == Some("synthetic.keyx")
        ));

        let pick_failed = credential_key_file_from_events(vec![Event::Save(
            save::Event::CredentialKeyFileFailed(save::Error::CredentialSameFile),
        )]);
        assert!(matches!(pick_failed, Err(Issue::CredentialSameFile)));

        let cancelled = credential_key_file_from_events(vec![]);
        assert!(matches!(cancelled, Ok(None)));
    }
}
