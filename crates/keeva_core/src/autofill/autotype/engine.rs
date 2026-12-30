//! Desktop global Auto-Type session state machine.
//! Enforces unlock-only hotkey registration, epoch/generation binding, and TTL revocation.

use keeva_platform::{
    GlobalHotkey, InputInjectionCapability, InputInjectionError, InputStep, Token,
};
use serde::{Deserialize, Serialize};

use super::AUTOTYPE_SESSION_TTL_MS;
use super::matcher::{
    AutoTypeMatchLevel, DesktopWindowTarget, MatchedAutoType, is_own_desktop_window,
    match_desktop_entries, suggested_window_pattern,
};
use super::sequence::expand_sequence;
use crate::autofill::lookup::AutofillLookupCache;
use crate::autofill::requests::{Vault, nonce};

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AutoTypeSettings {
    pub enabled: bool,
    pub hotkey: Option<GlobalHotkey>,
    pub always_confirm: bool,
}

impl Default for AutoTypeSettings {
    fn default() -> Self {
        Self {
            enabled: false,
            hotkey: None,
            always_confirm: true,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AutoTypePhase {
    PendingConfirm,
    Performing,
    Completed,
    Failed(InputInjectionError),
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AutoTypeCandidateView {
    pub entry: String,
    pub group: String,
    pub title: String,
    pub username: String,
    pub match_level: AutoTypeMatchLevel,
    pub matched_pattern: Option<String>,
    /// Placeholder template (for example `{USERNAME}{TAB}{PASSWORD}{ENTER}`). Never expanded.
    pub sequence_preview: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AutoTypeView {
    pub session_id: String,
    pub target_title: String,
    pub target_app: String,
    pub phase: AutoTypePhase,
    pub candidates: Vec<AutoTypeCandidateView>,
    pub can_perform: bool,
    pub remember_pattern: Option<String>,
}

pub enum AutoTypeTriggerResult {
    Ignored,
    DirectPerform {
        window_handle: String,
        steps: Vec<InputStep>,
    },
    ShowPicker,
}

struct PendingSession {
    session_id: String,
    epoch: u64,
    generation: u64,
    library: String,
    target: DesktopWindowTarget,
    created_ms: u64,
    phase: AutoTypePhase,
    last_matches: Vec<MatchedAutoType>,
    pending_remember: Option<(keepass::db::EntryId, String)>,
}

impl PendingSession {
    fn matches_vault(&self, vault: Vault<'_>, now_ms: u64) -> bool {
        if now_ms < self.created_ms
            || now_ms.saturating_sub(self.created_ms) > AUTOTYPE_SESSION_TTL_MS
        {
            return false;
        }
        matches!(
            vault,
            Vault::Open {
                epoch,
                generation,
                library,
                ..
            } if epoch == self.epoch && generation == self.generation && library == self.library
        )
    }
}

pub(crate) struct AutoTypeState {
    settings: AutoTypeSettings,
    capability: InputInjectionCapability,
    hotkey_error: Option<InputInjectionError>,
    registered_hotkey: Option<GlobalHotkey>,
    pending_hotkey_token: Option<Token>,
    pending_capability_token: Option<Token>,
    in_flight_sequence: Option<(Token, u64, bool)>,
    pending_session: Option<PendingSession>,
    lookup_cache: AutofillLookupCache,
}

impl Default for AutoTypeState {
    fn default() -> Self {
        Self {
            settings: AutoTypeSettings::default(),
            capability: InputInjectionCapability::Unsupported,
            hotkey_error: None,
            registered_hotkey: None,
            pending_hotkey_token: None,
            pending_capability_token: None,
            in_flight_sequence: None,
            pending_session: None,
            lookup_cache: AutofillLookupCache::default(),
        }
    }
}

impl AutoTypeState {
    pub(crate) fn settings(&self) -> &AutoTypeSettings {
        &self.settings
    }

    pub(crate) fn capability(&self) -> InputInjectionCapability {
        self.capability
    }

    pub(crate) fn hotkey_error(&self) -> Option<InputInjectionError> {
        self.hotkey_error
    }

    pub(crate) fn apply_settings(&mut self, settings: AutoTypeSettings) {
        let valid_hotkey = settings.hotkey.filter(|hk| hk.is_valid());
        self.settings = AutoTypeSettings {
            enabled: settings.enabled && valid_hotkey.is_some(),
            hotkey: valid_hotkey,
            always_confirm: settings.always_confirm,
        };
        self.hotkey_error = None;
    }

    /// Computes desired hotkey registration change (`Some(target)` to issue Effect).
    pub(crate) fn desired_hotkey_change(
        &mut self,
        unlocked: bool,
        token_issuer: impl FnOnce() -> Token,
    ) -> Option<(Token, Option<GlobalHotkey>)> {
        let desired = if unlocked && self.settings.enabled {
            self.settings.hotkey
        } else {
            None
        };
        if desired == self.registered_hotkey && self.pending_hotkey_token.is_none() {
            return None;
        }
        let token = token_issuer();
        self.pending_hotkey_token = Some(token);
        self.registered_hotkey = desired;
        if desired.is_none() {
            self.hotkey_error = None;
        }
        Some((token, desired))
    }

    pub(crate) fn set_capability_token(&mut self, token: Token) {
        self.pending_capability_token = Some(token);
    }

    pub(crate) fn on_hotkey_result(
        &mut self,
        token: Token,
        result: Result<(), InputInjectionError>,
    ) -> bool {
        if self.pending_hotkey_token != Some(token) {
            return false;
        }
        self.pending_hotkey_token = None;
        match result {
            Ok(()) => {
                self.hotkey_error = None;
            }
            Err(err) => {
                self.registered_hotkey = None;
                self.hotkey_error = Some(err);
            }
        }
        true
    }

    pub(crate) fn on_capability_result(
        &mut self,
        token: Token,
        capability: InputInjectionCapability,
    ) -> bool {
        if self.pending_capability_token != Some(token) {
            return false;
        }
        self.pending_capability_token = None;
        self.capability = capability;
        true
    }

    pub(crate) fn on_sequence_result(
        &mut self,
        token: Token,
        result: Result<(), InputInjectionError>,
    ) -> (bool, Option<(keepass::db::EntryId, String)>) {
        if !matches!(self.in_flight_sequence, Some((t, _, _)) if t == token) {
            return (false, None);
        }
        self.in_flight_sequence = None;
        let mut remember = None;
        if let Some(session) = self.pending_session.as_mut() {
            match result {
                Ok(()) => {
                    session.phase = AutoTypePhase::Completed;
                    remember = session.pending_remember.take();
                }
                Err(err) => {
                    session.phase = AutoTypePhase::Failed(err);
                    session.pending_remember = None;
                }
            }
        }
        (true, remember)
    }

    pub(crate) fn set_sequence_token(&mut self, token: Token, epoch: u64) {
        self.in_flight_sequence = Some((token, epoch, false));
    }

    pub(crate) fn claim_sequence(&mut self, token: Token, current_epoch: u64) -> bool {
        match self.in_flight_sequence.as_mut() {
            Some((t, epoch, claimed)) if *t == token && *epoch == current_epoch && !*claimed => {
                *claimed = true;
                true
            }
            _ => false,
        }
    }

    pub(crate) fn has_in_flight_sequence(&self) -> bool {
        self.in_flight_sequence.is_some()
    }

    pub(crate) fn clear_on_lock(&mut self) {
        self.pending_session = None;
        self.in_flight_sequence = None;
        self.lookup_cache.clear();
    }

    pub(crate) fn trigger(
        &mut self,
        target: DesktopWindowTarget,
        vault: Vault<'_>,
        now_ms: u64,
    ) -> AutoTypeTriggerResult {
        if !self.settings.enabled
            || self.in_flight_sequence.is_some()
            || target.window_handle.is_empty()
            || is_own_desktop_window(&target)
        {
            return AutoTypeTriggerResult::Ignored;
        }
        let Vault::Open {
            epoch,
            generation,
            library,
            database,
        } = vault
        else {
            return AutoTypeTriggerResult::Ignored;
        };
        let Some(lookup) = self.lookup_cache.sync_vault(vault) else {
            return AutoTypeTriggerResult::Ignored;
        };
        let matches = match_desktop_entries(lookup, database, &target, None);

        // Single strong association match with always_confirm off types immediately.
        if !self.settings.always_confirm
            && matches.len() == 1
            && matches[0].match_level == AutoTypeMatchLevel::Association
            && let Some(entry) = database.entry(matches[0].entry_id)
            && let Ok(steps) = expand_sequence(&entry, &matches[0].sequence, now_ms)
        {
            self.pending_session = None;
            return AutoTypeTriggerResult::DirectPerform {
                window_handle: target.window_handle,
                steps,
            };
        }

        let Some(session_id) = nonce() else {
            return AutoTypeTriggerResult::Ignored;
        };
        self.pending_session = Some(PendingSession {
            session_id,
            epoch,
            generation,
            library: library.to_owned(),
            target,
            created_ms: now_ms,
            phase: AutoTypePhase::PendingConfirm,
            last_matches: matches,
            pending_remember: None,
        });
        AutoTypeTriggerResult::ShowPicker
    }

    pub(crate) fn view(
        &mut self,
        vault: Vault<'_>,
        search: Option<&str>,
        can_remember: bool,
        now_ms: u64,
    ) -> Option<AutoTypeView> {
        let valid = self
            .pending_session
            .as_ref()
            .is_some_and(|s| s.matches_vault(vault, now_ms));
        if !valid {
            self.pending_session = None;
            return None;
        }
        let Vault::Open {
            library, database, ..
        } = vault
        else {
            self.pending_session = None;
            return None;
        };
        let lookup = self.lookup_cache.sync_vault(vault)?;
        let session = self.pending_session.as_mut()?;
        let matches = if let Some(q) = search.map(str::trim).filter(|s| !s.is_empty()) {
            let found = match_desktop_entries(lookup, database, &session.target, Some(q));
            session.last_matches = found.clone();
            found
        } else {
            let found = match_desktop_entries(lookup, database, &session.target, None);
            session.last_matches = found.clone();
            found
        };
        let candidates = matches
            .into_iter()
            .map(|m| AutoTypeCandidateView {
                entry: format!("{library}/{}", m.entry_id.uuid()),
                group: m.group,
                title: m.title,
                username: m.username,
                match_level: m.match_level,
                matched_pattern: m.matched_pattern,
                sequence_preview: m.sequence,
            })
            .collect();
        let target_app = session
            .target
            .app_name
            .clone()
            .or_else(|| session.target.app_id.clone())
            .unwrap_or_default();
        let can_perform = session.phase == AutoTypePhase::PendingConfirm;
        let remember_pattern = can_remember
            .then(|| suggested_window_pattern(&session.target))
            .flatten();
        Some(AutoTypeView {
            session_id: session.session_id.clone(),
            target_title: session.target.window_title.clone(),
            target_app,
            phase: session.phase,
            candidates,
            can_perform,
            remember_pattern,
        })
    }

    pub(crate) fn confirm(
        &mut self,
        session_id: &str,
        entry_ref: &str,
        remember_window: bool,
        vault: Vault<'_>,
        now_ms: u64,
    ) -> Result<(String, Vec<InputStep>), InputInjectionError> {
        let valid = self
            .pending_session
            .as_ref()
            .is_some_and(|s| s.session_id == session_id && s.matches_vault(vault, now_ms));
        if !valid {
            return Err(InputInjectionError::Cancelled);
        }
        let Vault::Open {
            library, database, ..
        } = vault
        else {
            return Err(InputInjectionError::Cancelled);
        };
        let session = self
            .pending_session
            .as_mut()
            .ok_or(InputInjectionError::Cancelled)?;
        if session.phase != AutoTypePhase::PendingConfirm {
            return Err(InputInjectionError::Cancelled);
        }
        let uuid_str = entry_ref
            .strip_prefix(&format!("{library}/"))
            .unwrap_or(entry_ref);
        let parsed_uuid =
            uuid::Uuid::parse_str(uuid_str).map_err(|_| InputInjectionError::Failed)?;
        let matched = session
            .last_matches
            .iter()
            .find(|m| m.entry_id.uuid() == parsed_uuid)
            .ok_or(InputInjectionError::Failed)?;
        let entry = database
            .entry(matched.entry_id)
            .ok_or(InputInjectionError::Failed)?;
        let steps = expand_sequence(&entry, &matched.sequence, now_ms)
            .map_err(|_| InputInjectionError::Failed)?;
        session.pending_remember = if remember_window {
            suggested_window_pattern(&session.target).and_then(|pattern| {
                let needle = pattern.trim().to_lowercase();
                let already_present = entry.autotype.as_ref().is_some_and(|at| {
                    at.associations
                        .iter()
                        .any(|assoc| assoc.window.trim().to_lowercase() == needle)
                });
                (!already_present).then_some((matched.entry_id, pattern))
            })
        } else {
            None
        };
        session.phase = AutoTypePhase::Performing;
        Ok((session.target.window_handle.clone(), steps))
    }

    pub(crate) fn cancel(&mut self, session_id: &str) -> bool {
        if self
            .pending_session
            .as_ref()
            .is_some_and(|s| s.session_id == session_id)
        {
            self.pending_session = None;
            return true;
        }
        false
    }

    pub(crate) fn dismiss(&mut self, session_id: &str) -> bool {
        self.cancel(session_id)
    }
}
