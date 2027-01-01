//! Quick unlock enrollment and biometric key-read verification.
use super::quick_unlock_sweep::{decode_quick, encode_quick};
use super::*;

/// 来源决定了前台守卫、失败回退与取消语义。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(in crate::session) enum QuickUnlockOrigin {
    Manual,
    AutoForeground,
    ExternalHeadless,
}

/// 进行中的快速解锁操作（同一时间一个）。
pub(in crate::session) enum PendingQuick {
    Enable {
        token: Token,
        op_id: u64,
        id: String,
        quick: QuickUnlock,
        claimed: bool,
    },
    Unlock {
        token: Token,
        op_id: u64,
        id: String,
        quick: QuickUnlock,
        origin: QuickUnlockOrigin,
    },
}

impl Core {
    pub(super) fn begin_enrollment(&self, s: &mut State, vault: &RecentVault, reply: &mut Reply) {
        let op_id = self.diagnostics.next_op_id();
        if s.quick.pending.is_some() {
            self.diagnostics.record(
                DiagnosticEvent::new(
                    DiagnosticLevel::WARN,
                    DiagnosticOp::QuickUnlockEnroll,
                    DiagnosticStage::Request,
                    DiagnosticOutcome::Blocked,
                    op_id,
                )
                .vault(Some(vault.id.clone()))
                .reason(Some(DiagnosticReason::Busy)),
            );
            reply
                .events
                .push(Event::QuickUnlockEnableFailed(QuickUnlockError::Busy));
            return;
        }
        let Some(digest) = s.unlocked.as_ref().map(|u| u.digest.clone()) else {
            self.diagnostics.record(
                DiagnosticEvent::new(
                    DiagnosticLevel::WARN,
                    DiagnosticOp::QuickUnlockEnroll,
                    DiagnosticStage::Request,
                    DiagnosticOutcome::Blocked,
                    op_id,
                )
                .vault(Some(vault.id.clone()))
                .reason(Some(DiagnosticReason::QuickUnlockUnavailable)),
            );
            reply.events.push(Event::QuickUnlockEnableFailed(
                QuickUnlockError::NotAvailable,
            ));
            return;
        };
        let previous = self.recent().and_then(|r| r.registration(&vault.id));
        let token = s.tokens.issue(TokenOwner::QuickUnlock);
        let quick = QuickUnlock {
            requires_password: false,
            account: uuid::Uuid::new_v4().to_string(),
            version: previous.map_or(1, |q| q.version.wrapping_add(1)),
        };
        self.diagnostics.record(
            DiagnosticEvent::new(
                DiagnosticLevel::INFO,
                DiagnosticOp::QuickUnlockEnroll,
                DiagnosticStage::DeviceAuth,
                DiagnosticOutcome::Started,
                op_id,
            )
            .vault(Some(vault.id.clone())),
        );
        reply.effects.push(Effect::KeychainPut {
            account: quick.account.clone(),
            policy: KeychainPolicy::BiometricProtected,
            bytes: encode_quick(quick.version, &digest),
            token,
        });
        s.quick.pending = Some(PendingQuick::Enable {
            token,
            op_id,
            id: vault.id.clone(),
            quick,
            claimed: false,
        });
    }

    pub(super) fn disable_enrollment(&self, id: &str) -> Reply {
        let mut reply = Reply::default();
        let planned = self.with(|s| {
            if s.access.stopped || s.unlocked.is_none() {
                return None;
            }
            let v = s.access.target.as_ref().filter(|v| v.id == id)?.clone();
            s.revoke_quick();
            self.cancel_quick_file(s, &mut reply);
            let recent = self.recent()?;
            Some((v, recent))
        });
        let Some((vault, recent)) = planned else {
            return reply;
        };
        let persisted = {
            let _persist_guard = self.disk_persist_guard();
            recent
                .registration(&vault.id)
                .map(|q| (q, recent.register(&vault, None).is_ok()))
        };
        let Some((q, ok)) = persisted else {
            return reply;
        };
        self.with(|s| {
            let op_id = self.diagnostics.next_op_id();
            if !ok {
                self.diagnostics.record(
                    DiagnosticEvent::new(
                        DiagnosticLevel::ERROR,
                        DiagnosticOp::QuickUnlockDisable,
                        DiagnosticStage::RustVerify,
                        DiagnosticOutcome::Failed,
                        op_id,
                    )
                    .vault(Some(vault.id.clone()))
                    .reason(Some(DiagnosticReason::RecentSaveFailed)),
                );
                reply.events.push(Event::RecentSaveFailed);
                return;
            }
            if let Some(v) = s.access.target.as_mut().filter(|v| v.id == vault.id) {
                v.quick_unlock = None;
            }
            s.access.suspended.remove(&vault.id);
            s.access.invalidated.remove(&vault.id);
            s.quick.startup_unverified.remove(&vault.id);
            self.diagnostics.record(
                DiagnosticEvent::new(
                    DiagnosticLevel::INFO,
                    DiagnosticOp::QuickUnlockDisable,
                    DiagnosticStage::DeviceAuth,
                    DiagnosticOutcome::Succeeded,
                    op_id,
                )
                .vault(Some(vault.id.clone())),
            );
            reply.effects.push(Effect::KeychainDelete {
                token: s.token(),
                account: q.account,
            });
            reply.events.push(Event::QuickUnlockDisabled);
        });
        reply
    }

    pub(super) fn finish_quick_store(
        &self,
        token: Token,
        result: Result<(), KeychainError>,
        system_error: Option<SystemErrorDetail>,
    ) -> Reply {
        let mut reply = Reply::default();
        let next = self.with(|s| {
            if let Some(account) = s.quick.retired_writes.remove(&token) {
                s.tokens.remove(token);
                s.record_late_receipt(token, DiagnosticOp::QuickUnlockEnroll, system_error);
                if result.is_ok() {
                    reply.effects.push(Effect::KeychainDelete {
                        token: s.token(),
                        account,
                    });
                }
                return None;
            }
            if !matches!(&s.quick.pending, Some(PendingQuick::Enable { token: t, claimed: true, .. }) if *t == token)
            {
                return None;
            }
            s.tokens.remove(token);
            let Some(PendingQuick::Enable {
                op_id, id, quick, ..
            }) = s.quick.pending.take()
            else {
                unreachable!()
            };
            if let Err(e) = result {
                if e == KeychainError::Unavailable {
                    s.access.biometric = None;
                    s.refresh_capability(&mut reply);
                }
                let (level, outcome_kind) = if e == KeychainError::NotForeground {
                    (DiagnosticLevel::INFO, DiagnosticOutcome::Skipped)
                } else {
                    (DiagnosticLevel::ERROR, DiagnosticOutcome::Failed)
                };
                self.diagnostics.record(
                    DiagnosticEvent::new(
                        level,
                        DiagnosticOp::QuickUnlockEnroll,
                        DiagnosticStage::DeviceAuth,
                        outcome_kind,
                        op_id,
                    )
                    .vault(Some(id))
                    .reason(Some(reason_from_keychain_error(e)))
                    .system_error(system_error),
                );
                reply
                    .events
                    .push(Event::QuickUnlockEnableFailed(QuickUnlockError::Keychain(
                        e,
                    )));
                return None;
            }
            self.diagnostics.record(
                DiagnosticEvent::new(
                    DiagnosticLevel::INFO,
                    DiagnosticOp::QuickUnlockEnroll,
                    DiagnosticStage::DeviceAuth,
                    DiagnosticOutcome::Succeeded,
                    op_id,
                )
                .vault(Some(id.clone())),
            );
            let recent = self.recent()?;
            let Some(vault) = s.access.target.as_ref().filter(|v| v.id == id).cloned() else {
                reply.effects.push(Effect::KeychainDelete {
                    token: s.token(),
                    account: quick.account,
                });
                return None;
            };
            Some((s.epoch, recent, vault, op_id, quick))
        });
        let Some((observed_epoch, recent, vault, op_id, quick)) = next else {
            return reply;
        };
        let _persist_guard = self.disk_persist_guard();
        let still_current = self.with(|s| {
            !s.access.stopped
                && s.epoch == observed_epoch
                && s.access.target.as_ref().is_some_and(|v| v.id == vault.id)
        });
        if !still_current {
            self.with(|s| {
                reply.effects.push(Effect::KeychainDelete {
                    token: s.token(),
                    account: quick.account,
                });
            });
            return reply;
        }
        let previous = recent.registration(&vault.id);
        let register_ok = recent.register(&vault, Some(quick.clone())).is_ok();
        let rollback = self.with(|s| {
            self.apply_quick_store_outcome(
                s,
                observed_epoch,
                previous.clone(),
                register_ok,
                &vault,
                op_id,
                quick.clone(),
                &mut reply,
            )
        });
        if rollback {
            if recent.registration(&vault.id).as_ref() == Some(&quick) {
                let _ = recent.register(&vault, previous);
            }
            self.with(|s| {
                reply.effects.push(Effect::KeychainDelete {
                    token: s.token(),
                    account: quick.account,
                });
            });
        }
        reply
    }

    #[allow(clippy::too_many_arguments)]
    fn apply_quick_store_outcome(
        &self,
        s: &mut State,
        observed_epoch: u64,
        previous: Option<QuickUnlock>,
        register_ok: bool,
        vault: &RecentVault,
        op_id: u64,
        quick: QuickUnlock,
        reply: &mut Reply,
    ) -> bool {
        if register_ok {
            let current = !s.access.stopped
                && s.epoch == observed_epoch
                && s.access.target.as_ref().is_some_and(|v| v.id == vault.id);
            if !current {
                return true;
            }
            self.diagnostics.record(
                DiagnosticEvent::new(
                    DiagnosticLevel::INFO,
                    DiagnosticOp::QuickUnlockEnroll,
                    DiagnosticStage::RustVerify,
                    DiagnosticOutcome::Succeeded,
                    op_id,
                )
                .vault(Some(vault.id.clone())),
            );
            if let Some(v) = s.access.target.as_mut().filter(|v| v.id == vault.id) {
                v.quick_unlock = Some(quick.clone());
                s.access.suspended.remove(&v.id);
                s.access.invalidated.remove(&v.id);
                s.quick.startup_unverified.remove(&v.id);
            }
            if let Some(old) = previous
                && old.account != quick.account
            {
                reply.effects.push(Effect::KeychainDelete {
                    token: s.token(),
                    account: old.account,
                });
            }
            reply.events.push(Event::QuickUnlockEnabled);
            false
        } else {
            self.diagnostics.record(
                DiagnosticEvent::new(
                    DiagnosticLevel::ERROR,
                    DiagnosticOp::QuickUnlockEnroll,
                    DiagnosticStage::RustVerify,
                    DiagnosticOutcome::Failed,
                    op_id,
                )
                .vault(Some(vault.id.clone()))
                .reason(Some(DiagnosticReason::RecentSaveFailed)),
            );
            reply.effects.push(Effect::KeychainDelete {
                token: s.token(),
                account: quick.account,
            });
            reply.events.push(Event::RecentSaveFailed);
            reply.events.push(Event::QuickUnlockEnableFailed(
                QuickUnlockError::NotAvailable,
            ));
            false
        }
    }

    pub(super) fn finish_quick_read(
        &self,
        token: Token,
        result: Result<Zeroizing<Vec<u8>>, KeychainError>,
        system_error: Option<SystemErrorDetail>,
        now_ms: u64,
    ) -> Reply {
        let (reply, cached) = self.with(|s| {
            let mut reply = Reply::default();
            if matches!(
                &s.quick.pending,
                Some(PendingQuick::Enable { token: t, .. }) if *t == token
            ) {
                return (reply, None);
            }
            if !matches!(&s.quick.pending, Some(PendingQuick::Unlock { token: t, .. }) if *t == token)
            {
                s.tokens.remove(token);
                s.record_late_receipt(token, DiagnosticOp::UnlockQuick, system_error);
                return (reply, None);
            }
            s.tokens.remove(token);
            let Some(PendingQuick::Unlock {
                op_id,
                id,
                quick,
                origin,
                ..
            }) = s.quick.pending.take()
            else {
                unreachable!()
            };
            let external_headless = origin == QuickUnlockOrigin::ExternalHeadless;
            let was_cancelled = matches!(result, Err(KeychainError::Cancelled));
            let was_not_foreground = matches!(result, Err(KeychainError::NotForeground));
            let Some(digest) = self.decode_quick_read(
                s,
                op_id,
                &id,
                quick.version,
                origin,
                result,
                system_error,
                &mut reply,
            ) else {
                s.revoke_background_restore(None);
                if external_headless {
                    if was_cancelled {
                        s.quick.external_unlock_cancelled = true;
                    } else {
                        if was_not_foreground {
                            s.quick.auto_unlock.arm_for_external_activation(
                                s.phase(),
                                s.close_coordination_active(),
                                self.clock.monotonic_ms(),
                            );
                        } else {
                            s.quick.auto_unlock.disarm();
                        }
                        reply.effects.push(Effect::ActivateWindow);
                    }
                }
                return (reply, None);
            };
            let Some(target) = s.access.target.as_ref().filter(|v| v.id == id).cloned() else {
                return (reply, None);
            };
            if let Some(digest) = digest {
                let cached = self.begin_unlock_or_take_cached(
                    s,
                    &target,
                    digest,
                    true,
                    external_headless,
                    op_id,
                    &mut reply,
                );
                (reply, cached)
            } else {
                s.revoke_background_restore(None);
                self.invalidate_quick_unlock(s, &target, op_id, quick, &mut reply);
                if external_headless {
                    s.quick.auto_unlock.disarm();
                    reply.effects.push(Effect::ActivateWindow);
                }
                (reply, None)
            }
        });
        if let Some((token, job, read)) = cached {
            return self.finish_access_read(token, job, read, now_ms, reply);
        }
        reply
    }

    #[allow(clippy::too_many_arguments)]
    fn decode_quick_read(
        &self,
        s: &mut State,
        op_id: u64,
        id: &str,
        version: u32,
        origin: QuickUnlockOrigin,
        result: Result<Zeroizing<Vec<u8>>, KeychainError>,
        system_error: Option<SystemErrorDetail>,
        reply: &mut Reply,
    ) -> Option<Option<Zeroizing<[u8; 32]>>> {
        match result {
            Ok(bytes) => {
                self.diagnostics.record(
                    DiagnosticEvent::new(
                        DiagnosticLevel::INFO,
                        DiagnosticOp::UnlockQuick,
                        DiagnosticStage::DeviceAuth,
                        DiagnosticOutcome::Succeeded,
                        op_id,
                    )
                    .vault(Some(id.to_owned())),
                );
                Some(decode_quick(&bytes, version))
            }
            Err(KeychainError::NotFound) => {
                self.diagnostics.record(
                    DiagnosticEvent::new(
                        DiagnosticLevel::WARN,
                        DiagnosticOp::UnlockQuick,
                        DiagnosticStage::DeviceAuth,
                        DiagnosticOutcome::Failed,
                        op_id,
                    )
                    .vault(Some(id.to_owned()))
                    .reason(Some(DiagnosticReason::KeychainNotFound))
                    .system_error(system_error),
                );
                Some(None)
            }
            Err(KeychainError::NotForeground) => {
                match origin {
                    QuickUnlockOrigin::AutoForeground => {
                        s.quick.auto_unlock.defer_until_foreground();
                    }
                    QuickUnlockOrigin::ExternalHeadless | QuickUnlockOrigin::Manual => {}
                }
                self.diagnostics.record(
                    DiagnosticEvent::new(
                        DiagnosticLevel::INFO,
                        DiagnosticOp::UnlockQuick,
                        DiagnosticStage::DeviceAuth,
                        DiagnosticOutcome::Skipped,
                        op_id,
                    )
                    .vault(Some(id.to_owned()))
                    .reason(Some(DiagnosticReason::KeychainNotForeground))
                    .system_error(system_error),
                );
                if origin == QuickUnlockOrigin::Manual {
                    reply
                        .events
                        .push(Event::QuickUnlockFailed(QuickUnlockError::Keychain(
                            KeychainError::NotForeground,
                        )));
                }
                None
            }
            Err(e) => {
                if e == KeychainError::Unavailable {
                    s.access.biometric = None;
                    s.refresh_capability(reply);
                }
                if origin == QuickUnlockOrigin::ExternalHeadless {
                    s.quick.auto_unlock.disarm();
                } else {
                    s.quick
                        .auto_unlock
                        .disarm_with_cooldown(self.clock.monotonic_ms());
                }
                let (level, outcome_kind) = if e == KeychainError::Cancelled {
                    (DiagnosticLevel::INFO, DiagnosticOutcome::Cancelled)
                } else {
                    (DiagnosticLevel::ERROR, DiagnosticOutcome::Failed)
                };
                s.access.last_failure_op_id.insert(id.to_owned(), op_id);
                self.diagnostics.record(
                    DiagnosticEvent::new(
                        level,
                        DiagnosticOp::UnlockQuick,
                        DiagnosticStage::DeviceAuth,
                        outcome_kind,
                        op_id,
                    )
                    .vault(Some(id.to_owned()))
                    .reason(Some(reason_from_keychain_error(e)))
                    .system_error(system_error),
                );
                if e != KeychainError::Cancelled && s.access.started {
                    s.issue(AccessIssueKind::Quick(QuickUnlockError::Keychain(e)));
                }
                reply
                    .events
                    .push(Event::QuickUnlockFailed(QuickUnlockError::Keychain(e)));
                None
            }
        }
    }

    fn invalidate_quick_unlock(
        &self,
        s: &mut State,
        target: &RecentVault,
        op_id: u64,
        quick: QuickUnlock,
        reply: &mut Reply,
    ) {
        s.quick
            .auto_unlock
            .disarm_with_cooldown(self.clock.monotonic_ms());
        s.access.last_failure_op_id.insert(target.id.clone(), op_id);
        self.diagnostics.record(
            DiagnosticEvent::new(
                DiagnosticLevel::WARN,
                DiagnosticOp::UnlockQuick,
                DiagnosticStage::RustVerify,
                DiagnosticOutcome::Failed,
                op_id,
            )
            .vault(Some(target.id.clone()))
            .reason(Some(DiagnosticReason::QuickUnlockInvalidated)),
        );
        if let Some(r) = self.recent()
            && r.registration(&target.id) == Some(quick.clone())
        {
            if r.register(target, None).is_err() {
                s.clear_inspected_remote();
                s.access.invalidated.insert(target.id.clone());
                reply.events.push(Event::RecentSaveFailed);
                s.issue(AccessIssueKind::SaveFailed);
                return;
            }
            reply.effects.push(Effect::KeychainDelete {
                token: s.token(),
                account: quick.account,
            });
        }
        if let Some(v) = &mut s.access.target {
            v.quick_unlock = None;
        }
        s.issue(AccessIssueKind::Quick(QuickUnlockError::Invalidated));
        reply.events.extend([
            Event::QuickUnlockFailed(QuickUnlockError::Invalidated),
            Event::QuickUnlockDisabled,
        ]);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::session::tests::{PASSWORD, fixture, unlock_fixture};

    #[test]
    fn apply_quick_store_outcome_skips_event_and_requests_rollback_on_epoch_or_stop_change() {
        let dir = tempfile::tempdir().unwrap();
        let core = Core::new();
        core.start(Arc::new(keeva_platform::MemoryAppStorage::new()));
        unlock_fixture(&core, dir.path(), &fixture(), PASSWORD, 0);
        let vault = core.with(|s| s.access.target.clone().unwrap());
        let quick = QuickUnlock {
            requires_password: false,
            account: "new-quick-account".into(),
            version: 1,
        };
        let mut reply = Reply::default();
        let rollback = core.with(|s| {
            let observed = s.epoch;
            s.epoch += 1;
            core.apply_quick_store_outcome(
                s,
                observed,
                None,
                true,
                &vault,
                1,
                quick.clone(),
                &mut reply,
            )
        });
        assert!(rollback);
        assert!(
            !reply
                .events
                .iter()
                .any(|e| matches!(e, Event::QuickUnlockEnabled))
        );
        assert!(core.with(|s| s.access.target.as_ref().unwrap().quick_unlock.is_none()));

        let mut stopped_reply = Reply::default();
        let rollback_stopped = core.with(|s| {
            let observed = s.epoch;
            s.access.stopped = true;
            core.apply_quick_store_outcome(
                s,
                observed,
                None,
                true,
                &vault,
                2,
                quick,
                &mut stopped_reply,
            )
        });
        assert!(rollback_stopped);
        assert!(
            !stopped_reply
                .events
                .iter()
                .any(|e| matches!(e, Event::QuickUnlockEnabled))
        );
    }
}
