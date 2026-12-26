//! Create and verify the selected files before publishing a recent record.
use super::{
    AccessPhase, CheckedHeader, Core, CreatedMetadata, Event, OpenError, Reply, State, TokenOwner,
    password_digest,
};
use crate::connections::ConnectionKind;
use crate::diagnostics::{
    DiagnosticEvent, DiagnosticLevel, DiagnosticMeta, DiagnosticOp, DiagnosticOutcome,
    DiagnosticReason, DiagnosticStage, identity_fingerprint, reason_from_open_error,
};
use crate::kdbx::{self, CreateError, GeneratedKeyFile, ReadError};
use keeva_platform::{FileSelection, Outcome, SaveGrant, SystemErrorDetail, Token};
use zeroize::Zeroizing;

mod phases;
mod remote;
#[cfg(test)]
mod tests;

use phases::{
    AdvanceOutcome, StepContext, VerifyVault, discard, discard_unclaimed, discard_vault_grant,
    picker, references, selection,
};
pub(in crate::session) use remote::RemoteCreateDestination;

/// Validation failures for vault creation input before starting KDBX encoding.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CreateValidationError {
    EmptyName,
    EmptyPassword,
    PasswordTooLong,
    PasswordConfirmationMismatch,
}

/// Validate vault creation inputs prior to encoding or opening system pickers.
pub fn validate_create_vault_input(
    name: &str,
    password: &str,
    confirmation: &str,
) -> Result<(), CreateValidationError> {
    if name.trim().is_empty() {
        return Err(CreateValidationError::EmptyName);
    }
    if password.is_empty() {
        return Err(CreateValidationError::EmptyPassword);
    }
    if password.len() > crate::MAX_PASSWORD_BYTES {
        return Err(CreateValidationError::PasswordTooLong);
    }
    if password != confirmation {
        return Err(CreateValidationError::PasswordConfirmationMismatch);
    }
    Ok(())
}

fn normalize_create_destination(destination: CreateDestination) -> CreateDestination {
    match destination {
        CreateDestination::Local => CreateDestination::Local,
        CreateDestination::Remote {
            connection_id,
            folder_path,
        } => CreateDestination::Remote {
            connection_id,
            folder_path: if folder_path.trim().is_empty() {
                "/".to_owned()
            } else {
                folder_path
            },
        },
    }
}

/// Key file strategy during vault creation.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CreateKeyFileMode {
    None,
    Generate,
    Existing,
}

/// The vault destination; generated key files always stay local.
#[derive(Clone, PartialEq, Eq)]
pub enum CreateDestination {
    Local,
    Remote {
        connection_id: String,
        folder_path: String,
    },
}

impl std::fmt::Debug for CreateDestination {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Local => f.write_str("CreateDestination::Local"),
            Self::Remote { .. } => f
                .debug_struct("CreateDestination::Remote")
                .finish_non_exhaustive(),
        }
    }
}

/// The generated key file might outlive a failed vault creation.
#[derive(Debug, PartialEq, Eq)]
pub enum CreatedKeyFileState {
    Saved { display_name: Option<String> },
    Uncertain { display_name: Option<String> },
}

impl CreatedKeyFileState {
    fn saved(display_name: Option<&str>) -> Self {
        Self::Saved {
            display_name: display_name.map(str::to_owned),
        }
    }
}

fn failure(error: OpenError, key_file: Option<CreatedKeyFileState>) -> Event {
    Event::CreateFailed { error, key_file }
}

pub(super) struct PendingCreate {
    pub(super) epoch: u64,
    pub(super) token: Token,
    pub(super) op_id: u64,
    name: String,
    local_initial_dir: Option<String>,
    accepted_grants: Vec<String>,
    remote: Option<RemoteCreateDestination>,
    phase: Phase,
}

struct EncodedVault {
    bytes: Zeroizing<Vec<u8>>,
    digest: Factors,
}

/// 主密码摘要与创建时的 KDF 结果。读回校验复用后者，创建只跑一次 KDF。
struct Factors {
    digest: Zeroizing<[u8; 32]>,
    kdf_key: kdbx::Kdbx4TransformedKey,
}

struct KeyGrant {
    grant: SaveGrant,
    key: GeneratedKeyFile,
}

struct Write {
    grant: String,
    claimed: bool,
}

pub(super) struct PendingCreateKeyPick {
    token: Token,
    epoch: u64,
    phase: CreateKeyPickPhase,
}

enum CreateKeyPickPhase {
    Choosing,
    Reading(FileSelection),
}

pub(super) struct BoundKey {
    pub(super) file: FileSelection,
    pub(super) canonical: Zeroizing<String>,
    pub(super) generated: bool,
}

impl BoundKey {
    pub(super) fn saved(&self) -> Option<CreatedKeyFileState> {
        self.generated
            .then(|| CreatedKeyFileState::saved(self.file.display_name.as_deref()))
    }
}

enum Phase {
    PickKey {
        vault: EncodedVault,
        key: GeneratedKeyFile,
    },
    PickVault {
        vault: EncodedVault,
        key: Option<KeyGrant>,
        existing_key: Option<BoundKey>,
    },
    WriteKey {
        vault: EncodedVault,
        vault_grant: Option<SaveGrant>,
        write: Write,
        key_name: Option<String>,
        canonical: Zeroizing<String>,
    },
    ReadKey {
        vault: EncodedVault,
        vault_grant: Option<SaveGrant>,
        file: keeva_platform::CreatedFile,
        canonical: Zeroizing<String>,
    },
    WriteVault {
        write: Write,
        digest: Factors,
        key: Option<BoundKey>,
    },
    ReadVault {
        file: keeva_platform::CreatedFile,
        digest: Factors,
        key: Option<BoundKey>,
    },
    CheckRemoteVault {
        vault: EncodedVault,
        key: Option<BoundKey>,
    },
    WriteRemoteVault {
        claimed: bool,
        digest: Factors,
        ciphertext_hash: [u8; 32],
        key: Option<BoundKey>,
    },
    ReadRemoteVault {
        source: crate::remote::VaultSource,
        version: Option<crate::remote::RemoteVersion>,
        digest: Factors,
        ciphertext_hash: [u8; 32],
        key: Option<BoundKey>,
    },
    VerifyVault {
        references: Vec<String>,
    },
}

impl Phase {
    fn accepts(&self, outcome: &Outcome) -> bool {
        matches!(
            (self, outcome),
            (
                Self::PickKey { .. } | Self::PickVault { .. },
                Outcome::SaveFilePicked { .. }
            ) | (
                Self::WriteKey {
                    write: Write { claimed: true, .. },
                    ..
                } | Self::WriteVault {
                    write: Write { claimed: true, .. },
                    ..
                },
                Outcome::NewFileWritten { .. }
            ) | (
                Self::ReadKey { .. } | Self::ReadVault { .. },
                Outcome::FileRead { .. }
            )
        )
    }

    fn retains(&self, reference: &str) -> bool {
        match self {
            Self::PickVault { existing_key, .. } => existing_key
                .as_ref()
                .is_some_and(|key| key.file.reference == reference),
            Self::ReadKey { file, .. } => file.reference == reference,
            Self::WriteVault { key, .. }
            | Self::CheckRemoteVault { key, .. }
            | Self::WriteRemoteVault { key, .. }
            | Self::ReadRemoteVault { key, .. } => key
                .as_ref()
                .is_some_and(|key| key.file.reference == reference),
            Self::ReadVault { file, key, .. } => {
                file.reference == reference
                    || key
                        .as_ref()
                        .is_some_and(|key| key.file.reference == reference)
            }
            Self::VerifyVault { references } => references.iter().any(|active| active == reference),
            _ => false,
        }
    }

    fn revoke(self, reply: &mut Reply) -> Vec<String> {
        match self {
            Self::PickVault {
                key: Some(key),
                existing_key,
                ..
            } => {
                discard(key.grant.token, reply);
                return existing_key.into_iter().map(|k| k.file.reference).collect();
            }
            Self::PickVault {
                key: None,
                existing_key: Some(key),
                ..
            } => return vec![key.file.reference],
            Self::WriteKey {
                vault_grant, write, ..
            } => {
                discard_vault_grant(vault_grant, reply);
                discard_unclaimed(write, reply);
            }
            Self::ReadKey {
                vault_grant, file, ..
            } => {
                discard_vault_grant(vault_grant, reply);
                return vec![file.reference];
            }
            Self::WriteVault { write, key, .. } => {
                discard_unclaimed(write, reply);
                return key.into_iter().map(|key| key.file.reference).collect();
            }
            Self::ReadVault { file, key, .. } => return references(&file, key.as_ref()),
            Self::CheckRemoteVault { key, .. }
            | Self::WriteRemoteVault { key, .. }
            | Self::ReadRemoteVault { key, .. } => {
                return key.into_iter().map(|key| key.file.reference).collect();
            }
            // The verifier still owns the references and releases them on return.
            Self::PickKey { .. }
            | Self::PickVault {
                key: None,
                existing_key: None,
                ..
            }
            | Self::VerifyVault { .. } => {}
        }
        Vec::new()
    }
}

impl State {
    fn can_create(&self) -> bool {
        self.access.started
            && !self.access.stopped
            && self.creation.is_none()
            && self.save.pending.is_none()
            && matches!(
                self.phase(),
                AccessPhase::Locked | AccessPhase::Welcome | AccessPhase::Unlocked
            )
    }

    pub(super) fn revoke_create_key_file(&mut self) -> Vec<String> {
        let mut refs = Vec::new();
        if let Some(pick) = self.pending_create_key_pick.take() {
            self.tokens.remove(pick.token);
            if let CreateKeyPickPhase::Reading(file) = pick.phase {
                refs.push(file.reference);
            }
        }
        if let Some(key) = self.pending_create_key_file.take() {
            refs.push(key.file.reference);
        }
        refs
    }

    pub(super) fn creation_retains(&self, reference: &str) -> bool {
        self.creation
            .as_ref()
            .is_some_and(|create| create.phase.retains(reference))
            || self
                .pending_create_key_file
                .as_ref()
                .is_some_and(|key| key.file.reference == reference)
            || self.pending_create_key_pick.as_ref().is_some_and(|pick| {
                matches!(&pick.phase, CreateKeyPickPhase::Reading(file) if file.reference == reference)
            })
    }

    pub(super) fn revoke_creation(&mut self, reply: &mut Reply) -> Vec<String> {
        let Some(create) = self.creation.take() else {
            return Vec::new();
        };
        self.files.receipt_diagnostics.remember(
            create.token,
            DiagnosticOp::CreateVault,
            create.op_id,
            None,
        );
        let retire = match &create.phase {
            Phase::PickKey { .. }
            | Phase::PickVault { .. }
            | Phase::ReadKey { .. }
            | Phase::ReadVault { .. } => true,
            Phase::WriteKey { write, .. } | Phase::WriteVault { write, .. } => {
                if write.claimed {
                    self.files
                        .retired_new_writes
                        .insert(create.token, write.grant.clone());
                    true
                } else {
                    false
                }
            }
            Phase::CheckRemoteVault { .. }
            | Phase::WriteRemoteVault { .. }
            | Phase::ReadRemoteVault { .. }
            | Phase::VerifyVault { .. } => false,
        };
        if retire {
            self.tokens.retire(create.token, TokenOwner::RetiredFile);
        } else {
            self.tokens.remove(create.token);
        }
        self.connections.remote.finish_create_connection();
        create.phase.revoke(reply)
    }

    pub(super) fn claim_creation_effect(&mut self, token: Token) -> bool {
        let Some(create) = self
            .creation
            .as_mut()
            .filter(|create| create.token == token && create.epoch == self.epoch)
        else {
            return false;
        };
        if create
            .remote
            .as_ref()
            .is_some_and(|remote| remote.kind == ConnectionKind::Dropbox)
            && self.connections.dropbox_app_key.is_none()
        {
            return false;
        }
        match &mut create.phase {
            Phase::WriteKey { write, .. } | Phase::WriteVault { write, .. } => {
                !std::mem::replace(&mut write.claimed, true)
            }
            Phase::WriteRemoteVault { claimed, .. } => !std::mem::replace(claimed, true),
            _ => false,
        }
    }

    pub(super) fn prepare_remote_create_write_retry(&mut self, token: Token) -> bool {
        let Some(create) = self
            .creation
            .as_mut()
            .filter(|create| create.token == token && create.epoch == self.epoch)
        else {
            return false;
        };
        if create
            .remote
            .as_ref()
            .is_some_and(|remote| remote.kind == ConnectionKind::Dropbox)
            && self.connections.dropbox_app_key.is_none()
        {
            return false;
        }
        if let Phase::WriteRemoteVault { claimed, .. } = &mut create.phase
            && *claimed
        {
            *claimed = false;
            return true;
        }
        false
    }

    pub(super) fn revoke_disabled_dropbox_creation(
        &mut self,
        ids: &[String],
        reply: &mut Reply,
    ) -> Vec<String> {
        if self
            .creation
            .as_ref()
            .and_then(|create| create.remote.as_ref())
            .is_some_and(|remote| {
                remote.kind == ConnectionKind::Dropbox && ids.contains(&remote.connection_id)
            })
        {
            return self.revoke_creation(reply);
        }
        Vec::new()
    }

    pub(super) fn grant_is_owned(&self, grant: &str) -> bool {
        self.files
            .retired_new_writes
            .values()
            .any(|active| active == grant)
            || self
                .creation
                .as_ref()
                .is_some_and(|create| create.accepted_grants.iter().any(|active| active == grant))
            || self
                .exports
                .pending_diagnostic
                .as_ref()
                .is_some_and(|export| export.uses_grant(grant))
            || self.unlocked.as_ref().is_some_and(|vault| {
                vault.credential_picker.uses_grant(grant)
                    || vault
                        .pending_export
                        .as_ref()
                        .is_some_and(|export| export.uses_grant(grant))
                    || vault
                        .pending_vault_export
                        .as_ref()
                        .is_some_and(|export| export.uses_grant(grant))
            })
    }
}

impl Core {
    /// Encode before asking for destinations. Neither picker creates a file.
    pub fn create_vault(&self, name: &str, password: &str, generate_key_file: bool) -> Reply {
        self.create_vault_at(name, password, generate_key_file, CreateDestination::Local)
    }

    /// Validate creation inputs and normalize remote folder whitespace before creating.
    pub fn create_vault_validated(
        &self,
        name: &str,
        password: &str,
        confirmation: &str,
        generate_key_file: bool,
        destination: CreateDestination,
    ) -> Result<Reply, CreateValidationError> {
        validate_create_vault_input(name, password, confirmation)?;
        let destination = normalize_create_destination(destination);
        Ok(self.create_vault_at(name, password, generate_key_file, destination))
    }

    pub fn pick_create_key_file(&self) -> Reply {
        let mut reply = Reply::default();
        self.with(|state| {
            if !state.access.started || state.access.stopped {
                reply.events.push(Event::CreateKeyFileCancelled);
                return;
            }
            let refs = state.revoke_create_key_file();
            self.release_access_refs(state, refs, &mut reply);
            let token = state.tokens.issue(TokenOwner::CreateKeyFile);
            state.pending_create_key_pick = Some(PendingCreateKeyPick {
                token,
                epoch: state.epoch,
                phase: CreateKeyPickPhase::Choosing,
            });
            reply.effects.push(keeva_platform::Effect::PickOpenFile {
                token,
                extensions: vec!["keyx".into(), "key".into()],
            });
        });
        reply
    }

    pub fn release_create_key_file(&self) -> Reply {
        let mut reply = Reply::default();
        self.with(|state| {
            let refs = state.revoke_create_key_file();
            self.release_access_refs(state, refs, &mut reply);
        });
        reply
    }

    pub(super) fn report_create_key_file(
        &self,
        outcome: Outcome,
        _system_error: Option<SystemErrorDetail>,
    ) -> Reply {
        let mut reply = Reply::default();
        self.with(|state| {
            let token = match &outcome {
                Outcome::OpenFilePicked { token, .. } | Outcome::FileRead { token, .. } => *token,
                _ => return,
            };
            let Some(pick) = state
                .pending_create_key_pick
                .take_if(|p| p.token == token && p.epoch == state.epoch)
            else {
                return;
            };
            state.tokens.remove(token);
            match (pick.phase, outcome) {
                (CreateKeyPickPhase::Choosing, Outcome::OpenFilePicked { result, .. }) => {
                    match result {
                        Ok(Some(file)) => {
                            let next_token = state.tokens.issue(TokenOwner::CreateKeyFile);
                            let reference = file.reference.clone();
                            state.pending_create_key_pick = Some(PendingCreateKeyPick {
                                token: next_token,
                                epoch: state.epoch,
                                phase: CreateKeyPickPhase::Reading(file),
                            });
                            reply.effects.push(keeva_platform::Effect::ReadFile {
                                token: next_token,
                                reference,
                                max_bytes: kdbx::MAX_KEYFILE_BYTES as u64,
                            });
                        }
                        Ok(None) => reply.events.push(Event::CreateKeyFileCancelled),
                        Err(err) => reply.events.push(Event::CreateKeyFileFailed {
                            error: super::file_error(err),
                        }),
                    }
                }
                (CreateKeyPickPhase::Reading(file), Outcome::FileRead { result, .. }) => {
                    match result {
                        Ok(read) => match kdbx::canonical_keyfile(&read.bytes) {
                            Ok(canonical) => {
                                let display_name = file.display_name.clone().unwrap_or_default();
                                let directory = file.directory.clone().unwrap_or_default();
                                let old = state.pending_create_key_file.replace(BoundKey {
                                    file,
                                    canonical,
                                    generated: false,
                                });
                                if let Some(prev) = old {
                                    self.release_access_refs(
                                        state,
                                        vec![prev.file.reference],
                                        &mut reply,
                                    );
                                }
                                reply.events.push(Event::CreateKeyFilePicked {
                                    display_name,
                                    directory,
                                });
                            }
                            Err(err) => {
                                self.release_access_refs(state, vec![file.reference], &mut reply);
                                reply.events.push(Event::CreateKeyFileFailed {
                                    error: OpenError::Read(err),
                                });
                            }
                        },
                        Err(err) => {
                            self.release_access_refs(state, vec![file.reference], &mut reply);
                            reply.events.push(Event::CreateKeyFileFailed {
                                error: super::file_error(err),
                            });
                        }
                    }
                }
                (CreateKeyPickPhase::Reading(file), _) => {
                    self.release_access_refs(state, vec![file.reference], &mut reply);
                    reply.events.push(Event::CreateKeyFileCancelled);
                }
                _ => reply.events.push(Event::CreateKeyFileCancelled),
            }
        });
        reply
    }

    pub fn create_vault_at(
        &self,
        name: &str,
        password: &str,
        generate_key_file: bool,
        destination: CreateDestination,
    ) -> Reply {
        self.create_vault_with_dirs(
            name,
            password,
            if generate_key_file {
                CreateKeyFileMode::Generate
            } else {
                CreateKeyFileMode::None
            },
            destination,
            None,
            None,
        )
    }

    pub fn create_vault_with_dirs(
        &self,
        name: &str,
        password: &str,
        key_file_mode: CreateKeyFileMode,
        destination: CreateDestination,
        local_directory: Option<String>,
        key_file_directory: Option<String>,
    ) -> Reply {
        self.track_access(|| {
            let mut reply = Reply::default();
            let op_id = self.diagnostics.next_op_id();
            let Some(epoch) = self.with(|state| state.can_create().then_some(state.epoch)) else {
                self.diagnostics.record(
                    DiagnosticEvent::new(
                        DiagnosticLevel::WARN,
                        DiagnosticOp::CreateVault,
                        DiagnosticStage::Request,
                        DiagnosticOutcome::Blocked,
                        op_id,
                    )
                    .reason(Some(DiagnosticReason::Busy)),
                );
                reply.events.push(failure(OpenError::Busy, None));
                return reply;
            };
            let remote = match destination {
                CreateDestination::Local => None,
                CreateDestination::Remote {
                    connection_id,
                    folder_path,
                } => {
                    match self.prepare_remote_create_destination(&connection_id, &folder_path, name)
                    {
                        Ok(remote) => Some(remote),
                        Err(error) => {
                            reply
                                .events
                                .push(failure(super::remote::open_error(error), None));
                            return reply;
                        }
                    }
                }
            };
            let local_initial_dir = local_directory
                .as_deref()
                .filter(|d| !d.trim().is_empty())
                .map(str::to_owned)
                .or_else(|| self.effective_local_vault_dir());
            let key_initial_dir = key_file_directory
                .as_deref()
                .filter(|d| !d.trim().is_empty())
                .map(str::to_owned)
                .or_else(|| local_initial_dir.clone());
            if remote.is_none()
                && let Some(dir) = local_directory.as_deref().filter(|d| !d.trim().is_empty())
                && self.validate_local_vault_dir(dir).is_err()
            {
                reply
                    .events
                    .push(failure(OpenError::PermissionDenied, None));
                return reply;
            }
            if key_file_mode == CreateKeyFileMode::Generate
                && let Some(dir) = key_file_directory
                    .as_deref()
                    .filter(|d| !d.trim().is_empty())
                && self.validate_local_vault_dir(dir).is_err()
            {
                reply
                    .events
                    .push(failure(OpenError::PermissionDenied, None));
                return reply;
            }
            let existing_key = if key_file_mode == CreateKeyFileMode::Existing {
                match self.with(|state| state.pending_create_key_file.take()) {
                    Some(key) => Some(key),
                    None => {
                        reply
                            .events
                            .push(failure(OpenError::Read(ReadError::InvalidKeyFile), None));
                        return reply;
                    }
                }
            } else {
                None
            };
            let prepared = (|| {
                let key = (key_file_mode == CreateKeyFileMode::Generate)
                    .then(GeneratedKeyFile::generate)
                    .transpose()?;
                let canonical = key
                    .as_ref()
                    .map(|key| key.canonical.as_str())
                    .or_else(|| existing_key.as_ref().map(|k| k.canonical.as_str()));
                let (bytes, kdf_key) = kdbx::create_with_keyfile(name, password, canonical)?;
                Ok((
                    EncodedVault {
                        bytes: Zeroizing::new(bytes),
                        digest: Factors {
                            digest: password_digest(password),
                            kdf_key,
                        },
                    },
                    key,
                ))
            })();
            self.with(|state| {
                if state.epoch != epoch || state.access.stopped {
                    if let Some(key) = existing_key {
                        self.release_access_refs(state, vec![key.file.reference], &mut reply);
                    }
                    return;
                }
                if !state.can_create() {
                    if let Some(key) = existing_key {
                        self.release_access_refs(state, vec![key.file.reference], &mut reply);
                    }
                    self.diagnostics.record(
                        DiagnosticEvent::new(
                            DiagnosticLevel::WARN,
                            DiagnosticOp::CreateVault,
                            DiagnosticStage::Request,
                            DiagnosticOutcome::Blocked,
                            op_id,
                        )
                        .reason(Some(DiagnosticReason::Busy)),
                    );
                    reply.events.push(failure(OpenError::Busy, None));
                    return;
                }
                if remote
                    .as_ref()
                    .is_some_and(|target| target.kind == ConnectionKind::Dropbox)
                    && state.connections.dropbox_app_key.is_none()
                {
                    if let Some(key) = existing_key {
                        self.release_access_refs(state, vec![key.file.reference], &mut reply);
                    }
                    reply.events.push(failure(OpenError::Io, None));
                    return;
                }
                let (vault, key) = match prepared {
                    Ok(prepared) => prepared,
                    Err(error) => {
                        if let Some(key) = existing_key {
                            self.release_access_refs(state, vec![key.file.reference], &mut reply);
                        }
                        let mapped = match error {
                            CreateError::EmptyPassword => OpenError::EmptyPassword,
                            CreateError::PasswordTooLong => {
                                OpenError::Read(ReadError::PasswordTooLong)
                            }
                            CreateError::Encode => OpenError::Io,
                        };
                        self.diagnostics.record(
                            DiagnosticEvent::new(
                                DiagnosticLevel::ERROR,
                                DiagnosticOp::CreateVault,
                                DiagnosticStage::RustVerify,
                                DiagnosticOutcome::Failed,
                                op_id,
                            )
                            .reason(Some(reason_from_open_error(mapped)))
                            .meta(DiagnosticMeta {
                                has_key_file: Some(key_file_mode != CreateKeyFileMode::None),
                                ..DiagnosticMeta::default()
                            }),
                        );
                        reply.events.push(failure(mapped, None));
                        return;
                    }
                };
                self.diagnostics.record(
                    DiagnosticEvent::new(
                        DiagnosticLevel::INFO,
                        DiagnosticOp::CreateVault,
                        DiagnosticStage::SystemPick,
                        DiagnosticOutcome::Started,
                        op_id,
                    )
                    .meta(DiagnosticMeta {
                        has_key_file: Some(key.is_some() || existing_key.is_some()),
                        ..DiagnosticMeta::default()
                    }),
                );
                let token = state.tokens.issue(TokenOwner::Create);
                let name = name.trim().to_owned();
                if let Some(remote) = &remote {
                    state
                        .connections
                        .remote
                        .begin_create_connection(&remote.connection_id);
                }
                let phase = match key {
                    Some(key) => {
                        reply.effects.push(picker(
                            token,
                            &name,
                            "keyx",
                            key_initial_dir.as_deref(),
                        ));
                        Phase::PickKey { vault, key }
                    }
                    None if remote.is_some() => {
                        match self.write_remote_created_vault(
                            state,
                            token,
                            remote.as_ref().unwrap(),
                            vault,
                            existing_key,
                            &mut reply,
                        ) {
                            Some(phase) => phase,
                            None => {
                                state.tokens.remove(token);
                                state.connections.remote.finish_create_connection();
                                return;
                            }
                        }
                    }
                    None => {
                        reply.effects.push(picker(
                            token,
                            &name,
                            "kdbx",
                            local_initial_dir.as_deref(),
                        ));
                        Phase::PickVault {
                            vault,
                            key: None,
                            existing_key,
                        }
                    }
                };
                state.creation = Some(PendingCreate {
                    epoch,
                    token,
                    op_id,
                    name,
                    local_initial_dir,
                    accepted_grants: Vec::new(),
                    remote,
                    phase,
                });
            });
            reply
        })
    }

    pub(super) fn report_creation(
        &self,
        outcome: Outcome,
        system_error: Option<SystemErrorDetail>,
        now_ms: u64,
    ) -> Reply {
        let mut reply = Reply::default();
        let readback = self.with(|state| {
            let readback = self.advance_creation(state, outcome, system_error, &mut reply);
            if state.creation.is_none() {
                state.connections.remote.finish_create_connection();
            }
            readback
        });
        if let Some((op_id, readback)) = readback {
            let verified = readback.verify();
            let _persist_guard = self.disk_persist_guard();
            let pending_persist = self.with(|state| {
                let Some(create) = state.creation.take_if(|create| {
                    create.token == readback.token
                        && create.epoch == state.epoch
                        && matches!(create.phase, Phase::VerifyVault { .. })
                }) else {
                    self.diagnostics.record(DiagnosticEvent::new(
                        DiagnosticLevel::WARN,
                        DiagnosticOp::CreateVault,
                        DiagnosticStage::LateReceipt,
                        DiagnosticOutcome::Revoked,
                        op_id,
                    ));
                    self.release_access_refs(
                        state,
                        references(&readback.file, readback.key.as_ref()),
                        &mut reply,
                    );
                    return None;
                };
                state.tokens.remove(readback.token);
                state.connections.remote.finish_create_connection();
                let key_file = readback.key.as_ref().and_then(BoundKey::saved);
                match verified {
                    Ok((minor, kdf)) => {
                        let file = crate::remote::SourceSelection::from(selection(
                            &readback.file,
                            &readback.read,
                        ));
                        let fp = readback
                            .read
                            .identity
                            .as_ref()
                            .and_then(identity_fingerprint);
                        state.clear_inspected_remote();
                        let Some(recent) = self.recent() else {
                            state.issue(crate::AccessIssueKind::SaveFailed);
                            self.diagnostics.record(
                                DiagnosticEvent::new(
                                    DiagnosticLevel::ERROR,
                                    DiagnosticOp::CreateVault,
                                    DiagnosticStage::RustVerify,
                                    DiagnosticOutcome::Failed,
                                    op_id,
                                )
                                .reason(Some(DiagnosticReason::RecentSaveFailed)),
                            );
                            reply.events.push(failure(OpenError::Io, key_file));
                            self.release_access_refs(
                                state,
                                references(&readback.file, readback.key.as_ref()),
                                &mut reply,
                            );
                            return None;
                        };
                        let (v, retry_resolved_auth) = Self::build_checked_record(
                            state,
                            recent,
                            super::access::Inspect::Open,
                            &file,
                            None,
                            CheckedHeader {
                                identity: readback.read.identity.clone(),
                                minor,
                                kdf: Some(kdf),
                                created: Some(CreatedMetadata {
                                    name: create.name,
                                    key_file: readback.key.as_ref().map(|key| key.file.clone()),
                                }),
                            },
                            now_ms,
                        );
                        Some((
                            state.epoch,
                            recent,
                            v,
                            retry_resolved_auth,
                            minor,
                            kdf,
                            fp,
                            key_file,
                        ))
                    }
                    Err(error) => {
                        self.diagnostics.record(
                            DiagnosticEvent::new(
                                DiagnosticLevel::ERROR,
                                DiagnosticOp::CreateVault,
                                DiagnosticStage::RustVerify,
                                DiagnosticOutcome::Failed,
                                op_id,
                            )
                            .reason(Some(reason_from_open_error(error))),
                        );
                        reply.events.push(failure(error, key_file));
                        self.release_access_refs(
                            state,
                            references(&readback.file, readback.key.as_ref()),
                            &mut reply,
                        );
                        None
                    }
                }
            });
            if let Some((
                observed_epoch,
                recent,
                v,
                retry_resolved_auth,
                minor,
                kdf,
                fp,
                key_file,
            )) = pending_persist
            {
                let unlocked_active = self.with(|state| state.unlocked.is_some());
                let store_result = recent.insert_entry(v.clone(), !unlocked_active);
                if store_result.is_ok()
                    && v.source.local_reference().is_some()
                    && !v.directory.is_empty()
                {
                    self.record_last_local_vault_dir(&v.directory);
                }
                self.with(|state| {
                    if !state.access.stopped && state.epoch == observed_epoch {
                        match store_result {
                            Ok(released) => {
                                let vault_id = v.id.clone();
                                if state.unlocked.is_none() {
                                    self.commit_checked_record(
                                        state,
                                        super::access::Inspect::Open,
                                        v,
                                        retry_resolved_auth,
                                        None,
                                        released,
                                        &mut reply,
                                    );
                                } else {
                                    self.release_access_refs(state, released, &mut reply);
                                }
                                self.diagnostics.record(
                                    DiagnosticEvent::new(
                                        DiagnosticLevel::INFO,
                                        DiagnosticOp::CreateVault,
                                        DiagnosticStage::RustVerify,
                                        DiagnosticOutcome::Succeeded,
                                        op_id,
                                    )
                                    .vault(Some(vault_id))
                                    .fingerprint(fp)
                                    .meta(DiagnosticMeta {
                                        kdbx_minor: Some(minor),
                                        kdf: Some(kdf),
                                        has_key_file: Some(key_file.is_some()),
                                        ..DiagnosticMeta::default()
                                    }),
                                );
                                reply.events.push(Event::Created);
                            }
                            Err(_) => {
                                state.issue(crate::AccessIssueKind::SaveFailed);
                                self.diagnostics.record(
                                    DiagnosticEvent::new(
                                        DiagnosticLevel::ERROR,
                                        DiagnosticOp::CreateVault,
                                        DiagnosticStage::RustVerify,
                                        DiagnosticOutcome::Failed,
                                        op_id,
                                    )
                                    .reason(Some(DiagnosticReason::RecentSaveFailed)),
                                );
                                reply.events.push(failure(OpenError::Io, key_file));
                            }
                        }
                    } else {
                        self.diagnostics.record(DiagnosticEvent::new(
                            DiagnosticLevel::WARN,
                            DiagnosticOp::CreateVault,
                            DiagnosticStage::LateReceipt,
                            DiagnosticOutcome::Revoked,
                            op_id,
                        ));
                        if let Ok(released) = store_result {
                            self.release_access_refs(state, released, &mut reply);
                        }
                    }
                    self.release_access_refs(
                        state,
                        references(&readback.file, readback.key.as_ref()),
                        &mut reply,
                    );
                });
            }
        }
        reply
    }

    fn advance_creation(
        &self,
        state: &mut State,
        outcome: Outcome,
        system_error: Option<SystemErrorDetail>,
        reply: &mut Reply,
    ) -> Option<(u64, VerifyVault)> {
        let token = match &outcome {
            Outcome::SaveFilePicked { token, .. }
            | Outcome::NewFileWritten { token, .. }
            | Outcome::FileRead { token, .. } => *token,
            _ => return None,
        };
        let Some(mut create) = state.creation.take_if(|create| {
            create.token == token && create.epoch == state.epoch && create.phase.accepts(&outcome)
        }) else {
            self.release_late_file_receipt(state, token, outcome, system_error, reply);
            return None;
        };
        state.tokens.remove(token);
        let op_id = create.op_id;
        if let Outcome::SaveFilePicked {
            result: Ok(Some(grant)),
            ..
        } = &outcome
        {
            create.accepted_grants.push(grant.token.clone());
        }
        let ctx = StepContext {
            op_id,
            name: &create.name,
            remote: create.remote.as_ref(),
            local_initial_dir: create.local_initial_dir.as_deref(),
        };
        let step = match create.phase {
            phase @ (Phase::PickKey { .. } | Phase::PickVault { .. }) => {
                self.advance_creation_pick(state, ctx, phase, outcome, system_error, reply)
            }
            phase @ (Phase::WriteKey { .. } | Phase::ReadKey { .. }) => {
                self.advance_creation_key_io(state, ctx, phase, outcome, system_error, reply)
            }
            phase @ (Phase::WriteVault { .. } | Phase::ReadVault { .. }) => {
                self.advance_creation_vault_io(state, op_id, phase, outcome, system_error, reply)
            }
            Phase::CheckRemoteVault { .. }
            | Phase::WriteRemoteVault { .. }
            | Phase::ReadRemoteVault { .. }
            | Phase::VerifyVault { .. } => {
                unreachable!("creation receipt checked before advancing")
            }
        };
        match step {
            AdvanceOutcome::Continue(next_token, next_phase) => {
                create.token = next_token;
                create.phase = next_phase;
                state.creation = Some(create);
                None
            }
            AdvanceOutcome::Verify(verify) => {
                create.token = verify.token;
                create.phase = Phase::VerifyVault {
                    references: references(&verify.file, verify.key.as_ref()),
                };
                state.creation = Some(create);
                Some((op_id, verify))
            }
            AdvanceOutcome::Done => None,
        }
    }
}
