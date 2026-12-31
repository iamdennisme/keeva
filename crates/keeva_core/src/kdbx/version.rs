//! Typed KDBX format versions and capability classification.
use std::fmt;

use keepass::config::DatabaseVersion;

use super::ReadError;

/// Ordered KDBX file format version (`major.minor`).
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, serde::Serialize, serde::Deserialize,
)]
pub struct KdbxVersion {
    pub major: u16,
    pub minor: u16,
}

impl KdbxVersion {
    pub const V3_0: Self = Self { major: 3, minor: 0 };
    pub const V3_1: Self = Self { major: 3, minor: 1 };
    pub const V4_0: Self = Self { major: 4, minor: 0 };
    pub const V4_1: Self = Self { major: 4, minor: 1 };
    /// Highest KDBX format version Keeva currently reads and writes natively.
    pub const LATEST: Self = Self::V4_1;

    pub const fn new(major: u16, minor: u16) -> Self {
        Self { major, minor }
    }

    pub fn from_database_version(version: &DatabaseVersion) -> Option<Self> {
        match *version {
            DatabaseVersion::KDB3(minor) => Some(Self::new(3, minor)),
            DatabaseVersion::KDB4(minor) => Some(Self::new(4, minor)),
            DatabaseVersion::KDB(_) | DatabaseVersion::KDB2(_) => None,
        }
    }

    pub fn to_database_version(self) -> Option<DatabaseVersion> {
        match self.major {
            3 => Some(DatabaseVersion::KDB3(self.minor)),
            4 => Some(DatabaseVersion::KDB4(self.minor)),
            _ => None,
        }
    }
}

impl fmt::Display for KdbxVersion {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}.{}", self.major, self.minor)
    }
}

/// How Keeva can handle a detected KDBX file version.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum VersionCapability {
    /// Directly openable and editable in Keeva; `upgrade_target` is set when a newer format exists.
    Native {
        version: KdbxVersion,
        upgrade_target: Option<KdbxVersion>,
    },
    /// Older KDBX format that Keeva upgrades by exporting a new vault in `target`.
    MigrateOnly {
        version: KdbxVersion,
        target: KdbxVersion,
    },
    /// Legacy pre-KDBX3 format (KeePass 1 `.kdb` or KDBX 2) that is not supported.
    TooOld(Option<KdbxVersion>),
    /// Format version newer than what this build of Keeva understands.
    TooNew(KdbxVersion),
}

impl VersionCapability {
    pub fn source_version(self) -> Option<KdbxVersion> {
        match self {
            Self::Native { version, .. }
            | Self::MigrateOnly { version, .. }
            | Self::TooNew(version) => Some(version),
            Self::TooOld(version) => version,
        }
    }

    pub fn upgrade_target(self) -> Option<KdbxVersion> {
        match self {
            Self::Native { upgrade_target, .. } => upgrade_target,
            Self::MigrateOnly { target, .. } => Some(target),
            Self::TooOld(_) | Self::TooNew(_) => None,
        }
    }
}

/// Classifies a parsed `DatabaseVersion` against Keeva's supported native and migration ranges.
pub fn classify_version(version: &DatabaseVersion) -> VersionCapability {
    match *version {
        DatabaseVersion::KDB(_) | DatabaseVersion::KDB2(_) => VersionCapability::TooOld(None),
        DatabaseVersion::KDB3(minor @ (0 | 1)) => VersionCapability::MigrateOnly {
            version: KdbxVersion::new(3, minor),
            target: KdbxVersion::LATEST,
        },
        DatabaseVersion::KDB3(minor) => VersionCapability::TooNew(KdbxVersion::new(3, minor)),
        DatabaseVersion::KDB4(minor) => {
            let parsed = KdbxVersion::new(4, minor);
            if parsed > KdbxVersion::LATEST {
                VersionCapability::TooNew(parsed)
            } else {
                VersionCapability::Native {
                    version: parsed,
                    upgrade_target: (parsed < KdbxVersion::LATEST).then_some(KdbxVersion::LATEST),
                }
            }
        }
    }
}

const KDB_SIG1: [u8; 4] = [0x03, 0xD9, 0xA2, 0x9A];
const KDB1_SIG2: [u8; 4] = [0x65, 0xFB, 0x4B, 0xB5];
const KDB2_SIG2: [u8; 4] = [0x66, 0xFB, 0x4B, 0xB5];
const KDBX_SIG2: [u8; 4] = [0x67, 0xFB, 0x4B, 0xB5];

/// Inspects the unencrypted 12-byte KDBX signature/version header without running KDF.
pub fn inspect_version(bytes: &[u8]) -> Result<VersionCapability, ReadError> {
    if bytes.len() < 12 || bytes[0..4] != KDB_SIG1 {
        return Err(ReadError::NotKdbx);
    }
    let sig2 = &bytes[4..8];
    if sig2 == KDB1_SIG2 || sig2 == KDB2_SIG2 {
        return Ok(VersionCapability::TooOld(None));
    }
    if sig2 != KDBX_SIG2 {
        return Err(ReadError::NotKdbx);
    }
    let minor = u16::from_le_bytes([bytes[8], bytes[9]]);
    let major = u16::from_le_bytes([bytes[10], bytes[11]]);
    let version = KdbxVersion::new(major, minor);
    match major {
        0..=2 => Ok(VersionCapability::TooOld(Some(version))),
        3 => Ok(classify_version(&DatabaseVersion::KDB3(minor))),
        4 => Ok(classify_version(&DatabaseVersion::KDB4(minor))),
        _ => Ok(VersionCapability::TooNew(version)),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn header_with(sig2: [u8; 4], minor: u16, major: u16) -> [u8; 12] {
        let mut h = [0u8; 12];
        h[0..4].copy_from_slice(&KDB_SIG1);
        h[4..8].copy_from_slice(&sig2);
        h[8..10].copy_from_slice(&minor.to_le_bytes());
        h[10..12].copy_from_slice(&major.to_le_bytes());
        h
    }

    #[test]
    fn inspect_version_classifies_legacy_native_and_future_headers() {
        assert_eq!(inspect_version(b"short"), Err(ReadError::NotKdbx));
        assert_eq!(
            inspect_version(b"not-a-kdbx-header"),
            Err(ReadError::NotKdbx)
        );
        assert_eq!(
            inspect_version(&header_with(KDB1_SIG2, 0, 3)),
            Ok(VersionCapability::TooOld(None))
        );
        assert_eq!(
            inspect_version(&header_with(KDB2_SIG2, 0, 2)),
            Ok(VersionCapability::TooOld(None))
        );
        assert_eq!(
            inspect_version(&header_with(KDBX_SIG2, 0, 2)),
            Ok(VersionCapability::TooOld(Some(KdbxVersion::new(2, 0))))
        );
        assert_eq!(
            inspect_version(&header_with(KDBX_SIG2, 1, 3)),
            Ok(VersionCapability::MigrateOnly {
                version: KdbxVersion::V3_1,
                target: KdbxVersion::LATEST,
            })
        );
        assert_eq!(
            inspect_version(&header_with(KDBX_SIG2, 0, 4)),
            Ok(VersionCapability::Native {
                version: KdbxVersion::V4_0,
                upgrade_target: Some(KdbxVersion::LATEST),
            })
        );
        assert_eq!(
            inspect_version(&header_with(KDBX_SIG2, 1, 4)),
            Ok(VersionCapability::Native {
                version: KdbxVersion::V4_1,
                upgrade_target: None,
            })
        );
        assert_eq!(
            inspect_version(&header_with(KDBX_SIG2, 2, 4)),
            Ok(VersionCapability::TooNew(KdbxVersion::new(4, 2)))
        );
        assert_eq!(
            inspect_version(&header_with(KDBX_SIG2, 0, 5)),
            Ok(VersionCapability::TooNew(KdbxVersion::new(5, 0)))
        );
    }
}
