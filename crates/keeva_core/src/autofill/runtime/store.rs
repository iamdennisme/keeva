use super::{
    AutofillIssue, Core, Effect, IDENTITY_ACCOUNT, Identity, Reply, Runtime, Token,
    strip_browser_prefix,
};
use crate::diagnostics::{
    DiagnosticEvent, DiagnosticLevel, DiagnosticOp, DiagnosticOutcome, DiagnosticReason,
    DiagnosticStage, reason_from_keychain_error,
};
use crate::{KeychainError, KeychainPolicy, Outcome, SystemErrorDetail};

pub(super) enum Operation {
    Read(Token),
    Reset(Token),
    Write {
        token: Token,
        next: Identity,
        purpose: Purpose,
        claimed: bool,
    },
}

pub(super) enum Purpose {
    Create,
    Enroll { owner: Token, client: String },
    Revoke,
    UpdateBrowser,
}

impl Runtime {
    pub(crate) fn has_identity(&self) -> bool {
        self.identity.is_some()
    }

    pub(crate) fn retry(&mut self, core: &Core, _now: u64, r: &mut Reply) {
        if !self.active
            || self.store.is_some()
            || !matches!(
                self.issue,
                Some(AutofillIssue::SecureStoreUnavailable | AutofillIssue::IdentityUnreadable)
            )
        {
            return;
        }
        let ids: Vec<_> = self.links.keys().cloned().collect();
        for id in ids {
            self.close(core, &id, r);
        }
        // Reload the committed revision before retrying a failed replacement.
        // Keep denied enrollment IDs until the fresh record confirms removal.
        self.identity = None;
        self.issue = None;
        self.read_identity(core, r);
    }

    pub(crate) fn reset_identity(&mut self, core: &Core, r: &mut Reply) {
        if !self.active
            || self.store.is_some()
            || self.issue != Some(AutofillIssue::IdentityUnreadable)
        {
            return;
        }
        let ids: Vec<_> = self.links.keys().cloned().collect();
        for id in ids {
            self.close(core, &id, r);
        }
        self.identity = None;
        self.issue = None;
        let token = core.autofill_token();
        self.store = Some(Operation::Reset(token));
        r.effects.push(Effect::KeychainDelete {
            token,
            account: IDENTITY_ACCOUNT.into(),
        });
    }

    pub(super) fn read_identity(&mut self, core: &Core, r: &mut Reply) {
        let token = core.autofill_token();
        self.store = Some(Operation::Read(token));
        r.effects.push(Effect::KeychainGet {
            token,
            account: IDENTITY_ACCOUNT.into(),
            interaction: crate::KeychainInteraction::Silent,
        });
    }

    pub(super) fn write_identity(
        &mut self,
        core: &Core,
        next: Identity,
        purpose: Purpose,
        r: &mut Reply,
    ) {
        debug_assert!(self.store.is_none());
        let token = core.autofill_token();
        r.effects.push(Effect::KeychainPut {
            token,
            account: IDENTITY_ACCOUNT.into(),
            policy: KeychainPolicy::DeviceUnlocked,
            bytes: next.encode(),
        });
        self.store = Some(Operation::Write {
            token,
            next,
            purpose,
            claimed: false,
        });
    }

    pub(crate) fn claim_write(&mut self, token: Token, now: u64) -> Option<bool> {
        let Some(Operation::Write {
            token: expected,
            claimed,
            purpose,
            ..
        }) = &mut self.store
        else {
            return None;
        };
        if *expected != token {
            return None;
        }
        if *claimed {
            return Some(false);
        }
        if let Purpose::Enroll { owner, .. } = purpose
            && !self
                .links
                .values()
                .any(|link| link.serial == *owner && !link.expired(now))
        {
            self.store = None;
            return Some(false);
        }
        *claimed = true;
        Some(true)
    }

    pub(crate) fn report_keychain(
        &mut self,
        core: &Core,
        outcome: &Outcome,
        detail: Option<SystemErrorDetail>,
        now: u64,
        r: &mut Reply,
    ) -> bool {
        match (&self.store, outcome) {
            (Some(Operation::Read(expected)), Outcome::KeychainRead { token, result })
                if expected == token =>
            {
                self.record_keychain_outcome(core, result.as_ref().map(|_| ()), detail);
                self.store = None;
                if self.active {
                    self.identity_read(core, result.as_deref().map(Vec::as_slice), now, r);
                }
            }
            (Some(Operation::Reset(expected)), Outcome::KeychainDeleted { token, result })
                if expected == token =>
            {
                self.record_keychain_outcome(core, result.as_ref().map(|_| ()), detail);
                self.store = None;
                if self.active {
                    match result {
                        Ok(()) | Err(KeychainError::NotFound) => match Identity::generate() {
                            Ok(next) => self.write_identity(core, next, Purpose::Create, r),
                            Err(_) => self.store_unavailable(core, r),
                        },
                        Err(_) => self.store_unavailable(core, r),
                    }
                }
            }
            (
                Some(Operation::Write {
                    token: expected,
                    claimed,
                    ..
                }),
                Outcome::KeychainStored { token, result },
            ) if expected == token => {
                if *claimed {
                    self.record_keychain_outcome(core, result.as_ref().map(|_| ()), detail);
                    self.identity_written(core, result.is_ok(), now, r);
                }
            }
            _ => return false,
        }
        true
    }

    fn record_keychain_outcome(
        &self,
        core: &Core,
        result: Result<(), &KeychainError>,
        detail: Option<SystemErrorDetail>,
    ) {
        let op_id = core.diagnostics.next_op_id();
        match result {
            Ok(()) => {
                core.diagnostics.record(DiagnosticEvent::new(
                    DiagnosticLevel::INFO,
                    DiagnosticOp::AutofillExtension,
                    DiagnosticStage::OsOutcome,
                    DiagnosticOutcome::Succeeded,
                    op_id,
                ));
            }
            Err(err) => {
                let level = if *err == KeychainError::NotFound {
                    DiagnosticLevel::INFO
                } else {
                    DiagnosticLevel::ERROR
                };
                core.diagnostics.record(
                    DiagnosticEvent::new(
                        level,
                        DiagnosticOp::AutofillExtension,
                        DiagnosticStage::OsOutcome,
                        DiagnosticOutcome::Failed,
                        op_id,
                    )
                    .reason(Some(reason_from_keychain_error(*err)))
                    .system_error(detail),
                );
            }
        }
    }

    fn identity_read(
        &mut self,
        core: &Core,
        result: Result<&[u8], &KeychainError>,
        now: u64,
        r: &mut Reply,
    ) {
        match result {
            Ok(bytes) => match Identity::decode(bytes) {
                Ok(identity) => {
                    self.identity = Some(identity);
                    self.identity_ready(core, now, r);
                }
                Err(_) => self.store_unreadable(core, r),
            },
            Err(KeychainError::NotFound) => match Identity::generate() {
                Ok(next) => self.write_identity(core, next, Purpose::Create, r),
                Err(_) => self.store_unavailable(core, r),
            },
            Err(KeychainError::Failed) => self.store_unreadable(core, r),
            Err(_) => self.store_unavailable(core, r),
        }
    }

    fn identity_written(&mut self, core: &Core, success: bool, now: u64, r: &mut Reply) {
        let Some(Operation::Write { next, purpose, .. }) = self.store.take() else {
            unreachable!()
        };
        if !success {
            if matches!(purpose, Purpose::UpdateBrowser) {
                return;
            }
            self.issue = Some(AutofillIssue::SecureStoreUnavailable);
            if let Purpose::Enroll { owner, .. } = purpose
                && let Some(id) = self.link_id(owner)
            {
                self.close(core, &id, r);
            }
            if self.identity.is_none() {
                self.store_unavailable(core, r);
            }
            return;
        }
        let is_browser_update = matches!(purpose, Purpose::UpdateBrowser);
        self.issue = None;
        self.identity = Some(next);
        if is_browser_update {
            r.events.push(crate::Event::AutofillChanged);
        }
        if let Purpose::Enroll { owner, client } = purpose {
            let id = self
                .link_id(owner)
                .filter(|id| !self.links[id].expired(now));
            if let Some(id) = id {
                let connection = &mut self.links.get_mut(&id).unwrap().protocol;
                let step = connection
                    .finish_pairing(self.identity.as_ref().unwrap(), core)
                    .ok();
                if step.is_none() {
                    self.revoked
                        .insert(strip_browser_prefix(&client).to_owned());
                }
                self.dispatch(core, &id, step, now, r);
            } else {
                // Retire an enrollment that lost its approving connection after
                // the platform claimed the write but before its receipt arrived.
                self.revoked
                    .insert(strip_browser_prefix(&client).to_owned());
            }
        }
        self.identity_ready(core, now, r);
    }

    fn link_id(&self, owner: Token) -> Option<String> {
        self.links
            .iter()
            .find(|(_, link)| link.serial == owner)
            .map(|(id, _)| id.clone())
    }

    fn store_unreadable(&mut self, core: &Core, r: &mut Reply) {
        self.issue = Some(AutofillIssue::IdentityUnreadable);
        core.diagnostics.record(
            DiagnosticEvent::new(
                DiagnosticLevel::ERROR,
                DiagnosticOp::AutofillExtension,
                DiagnosticStage::RustDecision,
                DiagnosticOutcome::Failed,
                core.diagnostics.next_op_id(),
            )
            .reason(Some(DiagnosticReason::AutofillIdentityUnreadable)),
        );
        let ids: Vec<_> = self.links.keys().cloned().collect();
        for id in ids {
            self.close(core, &id, r);
        }
    }

    fn store_unavailable(&mut self, core: &Core, r: &mut Reply) {
        self.issue = Some(AutofillIssue::SecureStoreUnavailable);
        core.diagnostics.record(
            DiagnosticEvent::new(
                DiagnosticLevel::ERROR,
                DiagnosticOp::AutofillExtension,
                DiagnosticStage::RustDecision,
                DiagnosticOutcome::Failed,
                core.diagnostics.next_op_id(),
            )
            .reason(Some(DiagnosticReason::KeychainUnavailable)),
        );
        let ids: Vec<_> = self.links.keys().cloned().collect();
        for id in ids {
            self.close(core, &id, r);
        }
    }

    pub(super) fn persist_revocations(&mut self, core: &Core, r: &mut Reply) {
        if self.store.is_some() {
            return;
        }
        let Some(identity) = &self.identity else {
            return;
        };
        self.revoked.retain(|id| identity.contains_client(id));
        if let Some(client) = self.revoked.first() {
            let mut next = identity.clone();
            if next.revoke(client) {
                self.write_identity(core, next, Purpose::Revoke, r);
            } else {
                self.issue = Some(AutofillIssue::SecureStoreUnavailable);
            }
        }
    }

    fn identity_ready(&mut self, core: &Core, now: u64, r: &mut Reply) {
        self.persist_revocations(core, r);
        if !self.active {
            if self.store.is_none() {
                self.identity = None;
            }
            return;
        }
        let ids: Vec<_> = self.links.keys().cloned().collect();
        for id in ids {
            let identity = self.identity.as_ref().unwrap();
            let link = self.links.get_mut(&id).unwrap();
            let fresh_client = link.protocol.authorized_client(identity);
            if link.expired(now)
                || link.client.as_ref().is_some_and(|c| {
                    self.revoked.contains(strip_browser_prefix(c))
                        || fresh_client.as_deref().map(strip_browser_prefix)
                            != Some(strip_browser_prefix(c))
                })
            {
                self.close(core, &id, r);
                continue;
            }
            if link.client.is_some()
                && let Some(fresh) = fresh_client
            {
                link.client = Some(fresh);
            }
        }
    }
}
