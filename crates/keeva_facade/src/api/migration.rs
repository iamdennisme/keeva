//! KDBX version migration commands and DTO projections.
//! Core owns all version rules, transcoding, auditing, and verification.

use keeva_core::{
    InnerCipherKind, KdbxVersion, KdfKind, KdfUpgradePolicy, MAX_DATABASE_BYTES, MigrationError,
    MigrationOffer, MigrationReport, PreparedMigration, Zeroizing,
};

use crate::runtime::ui_hub::UiDomain;

use super::session::core;
use super::ui::{dispatch_reply_events, publish_domain};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct KdbxVersionView {
    pub major: u16,
    pub minor: u16,
}

impl From<KdbxVersion> for KdbxVersionView {
    fn from(value: KdbxVersion) -> Self {
        Self {
            major: value.major,
            minor: value.minor,
        }
    }
}

impl From<KdbxVersionView> for KdbxVersion {
    fn from(value: KdbxVersionView) -> Self {
        Self::new(value.major, value.minor)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum KdfKindView {
    AesKdf,
    Argon2d,
    Argon2id,
}

impl From<KdfKind> for KdfKindView {
    fn from(value: KdfKind) -> Self {
        match value {
            KdfKind::AesKdf => Self::AesKdf,
            KdfKind::Argon2d => Self::Argon2d,
            KdfKind::Argon2id => Self::Argon2id,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum InnerCipherKindView {
    Plain,
    Salsa20,
    ChaCha20,
}

impl From<InnerCipherKind> for InnerCipherKindView {
    fn from(value: InnerCipherKind) -> Self {
        match value {
            InnerCipherKind::Plain => Self::Plain,
            InnerCipherKind::Salsa20 => Self::Salsa20,
            InnerCipherKind::ChaCha20 => Self::ChaCha20,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum KdfUpgradePolicyView {
    UpgradeWhenLegacy,
    AlwaysRecommendedArgon2id,
    KeepExisting,
}

impl From<KdfUpgradePolicyView> for KdfUpgradePolicy {
    fn from(value: KdfUpgradePolicyView) -> Self {
        match value {
            KdfUpgradePolicyView::UpgradeWhenLegacy => Self::UpgradeWhenLegacy,
            KdfUpgradePolicyView::AlwaysRecommendedArgon2id => Self::AlwaysRecommendedArgon2id,
            KdfUpgradePolicyView::KeepExisting => Self::KeepExisting,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct MigrationOfferView {
    pub id: u64,
    pub file_name: Option<String>,
    pub source_version: KdbxVersionView,
    pub target_version: KdbxVersionView,
    pub source_kdf: Option<KdfKindView>,
    pub key_file_name: Option<String>,
    pub suggested_file_name: String,
}

impl From<MigrationOffer> for MigrationOfferView {
    fn from(value: MigrationOffer) -> Self {
        Self {
            id: value.id,
            file_name: value.file_name,
            source_version: value.source_version.into(),
            target_version: value.target_version.into(),
            source_kdf: value.source_kdf.map(Into::into),
            key_file_name: value.key_file_name,
            suggested_file_name: value.suggested_file_name,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct MigrationReportView {
    pub from: KdbxVersionView,
    pub to: KdbxVersionView,
    pub kdf_before: KdfKindView,
    pub kdf_after: KdfKindView,
    pub inner_cipher_before: InnerCipherKindView,
    pub inner_cipher_after: InnerCipherKindView,
    pub entries: u64,
    pub groups: u64,
    pub history_versions: u64,
    pub attachments: u64,
    pub custom_icons: u64,
    pub header_hash_verified: Option<bool>,
}

impl From<MigrationReport> for MigrationReportView {
    fn from(value: MigrationReport) -> Self {
        Self {
            from: value.from.into(),
            to: value.to.into(),
            kdf_before: value.kdf_before.into(),
            kdf_after: value.kdf_after.into(),
            inner_cipher_before: value.inner_cipher_before.into(),
            inner_cipher_after: value.inner_cipher_after.into(),
            entries: value.entries as u64,
            groups: value.groups as u64,
            history_versions: value.history_versions as u64,
            attachments: value.attachments as u64,
            custom_icons: value.custom_icons as u64,
            header_hash_verified: value.header_hash_verified,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MigrationErrorView {
    TooLarge,
    PasswordTooLong,
    NotKdbx,
    UnsupportedSource,
    UnsupportedTarget,
    AlreadyAtOrAboveTarget,
    WrongPassword,
    InvalidKeyFile,
    ResourceLimit,
    Corrupted,
    UnmodeledData,
    AmbiguousKeys,
    UnresolvedReferences,
    SameAsSource,
    WriteFailed,
    VerifyFailed,
    StorageFailed,
}

impl From<MigrationError> for MigrationErrorView {
    fn from(value: MigrationError) -> Self {
        match value {
            MigrationError::TooLarge => Self::TooLarge,
            MigrationError::PasswordTooLong => Self::PasswordTooLong,
            MigrationError::NotKdbx => Self::NotKdbx,
            MigrationError::UnsupportedSource(_) => Self::UnsupportedSource,
            MigrationError::UnsupportedTarget(_) => Self::UnsupportedTarget,
            MigrationError::AlreadyAtOrAboveTarget { .. } => Self::AlreadyAtOrAboveTarget,
            MigrationError::WrongPassword => Self::WrongPassword,
            MigrationError::InvalidKeyFile => Self::InvalidKeyFile,
            MigrationError::ResourceLimit => Self::ResourceLimit,
            MigrationError::Corrupted => Self::Corrupted,
            MigrationError::UnmodeledData => Self::UnmodeledData,
            MigrationError::AmbiguousKeys => Self::AmbiguousKeys,
            MigrationError::UnresolvedReferences => Self::UnresolvedReferences,
            MigrationError::Encode => Self::WriteFailed,
            MigrationError::Verification => Self::VerifyFailed,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum MigrationPickOutcomeView {
    Staged { offer: MigrationOfferView },
    Cancelled,
    Failed { error: MigrationErrorView },
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum MigrationOutcomeView {
    Exported {
        report: MigrationReportView,
        new_directory: String,
        new_file_name: Option<String>,
        opened: bool,
    },
    Cancelled,
    Failed {
        error: MigrationErrorView,
    },
}

const MAX_KEYFILE_READ_BYTES: u64 = 1024 * 1024;

/// Pick and stage any local upgradable KDBX file (3.0, 3.1, or 4.0) for migration export.
pub fn access_pick_migration_file() -> MigrationPickOutcomeView {
    let Some(rt) = crate::runtime::HostRuntime::global() else {
        return MigrationPickOutcomeView::Failed {
            error: MigrationErrorView::StorageFailed,
        };
    };
    let platform = rt.platform();
    let selection = match platform.pick_open_file(&["kdbx".into()]) {
        Ok(Some(selection)) => selection,
        Ok(None) => return MigrationPickOutcomeView::Cancelled,
        Err(_) => {
            return MigrationPickOutcomeView::Failed {
                error: MigrationErrorView::Corrupted,
            };
        }
    };
    let read = match platform.read_file(&selection.reference, MAX_DATABASE_BYTES as u64) {
        Ok(read) => {
            platform.release_reference(&selection.reference);
            read
        }
        Err(_) => {
            platform.release_reference(&selection.reference);
            return MigrationPickOutcomeView::Failed {
                error: MigrationErrorView::Corrupted,
            };
        }
    };
    match core().stage_local_migration_file(selection.display_name, read.identity, read.bytes) {
        Ok((offer, reply)) => {
            let _ = dispatch_reply_events(reply);
            publish_domain(UiDomain::Access);
            MigrationPickOutcomeView::Staged {
                offer: offer.into(),
            }
        }
        Err(err) => MigrationPickOutcomeView::Failed { error: err.into() },
    }
}

/// Pick and validate a keyfile for the pending legacy KDBX migration offer.
pub fn access_pick_migration_key_file(offer_id: u64) -> Result<bool, MigrationErrorView> {
    let Some(rt) = crate::runtime::HostRuntime::global() else {
        return Err(MigrationErrorView::StorageFailed);
    };
    let platform = rt.platform();
    let selection = match platform.pick_open_file(&[]) {
        Ok(Some(selection)) => selection,
        Ok(None) => return Ok(false),
        Err(_) => return Err(MigrationErrorView::InvalidKeyFile),
    };
    let read = match platform.read_file(&selection.reference, MAX_KEYFILE_READ_BYTES) {
        Ok(read) => read,
        Err(_) => {
            platform.release_reference(&selection.reference);
            return Err(MigrationErrorView::InvalidKeyFile);
        }
    };
    let reply = core()
        .set_pending_migration_key_file(offer_id, selection, &read.bytes)
        .map_err(MigrationErrorView::from)?;
    let _ = dispatch_reply_events(reply);
    publish_domain(UiDomain::Access);
    Ok(true)
}

/// Remove the attached keyfile from the pending legacy KDBX migration offer.
pub fn access_clear_migration_key_file(offer_id: u64) {
    let _ = dispatch_reply_events(core().clear_pending_migration_key_file(offer_id));
    publish_domain(UiDomain::Access);
}

/// Cancel the pending legacy KDBX migration offer and wipe buffered source bytes.
pub fn access_cancel_migration() {
    let _ = dispatch_reply_events(core().cancel_pending_migration());
    publish_domain(UiDomain::Access);
}

/// Decrypt, migrate, roundtrip-verify, and export the pending legacy KDBX file as a new vault.
pub fn access_export_migrated_vault_local(
    offer_id: u64,
    password: String,
    kdf_policy: KdfUpgradePolicyView,
    open_after_export: bool,
) -> MigrationOutcomeView {
    let password = Zeroizing::new(password);
    let prepared = match core().prepare_pending_migration(offer_id, &password, kdf_policy.into()) {
        Ok(prepared) => prepared,
        Err(err) => return MigrationOutcomeView::Failed { error: err.into() },
    };
    drop(password);
    export_prepared_migration_local(prepared, open_after_export)
}

/// Certify, migrate, roundtrip-verify, and export the unlocked older vault (e.g. 4.0 -> 4.1) as a new vault.
pub fn workspace_upgrade_vault_local(
    session: String,
    kdf_policy: KdfUpgradePolicyView,
    open_after_export: bool,
) -> MigrationOutcomeView {
    let prepared = match core().prepare_workspace_migration(&session, kdf_policy.into()) {
        Ok(prepared) => prepared,
        Err(err) => return MigrationOutcomeView::Failed { error: err.into() },
    };
    export_prepared_migration_local(prepared, open_after_export)
}

fn export_prepared_migration_local(
    prepared: PreparedMigration,
    open_after_export: bool,
) -> MigrationOutcomeView {
    let Some(rt) = crate::runtime::HostRuntime::global() else {
        return MigrationOutcomeView::Failed {
            error: MigrationErrorView::StorageFailed,
        };
    };
    let platform = rt.platform();
    let initial_dir = core().effective_local_vault_dir();
    let grant = match platform.pick_save_file(
        &prepared.suggested_file_name,
        &["kdbx".into()],
        initial_dir.as_deref(),
    ) {
        Ok(Some(grant)) => grant,
        Ok(None) => return MigrationOutcomeView::Cancelled,
        Err(_) => {
            return MigrationOutcomeView::Failed {
                error: MigrationErrorView::WriteFailed,
            };
        }
    };
    if core()
        .check_migration_destination_not_source(&prepared, grant.destination_identity.as_ref())
        .is_err()
    {
        platform.discard_save_grant(&grant.token);
        return MigrationOutcomeView::Failed {
            error: MigrationErrorView::SameAsSource,
        };
    }
    let created = match platform.write_new_file(&grant.token, &prepared.bytes) {
        Ok(file) => file,
        Err(_) => {
            return MigrationOutcomeView::Failed {
                error: MigrationErrorView::WriteFailed,
            };
        }
    };
    let readback = match platform.read_file(&created.reference, MAX_DATABASE_BYTES as u64) {
        Ok(read) => read,
        Err(_) => {
            platform.release_reference(&created.reference);
            return MigrationOutcomeView::Failed {
                error: MigrationErrorView::VerifyFailed,
            };
        }
    };
    if core()
        .verify_migrated_export_readback(&prepared, &readback.bytes)
        .is_err()
    {
        platform.release_reference(&created.reference);
        return MigrationOutcomeView::Failed {
            error: MigrationErrorView::VerifyFailed,
        };
    }
    let report = MigrationReportView::from(prepared.report.clone());
    let new_directory = created
        .directory
        .clone()
        .or(grant.directory)
        .unwrap_or_default();
    let new_file_name = created.display_name.clone().or(grant.display_name);
    let now_ms = crate::runtime::wake::now_wall_ms();
    match core().commit_migrated_local_vault(created, prepared, open_after_export, now_ms) {
        Ok(reply) => {
            let _ = dispatch_reply_events(reply);
            publish_domain(UiDomain::Access);
            publish_domain(UiDomain::Workspace);
            MigrationOutcomeView::Exported {
                report,
                new_directory,
                new_file_name,
                opened: open_after_export,
            }
        }
        Err(_) => MigrationOutcomeView::Failed {
            error: MigrationErrorView::StorageFailed,
        },
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn migration_dto_conversions_preserve_all_fields() {
        let offer = MigrationOfferView::from(MigrationOffer {
            id: 7,
            file_name: Some("legacy.kdbx".into()),
            source_version: KdbxVersion::V3_1,
            target_version: KdbxVersion::V4_1,
            source_kdf: Some(KdfKind::AesKdf),
            key_file_name: Some("vault.keyx".into()),
            suggested_file_name: "legacy-v4.1.kdbx".into(),
        });
        assert_eq!(offer.id, 7);
        assert_eq!(offer.source_version, KdbxVersionView { major: 3, minor: 1 });
        assert_eq!(offer.target_version, KdbxVersionView { major: 4, minor: 1 });
        assert_eq!(offer.source_kdf, Some(KdfKindView::AesKdf));
        assert_eq!(offer.suggested_file_name, "legacy-v4.1.kdbx");

        let report = MigrationReportView::from(MigrationReport {
            from: KdbxVersion::V3_1,
            to: KdbxVersion::V4_1,
            steps: vec![],
            kdf_before: KdfKind::AesKdf,
            kdf_after: KdfKind::Argon2id,
            inner_cipher_before: InnerCipherKind::Salsa20,
            inner_cipher_after: InnerCipherKind::ChaCha20,
            entries: 12,
            groups: 4,
            history_versions: 3,
            attachments: 2,
            custom_icons: 1,
            header_hash_verified: Some(true),
        });
        assert_eq!(report.kdf_before, KdfKindView::AesKdf);
        assert_eq!(report.kdf_after, KdfKindView::Argon2id);
        assert_eq!(report.inner_cipher_before, InnerCipherKindView::Salsa20);
        assert_eq!(report.inner_cipher_after, InnerCipherKindView::ChaCha20);
        assert_eq!(report.entries, 12);
        assert_eq!(report.header_hash_verified, Some(true));
    }
}
