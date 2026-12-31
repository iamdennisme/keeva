use super::*;
use crate::kdbx::{GeneratedKeyFile, classify_version};
use base64::{Engine as _, engine::general_purpose::STANDARD};
use flate2::{Compression, write::GzEncoder};
use keepass::{
    config::{CompressionConfig, DatabaseVersion, InnerCipherConfig, KdfConfig, OuterCipherConfig},
    db::{CustomDataItem, CustomDataValue, Value, fields},
};
use std::io::Write;

const PASSWORD: &str = "synthetic-migration-password";

fn password_digest(password: &str) -> [u8; 32] {
    Sha256::digest(password.as_bytes()).into()
}

fn fast_argon2id() -> KdfConfig {
    KdfConfig::Argon2id {
        iterations: 1,
        memory: 64 * 1024,
        parallelism: 1,
        version: argon2::Version::V0x13,
    }
}

// ---------------------------------------------------------------------------
// Minimal pure-Rust AES-256 (ECB/CBC) & Salsa20/20 helper for synthetic KDBX 3.x fixtures.
// ---------------------------------------------------------------------------

const AES_SBOX: [u8; 256] = [
    0x63, 0x7c, 0x77, 0x7b, 0xf2, 0x6b, 0x6f, 0xc5, 0x30, 0x01, 0x67, 0x2b, 0xfe, 0xd7, 0xab, 0x76,
    0xca, 0x82, 0xc9, 0x7d, 0xfa, 0x59, 0x47, 0xf0, 0xad, 0xd4, 0xa2, 0xaf, 0x9c, 0xa4, 0x72, 0xc0,
    0xb7, 0xfd, 0x93, 0x26, 0x36, 0x3f, 0xf7, 0xcc, 0x34, 0xa5, 0xe5, 0xf1, 0x71, 0xd8, 0x31, 0x15,
    0x04, 0xc7, 0x23, 0xc3, 0x18, 0x96, 0x05, 0x9a, 0x07, 0x12, 0x80, 0xe2, 0xeb, 0x27, 0xb2, 0x75,
    0x09, 0x83, 0x2c, 0x1a, 0x1b, 0x6e, 0x5a, 0xa0, 0x52, 0x3b, 0xd6, 0xb3, 0x29, 0xe3, 0x2f, 0x84,
    0x53, 0xd1, 0x00, 0xed, 0x20, 0xfc, 0xb1, 0x5b, 0x6a, 0xcb, 0xbe, 0x39, 0x4a, 0x4c, 0x58, 0xcf,
    0xd0, 0xef, 0xaa, 0xfb, 0x43, 0x4d, 0x33, 0x85, 0x45, 0xf9, 0x02, 0x7f, 0x50, 0x3c, 0x9f, 0xa8,
    0x51, 0xa3, 0x40, 0x8f, 0x92, 0x9d, 0x38, 0xf5, 0xbc, 0xb6, 0xda, 0x21, 0x10, 0xff, 0xf3, 0xd2,
    0xcd, 0x0c, 0x13, 0xec, 0x5f, 0x97, 0x44, 0x17, 0xc4, 0xa7, 0x7e, 0x3d, 0x64, 0x5d, 0x19, 0x73,
    0x60, 0x81, 0x4f, 0xdc, 0x22, 0x2a, 0x90, 0x88, 0x46, 0xee, 0xb8, 0x14, 0xde, 0x5e, 0x0b, 0xdb,
    0xe0, 0x32, 0x3a, 0x0a, 0x49, 0x06, 0x24, 0x5c, 0xc2, 0xd3, 0xac, 0x62, 0x91, 0x95, 0xe4, 0x79,
    0xe7, 0xc8, 0x37, 0x6d, 0x8d, 0xd5, 0x4e, 0xa9, 0x6c, 0x56, 0xf4, 0xea, 0x65, 0x7a, 0xae, 0x08,
    0xba, 0x78, 0x25, 0x2e, 0x1c, 0xa6, 0xb4, 0xc6, 0xe8, 0xdd, 0x74, 0x1f, 0x4b, 0xbd, 0x8b, 0x8a,
    0x70, 0x3e, 0xb5, 0x66, 0x48, 0x03, 0xf6, 0x0e, 0x61, 0x35, 0x57, 0xb9, 0x86, 0xc1, 0x1d, 0x9e,
    0xe1, 0xf8, 0x98, 0x11, 0x69, 0xd9, 0x8e, 0x94, 0x9b, 0x1e, 0x87, 0xe9, 0xce, 0x55, 0x28, 0xdf,
    0x8c, 0xa1, 0x89, 0x0d, 0xbf, 0xe6, 0x42, 0x68, 0x41, 0x99, 0x2d, 0x0f, 0xb0, 0x54, 0xbb, 0x16,
];

fn xtime(x: u8) -> u8 {
    (x << 1) ^ if x & 0x80 != 0 { 0x1b } else { 0 }
}

fn aes256_expand_key(key: &[u8; 32]) -> [[u8; 16]; 15] {
    let mut w = [[0u8; 4]; 60];
    for i in 0..8 {
        w[i].copy_from_slice(&key[i * 4..i * 4 + 4]);
    }
    let mut rcon = 1u8;
    for i in 8..60 {
        let mut temp = w[i - 1];
        if i % 8 == 0 {
            temp = [
                AES_SBOX[temp[1] as usize] ^ rcon,
                AES_SBOX[temp[2] as usize],
                AES_SBOX[temp[3] as usize],
                AES_SBOX[temp[0] as usize],
            ];
            rcon = xtime(rcon);
        } else if i % 8 == 4 {
            for b in &mut temp {
                *b = AES_SBOX[*b as usize];
            }
        }
        for j in 0..4 {
            w[i][j] = w[i - 8][j] ^ temp[j];
        }
    }
    let mut rk = [[0u8; 16]; 15];
    for r in 0..15 {
        for c in 0..4 {
            rk[r][c * 4..c * 4 + 4].copy_from_slice(&w[r * 4 + c]);
        }
    }
    rk
}

fn aes256_encrypt_block(rk: &[[u8; 16]; 15], block: &mut [u8; 16]) {
    for (b, k) in block.iter_mut().zip(&rk[0]) {
        *b ^= *k;
    }
    for (round, round_key) in rk.iter().enumerate().skip(1) {
        for b in block.iter_mut() {
            *b = AES_SBOX[*b as usize];
        }
        let s = *block;
        // ShiftRows (column-major layout)
        *block = [
            s[0], s[5], s[10], s[15], s[4], s[9], s[14], s[3], s[8], s[13], s[2], s[7], s[12],
            s[1], s[6], s[11],
        ];
        if round != 14 {
            for col in 0..4 {
                let i = col * 4;
                let (a0, a1, a2, a3) = (block[i], block[i + 1], block[i + 2], block[i + 3]);
                let t = a0 ^ a1 ^ a2 ^ a3;
                block[i] ^= t ^ xtime(a0 ^ a1);
                block[i + 1] ^= t ^ xtime(a1 ^ a2);
                block[i + 2] ^= t ^ xtime(a2 ^ a3);
                block[i + 3] ^= t ^ xtime(a3 ^ a0);
            }
        }
        for (b, k) in block.iter_mut().zip(round_key) {
            *b ^= *k;
        }
    }
}

fn aes256_cbc_encrypt(key: &[u8; 32], iv: &[u8; 16], plaintext: &[u8]) -> Vec<u8> {
    let rk = aes256_expand_key(key);
    let pad = 16 - (plaintext.len() % 16);
    let mut padded = Vec::with_capacity(plaintext.len() + pad);
    padded.extend_from_slice(plaintext);
    padded.resize(plaintext.len() + pad, pad as u8);
    let mut prev = *iv;
    for chunk in padded.as_chunks_mut::<16>().0 {
        let mut block = [0u8; 16];
        for i in 0..16 {
            block[i] = chunk[i] ^ prev[i];
        }
        aes256_encrypt_block(&rk, &mut block);
        *chunk = block;
        prev = block;
    }
    padded
}

struct Salsa20Stream {
    key: [u8; 32],
    iv: [u8; 8],
    counter: u64,
    buf: [u8; 64],
    pos: usize,
}

impl Salsa20Stream {
    fn from_protected_stream_key(stream_key: &[u8]) -> Self {
        let key: [u8; 32] = Sha256::digest(stream_key).into();
        Self {
            key,
            iv: [0xE8, 0x30, 0x09, 0x4B, 0x97, 0x20, 0x5D, 0x2A],
            counter: 0,
            buf: [0; 64],
            pos: 64,
        }
    }

    fn next_block(&mut self) {
        fn qr(x: &mut [u32; 16], a: usize, b: usize, c: usize, d: usize) {
            x[b] ^= x[a].wrapping_add(x[d]).rotate_left(7);
            x[c] ^= x[b].wrapping_add(x[a]).rotate_left(9);
            x[d] ^= x[c].wrapping_add(x[b]).rotate_left(13);
            x[a] ^= x[d].wrapping_add(x[c]).rotate_left(18);
        }
        let u = |s: &[u8]| u32::from_le_bytes(s.try_into().unwrap());
        let sigma = b"expand 32-byte k";
        let s = [
            u(&sigma[0..4]),
            u(&self.key[0..4]),
            u(&self.key[4..8]),
            u(&self.key[8..12]),
            u(&self.key[12..16]),
            u(&sigma[4..8]),
            u(&self.iv[0..4]),
            u(&self.iv[4..8]),
            self.counter as u32,
            (self.counter >> 32) as u32,
            u(&sigma[8..12]),
            u(&self.key[16..20]),
            u(&self.key[20..24]),
            u(&self.key[24..28]),
            u(&self.key[28..32]),
            u(&sigma[12..16]),
        ];
        let mut x = s;
        for _ in 0..10 {
            qr(&mut x, 0, 4, 8, 12);
            qr(&mut x, 5, 9, 13, 1);
            qr(&mut x, 10, 14, 2, 6);
            qr(&mut x, 15, 3, 7, 11);
            qr(&mut x, 0, 1, 2, 3);
            qr(&mut x, 5, 6, 7, 4);
            qr(&mut x, 10, 11, 8, 9);
            qr(&mut x, 15, 12, 13, 14);
        }
        for i in 0..16 {
            self.buf[i * 4..i * 4 + 4].copy_from_slice(&x[i].wrapping_add(s[i]).to_le_bytes());
        }
        self.counter += 1;
        self.pos = 0;
    }

    fn encrypt_b64(&mut self, plaintext: &[u8]) -> String {
        let mut out = plaintext.to_vec();
        for b in &mut out {
            if self.pos == 64 {
                self.next_block();
            }
            *b ^= self.buf[self.pos];
            self.pos += 1;
        }
        STANDARD.encode(out)
    }
}

#[derive(Clone)]
struct Kdbx3FixtureSpec {
    minor: u16,
    rounds: u64,
    compressed: bool,
    inner_stream_id: u32,
    include_header_hash: bool,
    corrupt_header_hash: bool,
    outer_comment: Option<Vec<u8>>,
    bad_block_id: bool,
    bad_block_hash: bool,
    keyfile_canonical: Option<String>,
}

impl Default for Kdbx3FixtureSpec {
    fn default() -> Self {
        Self {
            minor: 1,
            rounds: 10,
            compressed: true,
            inner_stream_id: 2, // Salsa20
            include_header_hash: true,
            corrupt_header_hash: false,
            outer_comment: None,
            bad_block_id: false,
            bad_block_hash: false,
            keyfile_canonical: None,
        }
    }
}

fn push_kdbx3_tlv(out: &mut Vec<u8>, kind: u8, value: &[u8]) {
    out.push(kind);
    out.extend_from_slice(&(value.len() as u16).to_le_bytes());
    out.extend_from_slice(value);
}

fn build_kdbx3_bytes(
    password: &str,
    spec: &Kdbx3FixtureSpec,
    build_xml: impl FnOnce(&str, &mut Salsa20Stream) -> String,
) -> Vec<u8> {
    let master_seed = [0x11_u8; 32];
    let transform_seed = [0x22_u8; 32];
    let iv = [0x33_u8; 16];
    let protected_stream_key = [0x44_u8; 32];
    let stream_start = [0x55_u8; 32];

    let mut header = vec![
        0x03,
        0xd9,
        0xa2,
        0x9a,
        0x67,
        0xfb,
        0x4b,
        0xb5,
        spec.minor.to_le_bytes()[0],
        spec.minor.to_le_bytes()[1],
        3,
        0,
    ];
    let aes256_uuid = [
        0x31, 0xc1, 0xf2, 0xe6, 0xbf, 0x71, 0x43, 0x50, 0xbe, 0x58, 0x05, 0x21, 0x6a, 0xfc, 0x5a,
        0xff,
    ];
    if let Some(comment) = &spec.outer_comment {
        push_kdbx3_tlv(&mut header, 1, comment);
    }
    push_kdbx3_tlv(&mut header, 2, &aes256_uuid);
    push_kdbx3_tlv(
        &mut header,
        3,
        &(if spec.compressed { 1u32 } else { 0u32 }).to_le_bytes(),
    );
    push_kdbx3_tlv(&mut header, 4, &master_seed);
    push_kdbx3_tlv(&mut header, 5, &transform_seed);
    push_kdbx3_tlv(&mut header, 6, &spec.rounds.to_le_bytes());
    push_kdbx3_tlv(&mut header, 7, &iv);
    push_kdbx3_tlv(&mut header, 8, &protected_stream_key);
    push_kdbx3_tlv(&mut header, 9, &stream_start);
    push_kdbx3_tlv(&mut header, 10, &spec.inner_stream_id.to_le_bytes());
    push_kdbx3_tlv(&mut header, 0, &[0x0d, 0x0a, 0x0d, 0x0a]);

    let mut header_hash: [u8; 32] = Sha256::digest(&header).into();
    if spec.corrupt_header_hash {
        header_hash[0] ^= 0xff;
    }
    let header_hash_tag = if spec.include_header_hash {
        format!("<HeaderHash>{}</HeaderHash>", STANDARD.encode(header_hash))
    } else {
        String::new()
    };

    let mut salsa = Salsa20Stream::from_protected_stream_key(&protected_stream_key);
    let xml = build_xml(&header_hash_tag, &mut salsa);

    let payload_data = if spec.compressed {
        let mut gz = GzEncoder::new(Vec::new(), Compression::default());
        gz.write_all(xml.as_bytes()).unwrap();
        gz.finish().unwrap()
    } else {
        xml.into_bytes()
    };

    let mut block_stream = Vec::new();
    block_stream.extend_from_slice(&stream_start);
    let block_id_0 = if spec.bad_block_id { 7u32 } else { 0u32 };
    let mut block_hash_0: [u8; 32] = Sha256::digest(&payload_data).into();
    if spec.bad_block_hash {
        block_hash_0[0] ^= 0x01;
    }
    block_stream.extend_from_slice(&block_id_0.to_le_bytes());
    block_stream.extend_from_slice(&block_hash_0);
    block_stream.extend_from_slice(&(payload_data.len() as u32).to_le_bytes());
    block_stream.extend_from_slice(&payload_data);
    // Terminating zero-length block
    block_stream.extend_from_slice(&1u32.to_le_bytes());
    block_stream.extend_from_slice(&[0u8; 32]);
    block_stream.extend_from_slice(&0u32.to_le_bytes());

    let pw_hash: [u8; 32] = Sha256::digest(password.as_bytes()).into();
    let composite_key: [u8; 32] = if let Some(hex_kf) = &spec.keyfile_canonical {
        let kf_bytes = hex::decode(hex_kf).unwrap();
        let mut hasher = Sha256::new();
        hasher.update(pw_hash);
        hasher.update(kf_bytes);
        hasher.finalize().into()
    } else {
        Sha256::digest(pw_hash).into()
    };

    let rk = aes256_expand_key(&transform_seed);
    let mut left: [u8; 16] = composite_key[..16].try_into().unwrap();
    let mut right: [u8; 16] = composite_key[16..].try_into().unwrap();
    for _ in 0..spec.rounds {
        aes256_encrypt_block(&rk, &mut left);
        aes256_encrypt_block(&rk, &mut right);
    }
    let mut transformed_input = [0u8; 32];
    transformed_input[..16].copy_from_slice(&left);
    transformed_input[16..].copy_from_slice(&right);
    let transformed_key: [u8; 32] = Sha256::digest(transformed_input).into();

    let mut mk_hasher = Sha256::new();
    mk_hasher.update(master_seed);
    mk_hasher.update(transformed_key);
    let master_key: [u8; 32] = mk_hasher.finalize().into();

    let encrypted_payload = aes256_cbc_encrypt(&master_key, &iv, &block_stream);
    let mut out = header;
    out.extend_from_slice(&encrypted_payload);
    out
}

fn gzip_bytes(data: &[u8]) -> Vec<u8> {
    let mut gz = GzEncoder::new(Vec::new(), Compression::default());
    gz.write_all(data).unwrap();
    gz.finish().unwrap()
}

fn save_kdbx4(db: &Database, password: &str, canonical_keyfile: Option<&str>) -> Vec<u8> {
    let digest = password_digest(password);
    let key = key_with_factors(&digest, canonical_keyfile).unwrap();
    let mut out = Vec::new();
    db.save(&mut out, key).unwrap();
    out
}

// ---------------------------------------------------------------------------
// 1. Version classification & step-chain extensibility tests
// ---------------------------------------------------------------------------

#[test]
fn version_capability_classifies_legacy_native_and_future_versions() {
    assert_eq!(
        classify_version(&DatabaseVersion::KDB(1)),
        VersionCapability::TooOld(None)
    );
    assert_eq!(
        classify_version(&DatabaseVersion::KDB2(0)),
        VersionCapability::TooOld(None)
    );
    assert_eq!(
        classify_version(&DatabaseVersion::KDB3(0)),
        VersionCapability::MigrateOnly {
            version: KdbxVersion::V3_0,
            target: KdbxVersion::V4_1,
        }
    );
    assert_eq!(
        classify_version(&DatabaseVersion::KDB3(1)),
        VersionCapability::MigrateOnly {
            version: KdbxVersion::V3_1,
            target: KdbxVersion::V4_1,
        }
    );
    assert_eq!(
        classify_version(&DatabaseVersion::KDB4(0)),
        VersionCapability::Native {
            version: KdbxVersion::V4_0,
            upgrade_target: Some(KdbxVersion::V4_1),
        }
    );
    assert_eq!(
        classify_version(&DatabaseVersion::KDB4(1)),
        VersionCapability::Native {
            version: KdbxVersion::V4_1,
            upgrade_target: None,
        }
    );
    assert_eq!(
        classify_version(&DatabaseVersion::KDB4(2)),
        VersionCapability::TooNew(KdbxVersion::new(4, 2))
    );
}

#[test]
fn step_planner_composes_multi_hop_upgrades_and_supports_future_4_2_extension() {
    let steps_31 = plan_steps(KdbxVersion::V3_1, KdbxVersion::V4_1).unwrap();
    assert_eq!(
        steps_31.iter().map(|s| (s.from, s.to)).collect::<Vec<_>>(),
        vec![
            (KdbxVersion::V3_1, KdbxVersion::V4_0),
            (KdbxVersion::V4_0, KdbxVersion::V4_1),
        ]
    );

    let steps_30 = plan_steps(KdbxVersion::V3_0, KdbxVersion::V4_1).unwrap();
    assert_eq!(steps_30.len(), 3);

    // Reject same-version and downgrade attempts.
    assert_eq!(
        plan_steps(KdbxVersion::V4_1, KdbxVersion::V4_1).err(),
        Some(MigrationError::AlreadyAtOrAboveTarget {
            current: KdbxVersion::V4_1,
            target: KdbxVersion::V4_1,
        })
    );
    assert_eq!(
        plan_steps(KdbxVersion::V4_1, KdbxVersion::V4_0).err(),
        Some(MigrationError::AlreadyAtOrAboveTarget {
            current: KdbxVersion::V4_1,
            target: KdbxVersion::V4_0,
        })
    );
    assert_eq!(
        plan_steps(KdbxVersion::V4_0, KdbxVersion::new(4, 2)).err(),
        Some(MigrationError::UnsupportedTarget(KdbxVersion::new(4, 2)))
    );

    // Adding a hypothetical 4.1 -> 4.2 step automatically composes 3.1 -> 4.2 with zero planner changes.
    fn synthetic_step_41_to_42(
        db: &mut Database,
        _options: &MigrationOptions,
        _kdf: &KdfConfig,
    ) -> Result<(), MigrationError> {
        db.config.version = DatabaseVersion::KDB4(2);
        Ok(())
    }
    let v42 = KdbxVersion::new(4, 2);
    let mut extended = MIGRATION_STEPS.to_vec();
    extended.push(MigrationStepSpec {
        from: KdbxVersion::V4_1,
        to: v42,
        apply: synthetic_step_41_to_42,
    });
    let chain = plan_steps_in(&extended, KdbxVersion::V3_1, v42).unwrap();
    assert_eq!(
        chain.iter().map(|s| (s.from, s.to)).collect::<Vec<_>>(),
        vec![
            (KdbxVersion::V3_1, KdbxVersion::V4_0),
            (KdbxVersion::V4_0, KdbxVersion::V4_1),
            (KdbxVersion::V4_1, v42),
        ]
    );
}

// ---------------------------------------------------------------------------
// 2. Full-field KDBX 3.1 -> 4.1 transcoding tests
// ---------------------------------------------------------------------------

#[test]
fn kdbx31_full_feature_vault_migrates_losslessly_to_kdbx41_with_argon2id_and_chacha20() {
    let icon_uuid = "AQEBAQEBAQEBAQEBAQEBAQ==";
    let root_uuid = "AQAAAAAAAAAAAAAAAAAAAA==";
    let work_uuid = "AgAAAAAAAAAAAAAAAAAAAA==";
    let trash_uuid = "AwAAAAAAAAAAAAAAAAAAAA==";
    let entry_uuid = "BAAAAAAAAAAAAAAAAAAAAA==";
    let deleted_uuid = "BQAAAAAAAAAAAAAAAAAAAA==";
    let dangling_nav_uuid = "BgAAAAAAAAAAAAAAAAAAAA==";

    let raw_att_0 = b"plain-uncompressed-attachment".to_vec();
    let raw_att_3 = b"gzipped-protected-secret-attachment-content".to_vec();
    let raw_att_7 = b"orphan-binary-preserved".to_vec();

    let kdbx3_bytes = build_kdbx3_bytes(
        PASSWORD,
        &Kdbx3FixtureSpec::default(),
        |header_hash, salsa| {
            let b0 = STANDARD.encode(&raw_att_0);
            // Compressed + Protected binary is encrypted with Salsa20 in KDBX 3.1 (verified against KeePassXC 2.8.0).
            let b3 = salsa.encrypt_b64(&gzip_bytes(&raw_att_3));
            let b7 = STANDARD.encode(&raw_att_7);
            // Document order: fields before <History>, <History> protected password, then field after <History> (pykeepass order).
            let pw_live = salsa.encrypt_b64("S3cr3t<&>\"'密码🔐".as_bytes());
            let pw_hist = salsa.encrypt_b64(b"old-synthetic-pw");
            let otp_after_hist = salsa.encrypt_b64(b"otpauth://totp/Keeva?secret=JBSWY3DPEHPK3PXP");

            format!(
                r#"<?xml version="1.0" encoding="utf-8" standalone="yes"?>
<KeePassFile>
  <Meta>
    <Generator>KeePass</Generator>
    {header_hash}
    <DatabaseName>Legacy 3.1 Vault</DatabaseName>
    <DatabaseNameChanged>2021-03-14T15:09:26Z</DatabaseNameChanged>
    <DatabaseDescription>Migrated from 3.1</DatabaseDescription>
    <DefaultUserName>alice</DefaultUserName>
    <MaintenanceHistoryDays>365</MaintenanceHistoryDays>
    <Color>#336699</Color>
    <MasterKeyChanged>2021-03-14T15:09:26Z</MasterKeyChanged>
    <MasterKeyChangeRec>-1</MasterKeyChangeRec>
    <MasterKeyChangeForce>-1</MasterKeyChangeForce>
    <MemoryProtection>
      <ProtectTitle>False</ProtectTitle>
      <ProtectUserName>False</ProtectUserName>
      <ProtectPassword>True</ProtectPassword>
      <ProtectURL>False</ProtectURL>
      <ProtectNotes>True</ProtectNotes>
    </MemoryProtection>
    <CustomIcons>
      <Icon>
        <UUID>{icon_uuid}</UUID>
        <Data>iVBORw0KGgo=</Data>
      </Icon>
    </CustomIcons>
    <RecycleBinEnabled>True</RecycleBinEnabled>
    <RecycleBinUUID>{trash_uuid}</RecycleBinUUID>
    <RecycleBinChanged>2021-03-14T15:09:26Z</RecycleBinChanged>
    <LastSelectedGroup>{dangling_nav_uuid}</LastSelectedGroup>
    <HistoryMaxItems>15</HistoryMaxItems>
    <HistoryMaxSize>6291456</HistoryMaxSize>
    <Binaries>
      <Binary ID="0" Compressed="False" Protected="False">{b0}</Binary>
      <Binary ID="3" Compressed="True" Protected="True">{b3}</Binary>
      <Binary ID="5" Compressed="True"/>
      <Binary ID="7" Compressed="False">{b7}</Binary>
    </Binaries>
  </Meta>
  <Root>
    <Group>
      <UUID>{root_uuid}</UUID>
      <Name>Root</Name>
      <IconID>48</IconID>
      <Times>
        <CreationTime>2020-01-01T00:00:00Z</CreationTime>
        <LastModificationTime>2021-03-14T15:09:26Z</LastModificationTime>
        <ExpiryTime>2030-01-01T00:00:00Z</ExpiryTime>
        <Expires>False</Expires>
        <UsageCount>3</UsageCount>
      </Times>
      <IsExpanded>True</IsExpanded>
      <EnableAutoType>null</EnableAutoType>
      <EnableSearching>True</EnableSearching>
      <Group>
        <UUID>{work_uuid}</UUID>
        <Name>Work</Name>
        <Notes>Ops folder</Notes>
        <IconID>19</IconID>
        <CustomIconUUID>{icon_uuid}</CustomIconUUID>
        <EnableAutoType>False</EnableAutoType>
        <EnableSearching>null</EnableSearching>
        <Entry>
          <UUID>{entry_uuid}</UUID>
          <IconID>12</IconID>
          <CustomIconUUID>{icon_uuid}</CustomIconUUID>
          <ForegroundColor>#112233</ForegroundColor>
          <BackgroundColor>#ddeeff</BackgroundColor>
          <OverrideURL>cmd://open</OverrideURL>
          <Tags>prod, ops	critical;zh-标签</Tags>
          <Times>
            <CreationTime>2021-01-02T03:04:05Z</CreationTime>
            <LastModificationTime>2022-05-06T07:08:09Z</LastModificationTime>
            <LastAccessTime>2022-05-06T07:08:09Z</LastAccessTime>
            <ExpiryTime>2029-12-31T23:59:59Z</ExpiryTime>
            <Expires>True</Expires>
            <UsageCount>42</UsageCount>
            <LocationChanged>2021-01-02T03:04:05Z</LocationChanged>
          </Times>
          <String><Key>Title</Key><Value>Prod &amp; Staging</Value></String>
          <String><Key>UserName</Key><Value>  padded-user  </Value></String>
          <String><Key>Password</Key><Value Protected="True">{pw_live}</Value></String>
          <String><Key>EmptyField</Key><Value/></String>
          <Binary><Key>plain.txt</Key><Value Ref="0"/></Binary>
          <Binary><Key>secret.bin</Key><Value Ref="3"/></Binary>
          <Binary><Key>empty.bin</Key><Value Ref="5"/></Binary>
          <AutoType>
            <Enabled>True</Enabled>
            <DataTransferObfuscation>1</DataTransferObfuscation>
            <DefaultSequence>{{USERNAME}}{{TAB}}{{PASSWORD}}{{ENTER}}</DefaultSequence>
            <Association>
              <Window>*Console*</Window>
              <KeystrokeSequence>{{PASSWORD}}{{ENTER}}</KeystrokeSequence>
            </Association>
          </AutoType>
          <History>
            <Entry>
              <UUID>{entry_uuid}</UUID>
              <String><Key>Title</Key><Value>Prod Old</Value></String>
              <String><Key>Password</Key><Value Protected="True">{pw_hist}</Value></String>
              <Binary><Key>secret.bin</Key><Value Ref="3"/></Binary>
            </Entry>
          </History>
          <String><Key>otp</Key><Value Protected="True">{otp_after_hist}</Value></String>
        </Entry>
      </Group>
      <Group>
        <UUID>{trash_uuid}</UUID>
        <Name>Recycle Bin</Name>
      </Group>
    </Group>
    <DeletedObjects>
      <DeletedObject>
        <UUID>{deleted_uuid}</UUID>
        <DeletionTime>2021-06-07T08:09:10Z</DeletionTime>
      </DeletedObject>
    </DeletedObjects>
  </Root>
</KeePassFile>"#
            )
        },
    );

    assert_eq!(
        inspect_version(&kdbx3_bytes),
        Ok(VersionCapability::MigrateOnly {
            version: KdbxVersion::V3_1,
            target: KdbxVersion::V4_1,
        })
    );

    let digest = password_digest(PASSWORD);
    let migrated = migrate_with_factors_and_kdf(
        &kdbx3_bytes,
        &digest,
        None,
        None,
        &MigrationOptions::default(),
        &fast_argon2id(),
    )
    .expect("migrate KDBX 3.1 to 4.1");

    // Verify migration report.
    assert_eq!(migrated.report.from, KdbxVersion::V3_1);
    assert_eq!(migrated.report.to, KdbxVersion::V4_1);
    assert_eq!(migrated.report.steps.len(), 2);
    assert_eq!(migrated.report.kdf_before, KdfKind::AesKdf);
    assert_eq!(migrated.report.kdf_after, KdfKind::Argon2id);
    assert_eq!(
        migrated.report.inner_cipher_before,
        InnerCipherKind::Salsa20
    );
    assert_eq!(
        migrated.report.inner_cipher_after,
        InnerCipherKind::ChaCha20
    );
    assert_eq!(migrated.report.entries, 1);
    assert_eq!(migrated.report.groups, 3);
    assert_eq!(migrated.report.history_versions, 1);
    assert_eq!(migrated.report.attachments, 4); // including empty and orphan binaries
    assert_eq!(migrated.report.custom_icons, 1);
    assert_eq!(migrated.report.header_hash_verified, Some(true));

    // Verify output is standard KDBX 4.1 with Argon2id + ChaCha20 + AES-256 + GZip.
    assert_eq!(super::super::inspect_header(&migrated.bytes), Ok(1));
    assert_eq!(
        super::super::inspect_kdf(&migrated.bytes),
        Ok(KdfKind::Argon2id)
    );

    let reopened = super::super::read(&migrated.bytes, PASSWORD).expect("reopen migrated 4.1");
    assert_eq!(reopened.config.version, DatabaseVersion::KDB4(1));
    assert_eq!(
        reopened.config.outer_cipher_config,
        OuterCipherConfig::AES256
    );
    assert_eq!(reopened.config.compression_config, CompressionConfig::GZip);
    assert_eq!(
        reopened.config.inner_cipher_config,
        InnerCipherConfig::ChaCha20
    );
    assert_eq!(
        reopened.meta.database_name.as_deref(),
        Some("Legacy 3.1 Vault")
    );
    assert_eq!(reopened.meta.default_username.as_deref(), Some("alice"));
    assert_eq!(reopened.meta.history_max_items, Some(15));
    assert_eq!(reopened.meta.history_max_size, Some(6_291_456));
    assert_eq!(reopened.deleted_objects.len(), 1);
    assert_eq!(reopened.num_custom_icons(), 1);

    let root = reopened.root();
    assert_eq!(root.enable_autotype, None);
    assert_eq!(root.enable_searching, Some(true));
    let work = root.group_by_name("Work").expect("Work group");
    assert_eq!(work.notes.as_deref(), Some("Ops folder"));
    assert_eq!(work.enable_autotype, Some(false));
    assert_eq!(work.enable_searching, None);
    assert!(work.custom_icon().is_some());

    let entry = work.entries().next().expect("migrated entry");
    assert_eq!(entry.get_title(), Some("Prod & Staging"));
    assert_eq!(entry.get_username(), Some("  padded-user  "));
    assert_eq!(entry.get_password(), Some("S3cr3t<&>\"'密码🔐"));
    assert!(entry.fields[fields::PASSWORD].is_protected());
    assert_eq!(entry.get("EmptyField"), Some(""));
    assert_eq!(
        entry.get("otp"),
        Some("otpauth://totp/Keeva?secret=JBSWY3DPEHPK3PXP")
    );
    assert!(entry.fields["otp"].is_protected());
    assert_eq!(entry.tags, vec!["prod", "ops", "critical", "zh-标签"]);
    assert_eq!(entry.override_url.as_deref(), Some("cmd://open"));
    assert!(entry.quality_check);
    assert_eq!(entry.times.usage_count, Some(42));
    assert_eq!(entry.times.expires, Some(true));

    // Verify sparse attachments were densely remapped & shared with history.
    assert_eq!(
        entry.attachment_data_by_name("plain.txt").unwrap().get(),
        &raw_att_0
    );
    let secret_att = entry.attachment_data_by_name("secret.bin").unwrap();
    assert!(secret_att.is_protected());
    assert_eq!(secret_att.get(), &raw_att_3);
    assert!(
        entry
            .attachment_data_by_name("empty.bin")
            .unwrap()
            .get()
            .is_empty()
    );

    let hist = entry.historical(0).expect("history snapshot");
    assert_eq!(hist.get_title(), Some("Prod Old"));
    assert_eq!(hist.get_password(), Some("old-synthetic-pw"));
    assert_eq!(
        hist.attachment_data_by_name("secret.bin").unwrap().get(),
        &raw_att_3
    );

    // Ensure the migrated 4.1 vault passes Keeva's strict CertifiedSource write admission (so it is immediately editable!).
    let certified = writer::CertifiedSource::open(&migrated.bytes, &digest, None)
        .expect("migrated 4.1 must be immediately certified-writable");
    let edited = certified
        .prepare(|db| {
            // 4.1-only feature: group tags must now succeed cleanly!
            db.root_mut()
                .group_by_name_mut("Work")
                .unwrap()
                .tags
                .push("v41-tag".to_owned());
            Ok(())
        })
        .expect("save 4.1-only group tags after migration");
    let after_edit = super::super::read(edited.encrypted_bytes(), PASSWORD).unwrap();
    assert_eq!(
        after_edit.root().group_by_name("Work").unwrap().tags,
        vec!["v41-tag"]
    );
}

#[test]
fn kdbx31_missing_fields_uncompressed_plain_stream_and_absent_header_hash_migrate_cleanly() {
    let spec = Kdbx3FixtureSpec {
        minor: 0, // KDBX 3.0 -> 3.1 -> 4.0 -> 4.1 (3 hops!)
        compressed: false,
        inner_stream_id: 0, // Plain
        include_header_hash: false,
        ..Default::default()
    };
    let bytes = build_kdbx3_bytes(PASSWORD, &spec, |_, _| {
        // Minimal XML: no <HeaderHash>, no <MemoryProtection>, no <Times> on group,
        // missing <ExpiryTime> on entry 1, empty <ExpiryTime/> on entry 2, empty <Tags/>,
        // empty optional UUIDs, UTF-8 BOM prefix.
        "\u{feff}<?xml version=\"1.0\" encoding=\"UTF-8\"?>\
        <KeePassFile>\
          <Meta><RecycleBinUUID/><LastSelectedGroup/></Meta>\
          <Root><Group><UUID>AQAAAAAAAAAAAAAAAAAAAA==</UUID><Name>Minimal</Name>\
            <Entry><UUID>AgAAAAAAAAAAAAAAAAAAAA==</UUID><Tags/>\
              <Times><CreationTime>2020-02-02T02:02:02Z</CreationTime></Times>\
              <String><Key>Title</Key><Value>MissingExpiry</Value></String>\
            </Entry>\
            <Entry><UUID>AwAAAAAAAAAAAAAAAAAAAA==</UUID>\
              <Times><ExpiryTime/></Times>\
              <String><Key>Title</Key><Value>EmptyExpiry</Value></String>\
            </Entry>\
          </Group></Root>\
        </KeePassFile>"
            .to_owned()
    });

    let digest = password_digest(PASSWORD);
    let migrated = migrate_with_factors_and_kdf(
        &bytes,
        &digest,
        None,
        None,
        &MigrationOptions::default(),
        &fast_argon2id(),
    )
    .expect("migrate minimal KDBX 3.0");

    assert_eq!(migrated.report.from, KdbxVersion::V3_0);
    assert_eq!(migrated.report.steps.len(), 3);
    assert_eq!(migrated.report.header_hash_verified, Some(false));
    assert_eq!(migrated.report.inner_cipher_before, InnerCipherKind::Plain);
    assert_eq!(
        migrated.report.inner_cipher_after,
        InnerCipherKind::ChaCha20
    );

    let reopened = super::super::read(&migrated.bytes, PASSWORD).unwrap();
    assert_eq!(reopened.config.compression_config, CompressionConfig::None);
    assert!(reopened.meta.memory_protection.is_none());
    assert!(reopened.meta.recyclebin_uuid.is_none());
    let root = reopened.root();
    let e1 = root.entry_by_name("MissingExpiry").unwrap();
    let e2 = root.entry_by_name("EmptyExpiry").unwrap();
    assert_eq!(e1.times.expiry, e2.times.expiry);
    assert!(e1.times.last_modification.is_none());
    assert!(e1.tags.is_empty());
}

#[test]
fn kdbx31_with_compound_keyfile_preserves_keyfile_factor_and_default_kdf_roundtrips() {
    let generated = GeneratedKeyFile::generate().unwrap();
    let spec = Kdbx3FixtureSpec {
        keyfile_canonical: Some(generated.canonical.to_string()),
        ..Default::default()
    };
    let bytes = build_kdbx3_bytes(PASSWORD, &spec, |header_hash, salsa| {
        let pw = salsa.encrypt_b64(b"compound-pw");
        format!(
            "<KeePassFile><Meta>{header_hash}</Meta><Root><Group>\
            <UUID>AQAAAAAAAAAAAAAAAAAAAA==</UUID><Name>Root</Name>\
            <Entry><UUID>AgAAAAAAAAAAAAAAAAAAAA==</UUID>\
            <String><Key>Title</Key><Value>Keyed</Value></String>\
            <String><Key>Password</Key><Value Protected=\"True\">{pw}</Value></String>\
            </Entry></Group></Root></KeePassFile>"
        )
    });
    let digest = password_digest(PASSWORD);

    // Missing keyfile -> WrongPassword.
    assert_eq!(
        migrate_with_factors_and_kdf(
            &bytes,
            &digest,
            None,
            None,
            &MigrationOptions::default(),
            &fast_argon2id(),
        )
        .err(),
        Some(MigrationError::WrongPassword)
    );

    // Real default_kdf() (64 MiB Argon2id) with keyfile succeeds and enforces keyfile on output.
    let migrated = migrate_with_factors(
        &bytes,
        &digest,
        Some(&generated.canonical),
        None,
        &MigrationOptions::default(),
    )
    .expect("migrate keyed 3.1 with default Argon2id");
    assert_eq!(
        super::super::read(&migrated.bytes, PASSWORD).err(),
        Some(ReadError::WrongPassword)
    );
    let reopened = super::super::read_with_canonical_factors(
        &migrated.bytes,
        &digest,
        Some(&generated.canonical),
    )
    .expect("open migrated 4.1 with same keyfile");
    assert_eq!(
        reopened
            .root()
            .entry_by_name("Keyed")
            .unwrap()
            .get_password(),
        Some("compound-pw")
    );
}

// ---------------------------------------------------------------------------
// 3. KDBX 4.0 -> 4.1 transcoding & KDF policy tests
// ---------------------------------------------------------------------------

#[test]
fn kdbx40_migrates_to_41_with_kdf_policies_and_preserves_public_custom_data() {
    use keepass::config::VariantDictionary;

    let mut db = Database::new();
    db.config.version = DatabaseVersion::KDB4(0);
    db.config.kdf_config = KdfConfig::Aes { rounds: 25 };
    let mut pcd = VariantDictionary::new();
    pcd.set("plugin.key", "opaque-value".to_owned());
    db.config.public_custom_data = Some(pcd);
    db.meta.database_name = Some("Vault 4.0".to_owned());
    db.meta.custom_data.insert(
        "ascii_like_b64".to_owned(),
        CustomDataItem {
            value: Some(CustomDataValue::String("test".to_owned())),
            last_modification_time: None,
        },
    );
    {
        let mut root = db.root_mut();
        let mut entry = root.add_entry();
        entry.set_unprotected(fields::TITLE, "Bank");
        entry.set_protected(fields::PASSWORD, "synthetic-40-pw");
        entry.add_attachment("doc.txt", Value::protected(b"pdf-bytes".to_vec()));
        let snap = (*entry).clone();
        entry.history.get_or_insert_default().append_entry(snap);
    }
    let raw40 = save_kdbx4(&db, PASSWORD, None);
    let digest = password_digest(PASSWORD);

    // Policy 1: UpgradeWhenLegacy keeps existing 4.0 AES-KDF.
    let kept = migrate_with_factors_and_kdf(
        &raw40,
        &digest,
        None,
        None,
        &MigrationOptions {
            target: KdbxVersion::V4_1,
            kdf_policy: KdfUpgradePolicy::UpgradeWhenLegacy,
        },
        &fast_argon2id(),
    )
    .expect("migrate 4.0 -> 4.1 keeping KDF");
    assert_eq!(kept.report.from, KdbxVersion::V4_0);
    assert_eq!(kept.report.to, KdbxVersion::V4_1);
    assert_eq!(kept.report.kdf_before, KdfKind::AesKdf);
    assert_eq!(kept.report.kdf_after, KdfKind::AesKdf);
    assert_eq!(kept.report.header_hash_verified, None);
    let opened_kept = super::super::read(&kept.bytes, PASSWORD).unwrap();
    assert_eq!(opened_kept.config.version, DatabaseVersion::KDB4(1));
    assert_eq!(opened_kept.config.kdf_config, KdfConfig::Aes { rounds: 25 });
    assert_eq!(
        opened_kept.config.public_custom_data,
        db.config.public_custom_data
    );

    // Policy 2: AlwaysRecommendedArgon2id upgrades 4.0 AES-KDF -> Argon2id.
    let upgraded_kdf = migrate_with_factors_and_kdf(
        &raw40,
        &digest,
        None,
        None,
        &MigrationOptions {
            target: KdbxVersion::V4_1,
            kdf_policy: KdfUpgradePolicy::AlwaysRecommendedArgon2id,
        },
        &fast_argon2id(),
    )
    .expect("migrate 4.0 -> 4.1 upgrading KDF");
    assert_eq!(upgraded_kdf.report.kdf_before, KdfKind::AesKdf);
    assert_eq!(upgraded_kdf.report.kdf_after, KdfKind::Argon2id);
    assert_eq!(
        super::super::inspect_kdf(&upgraded_kdf.bytes),
        Ok(KdfKind::Argon2id)
    );

    // Already 4.1 -> AlreadyAtOrAboveTarget (without running KDF).
    assert_eq!(
        migrate_with_factors_and_kdf(
            &upgraded_kdf.bytes,
            &digest,
            None,
            None,
            &MigrationOptions::default(),
            &fast_argon2id(),
        )
        .err(),
        Some(MigrationError::AlreadyAtOrAboveTarget {
            current: KdbxVersion::V4_1,
            target: KdbxVersion::V4_1,
        })
    );
}

// ---------------------------------------------------------------------------
// 4. Security, malformed header/stream, and strict lossless rejection tests
// ---------------------------------------------------------------------------

#[test]
fn kdbx3_security_preflight_blocks_excessive_rounds_bad_stream_and_corrupted_blocks() {
    let digest = password_digest(PASSWORD);
    let minimal_xml = |hh: &str, _: &mut Salsa20Stream| {
        format!(
            "<KeePassFile><Meta>{hh}</Meta><Root><Group><UUID>AQAAAAAAAAAAAAAAAAAAAA==</UUID><Name>R</Name></Group></Root></KeePassFile>"
        )
    };

    // Excessive AES rounds rejected BEFORE running KDF.
    let mut huge_rounds = build_kdbx3_bytes(PASSWORD, &Kdbx3FixtureSpec::default(), minimal_xml);
    // Find field 6 (kind=6, len=8,0) and overwrite u64 rounds with u64::MAX.
    let marker = [6u8, 8, 0];
    let at = huge_rounds.windows(3).position(|w| w == marker).unwrap() + 3;
    huge_rounds[at..at + 8].copy_from_slice(&u64::MAX.to_le_bytes());
    assert_eq!(
        migrate_with_factors_and_kdf(
            &huge_rounds,
            &digest,
            None,
            None,
            &MigrationOptions::default(),
            &fast_argon2id(),
        )
        .err(),
        Some(MigrationError::ResourceLimit)
    );

    // Zero rounds -> Corrupted without running KDF.
    let mut zero_rounds = huge_rounds.clone();
    zero_rounds[at..at + 8].copy_from_slice(&0u64.to_le_bytes());
    assert_eq!(
        migrate_with_factors_and_kdf(
            &zero_rounds,
            &digest,
            None,
            None,
            &MigrationOptions::default(),
            &fast_argon2id(),
        )
        .err(),
        Some(MigrationError::Corrupted)
    );

    // Unsupported inner cipher ArcFourVariant (1).
    let mut arc4 = build_kdbx3_bytes(PASSWORD, &Kdbx3FixtureSpec::default(), minimal_xml);
    let stream_marker = [10u8, 4, 0];
    let s_at = arc4.windows(3).position(|w| w == stream_marker).unwrap() + 3;
    arc4[s_at..s_at + 4].copy_from_slice(&1u32.to_le_bytes());
    assert!(matches!(
        migrate_with_factors_and_kdf(
            &arc4,
            &digest,
            None,
            None,
            &MigrationOptions::default(),
            &fast_argon2id(),
        ),
        Err(MigrationError::UnsupportedSource(_))
    ));

    // Corrupted <Meta><HeaderHash> -> Corrupted.
    let bad_hh = build_kdbx3_bytes(
        PASSWORD,
        &Kdbx3FixtureSpec {
            corrupt_header_hash: true,
            ..Default::default()
        },
        minimal_xml,
    );
    assert_eq!(
        migrate_with_factors_and_kdf(
            &bad_hh,
            &digest,
            None,
            None,
            &MigrationOptions::default(),
            &fast_argon2id(),
        )
        .err(),
        Some(MigrationError::Corrupted)
    );

    // Out-of-order block_id and corrupted block SHA-256 -> Corrupted.
    for spec in [
        Kdbx3FixtureSpec {
            bad_block_id: true,
            ..Default::default()
        },
        Kdbx3FixtureSpec {
            bad_block_hash: true,
            ..Default::default()
        },
    ] {
        let bad = build_kdbx3_bytes(PASSWORD, &spec, minimal_xml);
        assert_eq!(
            migrate_with_factors_and_kdf(
                &bad,
                &digest,
                None,
                None,
                &MigrationOptions::default(),
                &fast_argon2id(),
            )
            .err(),
            Some(MigrationError::Corrupted)
        );
    }

    // Wrong password -> WrongPassword.
    let valid = build_kdbx3_bytes(PASSWORD, &Kdbx3FixtureSpec::default(), minimal_xml);
    assert_eq!(
        migrate_with_factors_and_kdf(
            &valid,
            &password_digest("wrong-synthetic-pw"),
            None,
            None,
            &MigrationOptions::default(),
            &fast_argon2id(),
        )
        .err(),
        Some(MigrationError::WrongPassword)
    );
}

#[test]
fn kdbx3_strict_lossless_audit_rejects_unmodeled_xml_comments_duplicates_and_dangling_refs() {
    let digest = password_digest(PASSWORD);

    // Outer header comment -> UnmodeledData.
    let with_comment = build_kdbx3_bytes(
        PASSWORD,
        &Kdbx3FixtureSpec {
            outer_comment: Some(b"unmodeled header comment".to_vec()),
            ..Default::default()
        },
        |hh, _| {
            format!(
                "<KeePassFile><Meta>{hh}</Meta><Root><Group><UUID>AQAAAAAAAAAAAAAAAAAAAA==</UUID><Name>R</Name></Group></Root></KeePassFile>"
            )
        },
    );
    assert_eq!(
        migrate_with_factors_and_kdf(
            &with_comment,
            &digest,
            None,
            None,
            &MigrationOptions::default(),
            &fast_argon2id(),
        )
        .err(),
        Some(MigrationError::UnmodeledData)
    );

    let cases = [
        (
            "<KeePassFile><Meta><UnknownTag>x</UnknownTag></Meta><Root><Group><UUID>AQAAAAAAAAAAAAAAAAAAAA==</UUID><Name>R</Name></Group></Root></KeePassFile>",
            MigrationError::UnmodeledData,
        ),
        (
            "<KeePassFile><Meta><!-- comment --></Meta><Root><Group><UUID>AQAAAAAAAAAAAAAAAAAAAA==</UUID><Name>R</Name></Group></Root></KeePassFile>",
            MigrationError::UnmodeledData,
        ),
        (
            "<KeePassFile><Meta/><Root><Group><UUID>AQAAAAAAAAAAAAAAAAAAAA==</UUID><Name>R</Name><Entry><UUID>AgAAAAAAAAAAAAAAAAAAAA==</UUID><String><Key>a&amp;b</Key><Value>1</Value></String><String><Key><![CDATA[a&b]]></Key><Value>2</Value></String></Entry></Group></Root></KeePassFile>",
            MigrationError::AmbiguousKeys,
        ),
        (
            "<KeePassFile><Meta><Binaries><Binary ID=\"0\">AA==</Binary></Binaries></Meta><Root><Group><UUID>AQAAAAAAAAAAAAAAAAAAAA==</UUID><Name>R</Name><Entry><UUID>AgAAAAAAAAAAAAAAAAAAAA==</UUID><Binary><Key>x</Key><Value Ref=\"9\"/></Binary></Entry></Group></Root></KeePassFile>",
            MigrationError::UnresolvedReferences,
        ),
        (
            "<KeePassFile><Meta/><Root><Group><UUID>AQAAAAAAAAAAAAAAAAAAAA==</UUID><Name>R</Name><Entry><UUID>AgAAAAAAAAAAAAAAAAAAAA==</UUID><Binary><Key>inline</Key><Value>rawdata</Value></Binary></Entry></Group></Root></KeePassFile>",
            MigrationError::UnresolvedReferences,
        ),
        (
            "<KeePassFile><Meta/><Root><Group><UUID>AQAAAAAAAAAAAAAAAAAAAA==</UUID><Name>R</Name><Entry><UUID>AgAAAAAAAAAAAAAAAAAAAA==</UUID><History><Entry><UUID>AwAAAAAAAAAAAAAAAAAAAA==</UUID></Entry></History></Entry></Group></Root></KeePassFile>",
            MigrationError::UnresolvedReferences,
        ),
    ];

    for (xml, expected) in cases {
        let bytes = build_kdbx3_bytes(
            PASSWORD,
            &Kdbx3FixtureSpec {
                include_header_hash: false,
                ..Default::default()
            },
            |_, _| xml.to_owned(),
        );
        assert_eq!(
            migrate_with_factors_and_kdf(
                &bytes,
                &digest,
                None,
                None,
                &MigrationOptions::default(),
                &fast_argon2id(),
            )
            .err(),
            Some(expected),
            "XML case failed: {xml}"
        );
    }
}

#[test]
fn unsupported_versions_and_oversized_inputs_fail_fast() {
    let digest = password_digest(PASSWORD);

    // Non-KDBX bytes -> NotKdbx.
    assert_eq!(
        migrate_with_password(b"not a kdbx file", PASSWORD, &MigrationOptions::default()).err(),
        Some(MigrationError::NotKdbx)
    );

    // KeePass 1 KDB magic -> UnsupportedSource(TooOld(None)).
    let kdb1 = [
        0x03, 0xd9, 0xa2, 0x9a, 0x65, 0xfb, 0x4b, 0xb5, 0x00, 0x00, 0x03, 0x00,
    ];
    assert_eq!(
        migrate_with_factors_and_kdf(
            &kdb1,
            &digest,
            None,
            None,
            &MigrationOptions::default(),
            &fast_argon2id(),
        )
        .err(),
        Some(MigrationError::UnsupportedSource(
            VersionCapability::TooOld(None)
        ))
    );

    // Future KDBX 4.2 -> UnsupportedSource(TooNew(4.2)).
    let kdbx42 = [
        0x03, 0xd9, 0xa2, 0x9a, 0x67, 0xfb, 0x4b, 0xb5, 0x02, 0x00, 0x04, 0x00,
    ];
    assert_eq!(
        migrate_with_factors_and_kdf(
            &kdbx42,
            &digest,
            None,
            None,
            &MigrationOptions::default(),
            &fast_argon2id(),
        )
        .err(),
        Some(MigrationError::UnsupportedSource(
            VersionCapability::TooNew(KdbxVersion::new(4, 2),)
        ))
    );

    // Oversized password -> PasswordTooLong.
    let long_pw = "a".repeat(MAX_PASSWORD_BYTES + 1);
    assert_eq!(
        migrate_with_password(&kdbx42, &long_pw, &MigrationOptions::default()).err(),
        Some(MigrationError::PasswordTooLong)
    );
}
