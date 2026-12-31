//! The runtime owns the durable identity and all live protocol connections.
//! Its mutex precedes the session mutex. Platform effects run with both released.
mod store;
#[cfg(test)]
mod tests;

use std::collections::{BTreeMap, BTreeSet, VecDeque};
use std::sync::Arc;

use super::channel::strip_browser_prefix;
use super::{AutofillIssue, Connection, Dispatch, Identity, PairingPrompt};
use crate::session::autofill_connection::SendGuard;
use crate::{Core, Effect, Reply, Token, Zeroizing};
use keeva_platform::LocalIpcEvent;
use store::{Operation, Purpose};

pub(crate) const IDENTITY_ACCOUNT: &str = "chrome-autofill-identity-v1";
const MAX_CONNECTIONS: usize = 16;
const MAX_QUEUED_FRAMES: usize = 16;
const ENROLLMENT_MS: u64 = super::channel::ENROLLMENT_TIMEOUT_MS;

struct Link {
    serial: Token,
    opened: u64,
    opened_monotonic_ms: u64,
    clock: Arc<dyn crate::Clock>,
    protocol: Option<Connection>,
    first_frame: Option<Zeroizing<Vec<u8>>>,
    client: Option<String>,
    prompt: Option<PairingPrompt>,
    sending: Option<Sending>,
    queue: VecDeque<(Vec<u8>, Option<SendGuard>)>,
}

struct Sending {
    token: Token,
    guard: Option<SendGuard>,
    claimed: bool,
}

impl Link {
    fn expired(&self, now: u64) -> bool {
        let monotonic_end = self.opened_monotonic_ms.saturating_add(ENROLLMENT_MS);
        self.client.is_none()
            && (now
                .checked_sub(self.opened)
                .is_none_or(|age| age >= ENROLLMENT_MS)
                || !(self.opened_monotonic_ms..monotonic_end).contains(&self.clock.monotonic_ms())
                || self.protocol.as_ref().is_some_and(Connection::expired))
    }

    fn send_next(&mut self, core: &Core, id: &str, r: &mut Reply) {
        if self.sending.is_some() {
            return;
        }
        if let Some((bytes, guard)) = self.queue.pop_front() {
            let token = core.autofill_token();
            self.sending = Some(Sending {
                token,
                guard,
                claimed: false,
            });
            r.effects.push(Effect::LocalIpcSend {
                token,
                connection_id: id.into(),
                bytes: Zeroizing::new(bytes),
            });
        }
    }
}

#[derive(Default)]
pub(crate) struct Runtime {
    active: bool,
    identity: Option<Identity>,
    store: Option<Operation>,
    // Deny a revoked enrollment immediately, including while its durable write is pending.
    revoked: BTreeSet<String>,
    links: BTreeMap<String, Link>,
    issue: Option<AutofillIssue>,
}

impl Runtime {
    pub(crate) fn web_view(&self, core: &Core, now: i64) -> Option<crate::WebTotpBindView> {
        self.links
            .values()
            .filter(|l| l.client.is_some())
            .find_map(|l| l.protocol.as_ref()?.web_view(core, now))
    }
    pub(crate) fn can_save_web(
        &self,
        core: &Core,
        confirm: &crate::WebTotpBindConfirm,
        now: u64,
    ) -> bool {
        if self
            .links
            .values()
            .filter_map(|l| l.protocol.as_ref())
            .any(|c| c.web_saving().is_some())
        {
            return false;
        }
        self.links
            .values()
            .filter(|l| l.client.is_some())
            .filter_map(|l| l.protocol.as_ref())
            .any(|conn| conn.can_save_web(core, confirm, now))
    }
    pub(crate) fn confirm_web(
        &mut self,
        core: &Core,
        confirm: crate::WebTotpBindConfirm,
        now: u64,
        r: &mut Reply,
    ) {
        let Some(id) = self
            .links
            .iter()
            .find(|(_, l)| {
                l.client.is_some()
                    && l.protocol.as_ref().and_then(Connection::web_bind_id)
                        == Some(confirm.bind_id.as_str())
            })
            .map(|(id, _)| id.clone())
        else {
            return;
        };
        if self
            .links
            .values()
            .filter_map(|l| l.protocol.as_ref())
            .any(|c| c.web_saving().is_some())
        {
            return;
        }
        let step = self.identity.as_ref().and_then(|identity| {
            self.links
                .get_mut(&id)?
                .protocol
                .as_mut()?
                .confirm_web(core, confirm, identity, now)
                .ok()
        });
        self.dispatch(core, &id, step, now, r);
    }
    pub(crate) fn cancel_web(&mut self, core: &Core, bind_id: &str, now: u64, r: &mut Reply) {
        let Some(id) = self
            .links
            .iter()
            .find(|(_, l)| l.protocol.as_ref().and_then(Connection::web_bind_id) == Some(bind_id))
            .map(|(id, _)| id.clone())
        else {
            return;
        };
        let step = self.identity.as_ref().and_then(|identity| {
            self.links
                .get_mut(&id)?
                .protocol
                .as_mut()?
                .cancel_web(core, bind_id, identity)
                .ok()
        });
        self.dispatch(core, &id, step, now, r);
    }
    pub(crate) fn verified_web_save(
        &mut self,
        core: &Core,
        verified: &crate::session::save::VerifiedWebTotpSave,
        old_epoch: u64,
        old_open: Option<Token>,
        now: u64,
        r: &mut Reply,
    ) -> bool {
        if verified.epoch != old_epoch || old_open != Some(verified.old_snapshot) {
            return false;
        }
        let owners: Vec<_> = self
            .links
            .iter()
            .filter(|(_, l)| {
                l.client.is_some()
                    && l.protocol
                        .as_ref()
                        .and_then(Connection::web_saving)
                        .is_some()
            })
            .map(|(id, _)| id.clone())
            .collect();
        if owners.len() != 1 {
            return false;
        }
        let owner = &owners[0];
        let link = self.links.get(owner).expect("owner link");
        if link
            .protocol
            .as_ref()
            .and_then(Connection::web_saving)
            .is_none_or(|c| c.bind_id != verified.bind_id)
            || link.sending.as_ref().is_some_and(|s| s.guard.is_some())
            || link.queue.iter().any(|(_, g)| g.is_some())
        {
            return false;
        }
        let step = self.identity.as_ref().and_then(|identity| {
            self.links
                .get_mut(owner)?
                .protocol
                .as_mut()?
                .finish_web_save(identity, core, verified, now)
                .ok()
        });
        let Some(step) = step else {
            return false;
        };
        // Preserve only the owner. Every other connection follows the ordinary
        // invalidation path, including old query and relay grants.
        for id in self.authenticated().into_iter().filter(|id| id != owner) {
            self.invalidate_link(core, &id, now, r);
        }
        self.dispatch(core, owner, Some(step), now, r);
        true
    }
    pub(crate) fn recovered_web_save(
        &mut self,
        core: &Core,
        verified: &crate::session::save::VerifiedWebTotpSave,
        now: u64,
        reply: &mut Reply,
    ) {
        let Some(identity) = self.identity.as_ref() else {
            return;
        };
        for id in self.authenticated() {
            if self
                .links
                .get_mut(&id)
                .and_then(|link| link.protocol.as_mut())
                .is_some_and(|connection| {
                    connection.recover_web_save(identity, core, verified, now)
                })
            {
                reply.events.push(crate::Event::WebTotpBindChanged);
            }
        }
    }

    pub(crate) fn failed_web_save(
        &mut self,
        core: &Core,
        bind_id: &str,
        code: &'static str,
        now: u64,
        r: &mut Reply,
    ) {
        let ids = self.authenticated();
        for id in ids {
            let step = self.identity.as_ref().and_then(|identity| {
                self.links
                    .get_mut(&id)?
                    .protocol
                    .as_mut()?
                    .fail_web_save(identity, core, bind_id, code, now)
                    .ok()
            });
            if let Some(step) = step {
                self.dispatch(core, &id, Some(step), now, r);
            }
        }
    }

    pub(crate) fn web_credential_view(
        &self,
        core: &Core,
        now: i64,
    ) -> Option<crate::CredentialSaveView> {
        self.links
            .values()
            .filter(|l| l.client.is_some())
            .find_map(|l| l.protocol.as_ref()?.web_credential_view(core, now))
    }

    pub(crate) fn owns_web_credential_save(&self, save_id: &str) -> bool {
        self.links.values().filter(|l| l.client.is_some()).any(|l| {
            l.protocol
                .as_ref()
                .is_some_and(|c| c.owns_web_credential_save(save_id))
        })
    }

    pub(crate) fn can_save_web_credential(
        &self,
        core: &Core,
        confirm: &crate::CredentialSaveConfirm,
        now: u64,
    ) -> bool {
        if self
            .links
            .values()
            .filter_map(|l| l.protocol.as_ref())
            .any(|c| c.web_credential_saving().is_some())
        {
            return false;
        }
        self.links
            .values()
            .filter(|l| l.client.is_some())
            .filter_map(|l| l.protocol.as_ref())
            .any(|conn| conn.can_save_web_credential(core, confirm, now))
    }

    pub(crate) fn confirm_web_credential(
        &mut self,
        core: &Core,
        confirm: crate::CredentialSaveConfirm,
        now: u64,
        r: &mut Reply,
    ) {
        let Some(id) = self
            .links
            .iter()
            .find(|(_, l)| {
                l.client.is_some()
                    && l.protocol
                        .as_ref()
                        .and_then(Connection::web_credential_save_id)
                        == Some(confirm.save_id.as_str())
            })
            .map(|(id, _)| id.clone())
        else {
            return;
        };
        if self
            .links
            .values()
            .filter_map(|l| l.protocol.as_ref())
            .any(|c| c.web_credential_saving().is_some())
        {
            return;
        }
        let step = self.identity.as_ref().and_then(|identity| {
            self.links
                .get_mut(&id)?
                .protocol
                .as_mut()?
                .confirm_web_credential(core, confirm, identity, now)
                .ok()
        });
        self.dispatch(core, &id, step, now, r);
    }

    pub(crate) fn cancel_web_credential(
        &mut self,
        core: &Core,
        save_id: &str,
        now: u64,
        r: &mut Reply,
    ) {
        let Some(id) = self
            .links
            .iter()
            .find(|(_, l)| {
                l.protocol
                    .as_ref()
                    .and_then(Connection::web_credential_save_id)
                    == Some(save_id)
            })
            .map(|(id, _)| id.clone())
        else {
            return;
        };
        let step = self.identity.as_ref().and_then(|identity| {
            self.links
                .get_mut(&id)?
                .protocol
                .as_mut()?
                .cancel_web_credential(core, save_id, identity)
                .ok()
        });
        self.dispatch(core, &id, step, now, r);
    }

    pub(crate) fn verified_web_credential_save(
        &mut self,
        core: &Core,
        verified: &crate::session::save::VerifiedCredentialSave,
        old_epoch: u64,
        old_open: Option<Token>,
        now: u64,
        r: &mut Reply,
    ) -> bool {
        if verified.epoch != old_epoch || old_open != Some(verified.old_snapshot) {
            return false;
        }
        let owners: Vec<_> = self
            .links
            .iter()
            .filter(|(_, l)| {
                l.client.is_some()
                    && l.protocol
                        .as_ref()
                        .and_then(Connection::web_credential_saving)
                        .is_some()
            })
            .map(|(id, _)| id.clone())
            .collect();
        if owners.len() != 1 {
            return false;
        }
        let owner = &owners[0];
        let link = self.links.get(owner).expect("owner link");
        if link
            .protocol
            .as_ref()
            .and_then(Connection::web_credential_saving)
            .is_none_or(|c| c.save_id != verified.save_id)
            || link.sending.as_ref().is_some_and(|s| s.guard.is_some())
            || link.queue.iter().any(|(_, g)| g.is_some())
        {
            return false;
        }
        let step = self.identity.as_ref().and_then(|identity| {
            self.links
                .get_mut(owner)?
                .protocol
                .as_mut()?
                .finish_web_credential_save(identity, core, verified, now)
                .ok()
        });
        let Some(step) = step else {
            return false;
        };
        for id in self.authenticated().into_iter().filter(|id| id != owner) {
            self.invalidate_link(core, &id, now, r);
        }
        self.dispatch(core, owner, Some(step), now, r);
        true
    }

    pub(crate) fn recovered_web_credential_save(
        &mut self,
        core: &Core,
        verified: &crate::session::save::VerifiedCredentialSave,
        now: u64,
        reply: &mut Reply,
    ) {
        let Some(identity) = self.identity.as_ref() else {
            return;
        };
        for id in self.authenticated() {
            if self
                .links
                .get_mut(&id)
                .and_then(|link| link.protocol.as_mut())
                .is_some_and(|connection| {
                    connection.recover_web_credential_save(identity, core, verified, now)
                })
            {
                reply.events.push(crate::Event::CredentialSaveChanged);
            }
        }
    }

    pub(crate) fn failed_web_credential_save(
        &mut self,
        core: &Core,
        save_id: &str,
        code: &'static str,
        now: u64,
        r: &mut Reply,
    ) {
        let ids = self.authenticated();
        for id in ids {
            let step = self.identity.as_ref().and_then(|identity| {
                self.links
                    .get_mut(&id)?
                    .protocol
                    .as_mut()?
                    .fail_web_credential_save(identity, core, save_id, code, now)
                    .ok()
            });
            if let Some(step) = step {
                self.dispatch(core, &id, Some(step), now, r);
            }
        }
    }

    pub(crate) fn web_passkey_view(
        &self,
        core: &Core,
        now: u64,
    ) -> Option<crate::WebPasskeyCreateView> {
        self.links
            .values()
            .filter(|l| l.client.is_some())
            .filter_map(|l| l.protocol.as_ref()?.web_passkey_view(core, now))
            .min_by_key(|view| {
                !matches!(
                    view.phase,
                    crate::WebPasskeyCreatePhase::PendingConfirm
                        | crate::WebPasskeyCreatePhase::Saving
                )
            })
    }
    pub(crate) fn owns_web_passkey_save(&self, session_id: &str) -> bool {
        self.links.values().filter(|l| l.client.is_some()).any(|l| {
            l.protocol
                .as_ref()
                .is_some_and(|c| c.owns_web_passkey_save(session_id))
        })
    }
    pub(crate) fn confirm_web_passkey(
        &mut self,
        core: &Core,
        confirm: crate::PasskeyCreateConfirm,
        now: u64,
        r: &mut Reply,
    ) {
        let Some(id) = self
            .links
            .iter()
            .find(|(_, l)| {
                l.client.is_some()
                    && l.protocol
                        .as_ref()
                        .is_some_and(|c| c.owns_web_passkey(&confirm.session_id))
            })
            .map(|(id, _)| id.clone())
        else {
            return;
        };
        let step = self.identity.as_ref().and_then(|identity| {
            self.links
                .get_mut(&id)?
                .protocol
                .as_mut()?
                .confirm_web_passkey(core, confirm, identity, now)
                .ok()
        });
        self.dispatch(core, &id, step, now, r);
    }
    pub(crate) fn cancel_web_passkey(
        &mut self,
        core: &Core,
        session_id: &str,
        now: u64,
        r: &mut Reply,
    ) {
        let Some(id) = self
            .links
            .iter()
            .find(|(_, l)| {
                l.protocol
                    .as_ref()
                    .is_some_and(|c| c.owns_web_passkey(session_id))
            })
            .map(|(id, _)| id.clone())
        else {
            return;
        };
        let step = self.identity.as_ref().and_then(|identity| {
            self.links
                .get_mut(&id)?
                .protocol
                .as_mut()?
                .cancel_web_passkey(core, identity, session_id)
                .ok()
        });
        self.dispatch(core, &id, step, now, r);
    }
    pub(crate) fn verified_web_passkey_save(
        &mut self,
        core: &Core,
        verified: &crate::session::save::VerifiedPasskeySave,
        old_epoch: u64,
        old_open: Option<Token>,
        now: u64,
        r: &mut Reply,
    ) -> bool {
        if verified.epoch != old_epoch || old_open != Some(verified.old_snapshot) {
            return false;
        }
        let Some(owner) = self
            .links
            .iter()
            .find(|(_, l)| {
                l.client.is_some()
                    && l.protocol
                        .as_ref()
                        .is_some_and(|c| c.owns_web_passkey_save(&verified.session_id))
            })
            .map(|(id, _)| id.clone())
        else {
            return false;
        };
        let link = self.links.get(&owner).expect("owner link");
        if link.sending.as_ref().is_some_and(|s| s.guard.is_some())
            || link.queue.iter().any(|(_, g)| g.is_some())
        {
            return false;
        }
        let step = self.identity.as_ref().and_then(|identity| {
            self.links
                .get_mut(&owner)?
                .protocol
                .as_mut()?
                .finish_web_passkey_save(identity, core, verified, now)
                .ok()
        });
        let Some(step) = step else {
            return false;
        };
        for id in self.authenticated().into_iter().filter(|id| id != &owner) {
            self.invalidate_link(core, &id, now, r);
        }
        self.dispatch(core, &owner, Some(step), now, r);
        true
    }
    pub(crate) fn failed_web_passkey_save(
        &mut self,
        core: &Core,
        session_id: &str,
        error: crate::PasskeySessionError,
        now: u64,
        r: &mut Reply,
    ) {
        for id in self.authenticated() {
            let step = self.identity.as_ref().and_then(|identity| {
                self.links
                    .get_mut(&id)?
                    .protocol
                    .as_mut()?
                    .fail_web_passkey_save(identity, core, session_id, error)
                    .ok()
            });
            if let Some(step) = step {
                self.dispatch(core, &id, Some(step), now, r);
            }
        }
    }

    pub(crate) fn busy(&self) -> bool {
        self.store.is_some()
    }
    pub(crate) fn issue(&self) -> Option<AutofillIssue> {
        self.issue
    }
    pub(crate) fn clients(&self) -> Vec<String> {
        let Some(identity) = self.identity.as_ref() else {
            return Vec::new();
        };
        let mut live = std::collections::BTreeMap::new();
        for link in self.links.values() {
            if let Some((id, browser)) = link
                .protocol
                .as_ref()
                .and_then(|conn| conn.live_client_browser(identity))
            {
                live.insert(id, browser);
            }
        }
        identity.paired_clients_with_live(&live)
    }
    pub(crate) fn prompt(&self) -> Option<PairingPrompt> {
        self.links.values().find_map(|link| link.prompt.clone())
    }

    pub(crate) fn set_active(&mut self, core: &Core, active: bool, _now: u64, r: &mut Reply) {
        if self.active == active {
            return;
        }
        self.active = active;
        self.issue = None;
        if active {
            if self.store.is_none() {
                self.read_identity(core, r);
            }
        } else {
            let ids: Vec<_> = self.links.keys().cloned().collect();
            for id in ids {
                self.close(core, &id, r);
            }
            self.identity = None;
            // Retain reads and claimed writes until the platform receipt. A user
            // revocation also finishes when the listener has already stopped.
            if matches!(
                self.store,
                Some(Operation::Write {
                    purpose: Purpose::Create,
                    claimed: false,
                    ..
                })
            ) {
                self.store = None;
            }
        }
    }

    pub(crate) fn ipc(
        &mut self,
        core: &Core,
        event: LocalIpcEvent,
        now: u64,
        r: &mut Reply,
    ) -> Option<super::PendingWebDecode> {
        match event {
            LocalIpcEvent::Connected {
                connection_id: id,
                peer,
            } => {
                if !self.active
                    || id.is_empty()
                    || id.len() > 256
                    || peer.is_empty()
                    || self.links.len() >= MAX_CONNECTIONS
                    || self.links.contains_key(&id)
                    || (self.identity.is_none() && self.store.is_none())
                {
                    self.close(core, &id, r);
                    return None;
                }
                let clock = core.clock_source();
                let protocol = match self
                    .identity
                    .as_ref()
                    .map(|identity| Connection::new(identity, Arc::clone(&clock)))
                    .transpose()
                {
                    Ok(protocol) => protocol,
                    Err(_) => {
                        self.issue = Some(AutofillIssue::Connection);
                        self.close(core, &id, r);
                        return None;
                    }
                };
                self.links.insert(
                    id,
                    Link {
                        serial: core.autofill_token(),
                        opened: now,
                        opened_monotonic_ms: clock.monotonic_ms(),
                        clock,
                        protocol,
                        first_frame: None,
                        client: None,
                        prompt: None,
                        sending: None,
                        queue: VecDeque::new(),
                    },
                );
                self.schedule(r);
                None
            }
            LocalIpcEvent::Message {
                connection_id: id,
                bytes,
            } => self.message(core, &id, bytes, now, r),
            LocalIpcEvent::Disconnected { connection_id } => {
                if self.remove(core, &connection_id) {
                    r.events.push(crate::Event::WebTotpBindChanged);
                    r.events.push(crate::Event::CredentialSaveChanged);
                    r.events.push(crate::Event::AutofillChanged);
                }
                None
            }
        }
    }

    fn remove(&mut self, core: &Core, id: &str) -> bool {
        let mut changed = false;
        if let Some(mut link) = self.links.remove(id) {
            if let Some(protocol) = &mut link.protocol {
                changed = protocol.web_bind_id().is_some()
                    || protocol.web_credential_save_id().is_some()
                    || protocol.has_web_passkey();
                protocol.clear_passkeys();
                protocol.cancel_pending_copy(core);
            }
            if matches!(&self.store, Some(Operation::Write { purpose: Purpose::Enroll { owner, .. }, claimed: false, .. }) if *owner == link.serial)
            {
                self.store = None;
            }
        }
        changed
    }

    fn close(&mut self, core: &Core, id: &str, r: &mut Reply) {
        if self.remove(core, id) {
            r.events.push(crate::Event::AutofillChanged);
            r.events.push(crate::Event::WebTotpBindChanged);
            r.events.push(crate::Event::CredentialSaveChanged);
        }
        r.effects.push(Effect::LocalIpcClose {
            token: core.autofill_token(),
            connection_id: id.into(),
        });
    }

    fn message(
        &mut self,
        core: &Core,
        id: &str,
        bytes: Zeroizing<Vec<u8>>,
        now: u64,
        r: &mut Reply,
    ) -> Option<super::PendingWebDecode> {
        let link = self.links.get_mut(id)?;
        if link.expired(now) || bytes.len() > super::channel::MAX_FRAME_BYTES {
            self.close(core, id, r);
            return None;
        }
        let Some(identity) = &self.identity else {
            if link.first_frame.is_some() {
                self.close(core, id, r);
            } else {
                link.first_frame = Some(bytes);
            }
            return None;
        };
        let serial = link.serial;
        let mut result = link
            .protocol
            .as_mut()
            .and_then(|conn| conn.receive(&bytes, identity, core, now).ok());
        let job = result
            .as_mut()
            .and_then(|step| step.decode.take())
            .map(|mut job| {
                job.connection_id = id.to_owned();
                job.serial = serial;
                job
            });
        self.dispatch(core, id, result, now, r);
        job.filter(|job| {
            self.links
                .get(id)
                .is_some_and(|link| link.serial == job.serial && link.client.is_some())
        })
    }

    pub(crate) fn finish_web_decode(
        &mut self,
        core: &Core,
        job: super::PendingWebDecode,
        decoded: Result<crate::totp::qr::DecodedTotp, crate::totp::qr::DecodeError>,
        now: u64,
        reply: &mut Reply,
    ) {
        let Some(identity) = self.identity.as_ref() else {
            return;
        };
        let Some(link) = self.links.get_mut(&job.connection_id) else {
            return;
        };
        if link.serial != job.serial
            || link.client.is_none()
            || link
                .client
                .as_ref()
                .is_some_and(|client| self.revoked.contains(strip_browser_prefix(client)))
        {
            return;
        }
        let Some(connection) = link.protocol.as_mut() else {
            return;
        };
        if connection
            .authorized_client(identity)
            .as_deref()
            .map(strip_browser_prefix)
            != link.client.as_deref().map(strip_browser_prefix)
        {
            return;
        }
        let step = connection
            .finish_web_decode(&job, identity, core, decoded, now)
            .ok();
        self.dispatch(core, &job.connection_id, step, now, reply);
    }

    fn dispatch(&mut self, core: &Core, id: &str, step: Option<Dispatch>, now: u64, r: &mut Reply) {
        let Some(step) = step else {
            self.close(core, id, r);
            return;
        };
        r.append(step.session);
        let has_prompt = step.pairing.is_some();
        if has_prompt && self.prompt().is_some() {
            self.close(core, id, r);
            return;
        }
        let Some(link) = self.links.get_mut(id) else {
            return;
        };
        let identity = self
            .identity
            .as_ref()
            .expect("a live protocol has an identity");
        let mut backfill_identity = None;
        if let Some(client) = link
            .protocol
            .as_ref()
            .and_then(|conn| conn.authorized_client(identity))
        {
            if self.revoked.contains(strip_browser_prefix(&client)) {
                self.close(core, id, r);
                return;
            }
            if self.issue == Some(AutofillIssue::Connection) {
                self.issue = None;
            }
            let newly_authorized = link.client.as_deref().map(strip_browser_prefix)
                != Some(strip_browser_prefix(&client));
            let live_browser = link
                .protocol
                .as_ref()
                .and_then(|conn| conn.live_client_browser(identity));
            link.client = Some(client);
            if newly_authorized && let Some((enrollment_id, browser)) = live_browser {
                r.events.push(crate::Event::AutofillChanged);
                if self.store.is_none() && self.revoked.is_empty() {
                    backfill_identity = identity.update_client_browser(enrollment_id, browser);
                }
            }
        }
        if link.expired(now) || link.queue.len() + step.outbound.len() > MAX_QUEUED_FRAMES {
            self.close(core, id, r);
            return;
        }
        if let Some(next) = step.persist {
            if self.store.is_some() || !self.revoked.is_empty() || !next.is_successor_of(identity) {
                self.close(core, id, r);
                return;
            }
            let previous = identity.paired_clients();
            let Some(client) = next
                .paired_clients()
                .into_iter()
                .find(|id| !previous.contains(id))
            else {
                self.close(core, id, r);
                return;
            };
            let owner = link.serial;
            self.write_identity(core, next, Purpose::Enroll { owner, client }, r);
            return;
        }
        if has_prompt {
            link.prompt = step.pairing;
            core.disarm_auto_quick_unlock_from_autofill(r);
        }
        if has_prompt || step.activate_window {
            r.effects.push(Effect::ActivateWindow);
            if !has_prompt && step.activate_window {
                core.disarm_auto_quick_unlock_from_autofill(r);
            }
        } else if step.request_unlock && !core.try_external_headless_quick_unlock(r) {
            r.effects.push(Effect::ActivateWindow);
            core.arm_auto_quick_unlock_from_autofill(r);
        }
        link.queue.extend(
            step.outbound
                .into_iter()
                .map(|bytes| (bytes, step.guard.clone())),
        );
        link.send_next(core, id, r);
        if let Some(next) = backfill_identity {
            self.write_identity(core, next, Purpose::UpdateBrowser, r);
        }
        self.schedule(r);
    }

    pub(crate) fn decide(
        &mut self,
        core: &Core,
        pairing_id: &str,
        approve: bool,
        now: u64,
        r: &mut Reply,
    ) {
        let Some((id, link)) = self.links.iter_mut().find(|(_, l)| {
            l.prompt
                .as_ref()
                .is_some_and(|p| p.pairing_id == pairing_id)
        }) else {
            return;
        };
        let id = id.clone();
        link.prompt = None;
        let step = if approve && !link.expired(now) {
            link.protocol
                .as_mut()
                .and_then(|c| c.approve(pairing_id).ok())
        } else {
            None
        };
        self.dispatch(core, &id, step, now, r);
    }

    pub(crate) fn revoke(&mut self, core: &Core, client_id: &str, _now: u64, r: &mut Reply) {
        let raw_id = strip_browser_prefix(client_id);
        if !self
            .clients()
            .iter()
            .any(|id| strip_browser_prefix(id) == raw_id)
        {
            return;
        }
        self.revoked.insert(raw_id.to_owned());
        // A concurrent re-enrollment of this same key must not defeat revocation.
        let ids: Vec<_> = self
            .links
            .iter()
            .filter(|(_, link)| {
                link.client
                    .as_deref()
                    .is_none_or(|client| strip_browser_prefix(client) == raw_id)
            })
            .map(|(id, _)| id.clone())
            .collect();
        for id in ids {
            self.close(core, &id, r);
        }
        self.persist_revocations(core, r);
    }

    pub(crate) fn claim_send(&mut self, core: &Core, token: Token, now: u64) -> Option<bool> {
        let link = self
            .links
            .values_mut()
            .find(|link| link.sending.as_ref().is_some_and(|s| s.token == token))?;
        if link.expired(now) {
            return Some(false);
        }
        let sending = link.sending.as_mut().unwrap();
        if sending.claimed || sending.guard.as_ref().is_some_and(|g| !g.valid(core, now)) {
            return Some(false);
        }
        sending.claimed = true;
        Some(true)
    }

    pub(crate) fn report_sent(
        &mut self,
        core: &Core,
        token: Token,
        ok: bool,
        now: u64,
        r: &mut Reply,
    ) {
        let Some((id, link)) = self
            .links
            .iter_mut()
            .find(|(_, l)| l.sending.as_ref().is_some_and(|s| s.token == token))
        else {
            return;
        };
        let id = id.clone();
        let send = link.sending.take().unwrap();
        if !ok || !send.claimed || link.expired(now) {
            if !ok && send.claimed && self.issue.is_none() {
                self.issue = Some(AutofillIssue::Connection);
            }
            self.close(core, &id, r);
            return;
        }
        link.send_next(core, &id, r);
    }

    fn authenticated(&self) -> Vec<String> {
        self.links
            .iter()
            .filter(|(_, link)| link.client.is_some())
            .map(|(id, _)| id.clone())
            .collect()
    }

    pub(crate) fn invalidate(&mut self, core: &Core, now: u64, r: &mut Reply) {
        for id in self.authenticated() {
            self.invalidate_link(core, &id, now, r);
        }
    }
    fn invalidate_link(&mut self, core: &Core, id: &str, now: u64, r: &mut Reply) {
        let Some(link) = self.links.get_mut(id) else {
            return;
        };
        let changed = link.protocol.as_ref().is_some_and(|conn| {
            conn.web_bind_id().is_some()
                || conn.web_credential_save_id().is_some()
                || conn.has_web_passkey()
        });
        // Noise sequence numbers cannot skip encrypted queued responses.
        if link
            .sending
            .as_ref()
            .is_some_and(|s| s.guard.is_some() && !s.claimed)
            || link.queue.iter().any(|(_, g)| g.is_some())
        {
            self.close(core, id, r);
            return;
        }
        let step = link
            .protocol
            .as_mut()
            .and_then(|conn| conn.invalidate(self.identity.as_ref().unwrap(), core).ok())
            .map(|packet| Dispatch {
                outbound: vec![packet],
                ..Default::default()
            });
        self.dispatch(core, id, step, now, r);
        if changed {
            r.events.push(crate::Event::WebTotpBindChanged);
            r.events.push(crate::Event::CredentialSaveChanged);
            r.events.push(crate::Event::AutofillChanged);
        }
    }

    pub(crate) fn resume(&mut self, core: &Core, now: u64, r: &mut Reply) {
        self.for_clients(core, now, r, |c, i| c.resume(i, core, now).ok());
    }

    pub(crate) fn cancel_external_unlock(&mut self, core: &Core, now: u64, r: &mut Reply) {
        self.for_clients(core, now, r, |c, i| {
            c.cancel_external_unlock(i, core, now).ok()
        });
    }

    pub(crate) fn claim_copy(&mut self, core: &Core, token: Token, now: u64) -> Option<bool> {
        self.links
            .values_mut()
            .filter_map(|link| link.protocol.as_mut())
            .find_map(|conn| conn.claim_pending_copy(core, token, now))
    }

    pub(crate) fn clipboard_reported(
        &mut self,
        core: &Core,
        token: Token,
        now: u64,
        r: &mut Reply,
    ) {
        self.for_clients(core, now, r, |c, i| {
            c.clipboard_reported(token, i, core, now).ok()
        });
    }

    pub(crate) fn appearance_changed(&mut self, core: &Core, now: u64, r: &mut Reply) {
        self.for_clients(core, now, r, |c, i| {
            c.settings_changed(i, core).ok().map(|frame| Dispatch {
                outbound: frame.into_iter().collect(),
                ..Default::default()
            })
        });
    }

    fn for_clients(
        &mut self,
        core: &Core,
        now: u64,
        r: &mut Reply,
        mut action: impl FnMut(&mut Connection, &Identity) -> Option<Dispatch>,
    ) {
        for id in self.authenticated() {
            let conn = self.links.get_mut(&id).unwrap().protocol.as_mut().unwrap();
            let step = action(conn, self.identity.as_ref().unwrap());
            self.dispatch(core, &id, step, now, r);
        }
    }

    pub(crate) fn wake(&mut self, core: &Core, now: u64, r: &mut Reply) {
        let mut expired = Vec::new();
        for (id, link) in &mut self.links {
            if link.expired(now) {
                expired.push(id.clone());
            } else if let Some(conn) = &mut link.protocol
                && conn.expire_requests(core, now)
            {
                r.events.push(crate::Event::WebTotpBindChanged);
                r.events.push(crate::Event::CredentialSaveChanged);
                r.events.push(crate::Event::AutofillChanged);
            }
        }
        for id in expired {
            self.close(core, &id, r);
        }
        self.schedule(r);
    }

    fn schedule(&self, r: &mut Reply) {
        let deadline = self
            .links
            .values()
            .filter_map(|l| {
                if l.client.is_none() {
                    Some(l.opened.saturating_add(ENROLLMENT_MS))
                } else {
                    l.protocol
                        .as_ref()
                        .and_then(Connection::next_request_deadline)
                }
            })
            .min();
        if let Some(at_ms) = deadline {
            let wake = Effect::WakeAt { at_ms };
            if !r.effects.contains(&wake) {
                r.effects.push(wake);
            }
        }
    }
}
