//! Rust-owned multi-window close and termination coordinator driver.
//! Replaces `app/lib/host/close_coordinator.dart`.

use std::sync::Mutex;

use keeva_core::{CloseCoordinationKind, CloseCoordinationStep, CloseScope, Core};

pub(crate) trait CloseHostCallbacks: Send + Sync {
    fn prompt_window_close(&self, request_id: &str, window_id: &str, scope: CloseScope);
    fn complete_termination(&self);
}

#[derive(Default)]
#[allow(dead_code)]
pub(crate) struct NoopCloseHostCallbacks;

impl CloseHostCallbacks for NoopCloseHostCallbacks {
    fn prompt_window_close(&self, _: &str, _: &str, _: CloseScope) {}
    fn complete_termination(&self) {}
}

struct PendingTimeout {
    request_id: String,
    deadline_ms: u64,
}

pub(crate) struct CloseRuntimeDriver {
    active_timeout: Mutex<Option<PendingTimeout>>,
}

pub(crate) struct CloseStepHooks<C, A> {
    pub(crate) on_commit: C,
    pub(crate) on_abort: A,
}

impl CloseRuntimeDriver {
    pub(crate) fn new() -> Self {
        Self {
            active_timeout: Mutex::new(None),
        }
    }

    #[cfg_attr(target_os = "android", allow(dead_code))]
    pub(crate) fn begin<C: FnOnce() -> bool, A: FnOnce()>(
        &self,
        core: &Core,
        callbacks: &dyn CloseHostCallbacks,
        kind: CloseCoordinationKind,
        now_ms: u64,
        hooks: CloseStepHooks<C, A>,
    ) -> CloseCoordinationStep {
        let step = core.begin_close_coordination(kind);
        self.apply_step(core, callbacks, step.clone(), false, now_ms, hooks);
        step
    }

    #[cfg_attr(target_os = "android", allow(dead_code))]
    pub(crate) fn report_window_result<C: FnOnce() -> bool, A: FnOnce()>(
        &self,
        core: &Core,
        callbacks: &dyn CloseHostCallbacks,
        request_id: &str,
        approved: bool,
        now_ms: u64,
        hooks: CloseStepHooks<C, A>,
    ) -> CloseCoordinationStep {
        let (step, aborted) = core.advance_close_coordination_with_status(request_id, approved);
        self.apply_step(core, callbacks, step.clone(), aborted, now_ms, hooks);
        step
    }

    pub(crate) fn check_timeout<C: FnOnce() -> bool, A: FnOnce()>(
        &self,
        core: &Core,
        callbacks: &dyn CloseHostCallbacks,
        now_ms: u64,
        hooks: CloseStepHooks<C, A>,
    ) -> Option<u64> {
        let expired_id = {
            let guard = self
                .active_timeout
                .lock()
                .unwrap_or_else(|e| e.into_inner());
            match guard.as_ref() {
                Some(pending) if now_ms >= pending.deadline_ms => Some(pending.request_id.clone()),
                Some(pending) => return Some(pending.deadline_ms),
                None => return None,
            }
        };
        if let Some(request_id) = expired_id {
            let (step, revoked) = core.timeout_close_coordination_with_status(&request_id);
            if matches!(step, CloseCoordinationStep::NoOp) {
                self.active_timeout
                    .lock()
                    .unwrap_or_else(|e| e.into_inner())
                    .take();
                if revoked {
                    (hooks.on_abort)();
                }
                return None;
            }
            self.apply_step(core, callbacks, step, revoked, now_ms, hooks);
        }
        self.active_timeout
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .as_ref()
            .map(|p| p.deadline_ms)
    }

    fn apply_step<C: FnOnce() -> bool, A: FnOnce()>(
        &self,
        core: &Core,
        callbacks: &dyn CloseHostCallbacks,
        step: CloseCoordinationStep,
        aborted: bool,
        now_ms: u64,
        hooks: CloseStepHooks<C, A>,
    ) {
        match step {
            CloseCoordinationStep::PromptWindow {
                request_id,
                window_id,
                scope,
                timeout_ms,
            } => {
                *self
                    .active_timeout
                    .lock()
                    .unwrap_or_else(|e| e.into_inner()) = Some(PendingTimeout {
                    request_id: request_id.clone(),
                    deadline_ms: now_ms.saturating_add(timeout_ms),
                });
                callbacks.prompt_window_close(&request_id, &window_id, scope);
            }
            CloseCoordinationStep::CommitTerminate => {
                self.active_timeout
                    .lock()
                    .unwrap_or_else(|e| e.into_inner())
                    .take();
                if (hooks.on_commit)() {
                    callbacks.complete_termination();
                }
            }
            CloseCoordinationStep::AbortTerminate => {
                self.active_timeout
                    .lock()
                    .unwrap_or_else(|e| e.into_inner())
                    .take();
                (hooks.on_abort)();
            }
            CloseCoordinationStep::StartQueuedTermination => {
                self.active_timeout
                    .lock()
                    .unwrap_or_else(|e| e.into_inner())
                    .take();
                let next = core.begin_close_coordination(CloseCoordinationKind::Termination);
                self.apply_step(core, callbacks, next, false, now_ms, hooks);
            }
            CloseCoordinationStep::NoOp => {
                if aborted {
                    self.active_timeout
                        .lock()
                        .unwrap_or_else(|e| e.into_inner())
                        .take();
                    (hooks.on_abort)();
                }
            }
        }
    }
}
