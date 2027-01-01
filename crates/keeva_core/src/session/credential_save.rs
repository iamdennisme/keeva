//! Core entrypoints for Android credential save/update sessions (`AutofillService` and CredMan).
//! Plaintext secrets remain inside `SystemCredentialSaveState` (`Zeroizing<String>`) with a
//! 120s TTL; UI and Intents receive only the opaque `save_id` and redacted views.

use super::{Core, Event, Reply, State, autofill_connection, save, workspace};
use crate::autofill::credential_save::{
    CapturedCredential, CredentialOffer, CredentialSaveConfirm, CredentialSaveError,
    CredentialSaveMode, CredentialSavePhase, CredentialSaveView, CredentialSource,
    SystemCredentialBeginCreateStatus, SystemCredentialCaptureResult, collect_credential_entries,
    evaluate_credential_offer, resolve_source_target, validate_confirm_target,
};

fn write_block_error(state: &State, vault: &super::Unlocked) -> Option<CredentialSaveError> {
    if state.active_save_block().is_some() {
        return Some(CredentialSaveError::SaveBlocked);
    }
    if let Some(restriction) = workspace::write_restriction(state, vault) {
        return Some(match restriction {
            workspace::WriteRestriction::OfflineCache => CredentialSaveError::OfflineCache,
            workspace::WriteRestriction::FilePermission
            | workspace::WriteRestriction::SafePublicationUnavailable => {
                CredentialSaveError::ReadOnly
            }
        });
    }
    if vault.drafts.has_draft() {
        return Some(CredentialSaveError::DraftActive);
    }
    if state.save_in_progress() {
        return Some(CredentialSaveError::Busy);
    }
    None
}

fn reconcile_system_credential_receipt(state: &mut State, save_id: &str) {
    if let Some(verified) = state
        .save
        .verified_credential
        .as_ref()
        .filter(|v| v.save_id == save_id)
    {
        let entry = verified.entry_ref.clone();
        let group = verified.group_ref.clone();
        let updated = verified.updated;
        let epoch = verified.epoch;
        let library = verified.library.clone();
        let new_snapshot = verified.new_snapshot;
        let old_snapshot = verified.old_snapshot;
        if let Some(session) = state.system_credential_save.get_mut(save_id) {
            let valid = session.epoch == Some(epoch)
                && session.library.as_deref() == Some(library.as_str())
                && session.snapshot == Some(old_snapshot)
                && state.unlocked.as_ref().map(|u| u.snapshot) == Some(new_snapshot);
            if valid {
                session.snapshot = Some(new_snapshot);
                session.wipe_secrets();
                session.phase = CredentialSavePhase::Completed {
                    entry,
                    group,
                    updated,
                };
            }
        }
        state.save.verified_credential = None;
    }
    if let Some((failed_id, error)) = state.save.failed_credential.as_ref()
        && failed_id == save_id
    {
        let error = error.clone();
        state.save.failed_credential = None;
        let unresolved = state.credential_save_unresolved(save_id);
        if let Some(session) = state.system_credential_save.get_mut(save_id) {
            if error == CredentialSaveError::ReadbackUncertain && unresolved {
                session.phase = CredentialSavePhase::ReadbackUncertain;
            } else {
                session.wipe_secrets();
                session.phase = CredentialSavePhase::Failed { error };
            }
        }
    }
}

impl Core {
    pub fn system_credential_begin_create_status(&self) -> SystemCredentialBeginCreateStatus {
        self.with(|state| {
            let Some(open) = state.unlocked.as_ref() else {
                return SystemCredentialBeginCreateStatus::Locked;
            };
            if let Some(err) = write_block_error(state, open) {
                return SystemCredentialBeginCreateStatus::Blocked(err);
            }
            SystemCredentialBeginCreateStatus::Ready
        })
    }

    pub fn system_credential_stage_autofill_username(
        &self,
        app_id: String,
        web_domain: Option<String>,
        web_scheme: Option<String>,
        username: String,
        now_ms: u64,
    ) {
        let source = CredentialSource::AndroidAutofill {
            app_id,
            web_domain,
            web_scheme,
        };
        self.with(|state| {
            state
                .system_credential_save
                .stage_autofill_username(&source, &username, now_ms);
        });
    }

    pub fn system_credential_capture(
        &self,
        captured: CapturedCredential,
        now_ms: u64,
    ) -> SystemCredentialCaptureResult {
        self.with(|state| {
            let vault = autofill_connection::vault_parts(
                &state.access,
                state.unlocked.as_ref(),
                state.epoch,
            );
            state.system_credential_save.capture(
                captured,
                vault,
                state.system_fill.cache_mut(),
                now_ms,
            )
        })
    }

    pub fn system_credential_save_view(
        &self,
        save_id: &str,
        now_ms: u64,
    ) -> Option<CredentialSaveView> {
        self.with(|state| {
            state.system_credential_save.prune_expired(now_ms);
            reconcile_system_credential_receipt(state, save_id);
            let session = state.system_credential_save.get(save_id)?;
            let open = state.unlocked.as_ref()?;
            if now_ms >= open.lock_at_ms {
                return None;
            }
            let clock = state.system_credential_save.clock();
            if !session.is_terminal() && !session.is_valid(clock.as_ref(), now_ms) {
                return None;
            }
            if let Some(bound_epoch) = session.epoch
                && bound_epoch != state.epoch
            {
                return None;
            }
            let phase = match &session.phase {
                CredentialSavePhase::ReadbackUncertain => {
                    if state.credential_save_unresolved(save_id) {
                        CredentialSavePhase::ReadbackUncertain
                    } else {
                        CredentialSavePhase::Failed {
                            error: CredentialSaveError::ReadbackUncertain,
                        }
                    }
                }
                other => other.clone(),
            };
            let captured = session.captured.as_ref();
            let (
                origin_label,
                top_origin,
                cross_site_iframe,
                is_android,
                prefill_title,
                prefill_username,
                prefill_url,
                kind,
                mode,
                suggested_entry,
                entries,
                can_save,
            ) = if let Some(cap) = captured {
                let resolved = resolve_source_target(&cap.source).ok()?;
                let vault = autofill_connection::vault_parts(
                    &state.access,
                    state.unlocked.as_ref(),
                    state.epoch,
                );
                let lookup = state.system_fill.cache_mut().sync_vault(vault)?;
                let entries = collect_credential_entries(
                    lookup,
                    &open.database,
                    &open.workspace,
                    resolved.app_id.as_deref(),
                    resolved.trusted_web.as_ref(),
                    &cap.username,
                    cap.current_password.as_deref().map(String::as_str),
                    resolved.cross_site_iframe,
                    false,
                );
                let offer = evaluate_credential_offer(
                    lookup,
                    &open.database,
                    resolved.app_id.as_deref(),
                    resolved.trusted_web.as_ref(),
                    cap.kind,
                    &cap.username,
                    cap.password.as_str(),
                    cap.current_password.as_deref().map(String::as_str),
                    cap.confirm_password.as_deref().map(String::as_str),
                );
                if matches!(phase, CredentialSavePhase::PendingConfirm)
                    && offer == CredentialOffer::Noop
                {
                    let removed_id = session.save_id.clone();
                    state.system_credential_save.remove(&removed_id);
                    return None;
                }
                let (mode, suggested_entry) = match offer {
                    CredentialOffer::Update { entry_id, .. } => (
                        CredentialSaveMode::UpdatePassword,
                        Some(format!("{}/{}", open.workspace, entry_id.uuid())),
                    ),
                    CredentialOffer::UpdateAmbiguous => (CredentialSaveMode::UpdatePassword, None),
                    CredentialOffer::Noop | CredentialOffer::Save => {
                        (CredentialSaveMode::SaveNew, None)
                    }
                };
                let can_save = matches!(phase, CredentialSavePhase::PendingConfirm)
                    && write_block_error(state, open).is_none();
                (
                    resolved.origin_label,
                    resolved.top_origin,
                    resolved.cross_site_iframe,
                    resolved.is_android,
                    resolved.prefill_title,
                    cap.username.clone(),
                    resolved.prefill_url,
                    cap.kind,
                    mode,
                    suggested_entry,
                    entries,
                    can_save,
                )
            } else {
                (
                    String::new(),
                    String::new(),
                    false,
                    true,
                    String::new(),
                    String::new(),
                    String::new(),
                    crate::CredentialCaptureKind::Login,
                    CredentialSaveMode::SaveNew,
                    None,
                    Vec::new(),
                    false,
                )
            };
            let phase = if captured.is_some()
                && matches!(phase, CredentialSavePhase::PendingConfirm)
                && let Some(err) = write_block_error(state, open)
            {
                CredentialSavePhase::Failed { error: err }
            } else {
                phase
            };
            Some(CredentialSaveView {
                save_id: session.save_id.clone(),
                request_id: session.save_id.clone(),
                session: open.workspace.clone(),
                origin_label,
                top_origin,
                cross_site_iframe,
                is_android,
                mode,
                captured_kind: kind,
                prefill_title,
                prefill_username,
                prefill_url,
                password_length: session.password_length,
                suggested_entry,
                entries,
                phase,
                can_save,
            })
        })
    }

    pub fn system_credential_owns(&self, save_id: &str) -> bool {
        self.with(|state| state.system_credential_save.owns(save_id))
    }

    pub fn can_save_system_credential(&self, confirm: &CredentialSaveConfirm, now_ms: u64) -> bool {
        self.with(|state| {
            state.system_credential_save.prune_expired(now_ms);
            let Some(open) = state.unlocked.as_ref() else {
                return false;
            };
            if write_block_error(state, open).is_some() || now_ms >= open.lock_at_ms {
                return false;
            }
            let Some(session) = state.system_credential_save.get(&confirm.save_id) else {
                return false;
            };
            if !matches!(session.phase, CredentialSavePhase::PendingConfirm) {
                return false;
            }
            let Some(captured) = session.captured.as_ref() else {
                return false;
            };
            let Ok(resolved) = resolve_source_target(&captured.source) else {
                return false;
            };
            let existing_entry = match &confirm.target {
                crate::CredentialSaveTarget::Existing { entry } => {
                    workspace::entry_ref(open, entry).ok()
                }
                _ => None,
            };
            validate_confirm_target(
                &open.database,
                &resolved,
                &confirm.target,
                existing_entry,
                &captured.username,
                confirm.cross_site_confirmed,
            )
            .is_ok()
        })
    }

    pub fn confirm_system_credential_save(
        &self,
        confirm: CredentialSaveConfirm,
        now_ms: u64,
    ) -> Reply {
        self.with(|state| {
            let mut reply = Reply::default();
            state.system_credential_save.prune_expired(now_ms);
            let Some(open) = state.unlocked.as_ref() else {
                return reply;
            };
            let Some(session) = state.system_credential_save.get(&confirm.save_id) else {
                return reply;
            };
            if !matches!(session.phase, CredentialSavePhase::PendingConfirm) {
                return reply;
            }
            if let Some(err) = write_block_error(state, open) {
                if let Some(s) = state.system_credential_save.get_mut(&confirm.save_id) {
                    s.wipe_secrets();
                    s.phase = CredentialSavePhase::Failed { error: err };
                }
                reply.events.push(Event::CredentialSaveChanged);
                return reply;
            }
            let Some(captured) = session.captured.as_ref() else {
                return reply;
            };
            let Ok(resolved) = resolve_source_target(&captured.source) else {
                if let Some(s) = state.system_credential_save.get_mut(&confirm.save_id) {
                    s.wipe_secrets();
                    s.phase = CredentialSavePhase::Failed {
                        error: CredentialSaveError::Denied,
                    };
                }
                reply.events.push(Event::CredentialSaveChanged);
                return reply;
            };
            let existing_entry = match &confirm.target {
                crate::CredentialSaveTarget::Existing { entry } => {
                    workspace::entry_ref(open, entry).ok()
                }
                _ => None,
            };
            let target_op = match validate_confirm_target(
                &open.database,
                &resolved,
                &confirm.target,
                existing_entry,
                &captured.username,
                confirm.cross_site_confirmed,
            ) {
                Ok(op) => op,
                Err(Err(save_err)) => {
                    reply
                        .events
                        .push(Event::Save(save::Event::Failed(save_err)));
                    return reply;
                }
                Err(Ok(cred_err)) => {
                    if let Some(s) = state.system_credential_save.get_mut(&confirm.save_id) {
                        s.wipe_secrets();
                        s.phase = CredentialSavePhase::Failed { error: cred_err };
                    }
                    reply.events.push(Event::CredentialSaveChanged);
                    return reply;
                }
            };
            let workspace_session = open.workspace.clone();
            let snapshot = open.snapshot;
            let library = state
                .access
                .target
                .as_ref()
                .map(|t| t.id.clone())
                .unwrap_or_default();
            let password = captured.password.clone();
            let epoch = state.epoch;
            let op = save::CredentialSaveOperation {
                save_id: confirm.save_id.clone(),
                snapshot,
                target: target_op,
                password,
            };
            match self.start_credential_save(state, &workspace_session, op) {
                Ok(save_reply) => {
                    if let Some(s) = state.system_credential_save.get_mut(&confirm.save_id) {
                        s.epoch = Some(epoch);
                        s.snapshot = Some(snapshot);
                        s.library = Some(library);
                        s.phase = CredentialSavePhase::Saving;
                    }
                    reply.append(save_reply);
                    reply.events.push(Event::CredentialSaveChanged);
                }
                Err(_) => {
                    if let Some(s) = state.system_credential_save.get_mut(&confirm.save_id) {
                        s.wipe_secrets();
                        s.phase = CredentialSavePhase::Failed {
                            error: CredentialSaveError::SaveFailed,
                        };
                    }
                    reply.events.push(Event::CredentialSaveChanged);
                }
            }
            reply
        })
    }

    pub fn cancel_system_credential_save(&self, save_id: &str) -> Reply {
        self.with(|state| {
            let mut reply = Reply::default();
            if state.system_credential_save.remove(save_id).is_some() {
                if state
                    .save
                    .verified_credential
                    .as_ref()
                    .is_some_and(|v| v.save_id == save_id)
                {
                    state.save.verified_credential = None;
                }
                if state
                    .save
                    .failed_credential
                    .as_ref()
                    .is_some_and(|(id, _)| id == save_id)
                {
                    state.save.failed_credential = None;
                }
                reply.events.push(Event::CredentialSaveChanged);
            }
            reply
        })
    }

    pub fn system_credential_take_completed(&self, save_id: &str) -> Option<bool> {
        self.with(|state| {
            reconcile_system_credential_receipt(state, save_id);
            let session = state.system_credential_save.get(save_id)?;
            if let CredentialSavePhase::Completed { updated, .. } = session.phase {
                state.system_credential_save.remove(save_id);
                Some(updated)
            } else {
                None
            }
        })
    }

    pub fn system_credential_clear(&self) {
        self.with(|state| {
            state.system_credential_save.clear();
            state.save.verified_credential = None;
            state.save.failed_credential = None;
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::autofill::credential_save::{
        CredentialMatchLevel, CredentialSource, SYSTEM_CREDENTIAL_SAVE_TTL_MS,
    };
    use crate::session::{Effect, FileIdentity, FileRead, Outcome};
    use keepass::{Database, DatabaseKey, db::fields};
    use zeroize::Zeroizing;

    const PW: &str = crate::session::tests::PASSWORD;
    const OLD_PW: &str = "Synthetic-Old-Pass-1!";
    const NEW_PW: &str = "Synthetic-New-Pass-2!";

    struct FakeClock {
        wall: std::sync::atomic::AtomicU64,
        mono: std::sync::atomic::AtomicU64,
    }
    impl FakeClock {
        fn new(now: u64) -> Self {
            Self {
                wall: std::sync::atomic::AtomicU64::new(now),
                mono: std::sync::atomic::AtomicU64::new(1000),
            }
        }
        fn advance(&self, ms: u64) {
            self.wall.fetch_add(ms, std::sync::atomic::Ordering::SeqCst);
            self.mono.fetch_add(ms, std::sync::atomic::Ordering::SeqCst);
        }
    }
    impl crate::Clock for FakeClock {
        fn wall_ms(&self) -> u64 {
            self.wall.load(std::sync::atomic::Ordering::SeqCst)
        }
        fn monotonic_ms(&self) -> u64 {
            self.mono.load(std::sync::atomic::Ordering::SeqCst)
        }
    }

    fn bank_fixture(multi: bool) -> Vec<u8> {
        let mut db = Database::open(
            &mut crate::session::tests::fixture().as_slice(),
            DatabaseKey::new().with_password(PW),
        )
        .unwrap();
        {
            let mut root = db.root_mut();
            let mut e1 = root.add_entry();
            e1.set_unprotected(fields::TITLE, "Synthetic Bank Main");
            e1.set_unprotected(fields::USERNAME, "alice@bank.example");
            e1.set_unprotected(fields::URL, "androidapp://com.example.bank");
            e1.set_protected(fields::PASSWORD, OLD_PW);
            if multi {
                let mut e2 = root.add_entry();
                e2.set_unprotected(fields::TITLE, "Synthetic Bank Secondary");
                e2.set_unprotected(fields::USERNAME, "bob@bank.example");
                e2.set_unprotected(fields::URL, "androidapp://com.example.bank");
                e2.set_protected(fields::PASSWORD, "Other-Synthetic-Pass-3!");
            }
        }
        let mut out = Vec::new();
        db.save(&mut out, DatabaseKey::new().with_password(PW))
            .unwrap();
        out
    }

    fn read_file(core: &Core, reply: Reply, bytes: &[u8], id: &str, now: u64) -> Reply {
        let token = reply
            .effects
            .into_iter()
            .find_map(|e| match e {
                Effect::ReadFile { token, .. } => Some(token),
                _ => None,
            })
            .expect("ReadFile effect");
        core.report(
            Outcome::FileRead {
                token,
                result: Ok(FileRead {
                    bytes: Zeroizing::new(bytes.to_vec()),
                    identity: Some(FileIdentity {
                        scope: "test".into(),
                        value: id.into(),
                    }),
                    writable: Some(true),
                }),
            },
            now,
        )
    }

    fn setup_core(bytes: &[u8], now: u64) -> (Core, std::sync::Arc<FakeClock>, tempfile::TempDir) {
        let clock = std::sync::Arc::new(FakeClock::new(now));
        let core = Core::with_config_and_clock(crate::CoreConfig::default(), clock.clone());
        let dir = tempfile::tempdir().unwrap();
        core.start(std::sync::Arc::new(keeva_platform::MemoryAppStorage::new()));
        crate::session::tests::unlock_fixture(&core, dir.path(), bytes, PW, now);
        (core, clock, dir)
    }

    #[test]
    fn android_change_password_matches_current_password_and_preserves_history() {
        let bytes = bank_fixture(true);
        let now = 1_700_000_000_000;
        let (core, _clock, _dir) = setup_core(&bytes, now);

        // Confirm password mismatch -> Noop.
        let mismatch = core.system_credential_capture(
            CapturedCredential {
                source: CredentialSource::AndroidAutofill {
                    app_id: "com.example.bank".into(),
                    web_domain: None,
                    web_scheme: None,
                },
                kind: crate::CredentialCaptureKind::ChangePassword,
                username: String::new(),
                password: Zeroizing::new(NEW_PW.into()),
                current_password: Some(Zeroizing::new(OLD_PW.into())),
                confirm_password: Some(Zeroizing::new("Different!".into())),
            },
            now,
        );
        assert_eq!(mismatch, SystemCredentialCaptureResult::Noop);

        // Identical password -> Noop.
        let same = core.system_credential_capture(
            CapturedCredential {
                source: CredentialSource::AndroidAutofill {
                    app_id: "com.example.bank".into(),
                    web_domain: None,
                    web_scheme: None,
                },
                kind: crate::CredentialCaptureKind::ChangePassword,
                username: String::new(),
                password: Zeroizing::new(OLD_PW.into()),
                current_password: Some(Zeroizing::new(OLD_PW.into())),
                confirm_password: Some(Zeroizing::new(OLD_PW.into())),
            },
            now,
        );
        assert_eq!(same, SystemCredentialCaptureResult::Noop);

        // Multi-account WITHOUT current_password or username -> UpdateAmbiguous (suggested_entry == None).
        let ambiguous = core.system_credential_capture(
            CapturedCredential {
                source: CredentialSource::AndroidAutofill {
                    app_id: "com.example.bank".into(),
                    web_domain: None,
                    web_scheme: None,
                },
                kind: crate::CredentialCaptureKind::ChangePassword,
                username: String::new(),
                password: Zeroizing::new(NEW_PW.into()),
                current_password: None,
                confirm_password: Some(Zeroizing::new(NEW_PW.into())),
            },
            now,
        );
        let SystemCredentialCaptureResult::Pending {
            save_id: amb_id,
            locked: false,
        } = ambiguous
        else {
            panic!("expected pending ambiguous");
        };
        let amb_view = core.system_credential_save_view(&amb_id, now).unwrap();
        assert_eq!(amb_view.mode, CredentialSaveMode::UpdatePassword);
        assert_eq!(amb_view.suggested_entry, None);
        assert_eq!(amb_view.entries.len(), 2);
        core.cancel_system_credential_save(&amb_id);

        // Multi-account WITH current_password -> auto-suggests matching entry and persists history.
        let cap = core.system_credential_capture(
            CapturedCredential {
                source: CredentialSource::AndroidAutofill {
                    app_id: "com.example.bank".into(),
                    web_domain: None,
                    web_scheme: None,
                },
                kind: crate::CredentialCaptureKind::ChangePassword,
                username: String::new(),
                password: Zeroizing::new(NEW_PW.into()),
                current_password: Some(Zeroizing::new(OLD_PW.into())),
                confirm_password: Some(Zeroizing::new(NEW_PW.into())),
            },
            now,
        );
        let SystemCredentialCaptureResult::Pending {
            save_id,
            locked: false,
        } = cap
        else {
            panic!("expected pending");
        };
        let view = core.system_credential_save_view(&save_id, now).unwrap();
        assert!(view.is_android);
        assert_eq!(view.mode, CredentialSaveMode::UpdatePassword);
        let suggested = view.suggested_entry.expect("current_password auto-select");
        assert!(view.entries.iter().any(|e| e.entry == suggested
            && e.matched_current_password
            && e.match_level == CredentialMatchLevel::App));

        let started = core.confirm_system_credential_save(
            CredentialSaveConfirm {
                save_id: save_id.clone(),
                target: crate::CredentialSaveTarget::Existing { entry: suggested },
                cross_site_confirmed: false,
            },
            now,
        );
        let r1 = read_file(&core, started, &bytes, "fixture", now);
        let (tok, candidate) = r1
            .effects
            .into_iter()
            .find_map(|e| match e {
                Effect::AtomicReplace { token, bytes, .. } => Some((token, bytes)),
                _ => None,
            })
            .expect("AtomicReplace");
        assert!(core.claim_effect(tok));
        let replaced = core.report(
            Outcome::FileReplaced {
                token: tok,
                result: Ok(Some(FileIdentity {
                    scope: "test".into(),
                    value: "published".into(),
                })),
            },
            now,
        );
        let _final_reply = read_file(&core, replaced, &candidate, "published", now);

        assert_eq!(core.system_credential_take_completed(&save_id), Some(true));
        assert!(core.system_credential_save_view(&save_id, now).is_none());

        let reopened = Database::open(
            &mut candidate.as_slice(),
            DatabaseKey::new().with_password(PW),
        )
        .unwrap();
        let entry = reopened
            .iter_all_entries()
            .find(|e| {
                e.fields
                    .get(fields::TITLE)
                    .is_some_and(|v| v.get() == "Synthetic Bank Main")
            })
            .unwrap();
        assert_eq!(
            entry.fields.get(fields::PASSWORD).unwrap().get().as_str(),
            NEW_PW
        );
        assert_eq!(
            entry.history.as_ref().unwrap().get_entries()[0]
                .fields
                .get(fields::PASSWORD)
                .unwrap()
                .get()
                .as_str(),
            OLD_PW
        );
    }

    #[test]
    fn android_locked_capture_survives_unlock_respects_ttl_and_blocks_lock_secrets() {
        let bytes = bank_fixture(false);
        let now = 1_700_000_000_000;
        let clock = std::sync::Arc::new(FakeClock::new(now));
        let core = Core::with_config_and_clock(crate::CoreConfig::default(), clock.clone());
        let dir = tempfile::tempdir().unwrap();
        core.start(std::sync::Arc::new(keeva_platform::MemoryAppStorage::new()));
        assert_eq!(
            core.system_credential_begin_create_status(),
            SystemCredentialBeginCreateStatus::Locked
        );

        let cap = core.system_credential_capture(
            CapturedCredential {
                source: CredentialSource::AndroidCredMan {
                    app_id: "com.android.chrome".into(),
                    raw_verified_origin: Some("https://portal.example.invalid".into()),
                },
                kind: crate::CredentialCaptureKind::Signup,
                username: "alex@example.invalid".into(),
                password: Zeroizing::new(NEW_PW.into()),
                current_password: None,
                confirm_password: None,
            },
            now,
        );
        let SystemCredentialCaptureResult::Pending {
            save_id,
            locked: true,
        } = cap
        else {
            panic!("expected locked pending");
        };

        // Unlocking does not wipe the pending locked capture; view becomes available.
        crate::session::tests::unlock_fixture(&core, dir.path(), &bytes, PW, now);
        assert_eq!(
            core.system_credential_begin_create_status(),
            SystemCredentialBeginCreateStatus::Ready
        );
        let view = core.system_credential_save_view(&save_id, now).unwrap();
        assert_eq!(view.mode, CredentialSaveMode::SaveNew);
        assert_eq!(view.prefill_url, "https://portal.example.invalid");
        assert_eq!(view.prefill_title, "portal.example.invalid");

        // Advance past 120s TTL -> expired and wiped.
        clock.advance(SYSTEM_CREDENTIAL_SAVE_TTL_MS + 1);
        assert!(
            core.system_credential_save_view(&save_id, now + SYSTEM_CREDENTIAL_SAVE_TTL_MS + 1)
                .is_none()
        );

        // Lock clears any active system credential capture immediately.
        let cap2 = core.system_credential_capture(
            CapturedCredential {
                source: CredentialSource::AndroidAutofill {
                    app_id: "com.example.bank".into(),
                    web_domain: None,
                    web_scheme: None,
                },
                kind: crate::CredentialCaptureKind::Login,
                username: "alice@bank.example".into(),
                password: Zeroizing::new(NEW_PW.into()),
                current_password: None,
                confirm_password: None,
            },
            now + SYSTEM_CREDENTIAL_SAVE_TTL_MS + 2,
        );
        let SystemCredentialCaptureResult::Pending { save_id: id2, .. } = cap2 else {
            panic!("expected pending");
        };
        assert!(core.system_credential_owns(&id2));
        core.lock();
        assert!(!core.system_credential_owns(&id2));
    }

    #[test]
    fn confirm_failure_and_locked_noop_wipe_captured_secrets() {
        let bytes = bank_fixture(false);
        let now = 1_700_000_000_000;
        let clock = std::sync::Arc::new(FakeClock::new(now));
        let core = Core::with_config_and_clock(crate::CoreConfig::default(), clock);
        let dir = tempfile::tempdir().unwrap();
        core.start(std::sync::Arc::new(keeva_platform::MemoryAppStorage::new()));
        crate::session::tests::unlock_fixture(&core, dir.path(), &bytes, PW, now);

        // 1. Denied confirm transitions to Failed and wipes secrets.
        let cap = core.system_credential_capture(
            CapturedCredential {
                source: CredentialSource::AndroidAutofill {
                    app_id: "com.example.fail".into(),
                    web_domain: None,
                    web_scheme: None,
                },
                kind: crate::CredentialCaptureKind::Login,
                username: "bob@example.invalid".into(),
                password: Zeroizing::new("secret-to-wipe".into()),
                current_password: None,
                confirm_password: None,
            },
            now,
        );
        let SystemCredentialCaptureResult::Pending { save_id, .. } = cap else {
            panic!("expected pending");
        };
        let _ = core.confirm_system_credential_save(
            CredentialSaveConfirm {
                save_id: save_id.clone(),
                target: crate::CredentialSaveTarget::Existing {
                    entry: "nonexistent".into(),
                },
                cross_site_confirmed: false,
            },
            now,
        );
        core.with(|s| {
            let session = s.system_credential_save.get(&save_id).unwrap();
            assert!(matches!(
                session.phase,
                CredentialSavePhase::Failed {
                    error: CredentialSaveError::Denied
                }
            ));
            assert!(session.captured.is_none());
        });

        // 2. Locked capture that resolves to Noop after unlock is removed and wiped.
        core.lock();
        let cap_noop = core.system_credential_capture(
            CapturedCredential {
                source: CredentialSource::AndroidAutofill {
                    app_id: "com.android.chrome".into(),
                    web_domain: Some("portal.example.invalid".into()),
                    web_scheme: Some("https".into()),
                },
                kind: crate::CredentialCaptureKind::Login,
                username: "same-user".into(),
                password: Zeroizing::new("same-pass".into()),
                current_password: None,
                confirm_password: None,
            },
            now,
        );
        let SystemCredentialCaptureResult::Pending {
            save_id: noop_id,
            locked: true,
        } = cap_noop
        else {
            panic!("expected locked pending");
        };
        crate::session::tests::unlock_fixture(&core, dir.path(), &bytes, PW, now);
        core.with(|s| {
            let open = s.unlocked.as_mut().unwrap();
            let mut root = std::sync::Arc::get_mut(&mut open.database)
                .unwrap()
                .root_mut();
            let mut e = root.add_entry();
            e.set_unprotected(keepass::db::fields::TITLE, "Portal");
            e.set_unprotected(keepass::db::fields::URL, "https://portal.example.invalid");
            e.set_unprotected(keepass::db::fields::USERNAME, "same-user");
            e.set_protected(keepass::db::fields::PASSWORD, "same-pass");
            s.system_fill.clear();
        });
        assert!(core.system_credential_save_view(&noop_id, now).is_none());
        assert!(!core.system_credential_owns(&noop_id));
    }

    #[test]
    fn system_credential_capture_rejects_own_package_and_debug_redacts_secrets() {
        let now = 1_700_000_000_000;
        let core = Core::new();
        let captured = CapturedCredential {
            source: CredentialSource::AndroidAutofill {
                app_id: crate::OWN_ANDROID_PACKAGE.into(),
                web_domain: None,
                web_scheme: None,
            },
            kind: crate::CredentialCaptureKind::ChangePassword,
            username: "secret-user@example.invalid".into(),
            password: Zeroizing::new("SUPER-SECRET-PW".into()),
            current_password: Some(Zeroizing::new("OLD-SECRET-PW".into())),
            confirm_password: None,
        };
        let dbg = format!("{captured:?}");
        assert!(!dbg.contains("SUPER-SECRET-PW"));
        assert!(!dbg.contains("OLD-SECRET-PW"));
        assert!(!dbg.contains("secret-user@example.invalid"));
        assert_eq!(
            core.system_credential_capture(captured, now),
            SystemCredentialCaptureResult::Invalid
        );
    }

    #[test]
    fn staged_autofill_username_recovers_same_site_and_native_with_isolation_and_ttl() {
        use crate::autofill::credential_save::SYSTEM_STAGED_USERNAME_TTL_MS;

        let bytes = bank_fixture(false);
        let now = 1_700_000_000_000;
        let clock = std::sync::Arc::new(FakeClock::new(now));
        let core = Core::with_config_and_clock(crate::CoreConfig::default(), clock.clone());
        let dir = tempfile::tempdir().unwrap();
        core.start(std::sync::Arc::new(keeva_platform::MemoryAppStorage::new()));
        crate::session::tests::unlock_fixture(&core, dir.path(), &bytes, PW, now);

        let capture_pw_only = |app_id: &str,
                               web_domain: Option<&str>,
                               web_scheme: Option<&str>,
                               username: &str,
                               ts: u64| {
            let res = core.system_credential_capture(
                CapturedCredential {
                    source: CredentialSource::AndroidAutofill {
                        app_id: app_id.into(),
                        web_domain: web_domain.map(str::to_owned),
                        web_scheme: web_scheme.map(str::to_owned),
                    },
                    kind: crate::CredentialCaptureKind::Login,
                    username: username.into(),
                    password: Zeroizing::new(NEW_PW.into()),
                    current_password: None,
                    confirm_password: None,
                },
                ts,
            );
            let SystemCredentialCaptureResult::Pending { save_id, .. } = res else {
                panic!("expected pending capture");
            };
            let captured_user = core.with(|s| {
                s.system_credential_save
                    .get(&save_id)
                    .and_then(|sess| sess.captured.as_ref())
                    .map(|c| c.username.clone())
                    .unwrap()
            });
            if let Some(view) = core.system_credential_save_view(&save_id, ts) {
                assert_eq!(view.prefill_username, captured_user);
            }
            captured_user
        };

        // 1. Same host recovery.
        core.system_credential_stage_autofill_username(
            "com.android.chrome".into(),
            Some("id.example.com".into()),
            Some("https".into()),
            "alice@example.com".into(),
            now,
        );
        assert_eq!(
            capture_pw_only(
                "com.android.chrome",
                Some("id.example.com"),
                Some("https"),
                "",
                now + 100
            ),
            "alice@example.com"
        );

        // 2. HTTPS same-site subdomain recovery (id.example.com -> accounts.example.com).
        core.system_credential_stage_autofill_username(
            "com.android.chrome".into(),
            Some("id.example.com".into()),
            Some("https".into()),
            "sub@example.com".into(),
            now + 200,
        );
        assert_eq!(
            capture_pw_only(
                "com.android.chrome",
                Some("accounts.example.com"),
                Some("https"),
                "",
                now + 300
            ),
            "sub@example.com"
        );

        // 3. Native app recovery (app_id only).
        core.system_credential_stage_autofill_username(
            "com.example.native".into(),
            None,
            None,
            "native-user".into(),
            now + 400,
        );
        assert_eq!(
            capture_pw_only("com.example.native", None, None, "", now + 500),
            "native-user"
        );

        // 4. Isolation: cross-app, cross-site, web<->native, and HTTPS->HTTP downgrade.
        core.system_credential_stage_autofill_username(
            "com.android.chrome".into(),
            Some("id.example.com".into()),
            Some("https".into()),
            "scoped@example.com".into(),
            now + 600,
        );
        assert_eq!(
            capture_pw_only(
                "org.mozilla.firefox",
                Some("id.example.com"),
                Some("https"),
                "",
                now + 610
            ),
            ""
        );
        assert_eq!(
            capture_pw_only(
                "com.android.chrome",
                Some("other.example.org"),
                Some("https"),
                "",
                now + 620
            ),
            ""
        );
        assert_eq!(
            capture_pw_only("com.android.chrome", None, None, "", now + 630),
            ""
        );
        assert_eq!(
            capture_pw_only(
                "com.android.chrome",
                Some("id.example.com"),
                Some("http"),
                "",
                now + 640
            ),
            ""
        );
        // Original entry is still intact and recoverable on the matching HTTPS origin.
        assert_eq!(
            capture_pw_only(
                "com.android.chrome",
                Some("id.example.com"),
                Some("https"),
                "",
                now + 650
            ),
            "scoped@example.com"
        );

        // 5. Explicit username overrides and consumes staged username.
        core.system_credential_stage_autofill_username(
            "com.android.chrome".into(),
            Some("id.example.com".into()),
            Some("https".into()),
            "old-staged@example.com".into(),
            now + 700,
        );
        assert_eq!(
            capture_pw_only(
                "com.android.chrome",
                Some("id.example.com"),
                Some("https"),
                "explicit@example.com",
                now + 710
            ),
            "explicit@example.com"
        );
        assert_eq!(
            capture_pw_only(
                "com.android.chrome",
                Some("id.example.com"),
                Some("https"),
                "",
                now + 720
            ),
            ""
        );

        // 6. TTL expiry (5 minutes).
        core.system_credential_stage_autofill_username(
            "com.android.chrome".into(),
            Some("id.example.com".into()),
            Some("https".into()),
            "expiring@example.com".into(),
            now + 800,
        );
        clock.advance(SYSTEM_STAGED_USERNAME_TTL_MS + 1);
        assert_eq!(
            capture_pw_only(
                "com.android.chrome",
                Some("id.example.com"),
                Some("https"),
                "",
                now + 800 + SYSTEM_STAGED_USERNAME_TTL_MS + 1
            ),
            ""
        );

        // 7. system_credential_clear() wipes staged usernames.
        let t_clear = now + 1_000_000;
        core.system_credential_stage_autofill_username(
            "com.android.chrome".into(),
            Some("id.example.com".into()),
            Some("https".into()),
            "cleared@example.com".into(),
            t_clear,
        );
        core.system_credential_clear();
        assert_eq!(
            capture_pw_only(
                "com.android.chrome",
                Some("id.example.com"),
                Some("https"),
                "",
                t_clear + 10
            ),
            ""
        );
    }
}
