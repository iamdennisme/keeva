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
pub enum UiDomainView {
    Access,
    Workspace,
    Settings,
    Autofill,
    Diagnostics,
}

impl From<UiDomain> for UiDomainView {
    fn from(value: UiDomain) -> Self {
        match value {
            UiDomain::Access => Self::Access,
            UiDomain::Workspace => Self::Workspace,
            UiDomain::Settings => Self::Settings,
            UiDomain::Autofill => Self::Autofill,
            UiDomain::Diagnostics => Self::Diagnostics,
        }
    }
}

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
    pub state_seq: u64,
    pub changed: bool,
    pub domains: Vec<UiDomainView>,
    pub events: Vec<EventView>,
}

pub(crate) fn publish_domain(domain: UiDomain) {
    if let Some(rt) = HostRuntime::global() {
        rt.publish_domain(domain);
    }
}

pub(crate) fn dispatch_reply(reply: Reply) -> CommandResultView {
    if let Some(rt) = HostRuntime::global() {
        let res = rt.submit_sync(reply);
        CommandResultView {
            state_seq: res.state_seq,
            changed: res.changed,
            domains: res.domains.into_iter().map(Into::into).collect(),
            events: res.events,
        }
    } else {
        let changed = reply.changed();
        CommandResultView {
            state_seq: 0,
            changed,
            domains: if changed {
                UiDomain::ALL.into_iter().map(Into::into).collect()
            } else {
                Vec::new()
            },
            events: reply
                .events
                .into_iter()
                .filter_map(map_reply_event)
                .collect(),
        }
    }
}

pub(crate) fn dispatch_reply_wait(reply: Reply) -> CommandResultView {
    if let Some(rt) = HostRuntime::global() {
        let res = rt.submit_and_wait(reply);
        CommandResultView {
            state_seq: res.state_seq,
            changed: res.changed,
            domains: res.domains.into_iter().map(Into::into).collect(),
            events: res.events,
        }
    } else {
        let changed = reply.changed();
        CommandResultView {
            state_seq: 0,
            changed,
            domains: if changed {
                UiDomain::ALL.into_iter().map(Into::into).collect()
            } else {
                Vec::new()
            },
            events: reply
                .events
                .into_iter()
                .filter_map(map_reply_event)
                .collect(),
        }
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
