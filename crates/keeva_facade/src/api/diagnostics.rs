//! 诊断日志状态、开关、导出与清除接口。只暴露 facade 自有的视图类型。

use keeva_core::{
    DiagnosticClearError, DiagnosticExportError, DiagnosticExportOutcome, DiagnosticStatus,
};

use super::session::{FileErrorView, core};
use super::ui::{CommandResultView, dispatch_reply_wait, publish_domain};
use crate::runtime::ui_hub::UiDomain;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DiagnosticClearErrorView {
    Busy,
    Unavailable,
    Io,
}

impl From<DiagnosticClearError> for DiagnosticClearErrorView {
    fn from(value: DiagnosticClearError) -> Self {
        match value {
            DiagnosticClearError::Busy => Self::Busy,
            DiagnosticClearError::Unavailable => Self::Unavailable,
            DiagnosticClearError::Io => Self::Io,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DiagnosticExportErrorView {
    NoLogs,
    Busy,
    Unavailable,
    File(FileErrorView),
}

impl From<DiagnosticExportError> for DiagnosticExportErrorView {
    fn from(value: DiagnosticExportError) -> Self {
        match value {
            DiagnosticExportError::NoLogs => Self::NoLogs,
            DiagnosticExportError::Busy => Self::Busy,
            DiagnosticExportError::Unavailable => Self::Unavailable,
            DiagnosticExportError::File(err) => Self::File(err.into()),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DiagnosticExportOutcomeView {
    Succeeded,
    Cancelled,
    OutcomeUncertain,
    Failed(DiagnosticExportErrorView),
}

impl From<DiagnosticExportOutcome> for DiagnosticExportOutcomeView {
    fn from(value: DiagnosticExportOutcome) -> Self {
        match value {
            DiagnosticExportOutcome::Succeeded => Self::Succeeded,
            DiagnosticExportOutcome::Cancelled => Self::Cancelled,
            DiagnosticExportOutcome::OutcomeUncertain => Self::OutcomeUncertain,
            DiagnosticExportOutcome::Failed(err) => Self::Failed(err.into()),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct DiagnosticStatusView {
    pub enabled: bool,
    pub has_logs: Option<bool>,
    pub clearing: bool,
    pub export_in_progress: bool,
    pub can_export: bool,
    pub can_clear: bool,
    pub last_export: Option<DiagnosticExportOutcomeView>,
}

impl From<DiagnosticStatus> for DiagnosticStatusView {
    fn from(value: DiagnosticStatus) -> Self {
        Self {
            enabled: value.enabled,
            has_logs: value.has_logs,
            clearing: value.clearing,
            export_in_progress: value.export_in_progress,
            can_export: value.can_export,
            can_clear: value.can_clear,
            last_export: value.last_export.map(Into::into),
        }
    }
}

pub fn diagnostic_status() -> DiagnosticStatusView {
    core().diagnostic_status().into()
}

pub fn set_diagnostic_logging_enabled(enabled: bool) -> bool {
    let ok = core().set_diagnostic_logging_enabled(enabled);
    super::ui::publish_domain(crate::runtime::ui_hub::UiDomain::Diagnostics);
    ok
}

fn export_diagnostic_logs_with(
    core: &keeva_core::Core,
    publish: impl Fn(),
    dispatch: impl FnOnce(keeva_core::Reply) -> CommandResultView,
) -> Result<CommandResultView, DiagnosticExportErrorView> {
    let reply = core.export_diagnostic_logs()?;
    publish();
    let result = dispatch(reply);
    publish();
    Ok(result)
}

pub fn export_diagnostic_logs() -> Result<CommandResultView, DiagnosticExportErrorView> {
    export_diagnostic_logs_with(
        core(),
        || publish_domain(UiDomain::Diagnostics),
        dispatch_reply_wait,
    )
}

pub fn clear_diagnostic_logs() -> Result<(), DiagnosticClearErrorView> {
    let res = core().clear_diagnostic_logs().map_err(Into::into);
    super::ui::publish_domain(crate::runtime::ui_hub::UiDomain::Diagnostics);
    res
}

#[cfg(test)]
mod tests {
    use super::*;
    use keeva_core::{Core, Effect, FileError, Outcome, SaveGrant, SystemErrorDetail};

    #[test]
    fn status_toggle_export_and_clear_views_map_core_types() {
        let dir = tempfile::tempdir().unwrap();
        let core = Core::new();
        core.start(std::sync::Arc::new(crate::app_storage::FsAppStorage::new(
            dir.path().to_owned(),
        )));

        let initial: DiagnosticStatusView = core.diagnostic_status().into();
        assert!(!initial.enabled);
        assert_eq!(initial.has_logs, Some(false));
        assert!(!initial.clearing);
        assert!(!initial.export_in_progress);
        assert!(!initial.can_export);
        assert!(!initial.can_clear);
        assert_eq!(initial.last_export, None);
        assert_eq!(
            core.export_diagnostic_logs().err().map(Into::into),
            Some(DiagnosticExportErrorView::NoLogs)
        );

        assert!(core.set_diagnostic_logging_enabled(true));
        let enabled_status: DiagnosticStatusView = core.diagnostic_status().into();
        assert!(enabled_status.enabled);
        assert_eq!(enabled_status.has_logs, Some(true));
        assert!(enabled_status.can_export);
        assert!(enabled_status.can_clear);

        let reply = core.export_diagnostic_logs().unwrap();
        let token = match reply.effects.as_slice() {
            [Effect::PickSaveFile { token, .. }] => *token,
            other => panic!("unexpected effects: {other:?}"),
        };
        let picked = core.report(
            Outcome::SaveFilePicked {
                token,
                result: Ok(Some(SaveGrant {
                    token: "grant-1".into(),
                    display_name: Some("diag.jsonl".into()),
                    directory: None,
                    destination_identity: None,
                })),
            },
            10,
        );
        let write_token = match picked.effects.as_slice() {
            [Effect::WriteNewFile { token, .. }] => *token,
            other => panic!("unexpected effects: {other:?}"),
        };
        assert!(core.claim_effect(write_token));
        let _ = core.report(
            Outcome::NewFileWritten {
                token: write_token,
                result: Err(FileError::AlreadyExists),
            }
            .with_system_error(SystemErrorDetail::from_whitelisted("posix", 17)),
            20,
        );
        let after_fail: DiagnosticStatusView = core.diagnostic_status().into();
        assert_eq!(
            after_fail.last_export,
            Some(DiagnosticExportOutcomeView::Failed(
                DiagnosticExportErrorView::File(FileErrorView::AlreadyExists)
            ))
        );

        assert_eq!(
            core.clear_diagnostic_logs().map_err(Into::into),
            Ok::<(), DiagnosticClearErrorView>(())
        );
        let after_clear: DiagnosticStatusView = core.diagnostic_status().into();
        assert!(after_clear.enabled);
        assert_eq!(after_clear.has_logs, Some(false));
        assert!(!after_clear.can_export);
        assert!(!after_clear.can_clear);
    }

    #[cfg(unix)]
    #[test]
    fn unreadable_logs_report_none_has_logs_and_export_file_error() {
        use std::os::unix::fs::PermissionsExt as _;

        let dir = tempfile::tempdir().unwrap();
        let core = Core::new();
        core.start(std::sync::Arc::new(crate::app_storage::FsAppStorage::new(
            dir.path().to_owned(),
        )));
        assert!(core.set_diagnostic_logging_enabled(true));

        let log_path = dir
            .path()
            .join(keeva_core::DIAGNOSTICS_DIR_NAME)
            .join(keeva_core::DIAGNOSTICS_FILE_NAME);
        std::fs::set_permissions(&log_path, std::fs::Permissions::from_mode(0o000)).unwrap();

        let status: DiagnosticStatusView = core.diagnostic_status().into();
        assert_eq!(status.has_logs, None);
        assert_eq!(
            core.export_diagnostic_logs().err().map(Into::into),
            Some(DiagnosticExportErrorView::File(
                FileErrorView::PermissionDenied
            ))
        );
        assert_eq!(
            core.clear_diagnostic_logs().map_err(Into::into),
            Ok::<(), DiagnosticClearErrorView>(())
        );
        assert_eq!(
            DiagnosticStatusView::from(core.diagnostic_status()).has_logs,
            Some(false)
        );
    }

    struct ExportMockPlatform {
        core: std::sync::Arc<keeva_core::Core>,
        seen_domains: std::sync::Arc<std::sync::Mutex<Vec<Vec<UiDomain>>>>,
        pick_result: Option<SaveGrant>,
        in_progress_during_pick: std::sync::Arc<std::sync::atomic::AtomicBool>,
        published_before_pick_settled: std::sync::Arc<std::sync::atomic::AtomicBool>,
        write_calls: std::sync::Arc<std::sync::atomic::AtomicUsize>,
    }

    impl keeva_platform::Platform for ExportMockPlatform {
        fn pick_open_file(
            &self,
            _: &[String],
        ) -> keeva_platform::PlatformResult<Option<keeva_platform::FileSelection>, FileError>
        {
            Ok(None)
        }
        fn pick_save_file(
            &self,
            _: &str,
            _: &[String],
        ) -> keeva_platform::PlatformResult<Option<SaveGrant>, FileError> {
            self.in_progress_during_pick.store(
                self.core.diagnostic_status().export_in_progress,
                std::sync::atomic::Ordering::SeqCst,
            );
            self.published_before_pick_settled.store(
                self.seen_domains
                    .lock()
                    .unwrap()
                    .iter()
                    .any(|domains| domains.contains(&UiDomain::Diagnostics)),
                std::sync::atomic::Ordering::SeqCst,
            );
            Ok(self.pick_result.clone())
        }
        fn application_support_directory(
            &self,
        ) -> keeva_platform::PlatformResult<String, FileError> {
            Ok("/synthetic".into())
        }
        fn create_reference(
            &self,
            _: &str,
        ) -> keeva_platform::PlatformResult<keeva_platform::FileSelection, FileError> {
            Err(keeva_platform::PlatformFailure::new(
                FileError::InvalidReference,
            ))
        }
        fn release_reference(&self, _: &str) {}
        fn discard_handle(&self, _: &str) {}
        fn read_file(
            &self,
            _: &str,
            _: u64,
        ) -> keeva_platform::PlatformResult<keeva_platform::FileRead, FileError> {
            Err(keeva_platform::PlatformFailure::new(FileError::NotFound))
        }
        fn atomic_replace(
            &self,
            _: &str,
            _: &[u8],
        ) -> keeva_platform::PlatformResult<Option<keeva_platform::FileIdentity>, FileError>
        {
            Err(keeva_platform::PlatformFailure::new(FileError::NotFound))
        }
        fn write_new_file(
            &self,
            grant: &str,
            bytes: &[u8],
        ) -> keeva_platform::PlatformResult<keeva_platform::CreatedFile, FileError> {
            assert_eq!(grant, "grant-diag");
            assert!(!bytes.is_empty());
            self.write_calls
                .fetch_add(1, std::sync::atomic::Ordering::SeqCst);
            Ok(keeva_platform::CreatedFile {
                reference: "ref-diag".into(),
                display_name: Some("keeva-diagnostics.jsonl".into()),
                directory: None,
                identity: None,
            })
        }
        fn discard_save_grant(&self, _: &str) {}
        fn keychain_put(
            &self,
            _: &str,
            _: &[u8],
            _: keeva_platform::KeychainPolicy,
            _: Option<keeva_platform::KeychainPromptKind>,
        ) -> keeva_platform::PlatformResult<(), keeva_platform::KeychainError> {
            Ok(())
        }
        fn keychain_get(
            &self,
            _: &str,
            _: bool,
            _: Option<keeva_platform::KeychainPromptKind>,
        ) -> keeva_platform::PlatformResult<
            zeroize::Zeroizing<Vec<u8>>,
            keeva_platform::KeychainError,
        > {
            Err(keeva_platform::PlatformFailure::new(
                keeva_platform::KeychainError::NotFound,
            ))
        }
        fn keychain_delete(
            &self,
            _: &str,
        ) -> keeva_platform::PlatformResult<(), keeva_platform::KeychainError> {
            Ok(())
        }
        fn keychain_list(
            &self,
        ) -> keeva_platform::PlatformResult<Vec<String>, keeva_platform::KeychainError> {
            Ok(Vec::new())
        }
        fn biometric_capability(&self) -> Option<keeva_platform::BiometricMethod> {
            None
        }
        fn clipboard_write(&self, _: &str, _: bool) -> Option<String> {
            None
        }
        fn clipboard_clear_if_token(
            &self,
            _: &str,
        ) -> (
            keeva_platform::ClipboardClearResult,
            Option<SystemErrorDetail>,
        ) {
            (keeva_platform::ClipboardClearResult::Cleared, None)
        }
        fn clipboard_read_image(
            &self,
            _: u32,
            _: u64,
        ) -> keeva_platform::PlatformResult<
            zeroize::Zeroizing<Vec<u8>>,
            keeva_platform::ImageReadError,
        > {
            Err(keeva_platform::PlatformFailure::new(
                keeva_platform::ImageReadError::Empty,
            ))
        }
        fn capture_screen_image(
            &self,
            _: Option<u32>,
            _: bool,
            _: u32,
            _: u64,
        ) -> keeva_platform::PlatformResult<
            zeroize::Zeroizing<Vec<u8>>,
            keeva_platform::ImageReadError,
        > {
            Err(keeva_platform::PlatformFailure::new(
                keeva_platform::ImageReadError::Unavailable,
            ))
        }
        fn pick_photo_image(
            &self,
            _: u32,
            _: u64,
        ) -> keeva_platform::PlatformResult<
            zeroize::Zeroizing<Vec<u8>>,
            keeva_platform::ImageReadError,
        > {
            Err(keeva_platform::PlatformFailure::new(
                keeva_platform::ImageReadError::Cancelled,
            ))
        }
        fn capture_camera_image(
            &self,
            _: u32,
            _: u64,
        ) -> keeva_platform::PlatformResult<
            zeroize::Zeroizing<Vec<u8>>,
            keeva_platform::ImageReadError,
        > {
            Err(keeva_platform::PlatformFailure::new(
                keeva_platform::ImageReadError::Unavailable,
            ))
        }
        fn set_status_item(&self, _: Option<&keeva_platform::StatusItem>) {}
        fn activate_window(&self) {}
        fn hide_window(&self) {}
        fn request_application_termination(&self) {}
        fn open_url(&self, _: &str) -> bool {
            false
        }
        fn open_web_auth(
            &self,
            _: &str,
            _: &str,
        ) -> keeva_platform::PlatformResult<zeroize::Zeroizing<String>, keeva_platform::WebAuthError>
        {
            Err(keeva_platform::PlatformFailure::new(
                keeva_platform::WebAuthError::Unsupported,
            ))
        }
        fn reveal_in_file_manager(&self, _: &str) {}
    }

    impl crate::runtime::close_driver::CloseHostCallbacks for ExportMockPlatform {
        fn prompt_window_close(&self, _: &str, _: &str, _: keeva_core::CloseScope) {}
        fn complete_termination(&self) {}
    }

    fn run_export_with_host_runtime(pick_result: Option<SaveGrant>) {
        let dir = tempfile::tempdir().unwrap();
        let core = std::sync::Arc::new(Core::new());
        core.start(std::sync::Arc::new(crate::app_storage::FsAppStorage::new(
            dir.path().to_owned(),
        )));
        assert!(core.set_diagnostic_logging_enabled(true));

        let seen_domains = std::sync::Arc::new(std::sync::Mutex::new(Vec::<Vec<UiDomain>>::new()));
        let in_progress_during_pick =
            std::sync::Arc::new(std::sync::atomic::AtomicBool::new(false));
        let published_before_pick_settled =
            std::sync::Arc::new(std::sync::atomic::AtomicBool::new(false));
        let write_calls = std::sync::Arc::new(std::sync::atomic::AtomicUsize::new(0));
        let expected_outcome = if pick_result.is_some() {
            DiagnosticExportOutcome::Succeeded
        } else {
            DiagnosticExportOutcome::Cancelled
        };
        let expected_writes = usize::from(pick_result.is_some());

        let host = std::sync::Arc::new(ExportMockPlatform {
            core: std::sync::Arc::clone(&core),
            seen_domains: std::sync::Arc::clone(&seen_domains),
            pick_result,
            in_progress_during_pick: std::sync::Arc::clone(&in_progress_during_pick),
            published_before_pick_settled: std::sync::Arc::clone(&published_before_pick_settled),
            write_calls: std::sync::Arc::clone(&write_calls),
        });
        let rt = crate::runtime::HostRuntime::new_for_test(
            std::sync::Arc::clone(&core),
            host.clone(),
            host,
            "zh-CN".into(),
        );
        let seen_for_sink = std::sync::Arc::clone(&seen_domains);
        let prev_revs = std::sync::Arc::new(std::sync::Mutex::new(
            crate::runtime::ui_hub::DomainRevisions::default(),
        ));
        let prev_for_sink = std::sync::Arc::clone(&prev_revs);
        rt.attach_ui(
            "main".into(),
            Box::new(move |frame| {
                let revs = match frame {
                    crate::runtime::ui_hub::UiPushFrame::Bootstrap { revisions, .. } => {
                        *prev_for_sink.lock().unwrap() = revisions;
                        return true;
                    }
                    crate::runtime::ui_hub::UiPushFrame::Delta { revisions, .. } => revisions,
                };
                let mut prev = prev_for_sink.lock().unwrap();
                assert_eq!(revs.access, prev.access, "unexpected access bump");
                assert_eq!(revs.workspace, prev.workspace, "unexpected workspace bump");
                assert_eq!(revs.settings, prev.settings, "unexpected settings bump");
                assert_eq!(revs.autofill, prev.autofill, "unexpected autofill bump");
                if revs.diagnostics > prev.diagnostics {
                    seen_for_sink
                        .lock()
                        .unwrap()
                        .push(vec![UiDomain::Diagnostics]);
                }
                *prev = revs;
                true
            }),
        );

        let _res = export_diagnostic_logs_with(
            &core,
            || {
                rt.publish_domain(UiDomain::Diagnostics);
            },
            |reply| {
                let res = rt.submit_and_wait(reply);
                CommandResultView {
                    state_seq: res.state_seq,
                    changed: res.changed,
                    domains: res.domains.into_iter().map(Into::into).collect(),
                    events: res.events,
                }
            },
        )
        .unwrap();

        assert!(in_progress_during_pick.load(std::sync::atomic::Ordering::SeqCst));
        assert!(published_before_pick_settled.load(std::sync::atomic::Ordering::SeqCst));
        assert_eq!(
            write_calls.load(std::sync::atomic::Ordering::SeqCst),
            expected_writes
        );

        let status = core.diagnostic_status();
        assert!(!status.export_in_progress);
        assert_eq!(status.last_export, Some(expected_outcome));

        let diag_publishes = seen_domains
            .lock()
            .unwrap()
            .iter()
            .filter(|domains| domains.contains(&UiDomain::Diagnostics))
            .count();
        assert_eq!(diag_publishes, 2);
    }

    #[test]
    fn export_diagnostic_logs_waits_for_cancel_and_publishes_diagnostics_domain() {
        run_export_with_host_runtime(None);
    }

    #[test]
    fn export_diagnostic_logs_waits_for_success_and_publishes_diagnostics_domain() {
        run_export_with_host_runtime(Some(SaveGrant {
            token: "grant-diag".into(),
            display_name: Some("keeva-diagnostics.jsonl".into()),
            directory: None,
            destination_identity: None,
        }));
    }
}
