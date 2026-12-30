//! Core session entrypoints for desktop global Auto-Type.
//! Keeps hotkey registration bound strictly to the unlocked state and routes
//! all input injection through `keeva_platform::Effect`.

use super::{Core, Event, Reply, State, TokenOwner, autofill_connection};
use crate::autofill::autotype::{
    AutoTypeSettings, AutoTypeTriggerResult, AutoTypeView, DesktopWindowTarget,
};
use keeva_platform::{Effect, InputInjectionCapability, InputInjectionError, Outcome, Token};

impl Core {
    pub fn autotype_settings(&self) -> AutoTypeSettings {
        self.with(|s| s.autotype.settings().clone())
    }

    pub fn autotype_capability(&self) -> InputInjectionCapability {
        self.with(|s| s.autotype.capability())
    }

    pub fn autotype_hotkey_error(&self) -> Option<InputInjectionError> {
        self.with(|s| s.autotype.hotkey_error())
    }

    pub fn set_autotype_settings(&self, settings: AutoTypeSettings) -> Reply {
        self.with(|s| {
            let mut reply = Reply::default();
            if self.sensitive_settings_locked_in(s) {
                return reply;
            }
            s.autotype.apply_settings(settings);
            self.sync_autotype_hotkey(s, &mut reply);
            reply.events.push(Event::AutoTypeChanged);
            reply
        })
    }

    pub fn request_autotype_capability(&self) -> Reply {
        self.with(|s| {
            let mut reply = Reply::default();
            let token = s.tokens.issue(TokenOwner::AutoType);
            s.autotype.set_capability_token(token);
            reply
                .effects
                .push(Effect::InputInjectionCapability { token });
            reply
        })
    }

    pub(super) fn sync_autotype_hotkey(&self, state: &mut State, reply: &mut Reply) {
        let unlocked = state.unlocked.is_some() && !state.access.stopped;
        if let Some((token, hotkey)) = state
            .autotype
            .desired_hotkey_change(unlocked, || state.tokens.issue(TokenOwner::AutoType))
        {
            reply
                .effects
                .push(Effect::SetGlobalHotkey { token, hotkey });
        }
    }

    pub fn trigger_autotype(&self, target: DesktopWindowTarget, now_ms: u64) -> Reply {
        self.with(|s| {
            let mut reply = Reply::default();
            let vault = autofill_connection::vault_parts(&s.access, s.unlocked.as_ref(), s.epoch);
            match s.autotype.trigger(target, vault, now_ms) {
                AutoTypeTriggerResult::Ignored => {}
                AutoTypeTriggerResult::DirectPerform {
                    window_handle,
                    steps,
                } => {
                    let token = s.tokens.issue(TokenOwner::AutoType);
                    s.autotype.set_sequence_token(token, s.epoch);
                    reply.effects.push(Effect::PerformInputSequence {
                        token,
                        window_handle,
                        steps,
                    });
                }
                AutoTypeTriggerResult::ShowPicker => {
                    reply.effects.push(Effect::ActivateWindow);
                    reply.events.push(Event::AutoTypeChanged);
                }
            }
            reply
        })
    }

    pub fn autotype_view(&self, search: Option<&str>, now_ms: u64) -> Option<AutoTypeView> {
        self.with(|s| {
            let vault = autofill_connection::vault_parts(&s.access, s.unlocked.as_ref(), s.epoch);
            s.autotype.view(vault, search, now_ms)
        })
    }

    pub fn confirm_autotype(
        &self,
        session_id: &str,
        entry_ref: &str,
        now_ms: u64,
    ) -> Result<Reply, InputInjectionError> {
        self.with(|s| {
            let vault = autofill_connection::vault_parts(&s.access, s.unlocked.as_ref(), s.epoch);
            let (window_handle, steps) =
                s.autotype.confirm(session_id, entry_ref, vault, now_ms)?;
            let token = s.tokens.issue(TokenOwner::AutoType);
            s.autotype.set_sequence_token(token, s.epoch);
            let mut reply = Reply::default();
            reply.effects.push(Effect::HideWindow);
            reply.effects.push(Effect::PerformInputSequence {
                token,
                window_handle,
                steps,
            });
            reply.events.push(Event::AutoTypeChanged);
            Ok(reply)
        })
    }

    pub fn cancel_autotype(&self, session_id: &str) -> Reply {
        self.with(|s| {
            let mut reply = Reply::default();
            if s.autotype.cancel(session_id) {
                reply.events.push(Event::AutoTypeChanged);
            }
            reply
        })
    }

    pub fn dismiss_autotype(&self, session_id: &str) -> Reply {
        self.with(|s| {
            let mut reply = Reply::default();
            if s.autotype.dismiss(session_id) {
                reply.events.push(Event::AutoTypeChanged);
            }
            reply
        })
    }

    pub(super) fn report_autotype_outcome(&self, token: Token, outcome: Outcome) -> Reply {
        self.with(|s| {
            s.tokens.remove(token);
            let mut reply = Reply::default();
            let changed = match outcome {
                Outcome::GlobalHotkeySet { token, result } => {
                    s.autotype.on_hotkey_result(token, result)
                }
                Outcome::InputInjectionCapability { token, capability } => {
                    s.autotype.on_capability_result(token, capability)
                }
                Outcome::InputSequencePerformed { token, result } => {
                    s.autotype.on_sequence_result(token, result)
                }
                _ => false,
            };
            if changed {
                reply.events.push(Event::AutoTypeChanged);
            }
            reply
        })
    }
}
