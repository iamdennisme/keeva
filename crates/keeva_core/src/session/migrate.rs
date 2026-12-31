//! Session orchestration for exporting upgraded KDBX vaults (3.x -> 4.1, 4.0 -> 4.1, and future hops).
use keepass::Database;
use sha2::{Digest, Sha256};
use zeroize::Zeroizing;

use super::access::AuthenticatedRead;
use super::{
    AccessView, Core, CreatedFile, Event, FileIdentity, FileSelection, LockReason, OpenError,
    Reply, State, Token, password_digest, workspace,
};
use crate::kdbx::{
    KdbxVersion, KdfUpgradePolicy, MigrationError, MigrationOptions, MigrationReport,
    VersionCapability, inspect_version, migrate::migrate_with_factors,
};
use crate::recent::RecentVault;
use crate::remote::{SourceMode, VaultSource};

/// Read-only projection of a pending legacy KDBX file detected during file open.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct MigrationOffer {
    pub id: Token,
    pub file_name: Option<String>,
    pub source_version: KdbxVersion,
    pub target_version: KdbxVersion,
    pub source_kdf: Option<crate::KdfKind>,
    pub key_file_name: Option<String>,
    pub suggested_file_name: String,
}

pub(in crate::session) struct PendingMigration {
    pub(in crate::session) id: Token,
    pub(in crate::session) file_name: Option<String>,
    pub(in crate::session) source_identity: Option<FileIdentity>,
    pub(in crate::session) source_version: KdbxVersion,
    pub(in crate::session) target_version: KdbxVersion,
    pub(in crate::session) source_kdf: Option<crate::KdfKind>,
    pub(in crate::session) source_bytes: Zeroizing<Vec<u8>>,
    pub(in crate::session) key_file: Option<FileSelection>,
    pub(in crate::session) key_file_canonical: Option<Zeroizing<String>>,
}

impl PendingMigration {
    pub(in crate::session) fn to_offer(&self) -> MigrationOffer {
        MigrationOffer {
            id: self.id,
            file_name: self.file_name.clone(),
            source_version: self.source_version,
            target_version: self.target_version,
            source_kdf: self.source_kdf,
            key_file_name: self.key_file.as_ref().and_then(|k| k.display_name.clone()),
            suggested_file_name: suggested_migrated_file_name(
                self.file_name.as_deref(),
                None,
                self.target_version,
            ),
        }
    }

    pub(in crate::session) fn key_file_ref(&self) -> Option<String> {
        self.key_file.as_ref().map(|k| k.reference.clone())
    }
}

/// Verified upgraded vault bytes ready to be written to a new file and verified on readback.
pub struct PreparedMigration {
    pub bytes: Zeroizing<Vec<u8>>,
    pub sha256: [u8; 32],
    pub report: MigrationReport,
    pub suggested_file_name: String,
    pub source_identity: Option<FileIdentity>,
    pub database_name: Option<String>,
    pub key_file: Option<FileSelection>,
    pub(crate) digest: Zeroizing<[u8; 32]>,
    pub(crate) key_file_canonical: Option<Zeroizing<String>>,
    pub(crate) kdf_key: crate::kdbx::Kdbx4TransformedKey,
    pending_offer_id: Option<Token>,
}

/// Builds a safe default filename for an upgraded vault export (e.g. `Personal-v4.1.kdbx`).
pub fn suggested_migrated_file_name(
    file_name: Option<&str>,
    database_name: Option<&str>,
    target: KdbxVersion,
) -> String {
    let raw = file_name
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .or_else(|| database_name.map(str::trim).filter(|s| !s.is_empty()))
        .unwrap_or("Vault");
    let stripped =
        if raw.len() > 5 && raw.as_bytes()[raw.len() - 5..].eq_ignore_ascii_case(b".kdbx") {
            &raw[..raw.len() - 5]
        } else {
            raw
        };
    let mut cleaned = String::with_capacity(stripped.len().min(120));
    let mut prev_space = false;
    for ch in stripped.chars() {
        let mapped = if ch.is_control()
            || matches!(ch, '/' | '\\' | ':' | '*' | '?' | '"' | '<' | '>' | '|')
            || ch.is_whitespace()
        {
            ' '
        } else {
            ch
        };
        if mapped == ' ' {
            if !prev_space && !cleaned.is_empty() {
                cleaned.push(' ');
                prev_space = true;
            }
        } else {
            cleaned.push(mapped);
            prev_space = false;
        }
        if cleaned.len() >= 120 {
            break;
        }
    }
    let stem = cleaned.trim_matches(|ch: char| ch == ' ' || ch == '.');
    let stem = if stem.is_empty() { "Vault" } else { stem };
    format!("{stem}-v{target}.kdbx")
}

impl Core {
    /// Stages any local upgradable KDBX file (3.0, 3.1, or 4.0) as the pending migration offer.
    pub fn stage_local_migration_file(
        &self,
        file_name: Option<String>,
        identity: Option<FileIdentity>,
        bytes: Zeroizing<Vec<u8>>,
    ) -> Result<(MigrationOffer, Reply), MigrationError> {
        if bytes.len() > crate::MAX_DATABASE_BYTES {
            return Err(MigrationError::TooLarge);
        }
        let capability = inspect_version(&bytes).map_err(|err| match err {
            crate::ReadError::NotKdbx => MigrationError::NotKdbx,
            crate::ReadError::ResourceLimit => MigrationError::ResourceLimit,
            _ => MigrationError::Corrupted,
        })?;
        let (source_version, target_version, source_kdf) = match capability {
            VersionCapability::MigrateOnly { version, target } => {
                crate::kdbx::preflight_kdbx3(&bytes).map_err(|err| match err {
                    crate::ReadError::ResourceLimit => MigrationError::ResourceLimit,
                    crate::ReadError::NotKdbx => MigrationError::NotKdbx,
                    _ => MigrationError::Corrupted,
                })?;
                (version, target, Some(crate::KdfKind::AesKdf))
            }
            VersionCapability::Native {
                version,
                upgrade_target: Some(target),
            } => {
                let kdf = crate::kdbx::inspect_kdf(&bytes).map_err(|err| match err {
                    crate::ReadError::ResourceLimit => MigrationError::ResourceLimit,
                    crate::ReadError::NotKdbx => MigrationError::NotKdbx,
                    _ => MigrationError::Corrupted,
                })?;
                (version, target, Some(kdf))
            }
            VersionCapability::Native {
                version,
                upgrade_target: None,
            } => {
                return Err(MigrationError::AlreadyAtOrAboveTarget {
                    current: version,
                    target: KdbxVersion::LATEST,
                });
            }
            VersionCapability::TooOld(_) | VersionCapability::TooNew(_) => {
                return Err(MigrationError::UnsupportedSource(capability));
            }
        };
        let mut reply = Reply::default();
        let offer = self.with(|state| {
            self.clear_pending_migration_in(state, &mut reply);
            let id = state.token();
            let pending = PendingMigration {
                id,
                file_name,
                source_identity: identity,
                source_version,
                target_version,
                source_kdf,
                source_bytes: bytes,
                key_file: None,
                key_file_canonical: None,
            };
            let offer = pending.to_offer();
            state.access.pending_migration = Some(pending);
            reply.events.push(Event::AccessChanged);
            offer
        });
        Ok((offer, reply))
    }

    /// Attach and validate a keyfile for the pending legacy KDBX migration offer.
    pub fn set_pending_migration_key_file(
        &self,
        offer_id: Token,
        selection: FileSelection,
        raw_bytes: &[u8],
    ) -> Result<Reply, MigrationError> {
        let canonical = crate::kdbx::canonical_keyfile(raw_bytes)
            .map_err(|_| MigrationError::InvalidKeyFile)?;
        let mut reply = Reply::default();
        self.with(|state| {
            let Some(pending) = state
                .access
                .pending_migration
                .as_mut()
                .filter(|p| p.id == offer_id)
            else {
                self.release_access_refs(state, vec![selection.reference], &mut reply);
                return Err(MigrationError::Corrupted);
            };
            let old = pending.key_file.replace(selection);
            pending.key_file_canonical = Some(canonical);
            if let Some(prev) = old
                && pending
                    .key_file
                    .as_ref()
                    .is_none_or(|cur| cur.reference != prev.reference)
            {
                self.release_access_refs(state, vec![prev.reference], &mut reply);
            }
            reply.events.push(Event::AccessChanged);
            Ok(())
        })?;
        Ok(reply)
    }

    /// Clear any attached keyfile on the pending legacy KDBX migration offer.
    pub fn clear_pending_migration_key_file(&self, offer_id: Token) -> Reply {
        let mut reply = Reply::default();
        self.with(|state| {
            if let Some(pending) = state
                .access
                .pending_migration
                .as_mut()
                .filter(|p| p.id == offer_id)
            {
                pending.key_file_canonical = None;
                if let Some(old) = pending.key_file.take() {
                    self.release_access_refs(state, vec![old.reference], &mut reply);
                }
                reply.events.push(Event::AccessChanged);
            }
        });
        reply
    }

    /// Dismiss the pending legacy KDBX migration offer and wipe its buffered bytes.
    pub fn cancel_pending_migration(&self) -> Reply {
        let mut reply = Reply::default();
        self.with(|state| {
            self.clear_pending_migration_in(state, &mut reply);
        });
        reply
    }

    pub(in crate::session) fn clear_pending_migration_in(
        &self,
        state: &mut State,
        reply: &mut Reply,
    ) {
        if let Some(pending) = state.access.pending_migration.take() {
            if let Some(key_ref) = pending.key_file_ref() {
                self.release_access_refs(state, vec![key_ref], reply);
            }
            reply.events.push(Event::AccessChanged);
        }
    }

    /// Decrypts, audits, migrates, and roundtrip-verifies the pending legacy KDBX offer off-lock.
    pub fn prepare_pending_migration(
        &self,
        offer_id: Token,
        password: &str,
        kdf_policy: KdfUpgradePolicy,
    ) -> Result<PreparedMigration, MigrationError> {
        if password.len() > crate::MAX_PASSWORD_BYTES {
            return Err(MigrationError::PasswordTooLong);
        }
        let digest = password_digest(password);
        let snapshot = self.with(|state| {
            let pending = state
                .access
                .pending_migration
                .as_ref()
                .filter(|p| p.id == offer_id)
                .ok_or(MigrationError::Corrupted)?;
            Ok((
                pending.source_bytes.clone(),
                pending.file_name.clone(),
                pending.source_identity.clone(),
                pending.target_version,
                pending.key_file.clone(),
                pending.key_file_canonical.clone(),
            ))
        })?;
        let (source_bytes, file_name, source_identity, target, key_file, key_file_canonical) =
            snapshot;
        let options = MigrationOptions { target, kdf_policy };
        let migrated = migrate_with_factors(
            &source_bytes,
            &digest,
            key_file_canonical.as_deref().map(String::as_str),
            None,
            &options,
        )?;
        let sha256: [u8; 32] = Sha256::digest(&migrated.bytes).into();
        let database_name = extract_database_name(
            &migrated.bytes,
            &digest,
            key_file_canonical.as_deref().map(String::as_str),
            &migrated.kdf_key,
        );
        let suggested_file_name =
            suggested_migrated_file_name(file_name.as_deref(), database_name.as_deref(), target);
        Ok(PreparedMigration {
            bytes: migrated.bytes,
            sha256,
            report: migrated.report,
            suggested_file_name,
            source_identity,
            database_name,
            key_file,
            digest,
            key_file_canonical,
            kdf_key: migrated.kdf_key,
            pending_offer_id: Some(offer_id),
        })
    }

    /// Certifies, migrates, and roundtrip-verifies the currently unlocked older vault (e.g. 4.0 -> 4.1) off-lock.
    pub fn prepare_workspace_migration(
        &self,
        session: &str,
        kdf_policy: KdfUpgradePolicy,
    ) -> Result<PreparedMigration, MigrationError> {
        let snapshot = self.with(|state| {
            let vault =
                workspace::unlocked(state, session).map_err(|_| MigrationError::Corrupted)?;
            let capability = crate::classify_version(&vault.database.config.version);
            let target = capability.upgrade_target().ok_or_else(|| {
                let current = capability.source_version().unwrap_or(KdbxVersion::LATEST);
                MigrationError::AlreadyAtOrAboveTarget {
                    current,
                    target: KdbxVersion::LATEST,
                }
            })?;
            let raw = vault
                .raw_ciphertext
                .as_ref()
                .ok_or(MigrationError::Corrupted)?
                .clone();
            let target_meta = state.access.target.as_ref();
            let file_name = target_meta.and_then(|v| v.file_name.clone());
            let source_identity = target_meta.and_then(|v| v.identity.clone());
            let key_file = target_meta.and_then(|v| v.key_file.clone());
            let database_name = vault.database.meta.database_name.clone();
            let cached_kdf = vault.draft_auth.as_ref().and_then(|a| a.kdf_key().cloned());
            Ok((
                raw,
                vault.digest.clone(),
                vault.key_file.clone(),
                cached_kdf,
                file_name,
                source_identity,
                database_name,
                key_file,
                target,
            ))
        })?;
        let (
            raw,
            digest,
            key_file_canonical,
            cached_kdf,
            file_name,
            source_identity,
            database_name,
            key_file,
            target,
        ) = snapshot;
        let options = MigrationOptions { target, kdf_policy };
        let migrated = migrate_with_factors(
            &raw,
            &digest,
            key_file_canonical.as_deref().map(String::as_str),
            cached_kdf.as_ref(),
            &options,
        )?;
        let sha256: [u8; 32] = Sha256::digest(&migrated.bytes).into();
        let suggested_file_name =
            suggested_migrated_file_name(file_name.as_deref(), database_name.as_deref(), target);
        Ok(PreparedMigration {
            bytes: migrated.bytes,
            sha256,
            report: migrated.report,
            suggested_file_name,
            source_identity,
            database_name,
            key_file,
            digest,
            key_file_canonical,
            kdf_key: migrated.kdf_key,
            pending_offer_id: None,
        })
    }

    /// Rejects overwriting the exact same source file when exporting an upgraded vault.
    pub fn check_migration_destination_not_source(
        &self,
        prepared: &PreparedMigration,
        destination_identity: Option<&FileIdentity>,
    ) -> Result<(), MigrationError> {
        if let (Some(src), Some(dst)) = (&prepared.source_identity, destination_identity)
            && src == dst
        {
            return Err(MigrationError::Encode);
        }
        Ok(())
    }

    /// Verifies that the written file read back from storage matches the migrated SHA-256 and version.
    pub fn verify_migrated_export_readback(
        &self,
        prepared: &PreparedMigration,
        readback_bytes: &[u8],
    ) -> Result<(), MigrationError> {
        let observed: [u8; 32] = Sha256::digest(readback_bytes).into();
        if observed != prepared.sha256 {
            return Err(MigrationError::Verification);
        }
        match inspect_version(readback_bytes) {
            Ok(VersionCapability::Native { version, .. }) if version == prepared.report.to => {
                Ok(())
            }
            _ => Err(MigrationError::Verification),
        }
    }

    /// Registers a verified local migrated vault in RecentVaults and optionally unlocks it directly.
    pub fn commit_migrated_local_vault(
        &self,
        created: CreatedFile,
        prepared: PreparedMigration,
        open_after_export: bool,
        now_ms: u64,
    ) -> Result<Reply, OpenError> {
        let _persist_guard = self.disk_persist_guard();
        let target_dir = created.directory.clone().unwrap_or_default();
        if !target_dir.is_empty() {
            self.record_last_local_vault_dir(&target_dir);
        }

        let record = RecentVault {
            id: crate::recent::new_vault_id(),
            identity: created.identity.clone(),
            key_file: prepared.key_file.clone(),
            source: VaultSource::Local {
                reference: created.reference.clone(),
            },
            remote_version: None,
            display_name: prepared.database_name.clone(),
            file_name: created.display_name.clone(),
            directory: target_dir,
            kdbx_minor: Some(prepared.report.to.minor),
            kdf: Some(prepared.report.kdf_after),
            unavailable_reason: None,
            last_opened_ms: Some(now_ms),
            read_only: false,
            quick_unlock: None,
        };

        let unlocked_db: Option<Database> = if open_after_export {
            let (db, _) = crate::kdbx::read_with_canonical_factors_cached(
                &prepared.bytes,
                &prepared.digest,
                prepared.key_file_canonical.as_deref().map(String::as_str),
                Some(&prepared.kdf_key),
            )
            .map_err(OpenError::Read)?;
            Some(db)
        } else {
            None
        };

        let released = self
            .recent()
            .and_then(|r| r.store_entry(record.clone(), open_after_export).ok());

        let mut reply = Reply::default();
        let before: AccessView = self.with(|s| self.project_access(s));
        self.with(|s| {
            if let Some(offer_id) = prepared.pending_offer_id
                && s.access
                    .pending_migration
                    .as_ref()
                    .is_some_and(|p| p.id == offer_id)
            {
                // Keep the key_file ref alive if it was transferred into the new RecentVault.
                let transferred_ref = record.key_file.as_ref().map(|k| k.reference.clone());
                if let Some(pending) = s.access.pending_migration.take()
                    && let Some(old_ref) = pending.key_file_ref()
                    && transferred_ref.as_deref() != Some(old_ref.as_str())
                {
                    self.release_access_refs(s, vec![old_ref], &mut reply);
                }
            }
            if let Some(released_refs) = released {
                self.release_access_refs(s, released_refs, &mut reply);
            } else {
                reply.events.push(Event::RecentSaveFailed);
            }
            if let Some(database) = unlocked_db {
                if s.unlocked.is_some() {
                    self.lock_state(s, &mut reply, LockReason::Switched);
                }
                self.select(s, record.clone(), &mut reply);
                let workspace_id = format!("ws-{}", s.token());
                let snapshot = s.token();
                let browse_index =
                    workspace::BrowseIndex::build(snapshot, &workspace_id, &database);
                let settings = self.settings();
                let initial_scope = match settings.unlock_landing {
                    crate::UnlockLanding::All => workspace::Scope::All,
                    crate::UnlockLanding::Totp => workspace::Scope::Totp,
                    crate::UnlockLanding::LastSection => match settings.last_stable_section {
                        crate::StableSection::All => workspace::Scope::All,
                        crate::StableSection::Favorites => workspace::Scope::Favorites,
                        crate::StableSection::Totp => workspace::Scope::Totp,
                    },
                };
                let draft_auth = created.identity.and_then(|identity| {
                    super::draft::Authenticated::new(
                        identity,
                        None,
                        &prepared.bytes,
                        &prepared.digest,
                        prepared.key_file_canonical.as_deref().map(String::as_str),
                    )
                    .map(|auth| auth.with_kdf_key(Some(prepared.kdf_key)))
                });
                let auth_read = AuthenticatedRead {
                    ciphertext: prepared.bytes,
                    database: Box::new(database),
                    digest: prepared.digest,
                    key_file: prepared.key_file_canonical,
                    quick: false,
                    draft_auth,
                    writable: Some(true),
                    remote_version: None,
                    mode: SourceMode::Online,
                };
                let mut live = Self::build_unlocked_session(
                    s,
                    auth_read,
                    workspace_id,
                    snapshot,
                    browse_index,
                    initial_scope,
                    now_ms,
                );
                live.remember_history_limits();
                s.unlocked = Some(live);
                s.quick.auto_unlock.on_unlocked();
                s.access.issue = None;
                reply.events.push(Event::Unlocked);
                self.sync_autotype_hotkey(s, &mut reply);
                reply.effects.extend(s.wake());
            } else if s.unlocked.is_none() {
                self.select(s, record, &mut reply);
            }
            if before != self.project_access(s) && !reply.events.contains(&Event::Unlocked) {
                reply.events.push(Event::AccessChanged);
            }
        });
        Ok(reply)
    }
}

fn extract_database_name(
    bytes: &[u8],
    digest: &[u8; 32],
    canonical_keyfile: Option<&str>,
    kdf_key: &crate::kdbx::Kdbx4TransformedKey,
) -> Option<String> {
    crate::kdbx::read_with_canonical_factors_cached(bytes, digest, canonical_keyfile, Some(kdf_key))
        .ok()
        .and_then(|(db, _)| {
            db.meta
                .database_name
                .map(|n| n.trim().to_owned())
                .filter(|n| !n.is_empty())
        })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{AccessIntent, AccessPhase, Core, Effect, FileRead, Outcome};
    use keepass::{
        Database, DatabaseKey,
        config::{DatabaseVersion, KdfConfig},
        db::fields,
    };
    use keeva_platform::MemoryAppStorage;
    use std::sync::Arc;

    const PW: &str = "synthetic-session-migrate-pw";

    fn build_kdbx40_bytes() -> Vec<u8> {
        let mut db = Database::new();
        db.config.version = DatabaseVersion::KDB4(0);
        db.config.kdf_config = KdfConfig::Aes { rounds: 10 };
        db.meta.database_name = Some("Vault 4.0".to_owned());
        {
            let mut root = db.root_mut();
            let mut entry = root.add_entry();
            entry.set_unprotected(fields::TITLE, "Synthetic 4.0 Entry");
            entry.set_protected(fields::PASSWORD, "synthetic-40-secret");
        }
        let mut out = Vec::new();
        db.save(&mut out, DatabaseKey::new().with_password(PW))
            .unwrap();
        out
    }

    #[test]
    fn suggested_migrated_file_name_sanitizes_and_appends_target_version() {
        assert_eq!(
            suggested_migrated_file_name(Some("Personal.kdbx"), None, KdbxVersion::V4_1),
            "Personal-v4.1.kdbx"
        );
        assert_eq!(
            suggested_migrated_file_name(Some("Work/Prod:Old.KDBX"), None, KdbxVersion::V4_1),
            "Work Prod Old-v4.1.kdbx"
        );
        assert_eq!(
            suggested_migrated_file_name(None, Some("My Vault"), KdbxVersion::new(4, 2)),
            "My Vault-v4.2.kdbx"
        );
    }

    #[test]
    fn opening_kdbx31_file_exposes_pending_migration_offer_and_can_cancel_or_keyfile() {
        let core = Core::new();
        let storage = Arc::new(MemoryAppStorage::new());
        let _ = core.start(storage);

        // Minimal syntactically valid KDBX 3.1 header (passes preflight_kdbx3, no KDF run during inspect).
        let mut raw31 = vec![
            0x03, 0xd9, 0xa2, 0x9a, 0x67, 0xfb, 0x4b, 0xb5, 0x01, 0x00, 0x03, 0x00,
        ];
        let push_tlv = |out: &mut Vec<u8>, kind: u8, val: &[u8]| {
            out.push(kind);
            out.extend_from_slice(&(val.len() as u16).to_le_bytes());
            out.extend_from_slice(val);
        };
        push_tlv(
            &mut raw31,
            2,
            &[
                0x31, 0xc1, 0xf2, 0xe6, 0xbf, 0x71, 0x43, 0x50, 0xbe, 0x58, 0x05, 0x21, 0x6a, 0xfc,
                0x5a, 0xff,
            ],
        );
        push_tlv(&mut raw31, 3, &1u32.to_le_bytes());
        push_tlv(&mut raw31, 4, &[1u8; 32]);
        push_tlv(&mut raw31, 5, &[2u8; 32]);
        push_tlv(&mut raw31, 6, &10u64.to_le_bytes());
        push_tlv(&mut raw31, 7, &[3u8; 16]);
        push_tlv(&mut raw31, 8, &[4u8; 32]);
        push_tlv(&mut raw31, 9, &[5u8; 32]);
        push_tlv(&mut raw31, 10, &2u32.to_le_bytes());
        push_tlv(&mut raw31, 0, &[0x0d, 0x0a, 0x0d, 0x0a]);
        raw31.extend_from_slice(&[0u8; 64]);

        let open_reply = core
            .submit_access_intent_at(AccessIntent::OpenFile, 1_000)
            .unwrap();
        let pick_token = match open_reply.effects.as_slice() {
            [Effect::PickOpenFile { token, .. }] => *token,
            other => panic!("expected PickOpenFile, got {other:?}"),
        };
        let picked = core.report(
            Outcome::OpenFilePicked {
                token: pick_token,
                result: Ok(Some(FileSelection {
                    reference: "local-v31".into(),
                    display_name: Some("legacy31.kdbx".into()),
                    directory: Some("/synthetic".into()),
                    writable: Some(true),
                })),
            },
            1_050,
        );
        let read_token = match picked.effects.as_slice() {
            [Effect::ReadFile { token, .. }] => *token,
            other => panic!("expected ReadFile, got {other:?}"),
        };
        let _ = core.report(
            Outcome::FileRead {
                token: read_token,
                result: Ok(FileRead {
                    bytes: Zeroizing::new(raw31),
                    identity: Some(FileIdentity {
                        scope: "local".into(),
                        value: "id-v31".into(),
                    }),
                    writable: Some(true),
                }),
            },
            1_100,
        );

        let view = core.access_view();
        assert!(view.issue.is_none());
        let offer = view
            .pending_migration
            .expect("expected pending migration offer");
        assert_eq!(offer.source_version, KdbxVersion::V3_1);
        assert_eq!(offer.target_version, KdbxVersion::V4_1);
        assert_eq!(offer.suggested_file_name, "legacy31-v4.1.kdbx");
        assert_eq!(offer.key_file_name, None);

        // Attach and clear keyfile.
        let kf_reply = core
            .set_pending_migration_key_file(
                offer.id,
                FileSelection {
                    reference: "kf-ref".into(),
                    display_name: Some("vault.keyx".into()),
                    directory: Some("/synthetic".into()),
                    writable: Some(false),
                },
                &[0x42; 32],
            )
            .expect("attach keyfile");
        assert!(kf_reply.events.contains(&Event::AccessChanged));
        assert_eq!(
            core.access_view()
                .pending_migration
                .unwrap()
                .key_file_name
                .as_deref(),
            Some("vault.keyx")
        );
        let clear_reply = core.clear_pending_migration_key_file(offer.id);
        assert!(clear_reply.effects.contains(&Effect::ReleaseReference {
            reference: "kf-ref".into()
        }));
        assert_eq!(
            core.access_view().pending_migration.unwrap().key_file_name,
            None
        );

        // Cancel clears the offer.
        let _ = core.cancel_pending_migration();
        assert!(core.access_view().pending_migration.is_none());
    }

    #[test]
    fn unlocked_kdbx40_reports_upgrade_target_and_commits_migrated_41_vault() {
        let core = Core::new();
        let storage = Arc::new(MemoryAppStorage::new());
        let _ = core.start(storage);

        let raw40 = build_kdbx40_bytes();
        let open_reply = core
            .submit_access_intent_at(AccessIntent::OpenFile, 1_000)
            .unwrap();
        let pick_token = match open_reply.effects.as_slice() {
            [Effect::PickOpenFile { token, .. }] => *token,
            other => panic!("expected PickOpenFile, got {other:?}"),
        };
        let selection = FileSelection {
            reference: "local-v40".into(),
            display_name: Some("legacy40.kdbx".into()),
            directory: Some("/synthetic".into()),
            writable: Some(true),
        };
        let picked_reply = core.report(
            Outcome::OpenFilePicked {
                token: pick_token,
                result: Ok(Some(selection)),
            },
            1_000,
        );
        let read_token = match picked_reply.effects.as_slice() {
            [Effect::ReadFile { token, .. }] => *token,
            other => panic!("expected ReadFile, got {other:?}"),
        };
        let _ = core.report(
            Outcome::FileRead {
                token: read_token,
                result: Ok(FileRead {
                    bytes: Zeroizing::new(raw40.clone()),
                    identity: Some(FileIdentity {
                        scope: "local".into(),
                        value: "id-v40".into(),
                    }),
                    writable: Some(true),
                }),
            },
            1_100,
        );

        let target_id = core.access_view().target.unwrap().id;
        let unlock_reply = core
            .submit_access_intent_at(
                AccessIntent::UnlockWithPassword {
                    id: target_id,
                    secret: Zeroizing::new(PW.to_owned()),
                },
                1_150,
            )
            .unwrap();
        let unlock_read_token = match unlock_reply.effects.as_slice() {
            [Effect::ReadFile { token, .. }] => *token,
            other => panic!("expected ReadFile for unlock, got {other:?}"),
        };
        let _ = core.report(
            Outcome::FileRead {
                token: unlock_read_token,
                result: Ok(FileRead {
                    bytes: Zeroizing::new(raw40.clone()),
                    identity: Some(FileIdentity {
                        scope: "local".into(),
                        value: "id-v40".into(),
                    }),
                    writable: Some(true),
                }),
            },
            1_200,
        );

        assert_eq!(core.access_view().phase, AccessPhase::Unlocked);
        let session = core.workspace_start(0).unwrap().session;
        let settings = core.library_settings(&session).unwrap();
        assert_eq!(settings.kdbx_version, KdbxVersion::V4_0);
        assert_eq!(settings.upgrade_target, Some(KdbxVersion::V4_1));
        assert_eq!(settings.kdf_kind, crate::KdfKind::AesKdf);

        // Migrate unlocked 4.0 vault -> 4.1 new vault (keeping AES-KDF for test speed).
        let prepared = core
            .prepare_workspace_migration(&session, KdfUpgradePolicy::KeepExisting)
            .expect("prepare 4.0 -> 4.1 migration");
        assert_eq!(prepared.report.from, KdbxVersion::V4_0);
        assert_eq!(prepared.report.to, KdbxVersion::V4_1);
        assert_eq!(prepared.suggested_file_name, "legacy40-v4.1.kdbx");

        // Destination equal to source identity must be rejected.
        assert_eq!(
            core.check_migration_destination_not_source(
                &prepared,
                Some(&FileIdentity {
                    scope: "local".into(),
                    value: "id-v40".into(),
                }),
            ),
            Err(MigrationError::Encode)
        );

        // Corrupted readback must be rejected.
        let mut tampered = prepared.bytes.to_vec();
        tampered[0] ^= 1;
        assert_eq!(
            core.verify_migrated_export_readback(&prepared, &tampered),
            Err(MigrationError::Verification)
        );
        assert!(
            core.verify_migrated_export_readback(&prepared, &prepared.bytes)
                .is_ok()
        );

        // Commit newly written 4.1 vault and open immediately.
        let commit_reply = core
            .commit_migrated_local_vault(
                CreatedFile {
                    reference: "local-v41".into(),
                    display_name: Some("legacy40-v4.1.kdbx".into()),
                    directory: Some("/synthetic".into()),
                    identity: Some(FileIdentity {
                        scope: "local".into(),
                        value: "id-v41".into(),
                    }),
                },
                prepared,
                true,
                2_000,
            )
            .expect("commit migrated 4.1 vault");
        assert!(commit_reply.events.contains(&Event::Unlocked));

        let new_session = core.workspace_start(0).unwrap().session;
        assert_ne!(new_session, session);
        let new_settings = core.library_settings(&new_session).unwrap();
        assert_eq!(new_settings.kdbx_version, KdbxVersion::V4_1);
        assert_eq!(new_settings.upgrade_target, None);
        assert_eq!(core.access_view().target.unwrap().kdbx_minor, Some(1));
    }

    #[test]
    fn stage_local_migration_file_handles_31_40_41_and_non_kdbx() {
        let core = Core::new();
        let storage = Arc::new(MemoryAppStorage::new());
        let _ = core.start(storage);

        // Non-KDBX rejected.
        assert_eq!(
            core.stage_local_migration_file(
                Some("note.txt".into()),
                None,
                Zeroizing::new(b"not a kdbx file at all".to_vec()),
            )
            .unwrap_err(),
            MigrationError::NotKdbx
        );

        // KDBX 3.1 staged with AesKdf.
        let mut raw31 = vec![
            0x03, 0xd9, 0xa2, 0x9a, 0x67, 0xfb, 0x4b, 0xb5, 0x01, 0x00, 0x03, 0x00,
        ];
        let push_tlv = |out: &mut Vec<u8>, kind: u8, val: &[u8]| {
            out.push(kind);
            out.extend_from_slice(&(val.len() as u16).to_le_bytes());
            out.extend_from_slice(val);
        };
        push_tlv(
            &mut raw31,
            2,
            &[
                0x31, 0xc1, 0xf2, 0xe6, 0xbf, 0x71, 0x43, 0x50, 0xbe, 0x58, 0x05, 0x21, 0x6a, 0xfc,
                0x5a, 0xff,
            ],
        );
        push_tlv(&mut raw31, 3, &1u32.to_le_bytes());
        push_tlv(&mut raw31, 4, &[1u8; 32]);
        push_tlv(&mut raw31, 5, &[2u8; 32]);
        push_tlv(&mut raw31, 6, &10u64.to_le_bytes());
        push_tlv(&mut raw31, 7, &[3u8; 16]);
        push_tlv(&mut raw31, 8, &[4u8; 32]);
        push_tlv(&mut raw31, 9, &[5u8; 32]);
        push_tlv(&mut raw31, 10, &2u32.to_le_bytes());
        push_tlv(&mut raw31, 0, &[0x0d, 0x0a, 0x0d, 0x0a]);
        raw31.extend_from_slice(&[0u8; 64]);

        let (offer31, reply31) = core
            .stage_local_migration_file(
                Some("legacy31.kdbx".into()),
                Some(FileIdentity {
                    scope: "local".into(),
                    value: "src-31".into(),
                }),
                Zeroizing::new(raw31),
            )
            .expect("stage 3.1");
        assert!(reply31.events.contains(&Event::AccessChanged));
        assert_eq!(offer31.source_version, KdbxVersion::V3_1);
        assert_eq!(offer31.target_version, KdbxVersion::V4_1);
        assert_eq!(offer31.source_kdf, Some(crate::KdfKind::AesKdf));

        // KDBX 4.0 staged preserves AesKdf and works with prepare_pending_migration.
        let raw40 = build_kdbx40_bytes();
        let (offer40, _) = core
            .stage_local_migration_file(
                Some("legacy40.kdbx".into()),
                Some(FileIdentity {
                    scope: "local".into(),
                    value: "src-40".into(),
                }),
                Zeroizing::new(raw40),
            )
            .expect("stage 4.0");
        assert_ne!(offer40.id, offer31.id);
        assert_eq!(offer40.source_version, KdbxVersion::V4_0);
        assert_eq!(offer40.target_version, KdbxVersion::V4_1);
        assert_eq!(offer40.source_kdf, Some(crate::KdfKind::AesKdf));

        let prepared40 = core
            .prepare_pending_migration(offer40.id, PW, KdfUpgradePolicy::KeepExisting)
            .expect("prepare staged 4.0");
        assert_eq!(prepared40.report.from, KdbxVersion::V4_0);
        assert_eq!(prepared40.report.to, KdbxVersion::V4_1);

        // KDBX 4.1 rejected as already latest.
        assert_eq!(
            core.stage_local_migration_file(Some("latest41.kdbx".into()), None, prepared40.bytes,)
                .unwrap_err(),
            MigrationError::AlreadyAtOrAboveTarget {
                current: KdbxVersion::V4_1,
                target: KdbxVersion::V4_1,
            }
        );

        let _ = core.cancel_pending_migration();
    }
}
