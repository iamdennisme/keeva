//! Pure-UI FRB subscription and command result types.
//! Dart never executes effects, timers, local IPC, or system events.

use keeva_core::Reply;

use crate::frb_generated::StreamSink;
use crate::runtime::ui_hub::{DomainRevisions, UiDomain, UiLaunchIntent, UiPushFrame};
use crate::runtime::{HostRuntime, shared_core};

use super::remote::RemoteErrorView;
use super::session_conversions::map_reply_event;
use super::session_views::{
    ClipboardFieldView, ClipboardSourceView, EventView, FileErrorView, LockReasonView,
};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum UiLaunchIntentView {
    OpenMain,
    OpenGenerator,
    OpenSettings,
}

impl From<UiLaunchIntent> for UiLaunchIntentView {
    fn from(value: UiLaunchIntent) -> Self {
        match value {
            UiLaunchIntent::OpenMain => Self::OpenMain,
            UiLaunchIntent::OpenGenerator => Self::OpenGenerator,
            UiLaunchIntent::OpenSettings => Self::OpenSettings,
        }
    }
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct DomainRevisionsView {
    pub access: u64,
    pub workspace: u64,
    pub settings: u64,
    pub autofill: u64,
    pub diagnostics: u64,
}

impl From<DomainRevisions> for DomainRevisionsView {
    fn from(value: DomainRevisions) -> Self {
        Self {
            access: value.access,
            workspace: value.workspace,
            settings: value.settings,
            autofill: value.autofill,
            diagnostics: value.diagnostics,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum GlobalNoticeView {
    Locked {
        reason: LockReasonView,
    },
    ClipboardCopied {
        source: ClipboardSourceView,
        field: ClipboardFieldView,
        clear_after_ms: u64,
    },
    ClipboardCopyFailed,
    ClipboardCleared,
    WebsiteOpenFailed,
    AttachmentExported,
    AttachmentExportFailed {
        error: FileErrorView,
    },
    RecentSaveFailed,
    ConnectionFailed {
        error: RemoteErrorView,
    },
    RemoteBrowseFailed {
        error: RemoteErrorView,
    },
    CloseSaveSettled {
        request_id: String,
    },
    VaultEntriesUpdated,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum UiPushFrameView {
    Bootstrap {
        revisions: DomainRevisionsView,
        initial_intent: Option<UiLaunchIntentView>,
        pending_notices: Vec<GlobalNoticeView>,
        is_reattach: bool,
    },
    Delta {
        revisions: DomainRevisionsView,
        notices: Vec<GlobalNoticeView>,
        intent: Option<UiLaunchIntentView>,
    },
}

impl From<UiPushFrame> for UiPushFrameView {
    fn from(value: UiPushFrame) -> Self {
        match value {
            UiPushFrame::Bootstrap {
                revisions,
                initial_intent,
                pending_notices,
                is_reattach,
            } => Self::Bootstrap {
                revisions: revisions.into(),
                initial_intent: initial_intent.map(Into::into),
                pending_notices,
                is_reattach,
            },
            UiPushFrame::Delta {
                revisions,
                notices,
                intent,
            } => Self::Delta {
                revisions: revisions.into(),
                notices,
                intent: intent.map(Into::into),
            },
        }
    }
}

pub struct CommandResultView {
    pub events: Vec<EventView>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ClipboardCopyOutcomeView {
    Copied { clear_after_ms: u64 },
    Failed,
}

pub(crate) fn publish_domain(domain: UiDomain) {
    if let Some(rt) = HostRuntime::global() {
        rt.publish_domain(domain);
    }
}

pub(crate) fn dispatch_reply_events(reply: Reply) -> Vec<keeva_core::Event> {
    if let Some(rt) = HostRuntime::global() {
        rt.submit_sync_events(reply)
    } else {
        reply.events
    }
}

pub(crate) fn dispatch_reply_wait_events(reply: Reply) -> Vec<keeva_core::Event> {
    if let Some(rt) = HostRuntime::global() {
        rt.submit_and_wait_events(reply)
    } else {
        reply.events
    }
}

pub(crate) fn clipboard_copy_outcome_from_events(
    events: Vec<keeva_core::Event>,
) -> ClipboardCopyOutcomeView {
    events
        .into_iter()
        .rev()
        .find_map(|event| match event {
            keeva_core::Event::ClipboardCopied(info) => Some(ClipboardCopyOutcomeView::Copied {
                clear_after_ms: info.clear_after_ms,
            }),
            _ => None,
        })
        .unwrap_or(ClipboardCopyOutcomeView::Failed)
}

pub(crate) fn dispatch_reply(reply: Reply) -> CommandResultView {
    CommandResultView {
        events: dispatch_reply_events(reply)
            .into_iter()
            .filter_map(map_reply_event)
            .collect(),
    }
}

pub(crate) fn dispatch_reply_wait(reply: Reply) -> CommandResultView {
    CommandResultView {
        events: dispatch_reply_wait_events(reply)
            .into_iter()
            .filter_map(map_reply_event)
            .collect(),
    }
}

/// Attaches a Flutter engine UI sink to the persistent in-process `HostRuntime`.
/// Atomically emits `UiPushFrameView::Bootstrap` as frame #0.
/// Idempotent across engine destroy/recreate cycles.
pub fn attach_ui(window_id: String, sink: StreamSink<UiPushFrameView>) {
    let Some(rt) = HostRuntime::global() else {
        // Only reachable in headless Rust tests without an initialized HostRuntime.
        let _ = shared_core();
        let _ = sink.add(UiPushFrameView::Bootstrap {
            revisions: DomainRevisionsView::default(),
            initial_intent: None,
            pending_notices: Vec::new(),
            is_reattach: false,
        });
        return;
    };
    rt.attach_ui(
        window_id,
        Box::new(move |frame| sink.add(frame.into()).is_ok()),
    );
}

/// Detaches a Flutter engine UI sink synchronously during `windowWillClose`.
#[flutter_rust_bridge::frb(sync)]
pub fn detach_ui(window_id: String) {
    if let Some(rt) = HostRuntime::global() {
        rt.detach_ui(&window_id);
    }
}
