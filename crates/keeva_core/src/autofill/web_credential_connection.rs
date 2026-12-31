//! Browser credential save & update adapter on an authenticated native connection.
//! Keeps the Chrome/Edge/Firefox Noise wire protocol intact while delegating all validation,
//! offer evaluation, entry collection, and save transaction construction to `credential_save`.
use std::collections::HashMap;
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};

use keepass::db::{EntryId, fields};
use serde::{Deserialize, Serialize};
use zeroize::Zeroizing;

use super::*;
use crate::autofill::credential_save::{
    CredentialCaptureKind, CredentialOffer, CredentialSaveConfirm, CredentialSaveError,
    CredentialSaveMode, CredentialSavePhase, CredentialSaveView, CredentialSource,
    MAX_CREDENTIAL_USERNAME_BYTES, ResolvedSourceTarget, WEB_CREDENTIAL_CAPABILITY,
    collect_credential_entries, default_title_for_url, evaluate_credential_offer,
    resolve_source_target, validate_confirm_target, validate_credential_secrets,
};
use crate::autofill::lookup::is_entry_in_recycle_bin;
use crate::autofill::matching::{MatchLevel, ParsedWebUrl, Target};
use crate::autofill::requests::{
    BoundedPacket, Context, Lifetime, MAX_PLAINTEXT, UnlockLease, nonce, public_summary, valid_id,
};
use crate::autofill::web_totp::Capture as WebTotpCapture;

#[derive(Deserialize)]
#[serde(
    tag = "type",
    rename_all = "camelCase",
    rename_all_fields = "camelCase",
    deny_unknown_fields
)]
enum Input {
    WebCredentialCheck {
        request_id: String,
        context: Context,
        page_url: String,
        kind: CredentialCaptureKind,
        username: String,
        password: Zeroizing<String>,
        #[serde(default)]
        current_password: Option<Zeroizing<String>>,
    },
    WebCredentialBegin {
        request_id: String,
        context: Context,
        page_url: String,
        kind: CredentialCaptureKind,
        username: String,
        password: Zeroizing<String>,
        #[serde(default)]
        current_password: Option<Zeroizing<String>>,
    },
    WebCredentialCommit {
        request_id: String,
        context: Context,
        page_url: String,
        kind: CredentialCaptureKind,
        username: String,
        password: Zeroizing<String>,
        #[serde(default)]
        current_password: Option<Zeroizing<String>>,
        #[serde(default)]
        target_mode: Option<String>,
        #[serde(default)]
        entry_token: Option<String>,
        #[serde(default)]
        title: Option<String>,
    },
    WebCredentialUnlock {
        request_id: String,
        context: Context,
        #[serde(default)]
        open_window: bool,
    },
    WebCredentialCancel {
        request_id: String,
    },
    Unlock {
        request_id: String,
        context: Context,
        #[serde(default)]
        open_window: bool,
    },
    Cancel {
        request_id: String,
    },
}

impl Input {
    fn id(&self) -> &str {
        match self {
            Self::WebCredentialCheck { request_id, .. }
            | Self::WebCredentialBegin { request_id, .. }
            | Self::WebCredentialCommit { request_id, .. }
            | Self::WebCredentialUnlock { request_id, .. }
            | Self::WebCredentialCancel { request_id }
            | Self::Unlock { request_id, .. }
            | Self::Cancel { request_id } => request_id,
        }
    }
}

enum Phase {
    Locked {
        lease: Arc<UnlockLease>,
        activating: bool,
    },
    PendingConfirm,
    Saving,
    Completed {
        entry: String,
        group: String,
        updated: bool,
    },
    Failed(CredentialSaveError),
}

#[derive(Debug, Clone)]
struct DirectCommitOptions {
    target_mode: Option<String>,
    entry_token: Option<String>,
    title: Option<String>,
}

pub(crate) struct OfferTokenStore {
    epoch: u64,
    snapshot: u64,
    library: String,
    entries: HashMap<String, EntryId>,
}

pub(crate) struct CredentialCapture {
    id: String,
    pub(crate) save_id: String,
    context: Context,
    page_url: String,
    kind: CredentialCaptureKind,
    username: String,
    password: Option<Zeroizing<String>>,
    current_password: Option<Zeroizing<String>>,
    password_length: u32,
    epoch: u64,
    snapshot: Option<u64>,
    library: String,
    lifetime: Lifetime,
    direct_commit: Option<DirectCommitOptions>,
    phase: Phase,
    revocation: Arc<AtomicBool>,
}

impl CredentialCapture {
    fn fail(&mut self, error: CredentialSaveError) {
        self.revocation.store(false, Ordering::Release);
        self.phase = Phase::Failed(error);
        self.password = None;
        self.current_password = None;
    }

    fn busy(&self) -> bool {
        !matches!(self.phase, Phase::Completed { .. } | Phase::Failed(_))
    }

    fn visible(&self) -> bool {
        self.direct_commit.is_none()
            && matches!(
                self.phase,
                Phase::PendingConfirm | Phase::Saving | Phase::Completed { .. } | Phase::Failed(_)
            )
    }

    fn source(&self) -> CredentialSource {
        CredentialSource::WebExtension {
            page_url: self.page_url.clone(),
            top_origin: self.context.top_origin.clone(),
            frame_origin: self.context.frame_origin.clone(),
            cross_site_iframe: self.context.target().is_none(),
        }
    }

    fn web_target(context: &Context, page_url: &str) -> Option<Target> {
        WebTotpCapture::web_target(context, page_url)
    }
}

impl Drop for CredentialCapture {
    fn drop(&mut self) {
        self.revocation.store(false, Ordering::Release);
    }
}

fn validate_web_input(
    context: &Context,
    page_url: &str,
    username: &str,
    password: &str,
    current_password: Option<&str>,
) -> Result<Target, CredentialSaveError> {
    let target =
        CredentialCapture::web_target(context, page_url).ok_or(CredentialSaveError::Denied)?;
    validate_credential_secrets(username, password, current_password, None)?;
    Ok(target)
}

fn parse_input(
    input: &[u8],
    owned: Option<&str>,
) -> Option<Result<Input, (String, CredentialSaveError)>> {
    #[derive(Deserialize)]
    struct Header {
        #[serde(rename = "type")]
        kind: String,
        #[serde(rename = "requestId")]
        id: String,
    }
    let header = serde_json::from_slice::<Header>(input).ok()?;
    let web = matches!(
        header.kind.as_str(),
        "webCredentialCheck"
            | "webCredentialBegin"
            | "webCredentialCommit"
            | "webCredentialUnlock"
            | "webCredentialCancel"
    );
    if !(web
        || matches!(header.kind.as_str(), "unlock" | "cancel") && owned == Some(header.id.as_str()))
    {
        return None;
    }
    if !valid_id(&header.id) {
        return Some(Err((String::new(), CredentialSaveError::Denied)));
    }
    Some(
        serde_json::from_slice::<Input>(input)
            .map_err(|_| (header.id, CredentialSaveError::InvalidCredential)),
    )
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct OfferEntry {
    entry_token: String,
    title: String,
    username: String,
    match_level: &'static str,
    same_username: bool,
}

#[derive(Serialize)]
#[serde(
    tag = "type",
    rename_all = "camelCase",
    rename_all_fields = "camelCase"
)]
enum Response<'a> {
    Locked,
    WebCredentialOffer {
        action: &'a str,
        #[serde(skip_serializing_if = "Option::is_none")]
        suggested_title: Option<String>,
        #[serde(skip_serializing_if = "Option::is_none")]
        suggested_entry_token: Option<String>,
        #[serde(skip_serializing_if = "Option::is_none")]
        prefill_title: Option<String>,
        #[serde(skip_serializing_if = "Option::is_none")]
        entries: Option<Vec<OfferEntry>>,
    },
    WebCredentialPending,
    WebCredentialNoop,
    WebCredentialSaved {
        mode: &'a str,
    },
    Error {
        code: &'a str,
    },
}

#[derive(Serialize)]
struct Envelope<'a> {
    #[serde(rename = "requestId")]
    request_id: &'a str,
    #[serde(flatten)]
    response: Response<'a>,
}

enum ConfirmReject {
    Channel,
    FailSave(CredentialSaveError),
    SoftError(CredentialSaveError),
    SaveValidation(crate::session::save::Error),
}

struct CredentialRequest {
    request_id: String,
    context: Context,
    page_url: String,
    kind: CredentialCaptureKind,
    username: String,
    password: Zeroizing<String>,
    current_password: Option<Zeroizing<String>>,
}

fn eligible(
    state: &State,
    capture: &CredentialCapture,
    now: u64,
    saving: bool,
) -> Result<(), CredentialSaveError> {
    if !capture.lifetime.valid(now) {
        return Err(CredentialSaveError::Timeout);
    }
    let open = state.unlocked.as_ref().ok_or(CredentialSaveError::Denied)?;
    if state.access.stopped
        || state.epoch != capture.epoch
        || Some(open.snapshot) != capture.snapshot
        || now >= open.lock_at_ms
        || state.access.target.as_ref().map(|t| t.id.as_str()) != Some(capture.library.as_str())
    {
        return Err(CredentialSaveError::Denied);
    }
    if state.access.target.as_ref().is_some_and(|t| t.read_only) {
        return Err(CredentialSaveError::ReadOnly);
    }
    if open.draft_auth.is_none() {
        return Err(CredentialSaveError::Unavailable);
    }
    if open.drafts.has_draft() {
        return Err(CredentialSaveError::DraftActive);
    }
    if state.active_save_block().is_some() {
        return Err(CredentialSaveError::SaveBlocked);
    }
    if !saving && state.save_in_progress() {
        return Err(CredentialSaveError::Busy);
    }
    Ok(())
}

fn project_credential_phase(
    state: &State,
    capture: &CredentialCapture,
) -> Option<CredentialSavePhase> {
    match &capture.phase {
        Phase::PendingConfirm => Some(CredentialSavePhase::PendingConfirm),
        Phase::Saving => Some(CredentialSavePhase::Saving),
        Phase::Completed {
            entry,
            group,
            updated,
        } => Some(CredentialSavePhase::Completed {
            entry: entry.clone(),
            group: group.clone(),
            updated: *updated,
        }),
        Phase::Failed(CredentialSaveError::ReadbackUncertain) => {
            if state.credential_save_unresolved(&capture.save_id) {
                Some(CredentialSavePhase::ReadbackUncertain)
            } else {
                Some(CredentialSavePhase::Failed {
                    error: CredentialSaveError::ReadbackUncertain,
                })
            }
        }
        Phase::Failed(error) => Some(CredentialSavePhase::Failed {
            error: error.clone(),
        }),
        Phase::Locked { .. } => None,
    }
}

fn validate_web_credential_confirm(
    state: &State,
    capture: &CredentialCapture,
    confirm: &CredentialSaveConfirm,
    now: u64,
) -> Result<(String, crate::session::save::CredentialSaveOperation), ConfirmReject> {
    eligible(state, capture, now, false).map_err(ConfirmReject::FailSave)?;
    let open = state.unlocked.as_ref().expect("eligible open");
    let resolved: ResolvedSourceTarget =
        resolve_source_target(&capture.source()).map_err(|_| ConfirmReject::Channel)?;
    let existing_entry = match &confirm.target {
        crate::CredentialSaveTarget::Existing { entry } => {
            crate::session::workspace::entry_ref(open, entry).ok()
        }
        _ => None,
    };
    let selected = validate_confirm_target(
        &open.database,
        &resolved,
        &confirm.target,
        existing_entry,
        &capture.username,
        confirm.cross_site_confirmed,
    )
    .map_err(|err| match err {
        Ok(cred_err) => ConfirmReject::SoftError(cred_err),
        Err(save_err) => ConfirmReject::SaveValidation(save_err),
    })?;
    let password = capture.password.as_ref().ok_or(ConfirmReject::Channel)?;
    Ok((
        open.workspace.clone(),
        crate::session::save::CredentialSaveOperation {
            save_id: capture.save_id.clone(),
            snapshot: open.snapshot,
            target: selected,
            password: password.clone(),
        },
    ))
}

fn estimate_credential_capacity(id: &str, response: &Response<'_>) -> usize {
    let base = 64usize.saturating_add(id.len().saturating_mul(6));
    let extra = match response {
        Response::Locked | Response::WebCredentialPending | Response::WebCredentialNoop => 0,
        Response::WebCredentialOffer {
            action,
            suggested_title,
            suggested_entry_token,
            prefill_title,
            entries,
        } => {
            let entries_bytes: usize = entries.as_ref().map_or(0, |items| {
                items
                    .iter()
                    .map(|e| {
                        96usize
                            .saturating_add(e.entry_token.len())
                            .saturating_add(e.title.len().saturating_mul(6))
                            .saturating_add(e.username.len().saturating_mul(6))
                    })
                    .sum()
            });
            64usize
                .saturating_add(action.len().saturating_mul(6))
                .saturating_add(
                    suggested_title
                        .as_ref()
                        .map_or(0, |t| t.len().saturating_mul(6)),
                )
                .saturating_add(suggested_entry_token.as_ref().map_or(0, |t| t.len() + 32))
                .saturating_add(
                    prefill_title
                        .as_ref()
                        .map_or(0, |t| t.len().saturating_mul(6)),
                )
                .saturating_add(entries_bytes)
        }
        Response::WebCredentialSaved { mode } => {
            32usize.saturating_add(mode.len().saturating_mul(6))
        }
        Response::Error { code } => 24usize.saturating_add(code.len().saturating_mul(6)),
    };
    base.saturating_add(extra).min(MAX_PLAINTEXT)
}

fn encode_credential_envelope(
    id: &str,
    response: Response<'_>,
) -> Result<Zeroizing<Vec<u8>>, ChannelError> {
    let mut packet = BoundedPacket::with_capacity(estimate_credential_capacity(id, &response));
    serde_json::to_writer(
        &mut packet,
        &Envelope {
            request_id: id,
            response,
        },
    )
    .map_err(|_| ChannelError)?;
    Ok(packet.into_inner())
}

fn validate_direct_new_login(
    target: &Target,
    title: &str,
    username: &str,
    url: &str,
) -> Result<crate::session::save::CredentialSaveTargetOp, CredentialSaveError> {
    let level = ParsedWebUrl::parse(url).and_then(|u| target.classify_parsed(&u));
    if title.trim().is_empty()
        || title.len() > 1024
        || username.len() > MAX_CREDENTIAL_USERNAME_BYTES
        || url.len() > 2048
        || title.chars().any(char::is_control)
        || username.chars().any(char::is_control)
        || url.chars().any(char::is_control)
        || level.is_none()
    {
        return Err(CredentialSaveError::InvalidCredential);
    }
    Ok(crate::session::save::CredentialSaveTargetOp::NewLogin {
        entry_id: EntryId::from_uuid(uuid::Uuid::new_v4()),
        title: title.trim().to_owned(),
        username: username.to_owned(),
        url: url.to_owned(),
    })
}

impl Connection {
    fn web_credential_reply(
        &mut self,
        identity: &Identity,
        state: &mut State,
        dispatch: &mut Dispatch,
        id: &str,
        response: Response<'_>,
        lifetime: Option<Lifetime>,
    ) -> Result<(), ChannelError> {
        let bytes = encode_credential_envelope(id, response)?;
        dispatch.guard = lifetime.map(|l| SendGuard::capture(state, l)).transpose()?;
        if let Some(guard) = &mut dispatch.guard {
            guard.web_revocation = self
                .web_credential
                .as_ref()
                .filter(|c| c.id == id)
                .map(|c| Arc::downgrade(&c.revocation));
        }
        dispatch.outbound.push(self.channel.send(&bytes, identity)?);
        Ok(())
    }

    fn web_credential_error(
        &mut self,
        identity: &Identity,
        state: &mut State,
        dispatch: &mut Dispatch,
        id: &str,
        error: CredentialSaveError,
    ) -> Result<(), ChannelError> {
        self.web_credential_reply(
            identity,
            state,
            dispatch,
            id,
            Response::Error { code: error.code() },
            None,
        )
    }

    fn web_credential_fail(
        &mut self,
        identity: &Identity,
        state: &mut State,
        dispatch: &mut Dispatch,
        id: &str,
        error: CredentialSaveError,
    ) -> Result<(), ChannelError> {
        if let Some(capture) = self.web_credential.as_mut().filter(|c| c.id == id) {
            capture.fail(error.clone());
            dispatch
                .session
                .events
                .push(crate::Event::CredentialSaveChanged);
        }
        self.web_credential_error(identity, state, dispatch, id, error)
    }

    pub(crate) fn web_credential_save_id(&self) -> Option<&str> {
        self.web_credential
            .as_ref()
            .filter(|c| c.visible())
            .map(|c| c.save_id.as_str())
    }

    pub(crate) fn owns_web_credential_save(&self, save_id: &str) -> bool {
        self.web_credential
            .as_ref()
            .is_some_and(|c| c.save_id == save_id)
    }

    pub(crate) fn web_credential_saving(&self) -> Option<&CredentialCapture> {
        self.web_credential
            .as_ref()
            .filter(|c| matches!(c.phase, Phase::Saving))
    }

    pub(crate) fn clear_web_credential(&mut self) {
        self.web_credential_tokens = None;
        if !self
            .web_credential
            .as_ref()
            .is_some_and(|c| matches!(c.phase, Phase::Failed(_)))
        {
            self.web_credential = None;
        }
    }

    pub(crate) fn web_credential_deadline(&self) -> Option<u64> {
        self.web_credential.as_ref().and_then(|c| match &c.phase {
            Phase::Completed { .. } | Phase::Failed(_) => None,
            _ => Some(c.lifetime.wall_end),
        })
    }

    pub(super) fn expire_web_credential(&mut self, state: &State, now: u64) {
        if let Some(capture) = &mut self.web_credential {
            let terminal = matches!(capture.phase, Phase::Completed { .. } | Phase::Failed(_));
            if terminal && !capture.lifetime.valid(now) {
                capture.revocation.store(false, Ordering::Release);
            }
            if (!terminal && !capture.lifetime.valid(now))
                || capture.epoch != state.epoch
                || state
                    .access
                    .target
                    .as_ref()
                    .map(|target| target.id.as_str())
                    != Some(capture.library.as_str())
                || (terminal
                    && state
                        .unlocked
                        .as_ref()
                        .is_none_or(|open| now >= open.lock_at_ms))
                || (!matches!(capture.phase, Phase::Failed(_))
                    && capture.snapshot.is_some()
                    && state.unlocked.as_ref().map(|u| u.snapshot) != capture.snapshot)
            {
                self.web_credential = None;
            }
        }
    }

    pub(in crate::session::autofill_connection) fn receive_web_credential(
        &mut self,
        bytes: &[u8],
        identity: &Identity,
        core: &Core,
        now: u64,
        dispatch: &mut Dispatch,
    ) -> Result<bool, ChannelError> {
        let Some(input) = parse_input(bytes, self.web_credential.as_ref().map(|c| c.id.as_str()))
        else {
            return Ok(false);
        };
        if self.expire_requests(core, now) {
            dispatch
                .session
                .events
                .push(crate::Event::CredentialSaveChanged);
        }
        let input = match input {
            Ok(input) => input,
            Err((id, error)) => {
                if !id.is_empty() {
                    core.with(|s| self.web_credential_fail(identity, s, dispatch, &id, error))?;
                }
                return Ok(true);
            }
        };
        let id = input.id().to_owned();
        if self.channel.capabilities() & WEB_CREDENTIAL_CAPABILITY == 0 {
            core.with(|s| {
                self.web_credential_error(
                    identity,
                    s,
                    dispatch,
                    &id,
                    CredentialSaveError::Unsupported,
                )
            })?;
            return Ok(true);
        }
        core.with(|state| {
            self.dispatch_web_credential_input(core, input, identity, state, dispatch, now)
        })?;
        Ok(true)
    }

    fn dispatch_web_credential_input(
        &mut self,
        core: &Core,
        input: Input,
        identity: &Identity,
        state: &mut State,
        dispatch: &mut Dispatch,
        now: u64,
    ) -> Result<(), ChannelError> {
        match input {
            Input::WebCredentialCheck {
                request_id,
                context,
                page_url,
                kind,
                username,
                password,
                current_password,
            } => self.receive_web_credential_check(
                identity,
                state,
                dispatch,
                CredentialRequest {
                    request_id,
                    context,
                    page_url,
                    kind,
                    username,
                    password,
                    current_password,
                },
            ),
            Input::WebCredentialBegin {
                request_id,
                context,
                page_url,
                kind,
                username,
                password,
                current_password,
            } => self.receive_web_credential_begin(
                identity,
                state,
                dispatch,
                now,
                CredentialRequest {
                    request_id,
                    context,
                    page_url,
                    kind,
                    username,
                    password,
                    current_password,
                },
            ),
            Input::WebCredentialCommit {
                request_id,
                context,
                page_url,
                kind,
                username,
                password,
                current_password,
                target_mode,
                entry_token,
                title,
            } => self.receive_web_credential_commit(
                core,
                identity,
                state,
                dispatch,
                now,
                CredentialRequest {
                    request_id,
                    context,
                    page_url,
                    kind,
                    username,
                    password,
                    current_password,
                },
                DirectCommitOptions {
                    target_mode,
                    entry_token,
                    title,
                },
            ),
            Input::WebCredentialUnlock {
                request_id,
                context,
                open_window,
            }
            | Input::Unlock {
                request_id,
                context,
                open_window,
            } => self.receive_web_credential_unlock(
                core,
                identity,
                state,
                dispatch,
                now,
                &request_id,
                context,
                open_window,
            ),
            Input::WebCredentialCancel { request_id } | Input::Cancel { request_id } => {
                if self
                    .web_credential
                    .as_ref()
                    .is_some_and(|c| c.id == request_id)
                {
                    self.web_credential = None;
                    dispatch
                        .session
                        .events
                        .push(crate::Event::CredentialSaveChanged);
                }
                self.web_credential_error(
                    identity,
                    state,
                    dispatch,
                    &request_id,
                    CredentialSaveError::Cancelled,
                )
            }
        }
    }

    fn receive_web_credential_check(
        &mut self,
        identity: &Identity,
        state: &mut State,
        dispatch: &mut Dispatch,
        req: CredentialRequest,
    ) -> Result<(), ChannelError> {
        let target = match validate_web_input(
            &req.context,
            &req.page_url,
            &req.username,
            &req.password,
            req.current_password.as_deref().map(String::as_str),
        ) {
            Ok(target) => target,
            Err(error) => {
                return self.web_credential_error(
                    identity,
                    state,
                    dispatch,
                    &req.request_id,
                    error,
                );
            }
        };
        let response = match vault_parts(&state.access, state.unlocked.as_ref(), state.epoch) {
            Vault::Locked { .. } => Response::Locked,
            Vault::Unavailable => Response::WebCredentialOffer {
                action: "noop",
                suggested_title: None,
                suggested_entry_token: None,
                prefill_title: None,
                entries: None,
            },
            Vault::Open {
                epoch,
                generation,
                library,
                ..
            } => {
                let library = library.to_owned();
                let read_only = state.access.target.as_ref().is_some_and(|t| t.read_only);
                let writable = state
                    .unlocked
                    .as_ref()
                    .is_some_and(|open| open.draft_auth.is_some());
                if read_only || !writable {
                    Response::WebCredentialOffer {
                        action: "noop",
                        suggested_title: None,
                        suggested_entry_token: None,
                        prefill_title: None,
                        entries: None,
                    }
                } else {
                    let v = vault_parts(&state.access, state.unlocked.as_ref(), state.epoch);
                    let offer_result = if let Some(lookup) =
                        state.system_fill.cache_mut().sync_vault(v)
                        && let Some(open) = state.unlocked.as_ref()
                    {
                        let offer = evaluate_credential_offer(
                            lookup,
                            &open.database,
                            None,
                            Some(&target),
                            req.kind,
                            &req.username,
                            &req.password,
                            req.current_password.as_deref().map(String::as_str),
                            None,
                        );
                        if matches!(offer, CredentialOffer::Noop) {
                            None
                        } else {
                            let mut token_map = HashMap::new();
                            let mut items = Vec::new();
                            let mut suggested_entry_token = None;
                            let trimmed_user = req.username.trim();
                            let has_user = !trimmed_user.is_empty();
                            let suggested_id = match &offer {
                                CredentialOffer::Update { entry_id, .. } => Some(*entry_id),
                                _ => None,
                            };
                            let mut raw_matches = Vec::new();
                            for cached in lookup.entries() {
                                let (Some(cred_level), _) =
                                    crate::autofill::credential_save::classify_entry_urls(
                                        &cached.standard_url,
                                        cached.standard_url_protected,
                                        &cached.extra_system_urls,
                                        None,
                                        Some(&target),
                                    )
                                else {
                                    continue;
                                };
                                let level = match cred_level {
                                    crate::CredentialMatchLevel::Host => MatchLevel::Exact,
                                    crate::CredentialMatchLevel::Site => MatchLevel::Domain,
                                    crate::CredentialMatchLevel::App
                                    | crate::CredentialMatchLevel::Manual => {
                                        continue;
                                    }
                                };
                                let Some(entry) = open.database.entry(cached.entry_id) else {
                                    continue;
                                };
                                let entry_user = public_summary(&entry, fields::USERNAME);
                                let same_username = has_user
                                    && entry_user.trim().eq_ignore_ascii_case(trimmed_user);
                                raw_matches.push((
                                    if level == MatchLevel::Exact { 0u8 } else { 1u8 },
                                    !same_username,
                                    public_summary(&entry, fields::TITLE),
                                    entry_user,
                                    cached.entry_id,
                                    if level == MatchLevel::Exact {
                                        "host"
                                    } else {
                                        "site"
                                    },
                                    same_username,
                                ));
                            }
                            raw_matches.sort_by(|a, b| {
                                a.0.cmp(&b.0)
                                    .then(a.1.cmp(&b.1))
                                    .then(a.2.cmp(&b.2))
                                    .then(a.4.uuid().cmp(&b.4.uuid()))
                            });
                            for (_, _, title, username, entry_id, match_level, same_username) in
                                raw_matches.into_iter().take(8)
                            {
                                let Some(entry_token) = nonce() else {
                                    return Err(ChannelError);
                                };
                                if suggested_id == Some(entry_id) {
                                    suggested_entry_token = Some(entry_token.clone());
                                }
                                token_map.insert(entry_token.clone(), entry_id);
                                items.push(OfferEntry {
                                    entry_token,
                                    title,
                                    username,
                                    match_level,
                                    same_username,
                                });
                            }
                            self.web_credential_tokens = Some(OfferTokenStore {
                                epoch,
                                snapshot: generation,
                                library,
                                entries: token_map,
                            });
                            Some((offer, suggested_entry_token, items))
                        }
                    } else {
                        None
                    };
                    let prefill_title =
                        default_title_for_url(&req.page_url, &req.context.top_origin);
                    match offer_result {
                        None | Some((CredentialOffer::Noop, _, _)) => {
                            Response::WebCredentialOffer {
                                action: "noop",
                                suggested_title: None,
                                suggested_entry_token: None,
                                prefill_title: None,
                                entries: None,
                            }
                        }
                        Some((
                            CredentialOffer::Update {
                                suggested_title, ..
                            },
                            suggested_entry_token,
                            items,
                        )) => Response::WebCredentialOffer {
                            action: "update",
                            suggested_title: Some(suggested_title),
                            suggested_entry_token,
                            prefill_title: Some(prefill_title),
                            entries: (!items.is_empty()).then_some(items),
                        },
                        Some((CredentialOffer::UpdateAmbiguous, _, items)) => {
                            Response::WebCredentialOffer {
                                action: "update",
                                suggested_title: None,
                                suggested_entry_token: None,
                                prefill_title: Some(prefill_title),
                                entries: (!items.is_empty()).then_some(items),
                            }
                        }
                        Some((CredentialOffer::Save, suggested_entry_token, items)) => {
                            Response::WebCredentialOffer {
                                action: "save",
                                suggested_title: None,
                                suggested_entry_token,
                                prefill_title: Some(prefill_title),
                                entries: (!items.is_empty()).then_some(items),
                            }
                        }
                    }
                }
            }
        };
        self.web_credential_reply(identity, state, dispatch, &req.request_id, response, None)
    }

    fn receive_web_credential_begin(
        &mut self,
        identity: &Identity,
        state: &mut State,
        dispatch: &mut Dispatch,
        now: u64,
        req: CredentialRequest,
    ) -> Result<(), ChannelError> {
        if self
            .web_credential
            .as_ref()
            .is_some_and(CredentialCapture::busy)
        {
            return self.web_credential_error(
                identity,
                state,
                dispatch,
                &req.request_id,
                CredentialSaveError::Busy,
            );
        }
        let target = match validate_web_input(
            &req.context,
            &req.page_url,
            &req.username,
            &req.password,
            req.current_password.as_deref().map(String::as_str),
        ) {
            Ok(target) => target,
            Err(error) => {
                return self.web_credential_error(
                    identity,
                    state,
                    dispatch,
                    &req.request_id,
                    error,
                );
            }
        };
        let lifetime = Lifetime::new(now, Arc::clone(&self.clock));
        let Some(save_id) = nonce() else {
            return Err(ChannelError);
        };
        let password_length = req.password.chars().count().min(u32::MAX as usize) as u32;
        match vault(state).0 {
            Vault::Unavailable => self.web_credential_error(
                identity,
                state,
                dispatch,
                &req.request_id,
                CredentialSaveError::Unavailable,
            ),
            Vault::Locked { epoch, library } => {
                let library = library.to_owned();
                let Some(lease) = state.autofill_unlock.claim(epoch, lifetime.clone()) else {
                    return self.web_credential_error(
                        identity,
                        state,
                        dispatch,
                        &req.request_id,
                        CredentialSaveError::Busy,
                    );
                };
                self.web_credential = Some(CredentialCapture {
                    id: req.request_id.clone(),
                    save_id,
                    context: req.context,
                    page_url: req.page_url,
                    kind: req.kind,
                    username: req.username,
                    password: Some(req.password),
                    current_password: req.current_password,
                    password_length,
                    epoch,
                    snapshot: None,
                    library,
                    lifetime: lifetime.clone(),
                    direct_commit: None,
                    phase: Phase::Locked {
                        lease,
                        activating: false,
                    },
                    revocation: Arc::new(AtomicBool::new(true)),
                });
                self.web_credential_reply(
                    identity,
                    state,
                    dispatch,
                    &req.request_id,
                    Response::Locked,
                    Some(lifetime),
                )
            }
            Vault::Open {
                epoch,
                generation,
                library,
                ..
            } => {
                let capture = CredentialCapture {
                    id: req.request_id.clone(),
                    save_id,
                    context: req.context,
                    page_url: req.page_url,
                    kind: req.kind,
                    username: req.username,
                    password: Some(req.password),
                    current_password: req.current_password,
                    password_length,
                    epoch,
                    snapshot: Some(generation),
                    library: library.to_owned(),
                    lifetime: lifetime.clone(),
                    direct_commit: None,
                    phase: Phase::PendingConfirm,
                    revocation: Arc::new(AtomicBool::new(true)),
                };
                if let Err(error) = eligible(state, &capture, now, false) {
                    return self.web_credential_error(
                        identity,
                        state,
                        dispatch,
                        &req.request_id,
                        error,
                    );
                }
                let v = vault_parts(&state.access, state.unlocked.as_ref(), state.epoch);
                let is_noop = if let Some(lookup) = state.system_fill.cache_mut().sync_vault(v)
                    && let Some(open) = state.unlocked.as_ref()
                {
                    matches!(
                        evaluate_credential_offer(
                            lookup,
                            &open.database,
                            None,
                            Some(&target),
                            capture.kind,
                            &capture.username,
                            capture.password.as_deref().map_or("", String::as_str),
                            capture.current_password.as_deref().map(String::as_str),
                            None,
                        ),
                        CredentialOffer::Noop
                    )
                } else {
                    false
                };
                if is_noop {
                    drop(capture);
                    return self.web_credential_reply(
                        identity,
                        state,
                        dispatch,
                        &req.request_id,
                        Response::WebCredentialNoop,
                        None,
                    );
                }
                self.web_credential = Some(capture);
                dispatch.activate_window = true;
                dispatch
                    .session
                    .events
                    .push(crate::Event::CredentialSaveChanged);
                self.web_credential_reply(
                    identity,
                    state,
                    dispatch,
                    &req.request_id,
                    Response::WebCredentialPending,
                    Some(lifetime),
                )
            }
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn receive_web_credential_commit(
        &mut self,
        core: &Core,
        identity: &Identity,
        state: &mut State,
        dispatch: &mut Dispatch,
        now: u64,
        req: CredentialRequest,
        options: DirectCommitOptions,
    ) -> Result<(), ChannelError> {
        if self
            .web_credential
            .as_ref()
            .is_some_and(CredentialCapture::busy)
        {
            return self.web_credential_error(
                identity,
                state,
                dispatch,
                &req.request_id,
                CredentialSaveError::Busy,
            );
        }
        let target = match validate_web_input(
            &req.context,
            &req.page_url,
            &req.username,
            &req.password,
            req.current_password.as_deref().map(String::as_str),
        ) {
            Ok(target) => target,
            Err(error) => {
                return self.web_credential_error(
                    identity,
                    state,
                    dispatch,
                    &req.request_id,
                    error,
                );
            }
        };
        let lifetime = Lifetime::new(now, Arc::clone(&self.clock));
        let Some(save_id) = nonce() else {
            return Err(ChannelError);
        };
        let password_length = req.password.chars().count().min(u32::MAX as usize) as u32;
        match vault(state).0 {
            Vault::Unavailable => self.web_credential_error(
                identity,
                state,
                dispatch,
                &req.request_id,
                CredentialSaveError::Unavailable,
            ),
            Vault::Locked { epoch, library } => {
                let library = library.to_owned();
                let Some(lease) = state.autofill_unlock.claim(epoch, lifetime.clone()) else {
                    return self.web_credential_error(
                        identity,
                        state,
                        dispatch,
                        &req.request_id,
                        CredentialSaveError::Busy,
                    );
                };
                self.web_credential = Some(CredentialCapture {
                    id: req.request_id.clone(),
                    save_id,
                    context: req.context,
                    page_url: req.page_url,
                    kind: req.kind,
                    username: req.username,
                    password: Some(req.password),
                    current_password: req.current_password,
                    password_length,
                    epoch,
                    snapshot: None,
                    library,
                    lifetime: lifetime.clone(),
                    direct_commit: Some(options),
                    phase: Phase::Locked {
                        lease,
                        activating: false,
                    },
                    revocation: Arc::new(AtomicBool::new(true)),
                });
                self.web_credential_reply(
                    identity,
                    state,
                    dispatch,
                    &req.request_id,
                    Response::Locked,
                    Some(lifetime),
                )
            }
            Vault::Open {
                epoch,
                generation,
                library,
                ..
            } => {
                let capture = CredentialCapture {
                    id: req.request_id.clone(),
                    save_id,
                    context: req.context,
                    page_url: req.page_url,
                    kind: req.kind,
                    username: req.username,
                    password: Some(req.password),
                    current_password: req.current_password,
                    password_length,
                    epoch,
                    snapshot: Some(generation),
                    library: library.to_owned(),
                    lifetime,
                    direct_commit: Some(options),
                    phase: Phase::PendingConfirm,
                    revocation: Arc::new(AtomicBool::new(true)),
                };
                self.web_credential = Some(capture);
                self.start_direct_credential_commit(core, identity, state, dispatch, now, &target)
            }
        }
    }

    fn start_direct_credential_commit(
        &mut self,
        core: &Core,
        identity: &Identity,
        state: &mut State,
        dispatch: &mut Dispatch,
        now: u64,
        target: &Target,
    ) -> Result<(), ChannelError> {
        let Some(capture) = self.web_credential.as_ref() else {
            return Ok(());
        };
        let id = capture.id.clone();
        if let Err(error) = eligible(state, capture, now, false) {
            self.web_credential = None;
            return self.web_credential_error(identity, state, dispatch, &id, error);
        }
        let Some(options) = capture.direct_commit.clone() else {
            return Err(ChannelError);
        };
        let Some(password) = capture.password.clone() else {
            return Err(ChannelError);
        };
        let v = vault_parts(&state.access, state.unlocked.as_ref(), state.epoch);
        let Some(lookup) = state.system_fill.cache_mut().sync_vault(v) else {
            self.web_credential = None;
            return self.web_credential_error(
                identity,
                state,
                dispatch,
                &id,
                CredentialSaveError::Unavailable,
            );
        };
        let open = state.unlocked.as_ref().expect("eligible open");
        let resolved_target = match options.target_mode.as_deref() {
            Some("existing") => {
                let entry_id = options
                    .entry_token
                    .as_deref()
                    .and_then(|token| {
                        self.web_credential_tokens.as_ref().and_then(|store| {
                            (store.epoch == state.epoch
                                && store.snapshot == open.snapshot
                                && Some(store.library.as_str())
                                    == state.access.target.as_ref().map(|t| t.id.as_str()))
                            .then(|| store.entries.get(token).copied())
                            .flatten()
                        })
                    })
                    .or_else(|| {
                        match evaluate_credential_offer(
                            lookup,
                            &open.database,
                            None,
                            Some(target),
                            capture.kind,
                            &capture.username,
                            password.as_str(),
                            capture.current_password.as_deref().map(String::as_str),
                            None,
                        ) {
                            CredentialOffer::Update { entry_id, .. } => Some(entry_id),
                            _ => None,
                        }
                    });
                let Some(entry_id) = entry_id else {
                    self.web_credential = None;
                    return self.web_credential_error(
                        identity,
                        state,
                        dispatch,
                        &id,
                        CredentialSaveError::Denied,
                    );
                };
                let Some(found) = open.database.entry(entry_id) else {
                    self.web_credential = None;
                    return self.web_credential_error(
                        identity,
                        state,
                        dispatch,
                        &id,
                        CredentialSaveError::Denied,
                    );
                };
                let (cred_level, _) = crate::autofill::credential_save::classify_entry_ref_urls(
                    &found,
                    None,
                    Some(target),
                );
                let url_ok = matches!(
                    cred_level,
                    Some(crate::CredentialMatchLevel::Host | crate::CredentialMatchLevel::Site)
                );
                if is_entry_in_recycle_bin(&open.database, &found) || !url_ok {
                    self.web_credential = None;
                    return self.web_credential_error(
                        identity,
                        state,
                        dispatch,
                        &id,
                        CredentialSaveError::Denied,
                    );
                }
                let username =
                    (!capture.username.trim().is_empty()).then(|| capture.username.clone());
                crate::session::save::CredentialSaveTargetOp::UpdateExisting { entry_id, username }
            }
            Some("newLogin") => {
                let raw_title = options
                    .title
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(str::to_owned)
                    .unwrap_or_else(|| {
                        default_title_for_url(&capture.page_url, &capture.context.top_origin)
                    });
                match validate_direct_new_login(
                    target,
                    &raw_title,
                    &capture.username,
                    &capture.page_url,
                ) {
                    Ok(valid_target) => valid_target,
                    Err(err) => {
                        self.web_credential = None;
                        return self.web_credential_error(identity, state, dispatch, &id, err);
                    }
                }
            }
            Some(_) => {
                self.web_credential = None;
                return self.web_credential_error(
                    identity,
                    state,
                    dispatch,
                    &id,
                    CredentialSaveError::InvalidCredential,
                );
            }
            None => match evaluate_credential_offer(
                lookup,
                &open.database,
                None,
                Some(target),
                capture.kind,
                &capture.username,
                password.as_str(),
                capture.current_password.as_deref().map(String::as_str),
                None,
            ) {
                CredentialOffer::Noop => {
                    self.web_credential = None;
                    return self.web_credential_reply(
                        identity,
                        state,
                        dispatch,
                        &id,
                        Response::WebCredentialNoop,
                        None,
                    );
                }
                CredentialOffer::Update { entry_id, .. } => {
                    let username =
                        (!capture.username.trim().is_empty()).then(|| capture.username.clone());
                    crate::session::save::CredentialSaveTargetOp::UpdateExisting {
                        entry_id,
                        username,
                    }
                }
                CredentialOffer::UpdateAmbiguous => {
                    self.web_credential = None;
                    return self.web_credential_error(
                        identity,
                        state,
                        dispatch,
                        &id,
                        CredentialSaveError::Denied,
                    );
                }
                CredentialOffer::Save => {
                    let raw_title = options
                        .title
                        .as_deref()
                        .map(str::trim)
                        .filter(|s| !s.is_empty())
                        .map(str::to_owned)
                        .unwrap_or_else(|| {
                            default_title_for_url(&capture.page_url, &capture.context.top_origin)
                        });
                    match validate_direct_new_login(
                        target,
                        &raw_title,
                        &capture.username,
                        &capture.page_url,
                    ) {
                        Ok(valid_target) => valid_target,
                        Err(err) => {
                            self.web_credential = None;
                            return self.web_credential_error(identity, state, dispatch, &id, err);
                        }
                    }
                }
            },
        };
        let session = open.workspace.clone();
        let operation = crate::session::save::CredentialSaveOperation {
            save_id: capture.save_id.clone(),
            snapshot: open.snapshot,
            target: resolved_target,
            password,
        };
        match core.start_credential_save(state, &session, operation) {
            Ok(reply) => {
                self.web_credential.as_mut().expect("checked capture").phase = Phase::Saving;
                dispatch.session.append(reply);
                Ok(())
            }
            Err(_) => {
                self.web_credential = None;
                self.web_credential_error(
                    identity,
                    state,
                    dispatch,
                    &id,
                    CredentialSaveError::SaveFailed,
                )
            }
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn receive_web_credential_unlock(
        &mut self,
        core: &Core,
        identity: &Identity,
        state: &mut State,
        dispatch: &mut Dispatch,
        now: u64,
        request_id: &str,
        context: Context,
        open_window: bool,
    ) -> Result<(), ChannelError> {
        let Some(capture) = self
            .web_credential
            .as_mut()
            .filter(|c| c.id == request_id && c.context == context)
        else {
            return self.web_credential_error(
                identity,
                state,
                dispatch,
                request_id,
                CredentialSaveError::Denied,
            );
        };
        let Phase::Locked { lease, activating } = &mut capture.phase else {
            return self.web_credential_error(
                identity,
                state,
                dispatch,
                request_id,
                CredentialSaveError::Denied,
            );
        };
        if *activating || !lease.valid(now, state.epoch) {
            return self.web_credential_fail(
                identity,
                state,
                dispatch,
                request_id,
                CredentialSaveError::Denied,
            );
        }
        let fresh = Lifetime::new(now, Arc::clone(&self.clock));
        if let Some(renewed) = state
            .autofill_unlock
            .renew(lease, state.epoch, fresh.clone())
        {
            *lease = renewed;
            capture.lifetime = fresh;
        }
        *activating = true;
        if open_window {
            dispatch.activate_window = true;
        } else {
            dispatch.request_unlock = true;
        }
        self.resume_web_credential(core, identity, state, now, dispatch)
    }

    pub(in crate::session::autofill_connection) fn cancel_web_credential_unlock(
        &mut self,
        identity: &Identity,
        state: &mut State,
        now: u64,
        dispatch: &mut Dispatch,
    ) -> Result<(), ChannelError> {
        let Some(capture) = self.web_credential.as_mut() else {
            return Ok(());
        };
        let Phase::Locked { lease, activating } = &mut capture.phase else {
            return Ok(());
        };
        if !*activating {
            return Ok(());
        }
        *activating = false;
        let id = capture.id.clone();
        if !lease.valid(now, state.epoch)
            || state.epoch != capture.epoch
            || state.access.target.as_ref().map(|t| t.id.as_str()) != Some(capture.library.as_str())
        {
            return self.web_credential_fail(
                identity,
                state,
                dispatch,
                &id,
                CredentialSaveError::Denied,
            );
        }
        let lifetime = capture.lifetime.clone();
        self.web_credential_reply(
            identity,
            state,
            dispatch,
            &id,
            Response::Locked,
            Some(lifetime),
        )
    }

    pub(in crate::session::autofill_connection) fn resume_web_credential(
        &mut self,
        core: &Core,
        identity: &Identity,
        state: &mut State,
        now: u64,
        dispatch: &mut Dispatch,
    ) -> Result<(), ChannelError> {
        let Some(capture) = self.web_credential.as_mut() else {
            return Ok(());
        };
        let Phase::Locked {
            lease,
            activating: true,
        } = &capture.phase
        else {
            return Ok(());
        };
        let Some(open) = state.unlocked.as_ref() else {
            return Ok(());
        };
        let id = capture.id.clone();
        if !lease.valid(now, state.epoch)
            || state.epoch != capture.epoch
            || state.access.target.as_ref().map(|t| t.id.as_str()) != Some(capture.library.as_str())
        {
            return self.web_credential_fail(
                identity,
                state,
                dispatch,
                &id,
                CredentialSaveError::Denied,
            );
        }
        capture.snapshot = Some(open.snapshot);
        if let Err(error) = eligible(state, capture, now, false) {
            return self.web_credential_fail(identity, state, dispatch, &id, error);
        }
        let Some(target) = CredentialCapture::web_target(&capture.context, &capture.page_url)
        else {
            return self.web_credential_fail(
                identity,
                state,
                dispatch,
                &id,
                CredentialSaveError::Denied,
            );
        };
        if capture.direct_commit.is_some() {
            capture.phase = Phase::PendingConfirm;
            return self
                .start_direct_credential_commit(core, identity, state, dispatch, now, &target);
        }
        let v = vault_parts(&state.access, state.unlocked.as_ref(), state.epoch);
        let is_noop = if let Some(lookup) = state.system_fill.cache_mut().sync_vault(v)
            && let Some(open) = state.unlocked.as_ref()
        {
            matches!(
                evaluate_credential_offer(
                    lookup,
                    &open.database,
                    None,
                    Some(&target),
                    capture.kind,
                    &capture.username,
                    capture.password.as_deref().map_or("", String::as_str),
                    capture.current_password.as_deref().map(String::as_str),
                    None,
                ),
                CredentialOffer::Noop
            )
        } else {
            false
        };
        if is_noop {
            self.web_credential = None;
            return self.web_credential_reply(
                identity,
                state,
                dispatch,
                &id,
                Response::WebCredentialNoop,
                None,
            );
        }
        let capture = self.web_credential.as_mut().expect("checked capture");
        capture.phase = Phase::PendingConfirm;
        let lifetime = capture.lifetime.clone();
        dispatch.activate_window = true;
        dispatch
            .session
            .events
            .push(crate::Event::CredentialSaveChanged);
        self.web_credential_reply(
            identity,
            state,
            dispatch,
            &id,
            Response::WebCredentialPending,
            Some(lifetime),
        )
    }

    pub(crate) fn web_credential_view(&self, core: &Core, now: i64) -> Option<CredentialSaveView> {
        let wall_now = u64::try_from(now).ok()?;
        let capture = self.web_credential.as_ref().filter(|c| c.visible())?;
        let active = matches!(capture.phase, Phase::PendingConfirm | Phase::Saving);
        core.with(|state| {
            let open = state.unlocked.as_ref()?;
            if wall_now >= open.lock_at_ms || (active && !capture.lifetime.valid(wall_now)) {
                return None;
            }
            if state.epoch != capture.epoch
                || (!matches!(capture.phase, Phase::Failed(_))
                    && capture.snapshot != Some(open.snapshot))
                || state.access.target.as_ref().map(|t| t.id.as_str())
                    != Some(capture.library.as_str())
            {
                return None;
            }
            let resolved = resolve_source_target(&capture.source()).ok()?;
            let v = vault_parts(&state.access, state.unlocked.as_ref(), state.epoch);
            let lookup = state.system_fill.cache_mut().sync_vault(v)?;
            let entries = collect_credential_entries(
                lookup,
                &open.database,
                &open.workspace,
                None,
                resolved.trusted_web.as_ref(),
                &capture.username,
                capture.current_password.as_deref().map(String::as_str),
                resolved.cross_site_iframe,
                true,
            );
            let offer = capture.password.as_deref().map(|pw| {
                evaluate_credential_offer(
                    lookup,
                    &open.database,
                    None,
                    resolved.trusted_web.as_ref(),
                    capture.kind,
                    &capture.username,
                    pw.as_str(),
                    capture.current_password.as_deref().map(String::as_str),
                    None,
                )
            });
            let (mode, suggested_entry) = match offer {
                Some(CredentialOffer::Update { entry_id, .. }) => (
                    CredentialSaveMode::UpdatePassword,
                    Some(format!("{}/{}", open.workspace, entry_id.uuid())),
                ),
                Some(CredentialOffer::UpdateAmbiguous) => {
                    (CredentialSaveMode::UpdatePassword, None)
                }
                _ => (CredentialSaveMode::SaveNew, None),
            };
            let phase = project_credential_phase(state, capture)?;
            let can_save = matches!(capture.phase, Phase::PendingConfirm)
                && eligible(state, capture, wall_now, false).is_ok()
                && capture.password.is_some();
            Some(CredentialSaveView {
                save_id: capture.save_id.clone(),
                request_id: capture.id.clone(),
                session: open.workspace.clone(),
                origin_label: resolved.origin_label,
                top_origin: resolved.top_origin,
                cross_site_iframe: resolved.cross_site_iframe,
                is_android: false,
                mode,
                captured_kind: capture.kind,
                prefill_title: resolved.prefill_title,
                prefill_username: capture.username.clone(),
                prefill_url: resolved.prefill_url,
                password_length: capture.password_length,
                suggested_entry,
                entries,
                phase,
                can_save,
            })
        })
    }

    pub(crate) fn can_save_web_credential(
        &self,
        core: &Core,
        confirm: &CredentialSaveConfirm,
        now: u64,
    ) -> bool {
        let Some(capture) = self
            .web_credential
            .as_ref()
            .filter(|c| c.save_id == confirm.save_id && matches!(c.phase, Phase::PendingConfirm))
        else {
            return false;
        };
        core.with(|state| validate_web_credential_confirm(state, capture, confirm, now).is_ok())
    }

    pub(crate) fn confirm_web_credential(
        &mut self,
        core: &Core,
        confirm: CredentialSaveConfirm,
        identity: &Identity,
        now: u64,
    ) -> Result<Dispatch, ChannelError> {
        self.require_paired(identity)?;
        let mut dispatch = Dispatch::default();
        core.with(|state| -> Result<(), ChannelError> {
            let Some(capture) = self.web_credential.as_ref().filter(|c| {
                c.save_id == confirm.save_id && matches!(c.phase, Phase::PendingConfirm)
            }) else {
                return Ok(());
            };
            let id = capture.id.clone();
            let (session, operation) =
                match validate_web_credential_confirm(state, capture, &confirm, now) {
                    Ok(validated) => validated,
                    Err(ConfirmReject::Channel) => return Err(ChannelError),
                    Err(ConfirmReject::FailSave(error)) => {
                        return self.web_credential_fail(
                            identity,
                            state,
                            &mut dispatch,
                            &id,
                            error,
                        );
                    }
                    Err(ConfirmReject::SoftError(error)) => {
                        return self.web_credential_error(
                            identity,
                            state,
                            &mut dispatch,
                            &id,
                            error,
                        );
                    }
                    Err(ConfirmReject::SaveValidation(issue)) => {
                        dispatch.session.events.push(crate::Event::Save(
                            crate::session::save::Event::Failed(issue),
                        ));
                        return Ok(());
                    }
                };
            match core.start_credential_save(state, &session, operation) {
                Ok(reply) => {
                    self.web_credential.as_mut().expect("checked capture").phase = Phase::Saving;
                    dispatch.session.append(reply);
                    dispatch
                        .session
                        .events
                        .push(crate::Event::CredentialSaveChanged);
                    Ok(())
                }
                Err(_) => self.web_credential_fail(
                    identity,
                    state,
                    &mut dispatch,
                    &id,
                    CredentialSaveError::SaveFailed,
                ),
            }
        })?;
        Ok(dispatch)
    }

    pub(crate) fn cancel_web_credential(
        &mut self,
        core: &Core,
        save_id: &str,
        identity: &Identity,
    ) -> Result<Dispatch, ChannelError> {
        let mut dispatch = Dispatch::default();
        let Some(capture) = self.web_credential.take_if(|c| c.save_id == save_id) else {
            return Ok(dispatch);
        };
        dispatch
            .session
            .events
            .push(crate::Event::CredentialSaveChanged);
        if !capture.busy() {
            return Ok(dispatch);
        }
        core.with(|state| -> Result<(), ChannelError> {
            self.web_credential_error(
                identity,
                state,
                &mut dispatch,
                &capture.id,
                CredentialSaveError::Cancelled,
            )
        })?;
        Ok(dispatch)
    }

    pub(crate) fn finish_web_credential_save(
        &mut self,
        identity: &Identity,
        core: &Core,
        verified: &crate::session::save::VerifiedCredentialSave,
        now: u64,
    ) -> Result<Dispatch, ChannelError> {
        self.require_paired(identity)?;
        self.cancel_pending_copy(core);
        self.requests.clear();
        let mut dispatch = Dispatch::default();
        core.with(|state| -> Result<(), ChannelError> {
            let (id, lifetime) = self.verify_and_complete_credential_save(state, verified, now)?;
            let invalidate = serde_json::to_vec(
                &serde_json::json!({"type":"invalidate", "preserveRequestId":id}),
            )
            .map_err(|_| ChannelError)?;
            dispatch
                .outbound
                .push(self.channel.send(&invalidate, identity)?);
            let mode = if verified.updated {
                "updated"
            } else {
                "created"
            };
            let is_direct = self
                .web_credential
                .as_ref()
                .is_some_and(|c| c.direct_commit.is_some());
            self.web_credential_reply(
                identity,
                state,
                &mut dispatch,
                &id,
                Response::WebCredentialSaved { mode },
                Some(lifetime),
            )?;
            if is_direct {
                self.web_credential_tokens = None;
            } else {
                dispatch
                    .session
                    .events
                    .push(crate::Event::CredentialSaveChanged);
            }
            Ok(())
        })?;
        Ok(dispatch)
    }

    fn verify_and_complete_credential_save(
        &mut self,
        state: &mut State,
        verified: &crate::session::save::VerifiedCredentialSave,
        now: u64,
    ) -> Result<(String, Lifetime), ChannelError> {
        let capture = self
            .web_credential
            .as_mut()
            .filter(|c| c.save_id == verified.save_id && matches!(c.phase, Phase::Saving))
            .ok_or(ChannelError)?;
        let open = state.unlocked.as_ref().ok_or(ChannelError)?;
        if self.channel.capabilities() & WEB_CREDENTIAL_CAPABILITY == 0
            || state.epoch != verified.epoch
            || capture.epoch != verified.epoch
            || capture.snapshot != Some(verified.old_snapshot)
            || open.snapshot != verified.new_snapshot
            || capture.library != verified.library
            || state.access.target.as_ref().map(|t| t.id.as_str())
                != Some(verified.library.as_str())
        {
            return Err(ChannelError);
        }
        capture.snapshot = Some(verified.new_snapshot);
        eligible(state, capture, now, true).map_err(|_| ChannelError)?;
        let entry = open.database.entry(verified.entry_id).ok_or(ChannelError)?;
        if is_entry_in_recycle_bin(&open.database, &entry) {
            return Err(ChannelError);
        }
        let lifetime = capture.lifetime.clone();
        let id = capture.id.clone();
        capture.phase = Phase::Completed {
            entry: verified.entry_ref.clone(),
            group: verified.group_ref.clone(),
            updated: verified.updated,
        };
        capture.password = None;
        capture.current_password = None;
        Ok((id, lifetime))
    }

    pub(crate) fn recover_web_credential_save(
        &mut self,
        identity: &Identity,
        core: &Core,
        verified: &crate::session::save::VerifiedCredentialSave,
        now: u64,
    ) -> bool {
        if self.require_paired(identity).is_err() {
            return false;
        }
        core.with(|state| {
            let Some(open) = state.unlocked.as_ref() else {
                return false;
            };
            let Some(capture) = self.web_credential.as_mut().filter(|capture| {
                capture.save_id == verified.save_id
                    && matches!(
                        capture.phase,
                        Phase::Failed(CredentialSaveError::ReadbackUncertain)
                    )
            }) else {
                return false;
            };
            if state.access.stopped
                || now >= open.lock_at_ms
                || state.epoch != verified.epoch
                || capture.epoch != verified.epoch
                || capture.library != verified.library
                || state
                    .access
                    .target
                    .as_ref()
                    .map(|target| target.id.as_str())
                    != Some(verified.library.as_str())
                || capture.snapshot != Some(verified.old_snapshot)
                || open.snapshot != verified.new_snapshot
            {
                return false;
            }
            capture.snapshot = Some(verified.new_snapshot);
            capture.password = None;
            capture.current_password = None;
            capture.revocation.store(false, Ordering::Release);
            capture.phase = Phase::Completed {
                entry: verified.entry_ref.clone(),
                group: verified.group_ref.clone(),
                updated: verified.updated,
            };
            true
        })
    }

    pub(crate) fn fail_web_credential_save(
        &mut self,
        identity: &Identity,
        core: &Core,
        save_id: &str,
        code: &'static str,
        now: u64,
    ) -> Result<Dispatch, ChannelError> {
        let mut dispatch = Dispatch::default();
        self.require_paired(identity)?;
        let settled = core.with(|state| {
            let Some(open) = state.unlocked.as_ref() else {
                return false;
            };
            let Some(capture) = self.web_credential.as_mut().filter(|capture| {
                capture.save_id == save_id
                    && matches!(
                        capture.phase,
                        Phase::Failed(CredentialSaveError::ReadbackUncertain)
                    )
            }) else {
                return false;
            };
            if state.access.stopped
                || now >= open.lock_at_ms
                || state.epoch != capture.epoch
                || state
                    .access
                    .target
                    .as_ref()
                    .map(|target| target.id.as_str())
                    != Some(capture.library.as_str())
                || capture.snapshot != Some(open.snapshot)
            {
                return false;
            }
            capture.fail(CredentialSaveError::from_code(code));
            true
        });
        if settled {
            dispatch
                .session
                .events
                .push(crate::Event::CredentialSaveChanged);
            return Ok(dispatch);
        }
        let Some(id) = self
            .web_credential
            .as_ref()
            .filter(|c| c.save_id == save_id && matches!(c.phase, Phase::Saving))
            .map(|c| c.id.clone())
        else {
            return Ok(dispatch);
        };
        core.with(|state| -> Result<(), ChannelError> {
            self.web_credential_fail(
                identity,
                state,
                &mut dispatch,
                &id,
                CredentialSaveError::from_code(code),
            )
        })?;
        Ok(dispatch)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};

    #[test]
    fn error_codes_roundtrip_and_match_protocol_table() {
        for &(code, _, _) in crate::autofill::protocol_constants::WEB_CREDENTIAL_ERRORS {
            let parsed = CredentialSaveError::from_code(code);
            assert_eq!(parsed.code(), code);
        }
    }

    #[test]
    fn parse_recognizes_web_credential_and_owned_unlock_cancel() {
        let id = URL_SAFE_NO_PAD.encode([9u8; 16]);
        let invalid = serde_json::to_vec(&serde_json::json!({
            "type": "webCredentialBegin",
            "requestId": id,
            "unexpected": true
        }))
        .unwrap();
        assert!(matches!(
            parse_input(&invalid, None),
            Some(Err((ref got, CredentialSaveError::InvalidCredential))) if got == &id
        ));

        let unowned_cancel = serde_json::to_vec(&serde_json::json!({
            "type": "cancel",
            "requestId": id
        }))
        .unwrap();
        assert!(parse_input(&unowned_cancel, None).is_none());
        assert!(matches!(
            parse_input(&unowned_cancel, Some(&id)),
            Some(Ok(Input::Cancel { request_id })) if request_id == id
        ));

        let bad_id = serde_json::to_vec(&serde_json::json!({
            "type": "webCredentialCheck",
            "requestId": "bad"
        }))
        .unwrap();
        assert!(matches!(
            parse_input(&bad_id, None),
            Some(Err((ref got, CredentialSaveError::Denied))) if got.is_empty()
        ));
    }

    #[test]
    fn max_credential_limits_remain_bounded() {
        assert_eq!(
            crate::autofill::credential_save::MAX_CREDENTIAL_PASSWORD_BYTES,
            4096
        );
        assert_eq!(MAX_CREDENTIAL_USERNAME_BYTES, 2048);
    }

    #[test]
    fn extra_urls_match_on_confirm_for_android_and_web() {
        let mut db = keepass::Database::new();
        let entry_ids: Vec<keepass::db::EntryId>;
        {
            let mut root = db.root_mut();
            let mut e1 = root.add_entry();
            e1.set_unprotected(keepass::db::fields::TITLE, "KP2A");
            e1.set_unprotected(keepass::db::fields::URL, "https://other.example.invalid");
            e1.set_unprotected("KP2A_URL", "androidapp://com.example.bank/login");
            let id1 = e1.id();

            let mut e2 = root.add_entry();
            e2.set_unprotected(keepass::db::fields::TITLE, "KP2A_1");
            e2.set_unprotected(keepass::db::fields::URL, "");
            e2.set_unprotected("KP2A_URL_1", "https://login.example.invalid");
            let id2 = e2.id();

            let mut e3 = root.add_entry();
            e3.set_unprotected(keepass::db::fields::TITLE, "AndroidApp");
            e3.set_unprotected(keepass::db::fields::URL, "https://other.example.invalid");
            e3.set_unprotected("AndroidApp", "androidapp://com.example.bank");
            let id3 = e3.id();

            let mut e4 = root.add_entry();
            e4.set_unprotected(keepass::db::fields::TITLE, "KeepassXC");
            e4.set_unprotected(keepass::db::fields::URL, "https://other.example.invalid");
            e4.custom_data.insert(
                "KeePassXC-Browser Settings".into(),
                keepass::db::CustomDataItem {
                    value: Some(keepass::db::CustomDataValue::String(
                        r#"{"additional_urls":["https://login.example.invalid"]}"#.into(),
                    )),
                    last_modification_time: None,
                },
            );
            let id4 = e4.id();
            entry_ids = vec![id1, id2, id3, id4];
        }

        let app_resolved = crate::autofill::credential_save::resolve_source_target(
            &CredentialSource::AndroidAutofill {
                app_id: "com.example.bank".into(),
                web_domain: None,
                web_scheme: None,
            },
        )
        .unwrap();
        let web_resolved = crate::autofill::credential_save::resolve_source_target(
            &CredentialSource::WebExtension {
                page_url: "https://login.example.invalid/signin".into(),
                top_origin: "https://login.example.invalid".into(),
                frame_origin: "https://login.example.invalid".into(),
                cross_site_iframe: false,
            },
        )
        .unwrap();

        for (id, resolved) in [
            (entry_ids[0], &app_resolved),
            (entry_ids[1], &web_resolved),
            (entry_ids[2], &app_resolved),
            (entry_ids[3], &web_resolved),
        ] {
            let entry = db.entry(id).unwrap();
            let res = crate::autofill::credential_save::validate_confirm_target(
                &db,
                resolved,
                &crate::CredentialSaveTarget::Existing {
                    entry: id.uuid().to_string(),
                },
                Some(entry),
                "alice",
                false,
            );
            assert!(
                res.is_ok(),
                "expected extra URL match to succeed without cross_site_confirmed for {:?}",
                id.uuid()
            );
        }
    }
}
