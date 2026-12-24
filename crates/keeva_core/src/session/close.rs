//! Keep the original system close request pending while a save runs.
use super::{CloseScope as Scope, Core, Event, Reply, State, Token, workspace};
use crate::diagnostics::{
    DiagnosticEvent, DiagnosticLevel, DiagnosticMeta, DiagnosticOp, DiagnosticOutcome,
    DiagnosticReason, DiagnosticStage,
};
use uuid::Uuid;

const MAX_COMPLETED_REQUESTS: usize = 32;
pub const TERMINATION_STEP_TIMEOUT_MS: u64 = 120_000;
const MAIN_WINDOW_ID: &str = "main";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CloseCoordinationKind {
    Window,
    Termination,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum CloseCoordinationStep {
    PromptWindow {
        request_id: String,
        window_id: String,
        scope: Scope,
        timeout_ms: u64,
    },
    CommitTerminate,
    AbortTerminate,
    StartQueuedTermination,
    NoOp,
}

/// Pure single-window close and termination sequencer driven by the main UI entry.
/// Individual window close requests still reuse [`PendingClose`].
#[derive(Default)]
pub struct TerminationCoordinator {
    active: Option<ActiveCoordination>,
    termination_queued: bool,
}

struct ActiveCoordination {
    kind: CloseCoordinationKind,
    request_id: String,
    scope: Scope,
    deadline_ms: u64,
}

impl TerminationCoordinator {
    pub fn new() -> Self {
        Self::default()
    }

    pub(in crate::session) fn is_active(&self) -> bool {
        self.active.is_some()
    }

    pub fn reset(&mut self) {
        self.active = None;
        self.termination_queued = false;
    }

    /// Starts main-window close or termination sequencing.
    pub fn begin_close_coordination(
        &mut self,
        kind: CloseCoordinationKind,
        now_ms: u64,
    ) -> CloseCoordinationStep {
        if let Some(active) = &self.active {
            if active.kind == CloseCoordinationKind::Window
                && kind == CloseCoordinationKind::Termination
            {
                self.termination_queued = true;
            }
            return CloseCoordinationStep::NoOp;
        }
        self.termination_queued = false;
        let scope = match kind {
            CloseCoordinationKind::Window => Scope::Window,
            CloseCoordinationKind::Termination => Scope::Process,
        };
        let request_id = Uuid::new_v4().to_string();
        self.active = Some(ActiveCoordination {
            kind,
            request_id: request_id.clone(),
            scope,
            deadline_ms: now_ms.saturating_add(TERMINATION_STEP_TIMEOUT_MS),
        });
        CloseCoordinationStep::PromptWindow {
            request_id,
            window_id: MAIN_WINDOW_ID.to_owned(),
            scope,
            timeout_ms: TERMINATION_STEP_TIMEOUT_MS,
        }
    }

    /// Advances the active coordination step after one window decision settles.
    pub fn advance(
        &mut self,
        request_id: &str,
        approved: bool,
        now_ms: u64,
    ) -> CloseCoordinationStep {
        self.advance_with_status(request_id, approved, now_ms).0
    }

    /// Advances the active coordination step and reports whether a matched coordination aborted.
    pub fn advance_with_status(
        &mut self,
        request_id: &str,
        approved: bool,
        now_ms: u64,
    ) -> (CloseCoordinationStep, bool) {
        let Some(active) = self.active.take() else {
            return (CloseCoordinationStep::NoOp, false);
        };
        if active.request_id != request_id {
            self.active = Some(active);
            return (CloseCoordinationStep::NoOp, false);
        }
        if !approved || now_ms >= active.deadline_ms {
            return (self.abort_active(active), true);
        }
        match (active.kind, active.scope) {
            (CloseCoordinationKind::Window, _) => {
                let step = if std::mem::take(&mut self.termination_queued) {
                    CloseCoordinationStep::StartQueuedTermination
                } else {
                    CloseCoordinationStep::NoOp
                };
                (step, false)
            }
            (CloseCoordinationKind::Termination, Scope::Process) => {
                self.termination_queued = false;
                (CloseCoordinationStep::CommitTerminate, false)
            }
            (CloseCoordinationKind::Termination, Scope::Window) => {
                (self.abort_active(active), true)
            }
        }
    }

    /// Aborts the active coordination when the 120-second deadline has elapsed.
    pub fn timeout(&mut self, request_id: &str, now_ms: u64) -> CloseCoordinationStep {
        self.timeout_with_status(request_id, now_ms).0
    }

    /// Aborts the active coordination when the 120-second deadline has elapsed,
    /// returning whether an active coordination was revoked.
    pub fn timeout_with_status(
        &mut self,
        request_id: &str,
        now_ms: u64,
    ) -> (CloseCoordinationStep, bool) {
        let Some(active) = self.active.take() else {
            return (CloseCoordinationStep::NoOp, false);
        };
        if active.request_id != request_id || now_ms < active.deadline_ms {
            self.active = Some(active);
            return (CloseCoordinationStep::NoOp, false);
        }
        (self.abort_active(active), true)
    }

    fn abort_active(&mut self, active: ActiveCoordination) -> CloseCoordinationStep {
        self.termination_queued = false;
        match active.kind {
            CloseCoordinationKind::Window => CloseCoordinationStep::NoOp,
            CloseCoordinationKind::Termination => CloseCoordinationStep::AbortTerminate,
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Decision {
    Continue,
    Discard,
    Save,
}

pub enum CloseReply {
    Allow(Reply),
    Cancel,
    Confirm { can_save: bool },
    StartSave(Reply),
    WaitForSave,
}

pub(super) struct PendingClose {
    request: String,
    scope: Scope,
    epoch: u64,
    op_id: u64,
    phase: Phase,
    unsubmitted: bool,
}

enum Phase {
    Confirm,
    WaitForSave {
        id: Token,
        then: AfterSave,
        finished: Option<bool>,
    },
}

#[derive(Clone, Copy)]
enum AfterSave {
    Confirm,
    Discard,
    Save,
}

impl PendingClose {
    fn new(request: String, scope: Scope, epoch: u64, op_id: u64) -> Self {
        Self {
            request,
            scope,
            epoch,
            op_id,
            phase: Phase::Confirm,
            unsubmitted: false,
        }
    }

    fn op(&self) -> DiagnosticOp {
        match self.scope {
            Scope::Window => DiagnosticOp::CloseWindow,
            Scope::Process => DiagnosticOp::Quit,
        }
    }

    fn wait_for_save(mut self, id: Token, then: AfterSave, state: &mut State) {
        self.phase = Phase::WaitForSave {
            id,
            then,
            finished: None,
        };
        state.close.pending = Some(self);
    }

    fn finish(self, state: &mut State) {
        let completed = &mut state.close.completed;
        if completed.contains(&self.request) {
            return;
        }
        if completed.len() == MAX_COMPLETED_REQUESTS {
            completed.pop_front();
        }
        completed.push_back(self.request);
    }

    fn allow(self, core: &Core, state: &mut State) -> CloseReply {
        let op = self.op();
        let op_id = self.op_id;
        let vault_id = state.access.target.as_ref().map(|v| v.id.clone());
        let mut reply = Reply::default();
        if self.scope == Scope::Window {
            // Closing the main window detaches/destroys only the UI engine; the vault stays
            // unlocked in background for browser autofill and passkeys while HostRuntime
            // enforces idle timeout, screen lock, sleep, tray lock, and clipboard clear.
            reply.effects.push(super::Effect::HideWindow);
        }
        core.diagnostics.record(
            DiagnosticEvent::new(
                DiagnosticLevel::INFO,
                op,
                DiagnosticStage::FinalAllow,
                DiagnosticOutcome::Allowed,
                op_id,
            )
            .vault(vault_id),
        );
        self.finish(state);
        CloseReply::Allow(reply)
    }

    fn cancel(
        self,
        core: &Core,
        state: &mut State,
        reason: Option<DiagnosticReason>,
    ) -> CloseReply {
        let op = self.op();
        let op_id = self.op_id;
        let vault_id = state.access.target.as_ref().map(|v| v.id.clone());
        core.diagnostics.record(
            DiagnosticEvent::new(
                DiagnosticLevel::WARN,
                op,
                DiagnosticStage::Revoke,
                DiagnosticOutcome::Revoked,
                op_id,
            )
            .vault(vault_id)
            .reason(reason),
        );
        self.finish(state);
        CloseReply::Cancel
    }

    fn cancel_decision(self, core: &Core, state: &mut State) -> CloseReply {
        let op = self.op();
        let op_id = self.op_id;
        let vault_id = state.access.target.as_ref().map(|v| v.id.clone());
        core.diagnostics.record(
            DiagnosticEvent::new(
                DiagnosticLevel::INFO,
                op,
                DiagnosticStage::DraftDecision,
                DiagnosticOutcome::Cancelled,
                op_id,
            )
            .vault(vault_id)
            .reason(Some(DiagnosticReason::DecisionContinue)),
        );
        self.finish(state);
        CloseReply::Cancel
    }
}

pub(super) fn cancel_pending_close_for_request(core: &Core, state: &mut State, request: &str) {
    if let Some(close) = state
        .close
        .pending
        .take_if(|close| close.request == request)
    {
        let _ = close.cancel_decision(core, state);
    }
}

impl State {
    pub(super) fn close_save_finished(&mut self, id: Token, success: bool) -> Option<String> {
        if let Some(close) = &mut self.close.pending
            && let Phase::WaitForSave {
                id: pending,
                finished,
                ..
            } = &mut close.phase
            && *pending == id
            && finished.is_none()
        {
            *finished = Some(success);
            return Some(close.request.clone());
        }
        None
    }
}

impl Core {
    /// Returns whether `request` is still pending and the session has not stopped.
    pub fn close_request_active(&self, request: &str) -> bool {
        self.with(|state| {
            !state.access.stopped
                && state
                    .close
                    .pending
                    .as_ref()
                    .is_some_and(|pending| pending.request == request)
        })
    }

    pub fn request_close(&self, request: String, scope: Scope) -> CloseReply {
        self.request_close_with_input(request, scope, false)
    }

    /// The host reports only whether input is still local to the editor.
    pub fn request_close_with_input(
        &self,
        request: String,
        scope: Scope,
        unsubmitted: bool,
    ) -> CloseReply {
        let mut result = self.with(|state| {
            let scope_op = match scope {
                Scope::Window => DiagnosticOp::CloseWindow,
                Scope::Process => DiagnosticOp::Quit,
            };
            let vault_id = state.access.target.as_ref().map(|v| v.id.clone());
            if state.access.stopped || state.close.completed.contains(&request) {
                let op_id = self.diagnostics.next_op_id();
                self.diagnostics.record(
                    DiagnosticEvent::new(
                        DiagnosticLevel::WARN,
                        scope_op,
                        DiagnosticStage::Request,
                        DiagnosticOutcome::Blocked,
                        op_id,
                    )
                    .vault(vault_id),
                );
                return CloseReply::Cancel;
            }
            state.quick.auto_unlock.disarm();
            let mut close = match state.close.pending.take() {
                Some(close) if close.request == request && close.scope == scope => close,
                Some(close) => {
                    let op_id = self.diagnostics.next_op_id();
                    self.diagnostics.record(
                        DiagnosticEvent::new(
                            DiagnosticLevel::WARN,
                            scope_op,
                            DiagnosticStage::Request,
                            DiagnosticOutcome::Blocked,
                            op_id,
                        )
                        .vault(vault_id)
                        .reason(Some(DiagnosticReason::Busy)),
                    );
                    state.close.pending = Some(close);
                    return CloseReply::Cancel;
                }
                None => {
                    let op_id = self.diagnostics.next_op_id();
                    self.diagnostics.record(
                        DiagnosticEvent::new(
                            DiagnosticLevel::INFO,
                            scope_op,
                            DiagnosticStage::Request,
                            DiagnosticOutcome::Started,
                            op_id,
                        )
                        .vault(vault_id.clone()),
                    );
                    PendingClose::new(request, scope, state.epoch, op_id)
                }
            };
            // A refresh cannot make already reported local edits eligible for a save.
            if unsubmitted && !close.unsubmitted {
                close.unsubmitted = true;
                if let Phase::WaitForSave { then, .. } = &mut close.phase {
                    *then = AfterSave::Confirm;
                }
            }
            // A waited save may finish while locked, but must not close a different session.
            if close.epoch != state.epoch
                && (matches!(close.phase, Phase::Confirm) || state.unlocked.is_some())
            {
                return close.cancel(self, state, Some(DiagnosticReason::StaleSession));
            }
            let then = match close.phase {
                Phase::Confirm => AfterSave::Confirm,
                Phase::WaitForSave {
                    finished: Some(false),
                    ..
                } => return close.cancel(self, state, Some(DiagnosticReason::SaveFailed)),
                Phase::WaitForSave {
                    finished: Some(true),
                    then,
                    ..
                } => then,
                Phase::WaitForSave { finished: None, .. } => {
                    self.diagnostics.record(
                        DiagnosticEvent::new(
                            DiagnosticLevel::INFO,
                            close.op(),
                            DiagnosticStage::WaitSave,
                            DiagnosticOutcome::Waiting,
                            close.op_id,
                        )
                        .vault(vault_id),
                    );
                    state.close.pending = Some(close);
                    return CloseReply::WaitForSave;
                }
            };
            self.advance_close(state, close, then)
        });
        if let CloseReply::Allow(reply) = &mut result {
            self.autofill_session_changed(reply);
        }
        result
    }

    pub fn choose_close(&self, request: &str, decision: Decision) -> CloseReply {
        let mut result = self.with(|state| {
            let Some(close) = state.close.pending.take() else {
                return CloseReply::Cancel;
            };
            if close.request != request {
                state.close.pending = Some(close);
                return CloseReply::Cancel;
            }
            if close.epoch != state.epoch {
                return close.cancel(self, state, Some(DiagnosticReason::StaleSession));
            }
            if decision == Decision::Continue {
                return close.cancel_decision(self, state);
            }
            if !matches!(close.phase, Phase::Confirm) {
                state.close.pending = Some(close);
                return CloseReply::Cancel;
            }
            let then = match decision {
                Decision::Continue => unreachable!(),
                Decision::Discard => {
                    let op = close.op();
                    let op_id = close.op_id;
                    let vault_id = state.access.target.as_ref().map(|v| v.id.clone());
                    self.diagnostics.record(
                        DiagnosticEvent::new(
                            DiagnosticLevel::INFO,
                            op,
                            DiagnosticStage::DraftDecision,
                            DiagnosticOutcome::Succeeded,
                            op_id,
                        )
                        .vault(vault_id)
                        .reason(Some(DiagnosticReason::DecisionDiscard)),
                    );
                    AfterSave::Discard
                }
                Decision::Save => {
                    let op = close.op();
                    let op_id = close.op_id;
                    let vault_id = state.access.target.as_ref().map(|v| v.id.clone());
                    self.diagnostics.record(
                        DiagnosticEvent::new(
                            DiagnosticLevel::INFO,
                            op,
                            DiagnosticStage::DraftDecision,
                            DiagnosticOutcome::Succeeded,
                            op_id,
                        )
                        .vault(vault_id)
                        .reason(Some(DiagnosticReason::DecisionSave)),
                    );
                    AfterSave::Save
                }
            };
            self.advance_close(state, close, then)
        });
        if let CloseReply::Allow(reply) = &mut result {
            self.autofill_session_changed(reply);
        }
        result
    }

    fn advance_close(&self, state: &mut State, close: PendingClose, then: AfterSave) -> CloseReply {
        let vault_id = state.access.target.as_ref().map(|v| v.id.clone());
        if let Some(save) = &state.save.pending {
            if !save.can_wait_for_result() {
                return close.cancel(self, state, Some(DiagnosticReason::SaveBlocked));
            }
            self.diagnostics.record(
                DiagnosticEvent::new(
                    DiagnosticLevel::INFO,
                    close.op(),
                    DiagnosticStage::WaitSave,
                    DiagnosticOutcome::Waiting,
                    close.op_id,
                )
                .vault(vault_id),
            );
            close.wait_for_save(save.id(), then, state);
            return CloseReply::WaitForSave;
        }
        match then {
            AfterSave::Confirm => self.confirm_close(state, close),
            AfterSave::Discard => self.discard_close(state, close),
            AfterSave::Save => self.save_close(state, close),
        }
    }

    fn confirm_close(&self, state: &mut State, mut close: PendingClose) -> CloseReply {
        let draft = state
            .unlocked
            .as_ref()
            .filter(|vault| vault.drafts.has_dirty());
        if draft.is_none() && !close.unsubmitted {
            return close.allow(self, state);
        }
        let can_save = !close.unsubmitted
            && state.active_save_block().is_none()
            && draft.is_some_and(|vault| workspace::write_restriction(state, vault).is_none());
        let vault_id = state.access.target.as_ref().map(|v| v.id.clone());
        self.diagnostics.record(
            DiagnosticEvent::new(
                DiagnosticLevel::INFO,
                close.op(),
                DiagnosticStage::DraftDecision,
                DiagnosticOutcome::ConfirmRequired,
                close.op_id,
            )
            .vault(vault_id)
            .meta(DiagnosticMeta {
                can_save: Some(can_save),
                ..DiagnosticMeta::default()
            }),
        );
        close.phase = Phase::Confirm;
        state.close.pending = Some(close);
        CloseReply::Confirm { can_save }
    }

    fn discard_close(&self, state: &mut State, close: PendingClose) -> CloseReply {
        if let Some(unlocked) = state.unlocked.as_mut() {
            unlocked.drafts.clear();
        }
        close.allow(self, state)
    }

    fn save_close(&self, state: &mut State, close: PendingClose) -> CloseReply {
        if close.unsubmitted {
            return close.cancel(self, state, Some(DiagnosticReason::SaveBlocked));
        }
        let Some(unlocked) = state.unlocked.as_ref() else {
            return close.allow(self, state);
        };
        let Some(revision) = unlocked.drafts.close_revision(&unlocked.workspace) else {
            return close.allow(self, state);
        };
        if state.active_save_block().is_some()
            || workspace::write_restriction(state, unlocked).is_some()
        {
            return close.cancel(self, state, Some(DiagnosticReason::SaveBlocked));
        }
        let session = unlocked.workspace.clone();
        let vault_id = state.access.target.as_ref().map(|v| v.id.clone());
        let reply = match self.start_draft_save(state, &session, &revision) {
            Ok(reply) => reply,
            Err(error) => {
                self.diagnostics.record(
                    DiagnosticEvent::new(
                        DiagnosticLevel::ERROR,
                        close.op(),
                        DiagnosticStage::WaitSave,
                        DiagnosticOutcome::Failed,
                        close.op_id,
                    )
                    .vault(vault_id)
                    .reason(Some(DiagnosticReason::SaveFailed)),
                );
                close.finish(state);
                return CloseReply::StartSave(Reply {
                    http_tasks: Vec::new(),
                    effects: Vec::new(),
                    events: vec![Event::Save(super::save::Event::Failed(error))],
                });
            }
        };
        let Some(save) = state.save.pending.as_ref() else {
            return close.cancel(self, state, Some(DiagnosticReason::SaveFailed));
        };
        self.diagnostics.record(
            DiagnosticEvent::new(
                DiagnosticLevel::INFO,
                close.op(),
                DiagnosticStage::WaitSave,
                DiagnosticOutcome::Waiting,
                close.op_id,
            )
            .vault(vault_id),
        );
        close.wait_for_save(save.id(), AfterSave::Save, state);
        CloseReply::StartSave(reply)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::session::{
        draft,
        tests::{PASSWORD, fixture, unlock_fixture},
    };
    use keepass::db::fields;
    use zeroize::Zeroizing;

    fn opened_core() -> (Core, tempfile::TempDir) {
        let dir = tempfile::tempdir().unwrap();
        let core = Core::new();
        core.start(std::sync::Arc::new(keeva_platform::MemoryAppStorage::new()));
        unlock_fixture(&core, dir.path(), &fixture(), PASSWORD, 0);
        (core, dir)
    }

    fn dirty_draft(core: &Core, session: &str) -> draft::Revision {
        let draft = core
            .begin_draft(
                session,
                draft::Target::New {
                    template: draft::Template::Login,
                    group: None,
                },
            )
            .unwrap();
        core.update_draft(
            session,
            &draft.revision,
            1,
            draft::Change::SetValue {
                field: fields::TITLE.into(),
                value: Zeroizing::new("Synthetic change".into()),
                edit_group: None,
            },
        )
        .unwrap()
        .revision
    }

    #[test]
    fn discard_does_not_confirm_again_when_a_waited_save_succeeds() {
        let (core, _dir) = opened_core();
        let session = core.workspace_start(1).unwrap().session;
        let revision = dirty_draft(&core, &session);
        let request = || core.request_close("close".into(), Scope::Process);
        assert!(matches!(request(), CloseReply::Confirm { can_save: true }));
        core.request_draft_save(&session, &revision).unwrap();
        assert!(matches!(
            core.choose_close("close", Decision::Discard),
            CloseReply::WaitForSave
        ));

        core.with(|state| {
            let save = state.save.pending.take().unwrap();
            state.close_save_finished(save.id(), true);
        });

        assert!(matches!(request(), CloseReply::Allow(_)));
        assert!(core.resume_draft(&session).unwrap().is_none());
    }

    #[test]
    fn closing_while_locked_does_not_confirm_or_authenticate() {
        let (core, _dir) = opened_core();
        let session = core.workspace_start(1).unwrap().session;
        dirty_draft(&core, &session);
        core.lock();

        assert!(matches!(
            core.request_close("close".into(), Scope::Process),
            CloseReply::Allow(_)
        ));
    }

    #[test]
    fn stale_confirmation_cannot_discard_a_new_session_draft() {
        let (core, dir) = opened_core();
        let session = core.workspace_start(1).unwrap().session;
        dirty_draft(&core, &session);
        let request = || core.request_close("close".into(), Scope::Process);
        assert!(matches!(request(), CloseReply::Confirm { .. }));

        core.lock();
        unlock_fixture(&core, dir.path(), &fixture(), PASSWORD, 2);
        let session = core.workspace_start(3).unwrap().session;
        let new_revision = dirty_draft(&core, &session);
        assert!(matches!(
            core.choose_close("close", Decision::Discard),
            CloseReply::Cancel
        ));
        assert!(matches!(request(), CloseReply::Cancel));
        assert_eq!(
            core.resume_draft(&session).unwrap().unwrap().revision,
            new_revision
        );
    }

    #[test]
    fn window_close_keeps_vault_unlocked_and_background_security_locks_still_fire() {
        for trigger in ["screen", "sleep", "idle", "manual"] {
            let (core, _dir) = opened_core();
            let CloseReply::Allow(allow) = core.request_close("win-bg".into(), Scope::Window)
            else {
                panic!("expected Allow for clean Window close");
            };
            assert!(
                allow
                    .effects
                    .iter()
                    .any(|e| matches!(e, super::super::Effect::HideWindow)),
                "Window close must emit HideWindow"
            );
            assert!(
                !allow.events.iter().any(|e| matches!(e, Event::Locked(_))),
                "Window close must not lock the vault"
            );
            assert_eq!(core.access_view().phase, crate::AccessPhase::Unlocked);

            let lock_reply = match trigger {
                "screen" => core.system_event(crate::SystemEvent::ScreenLocked),
                "sleep" => core.system_event(crate::SystemEvent::WillSleep),
                "idle" => core.report(crate::Outcome::Woke, u64::MAX / 2),
                "manual" => core.lock(),
                _ => unreachable!(),
            };
            assert!(
                lock_reply
                    .events
                    .iter()
                    .any(|e| matches!(e, Event::Locked(_))),
                "background trigger {trigger} must lock after Window close"
            );
            assert_eq!(core.access_view().phase, crate::AccessPhase::Locked);
        }
    }

    #[test]
    fn close_save_finished_returns_request_id_only_on_first_settle() {
        let (core, _dir) = opened_core();
        let session = core.workspace_start(1).unwrap().session;
        let revision = dirty_draft(&core, &session);
        core.request_draft_save(&session, &revision).unwrap();
        assert!(matches!(
            core.request_close("close-settle-1".into(), Scope::Process),
            CloseReply::WaitForSave
        ));

        core.with(|state| {
            let save_id = state.save.pending.as_ref().unwrap().id();
            assert!(
                state
                    .close_save_finished(save_id.wrapping_add(999), true)
                    .is_none()
            );
            assert!(state.close_save_finished(save_id, true).as_deref() == Some("close-settle-1"));
            assert!(state.close_save_finished(save_id, false).is_none());
        });
    }

    struct FakeClock(std::sync::atomic::AtomicU64);

    impl FakeClock {
        fn new(ms: u64) -> Self {
            Self(std::sync::atomic::AtomicU64::new(ms))
        }

        fn advance_by(&self, delta: u64) -> u64 {
            self.0.fetch_add(delta, std::sync::atomic::Ordering::SeqCst) + delta
        }
    }

    impl crate::Clock for FakeClock {
        fn wall_ms(&self) -> u64 {
            self.0.load(std::sync::atomic::Ordering::SeqCst)
        }

        fn monotonic_ms(&self) -> u64 {
            self.0.load(std::sync::atomic::Ordering::SeqCst)
        }
    }

    #[test]
    fn termination_coordinator_prompts_main_process_and_commits() {
        use crate::Clock;
        let clock = FakeClock::new(1_000);
        let mut coord = TerminationCoordinator::new();

        let step1 = coord
            .begin_close_coordination(CloseCoordinationKind::Termination, clock.monotonic_ms());
        let CloseCoordinationStep::PromptWindow {
            request_id: r1,
            window_id: w1,
            scope: s1,
            timeout_ms: t1,
        } = step1
        else {
            panic!("expected PromptWindow for main process termination");
        };
        assert_eq!(w1, "main");
        assert_eq!(s1, Scope::Process);
        assert_eq!(t1, 120_000);

        assert_eq!(
            coord.advance("wrong-id", true, clock.advance_by(10)),
            CloseCoordinationStep::NoOp
        );

        let step2 = coord.advance(&r1, true, clock.advance_by(50));
        assert_eq!(step2, CloseCoordinationStep::CommitTerminate);
        assert_eq!(
            coord.advance(&r1, true, clock.monotonic_ms()),
            CloseCoordinationStep::NoOp
        );
    }

    #[test]
    fn termination_coordinator_cancel_aborts_termination() {
        let mut coord = TerminationCoordinator::new();
        let CloseCoordinationStep::PromptWindow { request_id: r1, .. } =
            coord.begin_close_coordination(CloseCoordinationKind::Termination, 100)
        else {
            panic!("expected initial PromptWindow");
        };
        assert_eq!(
            coord.advance(&r1, false, 160),
            CloseCoordinationStep::AbortTerminate
        );
        assert_eq!(coord.advance(&r1, true, 170), CloseCoordinationStep::NoOp);
    }

    #[test]
    fn termination_coordinator_queues_termination_during_window_close_only_when_approved() {
        let mut coord = TerminationCoordinator::new();
        let CloseCoordinationStep::PromptWindow {
            request_id: w1,
            window_id,
            scope,
            ..
        } = coord.begin_close_coordination(CloseCoordinationKind::Window, 500)
        else {
            panic!("expected main Window PromptWindow");
        };
        assert_eq!(window_id, "main");
        assert_eq!(scope, Scope::Window);

        assert_eq!(
            coord.begin_close_coordination(CloseCoordinationKind::Termination, 510),
            CloseCoordinationStep::NoOp
        );

        assert_eq!(
            coord.advance(&w1, true, 520),
            CloseCoordinationStep::StartQueuedTermination
        );

        let CloseCoordinationStep::PromptWindow { request_id: w2, .. } =
            coord.begin_close_coordination(CloseCoordinationKind::Window, 600)
        else {
            panic!("expected second Window PromptWindow");
        };
        assert_eq!(
            coord.begin_close_coordination(CloseCoordinationKind::Termination, 610),
            CloseCoordinationStep::NoOp
        );
        assert_eq!(coord.advance(&w2, false, 620), CloseCoordinationStep::NoOp);

        let CloseCoordinationStep::PromptWindow { request_id: w3, .. } =
            coord.begin_close_coordination(CloseCoordinationKind::Window, 700)
        else {
            panic!("expected third Window PromptWindow");
        };
        assert_eq!(coord.advance(&w3, true, 710), CloseCoordinationStep::NoOp);
    }

    #[test]
    fn termination_coordinator_enforces_clock_120000ms_deadline_on_timeout_and_late_advance() {
        use crate::Clock;
        let clock = FakeClock::new(10_000);
        let mut coord = TerminationCoordinator::new();

        let CloseCoordinationStep::PromptWindow { request_id: r1, .. } = coord
            .begin_close_coordination(CloseCoordinationKind::Termination, clock.monotonic_ms())
        else {
            panic!("expected PromptWindow");
        };

        assert_eq!(
            coord.timeout(&r1, clock.advance_by(119_999)),
            CloseCoordinationStep::NoOp
        );
        assert_eq!(
            coord.timeout(&r1, clock.advance_by(1)),
            CloseCoordinationStep::AbortTerminate
        );

        let CloseCoordinationStep::PromptWindow { request_id: r2, .. } = coord
            .begin_close_coordination(CloseCoordinationKind::Termination, clock.monotonic_ms())
        else {
            panic!("expected PromptWindow for late advance");
        };
        assert_eq!(
            coord.advance(&r2, true, clock.advance_by(120_000)),
            CloseCoordinationStep::AbortTerminate
        );
    }

    #[test]
    fn termination_coordinator_reuses_single_pending_close_for_draft_save() {
        let (core, _dir) = opened_core();
        let session = core.workspace_start(1).unwrap().session;
        let _revision = dirty_draft(&core, &session);
        let mut coord = TerminationCoordinator::new();

        let CloseCoordinationStep::PromptWindow {
            request_id: r1,
            window_id: w1,
            scope: s1,
            ..
        } = coord.begin_close_coordination(CloseCoordinationKind::Termination, 1_000)
        else {
            panic!("expected main prompt");
        };
        assert_eq!(w1, "main");
        assert_eq!(s1, Scope::Process);

        assert!(matches!(
            core.request_close(r1.clone(), s1),
            CloseReply::Confirm { can_save: true }
        ));
        assert!(matches!(
            core.choose_close(&r1, Decision::Continue),
            CloseReply::Cancel
        ));
        assert_eq!(
            coord.advance(&r1, false, 1_200),
            CloseCoordinationStep::AbortTerminate
        );
    }

    #[test]
    fn termination_coordinator_status_methods_distinguish_aborts_from_non_abort_noops() {
        let mut coord = TerminationCoordinator::new();
        assert_eq!(
            coord.timeout_with_status("missing", 1_000),
            (CloseCoordinationStep::NoOp, false)
        );
        assert_eq!(
            coord.advance_with_status("missing", false, 1_000),
            (CloseCoordinationStep::NoOp, false)
        );

        let CloseCoordinationStep::PromptWindow {
            request_id: r_win, ..
        } = coord.begin_close_coordination(CloseCoordinationKind::Window, 1_000)
        else {
            panic!("expected Window PromptWindow");
        };
        assert_eq!(
            coord.timeout_with_status("wrong-id", 1_000 + TERMINATION_STEP_TIMEOUT_MS),
            (CloseCoordinationStep::NoOp, false)
        );
        assert_eq!(
            coord.timeout_with_status(&r_win, 1_000 + TERMINATION_STEP_TIMEOUT_MS - 1),
            (CloseCoordinationStep::NoOp, false)
        );
        assert_eq!(
            coord.advance_with_status("wrong-id", false, 1_000),
            (CloseCoordinationStep::NoOp, false)
        );
        assert_eq!(
            coord.timeout_with_status(&r_win, 1_000 + TERMINATION_STEP_TIMEOUT_MS),
            (CloseCoordinationStep::NoOp, true)
        );

        let CloseCoordinationStep::PromptWindow {
            request_id: r_win_abort,
            ..
        } = coord.begin_close_coordination(CloseCoordinationKind::Window, 2_000)
        else {
            panic!("expected second Window PromptWindow");
        };
        assert_eq!(
            coord.advance_with_status(&r_win_abort, false, 2_100),
            (CloseCoordinationStep::NoOp, true)
        );

        let CloseCoordinationStep::PromptWindow {
            request_id: r_win_ok,
            ..
        } = coord.begin_close_coordination(CloseCoordinationKind::Window, 3_000)
        else {
            panic!("expected third Window PromptWindow");
        };
        assert_eq!(
            coord.advance_with_status(&r_win_ok, true, 3_100),
            (CloseCoordinationStep::NoOp, false)
        );

        let CloseCoordinationStep::PromptWindow {
            request_id: r_win_queued,
            ..
        } = coord.begin_close_coordination(CloseCoordinationKind::Window, 3_500)
        else {
            panic!("expected Window PromptWindow for queued termination timeout");
        };
        assert_eq!(
            coord.begin_close_coordination(CloseCoordinationKind::Termination, 3_600),
            CloseCoordinationStep::NoOp
        );
        assert_eq!(
            coord.timeout_with_status(&r_win_queued, 3_500 + TERMINATION_STEP_TIMEOUT_MS),
            (CloseCoordinationStep::NoOp, true)
        );
        let CloseCoordinationStep::PromptWindow {
            request_id: r_win_after_abort,
            ..
        } = coord.begin_close_coordination(CloseCoordinationKind::Window, 3_700)
        else {
            panic!("expected Window PromptWindow after queued termination abort");
        };
        assert_eq!(
            coord.advance_with_status(
                &r_win_after_abort,
                true,
                3_700 + TERMINATION_STEP_TIMEOUT_MS
            ),
            (CloseCoordinationStep::NoOp, true)
        );

        let CloseCoordinationStep::PromptWindow {
            request_id: r_term, ..
        } = coord.begin_close_coordination(CloseCoordinationKind::Termination, 4_000)
        else {
            panic!("expected Termination PromptWindow");
        };
        assert_eq!(
            coord.timeout_with_status(&r_term, 4_000 + TERMINATION_STEP_TIMEOUT_MS),
            (CloseCoordinationStep::AbortTerminate, true)
        );
    }

    #[test]
    fn cancel_pending_close_for_request_cancels_only_matching_request_and_records_diagnostic() {
        let dir = tempfile::tempdir().unwrap();
        let core = Core::new();
        core.start(std::sync::Arc::new(keeva_platform::MemoryAppStorage::new()));
        assert!(core.set_diagnostic_logging_enabled(true));
        unlock_fixture(&core, dir.path(), &fixture(), PASSWORD, 0);
        let session = core.workspace_start(1).unwrap().session;
        let _rev = dirty_draft(&core, &session);

        assert!(matches!(
            core.request_close("active-req".into(), Scope::Window),
            CloseReply::Confirm { can_save: true }
        ));
        core.with(|state| {
            cancel_pending_close_for_request(&core, state, "other-req");
            assert_eq!(
                state.close.pending.as_ref().map(|p| p.request.as_str()),
                Some("active-req")
            );
            assert!(!state.close.completed.contains(&"active-req".to_owned()));

            cancel_pending_close_for_request(&core, state, "active-req");
            assert!(state.close.pending.is_none());
            assert!(state.close.completed.contains(&"active-req".to_owned()));
        });
        assert!(matches!(
            core.choose_close("active-req", Decision::Discard),
            CloseReply::Cancel
        ));

        let snapshot = core.diagnostics.export_snapshot().unwrap();
        let records: Vec<crate::DiagnosticRecord> = String::from_utf8(snapshot)
            .unwrap()
            .lines()
            .map(|line| serde_json::from_str(line).unwrap())
            .collect();
        assert!(records.iter().any(|record| {
            record.op == DiagnosticOp::CloseWindow
                && record.stage == DiagnosticStage::DraftDecision
                && record.outcome == DiagnosticOutcome::Cancelled
                && record.reason == Some(DiagnosticReason::DecisionContinue)
        }));
    }
}
