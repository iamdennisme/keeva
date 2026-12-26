//! 会话接口：解锁、锁定、用户活动、创建库。
//! 副作用执行、HTTP、定时器与 LocalIPC 全部由 `HostRuntime` 接管。

use std::sync::OnceLock;

use keeva_core::{Core, Zeroizing};

pub use super::close::*;
pub use super::session_views::*;
use super::ui::{dispatch_reply_events, dispatch_reply_wait_events};
use crate::runtime::shared_core;

pub(crate) fn core() -> &'static Core {
    static CORE_REF: OnceLock<std::sync::Arc<Core>> = OnceLock::new();
    CORE_REF.get_or_init(shared_core).as_ref()
}

#[derive(Clone)]
pub enum CreateVaultOutcomeView {
    Created,
    Failed {
        error: OpenErrorView,
        key_file: Option<CreatedKeyFileStateView>,
    },
    Cancelled,
}

pub fn pick_create_key_file() -> CreateKeyFilePickOutcomeView {
    let events = dispatch_reply_wait_events(core().pick_create_key_file());
    events
        .into_iter()
        .rev()
        .find_map(|event| match event {
            keeva_core::Event::CreateKeyFilePicked {
                display_name,
                directory,
            } => Some(CreateKeyFilePickOutcomeView::Picked {
                display_name,
                directory,
            }),
            keeva_core::Event::CreateKeyFileFailed { error } => {
                Some(CreateKeyFilePickOutcomeView::Failed {
                    error: error.into(),
                })
            }
            keeva_core::Event::CreateKeyFileCancelled => {
                Some(CreateKeyFilePickOutcomeView::Cancelled)
            }
            _ => None,
        })
        .unwrap_or(CreateKeyFilePickOutcomeView::Cancelled)
}

#[flutter_rust_bridge::frb(sync)]
pub fn release_create_key_file() {
    let _ = dispatch_reply_events(core().release_create_key_file());
}

/// Runs on the default bridge worker, as local creation does.
/// Validate vault creation inputs in Core before starting KDBX encoding or pickers.
pub fn create_vault_validated(
    name: String,
    master: String,
    confirmation: String,
    key_file_mode: CreateKeyFileModeView,
    destination: CreateDestinationView,
    local_directory: Option<String>,
    key_file_directory: Option<String>,
) -> Result<CreateVaultOutcomeView, CreateValidationErrorView> {
    let master = Zeroizing::new(master);
    let confirmation = Zeroizing::new(confirmation);
    keeva_core::validate_create_vault_input(&name, &master, &confirmation)
        .map_err(CreateValidationErrorView::from)?;
    let reply = core().create_vault_with_dirs(
        &name,
        &master,
        key_file_mode.into(),
        destination.into(),
        local_directory,
        key_file_directory,
    );
    let events = dispatch_reply_wait_events(reply);
    Ok(events
        .into_iter()
        .rev()
        .find_map(|event| match event {
            keeva_core::Event::Created => Some(CreateVaultOutcomeView::Created),
            keeva_core::Event::CreateFailed { error, key_file } => {
                Some(CreateVaultOutcomeView::Failed {
                    error: error.into(),
                    key_file: key_file.map(Into::into),
                })
            }
            _ => None,
        })
        .unwrap_or(CreateVaultOutcomeView::Cancelled))
}

pub fn lock() {
    let _ = dispatch_reply_events(core().lock());
}

#[flutter_rust_bridge::frb(sync)]
pub fn report_activity(now_ms: Option<u64>) {
    let now_ms = now_ms.unwrap_or_else(crate::runtime::wake::now_wall_ms);
    let _ = dispatch_reply_events(core().activity(now_ms));
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::api::remote::RemoteErrorView;
    use crate::api::ui::GlobalNoticeView;
    use crate::runtime::map_global_notice;
    use keeva_core::{
        CloseScope, CreateValidationError, Event, FileError,
        close::{CloseReply, Decision},
    };

    #[test]
    fn create_destination_maps_local_and_remote_without_changing_metadata() {
        let local: keeva_core::CreateDestination = CreateDestinationView::Local.into();
        assert!(local == keeva_core::CreateDestination::Local);
        let remote: keeva_core::CreateDestination = CreateDestinationView::Remote {
            connection_id: "synthetic-connection".into(),
            folder_path: "/Synthetic Folder/".into(),
        }
        .into();
        assert!(
            remote
                == keeva_core::CreateDestination::Remote {
                    connection_id: "synthetic-connection".into(),
                    folder_path: "/Synthetic Folder/".into(),
                }
        );
    }

    #[test]
    fn create_validation_errors_and_validated_command_delegate_to_core() {
        for (core_error, expected) in [
            (
                CreateValidationError::EmptyName,
                CreateValidationErrorView::EmptyName,
            ),
            (
                CreateValidationError::EmptyPassword,
                CreateValidationErrorView::EmptyPassword,
            ),
            (
                CreateValidationError::PasswordTooLong,
                CreateValidationErrorView::PasswordTooLong,
            ),
            (
                CreateValidationError::PasswordConfirmationMismatch,
                CreateValidationErrorView::PasswordConfirmationMismatch,
            ),
        ] {
            assert_eq!(CreateValidationErrorView::from(core_error), expected);
        }
        assert!(matches!(
            create_vault_validated(
                "   ".into(),
                "synthetic-pw".into(),
                "synthetic-pw".into(),
                CreateKeyFileModeView::None,
                CreateDestinationView::Local,
                None,
                None,
            ),
            Err(CreateValidationErrorView::EmptyName)
        ));
    }

    #[test]
    fn close_scope_and_decision_map_without_business_rules() {
        assert_eq!(CloseScope::from(CloseScopeView::Window), CloseScope::Window);
        assert_eq!(
            CloseScope::from(CloseScopeView::Process),
            CloseScope::Process
        );
        assert!(Decision::from(CloseDecisionView::ContinueEditing) == Decision::Continue);
        assert!(Decision::from(CloseDecisionView::Discard) == Decision::Discard);
        assert!(Decision::from(CloseDecisionView::Save) == Decision::Save);
        assert!(matches!(
            CloseReplyView::from(CloseReply::Confirm { can_save: true }),
            CloseReplyView::Confirm { can_save: true }
        ));
    }

    #[test]
    fn remote_events_and_file_error_unexpected_map_without_loss() {
        use crate::runtime::{event_domains, ui_hub::UiDomain};

        assert!(matches!(
            map_global_notice(&Event::ConnectionFailed(
                keeva_core::RemoteError::DropboxNotConfigured
            )),
            Some(GlobalNoticeView::ConnectionFailed {
                error: RemoteErrorView::DropboxNotConfigured
            })
        ));
        assert!(matches!(
            map_global_notice(&Event::CloseSaveSettled {
                request_id: "close-req-1".into(),
            }),
            Some(GlobalNoticeView::CloseSaveSettled { request_id })
                if request_id == "close-req-1"
        ));
        assert_eq!(map_global_notice(&Event::ConnectionsChanged), None);
        assert_eq!(map_global_notice(&Event::DropboxAuthCancelled), None);
        for (event, expected) in [
            (Event::ConnectionsChanged, vec![UiDomain::Access]),
            (Event::DropboxAuthCancelled, vec![UiDomain::Access]),
            (
                Event::ConnectionFailed(keeva_core::RemoteError::DropboxNotConfigured),
                vec![UiDomain::Access],
            ),
            (
                Event::CloseSaveSettled {
                    request_id: "close-req-1".into(),
                },
                vec![UiDomain::Workspace],
            ),
        ] {
            let mut domains = Vec::new();
            event_domains(&event, &mut domains);
            assert_eq!(domains, expected);
        }
        assert_eq!(
            FileError::from(FileErrorView::Unexpected),
            FileError::Unexpected
        );
        assert_eq!(
            FileErrorView::from(FileError::Unexpected),
            FileErrorView::Unexpected
        );
    }
}
