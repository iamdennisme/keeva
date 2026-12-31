//! Extensible, strict-lossless KDBX version migration pipeline.
//!
//! All upgrades export a brand-new encrypted vault without modifying the source file:
//! 1. Bounded preflight & format-specific decode + strict lossless XML audit -> `Database`
//! 2. Composed adjacent version steps (`v_i -> v_{i+1}`) from `MIGRATION_STEPS`
//! 3. Bounded KDBX 4 encode + single-KDF roundtrip semantic equality verification.

use std::cell::Cell;

use keepass::{
    Database, DatabaseKey,
    config::{DatabaseVersion, InnerCipherConfig, KdfConfig},
    db::{DatabaseOpenError, Kdbx3ReadLimits, Kdbx4TransformedKey},
};
use sha2::{Digest, Sha256};
use zeroize::Zeroizing;

use super::{
    CoreError, DECODE_GATE, KdfKind, MAX_DATABASE_BYTES, MAX_PASSWORD_BYTES, ReadError,
    check_database_limits, default_kdf, key_with_factors, payload, preflight, to_open_error,
    version::{KdbxVersion, VersionCapability, inspect_version},
    writer::{self, WriteError, WriteRestriction},
};

/// KDF policy applied during version migration.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum KdfUpgradePolicy {
    /// Upgrade legacy KDBX 3.x AES-KDF to recommended Argon2id; keep existing KDF on KDBX 4.x.
    #[default]
    UpgradeWhenLegacy,
    /// Upgrade any non-Argon2id KDF (including KDBX 4.0 AES-KDF or Argon2d) to recommended Argon2id.
    AlwaysRecommendedArgon2id,
    /// Keep the source KDF parameters unchanged whenever representable in the target version.
    KeepExisting,
}

/// Inner stream cipher used to protect `Protected="True"` XML fields.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum InnerCipherKind {
    Plain,
    Salsa20,
    ChaCha20,
}

impl From<&InnerCipherConfig> for InnerCipherKind {
    fn from(value: &InnerCipherConfig) -> Self {
        match value {
            InnerCipherConfig::Plain => Self::Plain,
            InnerCipherConfig::Salsa20 => Self::Salsa20,
            InnerCipherConfig::ChaCha20 => Self::ChaCha20,
            _ => Self::ChaCha20,
        }
    }
}

fn kdf_kind_from_config(config: &KdfConfig) -> KdfKind {
    match config {
        KdfConfig::Aes { .. } => KdfKind::AesKdf,
        KdfConfig::Argon2 { .. } => KdfKind::Argon2d,
        KdfConfig::Argon2id { .. } => KdfKind::Argon2id,
        _ => KdfKind::Argon2id,
    }
}

/// Options controlling a version migration run.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MigrationOptions {
    pub target: KdbxVersion,
    pub kdf_policy: KdfUpgradePolicy,
}

impl Default for MigrationOptions {
    fn default() -> Self {
        Self {
            target: KdbxVersion::LATEST,
            kdf_policy: KdfUpgradePolicy::UpgradeWhenLegacy,
        }
    }
}

/// One executed step in a migration chain.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct MigrationStepRecord {
    pub from: KdbxVersion,
    pub to: KdbxVersion,
}

/// Structured audit report produced by a verified migration.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MigrationReport {
    pub from: KdbxVersion,
    pub to: KdbxVersion,
    pub steps: Vec<MigrationStepRecord>,
    pub kdf_before: KdfKind,
    pub kdf_after: KdfKind,
    pub inner_cipher_before: InnerCipherKind,
    pub inner_cipher_after: InnerCipherKind,
    pub entries: usize,
    pub groups: usize,
    pub history_versions: usize,
    pub attachments: usize,
    pub custom_icons: usize,
    /// `Some(true)` if KDBX 3.x `<Meta><HeaderHash>` matched outer header SHA-256,
    /// `Some(false)` if KDBX 3.x omitted `<HeaderHash>`, `None` for KDBX 4.x (uses Header HMAC).
    pub header_hash_verified: Option<bool>,
}

/// Verified migrated vault ready to be written to a new file.
pub struct MigratedVault {
    pub bytes: Zeroizing<Vec<u8>>,
    pub(crate) kdf_key: Kdbx4TransformedKey,
    pub report: MigrationReport,
}

/// Failures during version inspection, decoding, auditing, stepping, encoding, or roundtrip verification.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MigrationError {
    TooLarge,
    PasswordTooLong,
    NotKdbx,
    UnsupportedSource(VersionCapability),
    UnsupportedTarget(KdbxVersion),
    AlreadyAtOrAboveTarget {
        current: KdbxVersion,
        target: KdbxVersion,
    },
    WrongPassword,
    InvalidKeyFile,
    ResourceLimit,
    Corrupted,
    UnmodeledData,
    AmbiguousKeys,
    UnresolvedReferences,
    Encode,
    Verification,
}

/// Single adjacent-version migration step registered in [`MIGRATION_STEPS`].
#[derive(Clone, Copy)]
pub struct MigrationStepSpec {
    pub from: KdbxVersion,
    pub to: KdbxVersion,
    pub apply: fn(&mut Database, &MigrationOptions, &KdfConfig) -> Result<(), MigrationError>,
}

/// Ordered registry of adjacent-version steps.
/// Adding KDBX 4.2 only appends `{ from: V4_1, to: V4_2, apply: step_41_to_42 }` here
/// and bumps `KdbxVersion::LATEST`; all multi-hop paths compose automatically.
pub const MIGRATION_STEPS: &[MigrationStepSpec] = &[
    MigrationStepSpec {
        from: KdbxVersion::V3_0,
        to: KdbxVersion::V3_1,
        apply: step_30_to_31,
    },
    MigrationStepSpec {
        from: KdbxVersion::V3_1,
        to: KdbxVersion::V4_0,
        apply: step_31_to_40,
    },
    MigrationStepSpec {
        from: KdbxVersion::V4_0,
        to: KdbxVersion::V4_1,
        apply: step_40_to_41,
    },
];

fn step_30_to_31(
    db: &mut Database,
    _options: &MigrationOptions,
    _recommended_kdf: &KdfConfig,
) -> Result<(), MigrationError> {
    db.config.version = DatabaseVersion::KDB3(1);
    Ok(())
}

fn step_31_to_40(
    db: &mut Database,
    options: &MigrationOptions,
    recommended_kdf: &KdfConfig,
) -> Result<(), MigrationError> {
    db.config.version = DatabaseVersion::KDB4(0);
    db.config.inner_cipher_config = InnerCipherConfig::ChaCha20;
    if options.kdf_policy != KdfUpgradePolicy::KeepExisting {
        db.config.kdf_config = recommended_kdf.clone();
    }
    Ok(())
}

fn step_40_to_41(
    db: &mut Database,
    options: &MigrationOptions,
    recommended_kdf: &KdfConfig,
) -> Result<(), MigrationError> {
    db.config.version = DatabaseVersion::KDB4(1);
    if options.kdf_policy == KdfUpgradePolicy::AlwaysRecommendedArgon2id
        && !matches!(db.config.kdf_config, KdfConfig::Argon2id { .. })
    {
        db.config.kdf_config = recommended_kdf.clone();
    }
    Ok(())
}

/// Plans the ordered hop-by-hop step chain from `from` to `to` against a step table.
pub fn plan_steps_in(
    registry: &[MigrationStepSpec],
    from: KdbxVersion,
    to: KdbxVersion,
) -> Result<Vec<&MigrationStepSpec>, MigrationError> {
    if from >= to {
        return Err(MigrationError::AlreadyAtOrAboveTarget {
            current: from,
            target: to,
        });
    }
    let mut chain = Vec::new();
    let mut cursor = from;
    // Bounded by registry length to guarantee termination even with custom test registries.
    for _ in 0..=registry.len() {
        if cursor == to {
            return Ok(chain);
        }
        let Some(next) = registry
            .iter()
            .find(|step| step.from == cursor && step.to > cursor)
        else {
            return Err(MigrationError::UnsupportedTarget(to));
        };
        chain.push(next);
        cursor = next.to;
    }
    Err(MigrationError::UnsupportedTarget(to))
}

/// Plans the ordered hop-by-hop step chain using Keeva's built-in [`MIGRATION_STEPS`].
pub fn plan_steps(
    from: KdbxVersion,
    to: KdbxVersion,
) -> Result<Vec<&'static MigrationStepSpec>, MigrationError> {
    if to > KdbxVersion::LATEST || to < KdbxVersion::V4_0 {
        return Err(MigrationError::UnsupportedTarget(to));
    }
    plan_steps_in(MIGRATION_STEPS, from, to)
}

/// Migrates a password-only KDBX file (3.0/3.1/4.0) to a newer target version (e.g. 4.1).
pub fn migrate_with_password(
    encrypted: &[u8],
    password: &str,
    options: &MigrationOptions,
) -> Result<MigratedVault, MigrationError> {
    if password.len() > MAX_PASSWORD_BYTES {
        return Err(MigrationError::PasswordTooLong);
    }
    let digest: [u8; 32] = Sha256::digest(password.as_bytes()).into();
    migrate_with_factors(encrypted, &digest, None, None, options)
}

/// Migrates a KDBX file using a SHA-256 password digest and optional canonical hex keyfile.
pub(crate) fn migrate_with_factors(
    encrypted: &[u8],
    digest: &[u8; 32],
    canonical_keyfile: Option<&str>,
    cached_kdf: Option<&Kdbx4TransformedKey>,
    options: &MigrationOptions,
) -> Result<MigratedVault, MigrationError> {
    migrate_with_factors_and_kdf(
        encrypted,
        digest,
        canonical_keyfile,
        cached_kdf,
        options,
        &default_kdf(),
    )
}

pub(crate) fn migrate_with_factors_and_kdf(
    encrypted: &[u8],
    digest: &[u8; 32],
    canonical_keyfile: Option<&str>,
    cached_kdf: Option<&Kdbx4TransformedKey>,
    options: &MigrationOptions,
    recommended_kdf: &KdfConfig,
) -> Result<MigratedVault, MigrationError> {
    if encrypted.len() > MAX_DATABASE_BYTES {
        return Err(MigrationError::TooLarge);
    }
    let capability = inspect_version(encrypted).map_err(map_read_error)?;
    let source_version = match capability {
        VersionCapability::Native { version, .. }
        | VersionCapability::MigrateOnly { version, .. } => version,
        other => return Err(MigrationError::UnsupportedSource(other)),
    };
    let steps = plan_steps(source_version, options.target)?;
    let key = key_with_factors(digest, canonical_keyfile).map_err(map_read_error)?;

    let (mut database, header_hash_verified) = match source_version.major {
        3 => decode_certified_kdbx3(encrypted, key.clone())?,
        4 => {
            let (db, _) = writer::read_certified_cached(encrypted, key.clone(), cached_kdf)
                .map_err(map_write_error)?;
            (db, None)
        }
        _ => return Err(MigrationError::UnsupportedSource(capability)),
    };

    check_database_limits(&database).map_err(|_| MigrationError::ResourceLimit)?;

    let kdf_before = kdf_kind_from_config(&database.config.kdf_config);
    let inner_cipher_before = InnerCipherKind::from(&database.config.inner_cipher_config);

    let mut executed = Vec::with_capacity(steps.len());
    for step in steps {
        (step.apply)(&mut database, options, recommended_kdf)?;
        executed.push(MigrationStepRecord {
            from: step.from,
            to: step.to,
        });
    }

    check_database_limits(&database).map_err(|_| MigrationError::ResourceLimit)?;
    let (out_bytes, kdf_key) = writer::encode(&database, key.clone()).map_err(map_write_error)?;

    // Reuse the just-derived KDF output so verification runs full header/HMAC/cipher/XML/model
    // checks without paying KDF cost twice.
    let (verified, _) = writer::read_certified_cached(&out_bytes, key, Some(&kdf_key)).map_err(
        |error| match error {
            WriteError::Read(ReadError::ResourceLimit) | WriteError::ResourceLimit => {
                MigrationError::ResourceLimit
            }
            _ => MigrationError::Verification,
        },
    )?;

    let kdf_after = kdf_kind_from_config(&database.config.kdf_config);
    let inner_cipher_after = InnerCipherKind::from(&database.config.inner_cipher_config);
    let entries = database.num_entries();
    let groups = database.num_groups();
    let history_versions: usize = database
        .iter_all_entries()
        .map(|entry| {
            entry
                .history
                .as_ref()
                .map_or(0, |history| history.get_entries().len())
        })
        .sum();
    let attachments = database.num_attachments();
    let custom_icons = database.num_custom_icons();

    if !database.kdbx4_roundtrip_matches(&verified) {
        return Err(MigrationError::Verification);
    }

    let report = MigrationReport {
        from: source_version,
        to: options.target,
        steps: executed,
        kdf_before,
        kdf_after,
        inner_cipher_before,
        inner_cipher_after,
        entries,
        groups,
        history_versions,
        attachments,
        custom_icons,
        header_hash_verified,
    };

    Ok(MigratedVault {
        bytes: Zeroizing::new(out_bytes),
        kdf_key,
        report,
    })
}

fn decode_certified_kdbx3(
    encrypted: &[u8],
    key: DatabaseKey,
) -> Result<(Database, Option<bool>), MigrationError> {
    preflight::check_kdbx3(encrypted).map_err(|err| match err {
        CoreError::InvalidDatabase => MigrationError::Corrupted,
        CoreError::ResourceLimit => MigrationError::ResourceLimit,
        CoreError::UnsupportedFormat => MigrationError::UnsupportedSource(
            inspect_version(encrypted).unwrap_or(VersionCapability::TooOld(None)),
        ),
    })?;
    preflight::check_kdbx3_header_lossless(encrypted).map_err(|err| match err {
        CoreError::UnsupportedFormat => MigrationError::UnmodeledData,
        CoreError::ResourceLimit => MigrationError::ResourceLimit,
        CoreError::InvalidDatabase => MigrationError::Corrupted,
    })?;

    let restriction = Cell::new(None);
    let validate = |xml: &[u8]| match payload::assess_xml_kdbx3(xml) {
        Ok(assessment) => {
            if let Some(issue) = assessment.restriction {
                restriction.set(Some(issue));
                return Err(to_open_error(CoreError::UnsupportedFormat));
            }
            Ok(())
        }
        Err(err) => Err(to_open_error(err)),
    };
    let limits = Kdbx3ReadLimits {
        payload_bytes: payload::MAX_PAYLOAD_BYTES,
        binary_bytes: payload::MAX_BINARY_BYTES,
        validate_xml: &validate,
    };

    let result = {
        let _permit = DECODE_GATE.lock().unwrap_or_else(|e| e.into_inner());
        Database::parse_kdbx3_limited(encrypted, key, &limits)
    };

    let (database, header_hash_verified) = result.map_err(|error| {
        if let Some(issue) = restriction.get() {
            return map_restriction(issue);
        }
        match error {
            DatabaseOpenError::ResourceLimit => MigrationError::ResourceLimit,
            DatabaseOpenError::Key(_)
            | DatabaseOpenError::Cryptography(keepass::error::CryptographyError::InvalidPadding(
                _,
            )) => MigrationError::WrongPassword,
            DatabaseOpenError::UnsupportedVersion => MigrationError::UnsupportedSource(
                inspect_version(encrypted).unwrap_or(VersionCapability::TooOld(None)),
            ),
            DatabaseOpenError::VersionParse(_) => MigrationError::NotKdbx,
            _ => MigrationError::Corrupted,
        }
    })?;

    Ok((database, Some(header_hash_verified)))
}

fn map_read_error(error: ReadError) -> MigrationError {
    match error {
        ReadError::TooLarge => MigrationError::TooLarge,
        ReadError::PasswordTooLong => MigrationError::PasswordTooLong,
        ReadError::NotKdbx => MigrationError::NotKdbx,
        ReadError::UnsupportedVersion => {
            MigrationError::UnsupportedSource(VersionCapability::TooOld(None))
        }
        ReadError::ResourceLimit => MigrationError::ResourceLimit,
        ReadError::WrongPassword => MigrationError::WrongPassword,
        ReadError::InvalidKeyFile => MigrationError::InvalidKeyFile,
        ReadError::Corrupted => MigrationError::Corrupted,
    }
}

fn map_restriction(restriction: WriteRestriction) -> MigrationError {
    match restriction {
        WriteRestriction::UnmodeledData => MigrationError::UnmodeledData,
        WriteRestriction::AmbiguousKeys => MigrationError::AmbiguousKeys,
        WriteRestriction::UnresolvedReferences => MigrationError::UnresolvedReferences,
        WriteRestriction::UnsupportedModel => MigrationError::UnmodeledData,
    }
}

fn map_write_error(error: WriteError) -> MigrationError {
    match error {
        WriteError::Read(read) => map_read_error(read),
        WriteError::Restricted(restriction) => map_restriction(restriction),
        WriteError::ResourceLimit => MigrationError::ResourceLimit,
        WriteError::Verification => MigrationError::Verification,
        WriteError::SourceChanged | WriteError::Edit | WriteError::Encode => MigrationError::Encode,
    }
}

#[cfg(test)]
mod tests;
