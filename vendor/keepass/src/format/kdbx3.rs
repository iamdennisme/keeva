use crate::{
    config::{CompressionConfig, DatabaseConfig, InnerCipherConfig, KdfConfig, OuterCipherConfig},
    crypt::{calculate_sha256, ciphers::Cipher},
    db::{Database, DatabaseFormatError, DatabaseOpenError, Kdbx3ReadLimits},
    format::DatabaseVersion,
    key::{DatabaseKey, DatabaseKeyError},
};

use base64::{engine::general_purpose as base64_engine, Engine as _};
use byteorder::{ByteOrder, LittleEndian};
use quick_xml::{events::Event, Reader};
use thiserror::Error;
use zeroize::Zeroizing;

use std::convert::{TryFrom, TryInto};

#[derive(Debug)]
struct KDBX3Header {
    // https://gist.github.com/msmuenchen/9318327
    outer_cipher: OuterCipherConfig,
    compression: CompressionConfig,
    master_seed: Vec<u8>,

    transform_seed: Vec<u8>,
    kdf_config: KdfConfig,

    outer_iv: Vec<u8>,
    protected_stream_key: Zeroizing<Vec<u8>>,
    stream_start: Vec<u8>,
    inner_cipher: InnerCipherConfig,
    body_start: usize,
}

fn parse_outer_header(data: &[u8]) -> Result<KDBX3Header, Kdbx3OuterHeaderError> {
    let mut outer_cipher: Option<OuterCipherConfig> = None;
    let mut compression: Option<CompressionConfig> = None;
    let mut master_seed: Option<Vec<u8>> = None;
    let mut transform_seed: Option<Vec<u8>> = None;
    let mut transform_rounds: Option<u64> = None;
    let mut outer_iv: Option<Vec<u8>> = None;
    let mut protected_stream_key: Option<Zeroizing<Vec<u8>>> = None;
    let mut stream_start: Option<Vec<u8>> = None;
    let mut inner_cipher: Option<InnerCipherConfig> = None;
    let mut seen = [false; 11];

    // skip over the version header
    let mut pos = DatabaseVersion::get_version_header_size();

    // parse header
    loop {
        // parse header blocks.
        //
        // every block is a triplet of (3 + entry_length) bytes with this structure:
        //
        // (
        //   entry_type: u8,                        // a numeric entry type identifier
        //   entry_length: u16,                     // length of the entry buffer
        //   entry_buffer: [u8; entry_length]       // the entry buffer
        // )

        let entry_type = *data.get(pos).ok_or(Kdbx3OuterHeaderError::UnexpectedEof)?;

        let len_start = pos.checked_add(1).ok_or(Kdbx3OuterHeaderError::UnexpectedEof)?;
        let len_end = pos.checked_add(3).ok_or(Kdbx3OuterHeaderError::UnexpectedEof)?;
        let entry_length = data
            .get(len_start..len_end)
            .ok_or(Kdbx3OuterHeaderError::UnexpectedEof)?;
        let entry_length = usize::from(LittleEndian::read_u16(entry_length));

        let entry_end = len_end
            .checked_add(entry_length)
            .ok_or(Kdbx3OuterHeaderError::UnexpectedEof)?;
        let entry_buffer = data
            .get(len_end..entry_end)
            .ok_or(Kdbx3OuterHeaderError::UnexpectedEof)?;

        pos = entry_end;

        if entry_type != 1 {
            if let Some(slot) = seen.get_mut(usize::from(entry_type)) {
                if *slot {
                    return Err(Kdbx3OuterHeaderError::DuplicateOuterHeaderEntry(entry_type));
                }
                *slot = true;
            }
        }

        match entry_type {
            // END - finished parsing header
            0 => {
                break;
            }

            // COMMENT
            1 => {}

            // CIPHERID - a UUID specifying which cipher suite
            //            should be used to encrypt the payload
            2 => {
                outer_cipher = Some(OuterCipherConfig::try_from(entry_buffer)?);
            }

            // COMPRESSIONFLAGS - first byte determines compression of payload
            3 => {
                let bytes: [u8; 4] = entry_buffer.try_into().map_err(|_| {
                    Kdbx3OuterHeaderError::InvalidEntryLength {
                        entry_type,
                        expected: 4,
                        actual: entry_buffer.len(),
                    }
                })?;
                compression = Some(CompressionConfig::try_from(u32::from_le_bytes(bytes))?);
            }

            // MASTERSEED - Master seed for deriving the master key
            4 => {
                if entry_buffer.len() != 32 {
                    return Err(Kdbx3OuterHeaderError::InvalidEntryLength {
                        entry_type,
                        expected: 32,
                        actual: entry_buffer.len(),
                    });
                }
                master_seed = Some(entry_buffer.to_vec());
            }

            // TRANSFORMSEED - Seed used in deriving the transformed key
            5 => {
                if entry_buffer.len() != 32 {
                    return Err(Kdbx3OuterHeaderError::InvalidEntryLength {
                        entry_type,
                        expected: 32,
                        actual: entry_buffer.len(),
                    });
                }
                transform_seed = Some(entry_buffer.to_vec());
            }

            // TRANSFORMROUNDS - Number of rounds used in derivation of transformed key
            6 => {
                let bytes: [u8; 8] = entry_buffer.try_into().map_err(|_| {
                    Kdbx3OuterHeaderError::InvalidEntryLength {
                        entry_type,
                        expected: 8,
                        actual: entry_buffer.len(),
                    }
                })?;
                transform_rounds = Some(u64::from_le_bytes(bytes));
            }

            // ENCRYPTIONIV - Initialization Vector for decrypting the payload
            7 => outer_iv = Some(entry_buffer.to_vec()),

            // PROTECTEDSTREAMKEY - Key for decrypting the inner protected values
            8 => {
                if entry_buffer.len() > 64 {
                    return Err(Kdbx3OuterHeaderError::InvalidEntryLength {
                        entry_type,
                        expected: 64,
                        actual: entry_buffer.len(),
                    });
                }
                protected_stream_key = Some(Zeroizing::new(entry_buffer.to_vec()));
            }

            // STREAMSTARTBYTES - First bytes of decrypted payload (to check correct decryption)
            9 => {
                if entry_buffer.len() != 32 {
                    return Err(Kdbx3OuterHeaderError::InvalidEntryLength {
                        entry_type,
                        expected: 32,
                        actual: entry_buffer.len(),
                    });
                }
                stream_start = Some(entry_buffer.to_vec());
            }

            // INNERRANDOMSTREAMID - specifies which cipher suite
            //                       to use for decrypting the inner protected values
            10 => {
                let bytes: [u8; 4] = entry_buffer.try_into().map_err(|_| {
                    Kdbx3OuterHeaderError::InvalidEntryLength {
                        entry_type,
                        expected: 4,
                        actual: entry_buffer.len(),
                    }
                })?;
                inner_cipher = Some(InnerCipherConfig::try_from(u32::from_le_bytes(bytes))?);
            }

            _ => {
                return Err(Kdbx3OuterHeaderError::InvalidOuterHeaderEntry(entry_type));
            }
        };
    }

    // at this point, the header needs to be fully defined - unwrap options and return errors if
    // something is missing

    fn get_or_err<T>(v: Option<T>, err: &'static str) -> Result<T, Kdbx3OuterHeaderError> {
        v.ok_or(Kdbx3OuterHeaderError::IncompleteOuterHeader(err))
    }

    let outer_cipher = get_or_err(outer_cipher, "Outer Cipher ID")?;
    let compression = get_or_err(compression, "Compression ID")?;
    let master_seed = get_or_err(master_seed, "Master seed")?;
    let transform_seed = get_or_err(transform_seed, "Transform seed")?;
    let transform_rounds = get_or_err(transform_rounds, "Number of transformation rounds")?;
    let outer_iv = get_or_err(outer_iv, "Outer cipher IV")?;
    let protected_stream_key = get_or_err(protected_stream_key, "Protected stream key")?;
    let stream_start = get_or_err(stream_start, "Stream start bytes")?;
    let inner_cipher = get_or_err(inner_cipher, "Inner cipher ID")?;

    // KDF type is always AES for KDBX3
    let kdf_config = KdfConfig::Aes {
        rounds: transform_rounds,
    };

    Ok(KDBX3Header {
        outer_cipher,
        compression,
        master_seed,
        transform_seed,
        kdf_config,
        outer_iv,
        protected_stream_key,
        stream_start,
        inner_cipher,
        body_start: pos,
    })
}

/// Errors related to parsing the outer header of a KDBX3 database
#[derive(Debug, Error)]
#[non_exhaustive]
pub enum Kdbx3OuterHeaderError {
    /// Errors related to parsing the inner cipher configuration
    #[error(transparent)]
    InnerCipher(#[from] crate::config::InnerCipherConfigError),

    /// Errors related to parsing the outer cipher configuration
    #[error(transparent)]
    OuterCipher(#[from] crate::config::OuterCipherConfigError),

    /// Errors related to parsing the compression configuration
    #[error(transparent)]
    Compression(#[from] crate::config::CompressionConfigError),

    /// An outer header entry has an invalid type identifier
    #[error("Encountered invalid outer header entry with type {0}")]
    InvalidOuterHeaderEntry(u8),

    /// A non-repeatable outer header entry appeared more than once
    #[error("Encountered duplicate outer header entry with type {0}")]
    DuplicateOuterHeaderEntry(u8),

    /// An outer header entry had an invalid byte length
    #[error("Invalid outer header entry {entry_type} length: {actual} (expected {expected})")]
    InvalidEntryLength {
        /// The entry type identifier
        entry_type: u8,
        /// The expected byte length
        expected: usize,
        /// The actual byte length
        actual: usize,
    },

    /// The outer header is missing a required entry
    #[error("Outer header is missing {0}")]
    IncompleteOuterHeader(&'static str),

    /// Encountered an unexpected end of file while reading the outer header
    #[error("Unexpected end of file while reading outer header")]
    UnexpectedEof,
}

/// Open, decrypt and parse a KeePass KDBX3 database with caller-owned payload and binary limits.
/// Returns `(database, header_hash_verified)`.
pub(crate) fn parse_kdbx3_limited(
    data: &[u8],
    db_key: &DatabaseKey,
    limits: &Kdbx3ReadLimits<'_>,
) -> Result<(Database, bool), DatabaseOpenError> {
    let (config, mut inner_decryptor, xml, header_sha256) =
        decrypt_kdbx3_impl(data, db_key, Some(limits))?;
    (limits.validate_xml)(&xml)?;
    let header_hash_verified = verify_optional_header_hash(&xml, &header_sha256)?;
    let mut db = crate::format::xml_db::parse_xml_limited(
        &xml,
        Vec::new(),
        &mut *inner_decryptor,
        Some(limits.binary_bytes),
    )
    .map_err(|error| {
        use crate::format::xml_db::{entry::UnprotectError, ParseXmlError};
        if matches!(&error, ParseXmlError::Unprotect(UnprotectError::Io(io)) if io.kind() == std::io::ErrorKind::FileTooLarge)
        {
            DatabaseOpenError::ResourceLimit
        } else {
            DatabaseOpenError::Format(DatabaseFormatError::Kdbx3(Kdbx3OpenError::Xml(error)))
        }
    })?;
    db.config = config;
    Ok((db, header_hash_verified))
}

/// Open, decrypt and parse a KeePass database from a source and a password
pub(crate) fn parse_kdbx3(data: &[u8], db_key: &DatabaseKey) -> Result<Database, DatabaseOpenError> {
    let (config, mut inner_decryptor, xml) = decrypt_kdbx3(data, db_key)?;

    // Parse XML data blocks
    let mut db = crate::format::xml_db::parse_xml(&xml, &[], &mut *inner_decryptor)
        .map_err(|e| DatabaseOpenError::Format(DatabaseFormatError::Kdbx3(Kdbx3OpenError::Xml(e))))?;

    db.config = config;

    Ok(db)
}

/// Open and decrypt a KeePass KDBX3 database from a source and a password
#[allow(clippy::type_complexity)]
pub(crate) fn decrypt_kdbx3(
    data: &[u8],
    db_key: &DatabaseKey,
) -> Result<(DatabaseConfig, Box<dyn Cipher>, Vec<u8>), DatabaseOpenError> {
    let (config, inner_decryptor, mut xml, _) = decrypt_kdbx3_impl(data, db_key, None)?;
    Ok((config, inner_decryptor, std::mem::take(&mut *xml)))
}

#[allow(clippy::type_complexity)]
fn decrypt_kdbx3_impl(
    data: &[u8],
    db_key: &DatabaseKey,
    limits: Option<&Kdbx3ReadLimits<'_>>,
) -> Result<(DatabaseConfig, Box<dyn Cipher>, Zeroizing<Vec<u8>>, [u8; 32]), DatabaseOpenError> {
    let version = DatabaseVersion::parse(data)?;
    let header = parse_outer_header(data)
        .map_err(|e| DatabaseOpenError::Format(DatabaseFormatError::Kdbx3(Kdbx3OpenError::OuterHeader(e))))?;

    let header_bytes = data
        .get(..header.body_start)
        .ok_or(DatabaseOpenError::UnexpectedEof)?;
    let header_sha256 = *calculate_sha256(&[header_bytes]);

    let inner_decryptor = header.inner_cipher.get_cipher(&header.protected_stream_key)?;

    let config = DatabaseConfig {
        version,
        outer_cipher_config: header.outer_cipher,
        compression_config: header.compression,
        inner_cipher_config: header.inner_cipher,
        kdf_config: header.kdf_config,
        public_custom_data: Default::default(),
    };

    let mut pos = header.body_start;

    // Turn enums into appropriate trait objects
    let compression = config.compression_config.get_compression();

    // Rest of file after header is payload
    let payload_encrypted = data.get(pos..).ok_or(DatabaseOpenError::UnexpectedEof)?;

    // derive master key from composite key, transform_seed, transform_rounds and master_seed
    let key_elements = db_key.get_key_elements()?;
    let key_elements_refs: Vec<&[u8]> = key_elements.iter().map(|v| &v[..]).collect();
    let composite_key = calculate_sha256(&key_elements_refs);
    drop(key_elements_refs);
    drop(key_elements);

    // transform the key
    let transformed_key = config
        .kdf_config
        .get_kdf_seeded(&header.transform_seed)
        .transform_key(&composite_key)?;

    let master_key = calculate_sha256(&[header.master_seed.as_ref(), &*transformed_key]);

    // Decrypt payload
    let payload = Zeroizing::new(
        config
            .outer_cipher_config
            .get_cipher(&*master_key, header.outer_iv.as_ref())?
            .decrypt(payload_encrypted)?,
    );

    // Check if we decrypted correctly
    let payload_start = payload
        .get(0..header.stream_start.len())
        .ok_or(DatabaseOpenError::UnexpectedEof)?;
    if payload_start != header.stream_start.as_slice() {
        return Err(DatabaseKeyError::IncorrectKey.into());
    }

    let mut buf = Zeroizing::new(Vec::new());

    pos = header.stream_start.len();
    let mut block_index: u32 = 0;
    loop {
        // Parse blocks in payload.
        //
        // Each block is a tuple of size (40 + block_size) with structure:
        //
        // (
        //   block_id: u32,                                 // a numeric block ID (starts at 0)
        //   block_hash: [u8, 32],                          // SHA256 of block_buffer_compressed
        //   block_size: u32,                               // block_size size in bytes
        //   block_buffer_compressed: [u8, block_size]      // Block data, possibly compressed
        // )

        let block = parse_payload_block(&payload, pos)?;
        if block.block_id != block_index {
            return Err(DatabaseOpenError::Format(DatabaseFormatError::Kdbx3(
                Kdbx3OpenError::BlockIndexMismatch {
                    expected: block_index,
                    actual: block.block_id,
                },
            )));
        }

        if block.data.is_empty() {
            if block.hash != [0_u8; 32].as_slice() {
                return Err(DatabaseOpenError::Format(DatabaseFormatError::Kdbx3(
                    Kdbx3OpenError::BlockHashMismatch(block_index as usize),
                )));
            }
            break;
        }

        // Test block hash
        let block_hash_check = calculate_sha256(&[block.data]);
        if block.hash != block_hash_check.as_slice() {
            return Err(DatabaseOpenError::Format(DatabaseFormatError::Kdbx3(
                Kdbx3OpenError::BlockHashMismatch(block_index as usize),
            )));
        }

        if let Some(limits) = limits {
            let next_len = buf
                .len()
                .checked_add(block.data.len())
                .ok_or(DatabaseOpenError::ResourceLimit)?;
            if next_len > limits.payload_bytes {
                return Err(DatabaseOpenError::ResourceLimit);
            }
        }

        buf.extend_from_slice(block.data);

        pos = block.next_pos;
        block_index = block_index
            .checked_add(1)
            .ok_or(DatabaseOpenError::ResourceLimit)?;
    }
    drop(payload);

    let xml = if let Some(limits) = limits {
        compression
            .decompress_limited(&buf, limits.payload_bytes)
            .map_err(|error| {
                if error.kind() == std::io::ErrorKind::FileTooLarge {
                    DatabaseOpenError::ResourceLimit
                } else {
                    DatabaseOpenError::Io(error)
                }
            })?
    } else {
        compression.decompress(&buf)?
    };
    drop(buf);

    Ok((config, inner_decryptor, xml, header_sha256))
}

fn verify_optional_header_hash(xml: &[u8], expected_sha256: &[u8; 32]) -> Result<bool, DatabaseOpenError> {
    let xml = xml.strip_prefix(b"\xEF\xBB\xBF").unwrap_or(xml);
    let mut reader = Reader::from_reader(xml);
    let mut depth: usize = 0;
    let mut in_meta = false;
    let mut in_header_hash = false;
    let mut text = String::new();
    let mut found = false;

    loop {
        match reader.read_event().map_err(|e| {
            DatabaseOpenError::Format(DatabaseFormatError::Kdbx3(Kdbx3OpenError::Xml(
                crate::format::xml_db::ParseXmlError::Xml(quick_xml::DeError::from(e)),
            )))
        })? {
            Event::Start(tag) => {
                let name = tag.name();
                let name_str = name.as_ref();
                if depth == 1 && name_str == "Meta" {
                    in_meta = true;
                } else if depth == 2 && in_meta && name_str == "HeaderHash" {
                    in_header_hash = true;
                    found = true;
                }
                depth = depth.saturating_add(1);
            }
            Event::Empty(tag) => {
                if depth == 2 && in_meta && tag.name().as_ref() == "HeaderHash" {
                    // Self-closing <HeaderHash/> carries no hash bytes.
                }
            }
            Event::End(_) => {
                depth = depth.saturating_sub(1);
                if (in_header_hash && depth == 2) || (in_meta && depth == 1) {
                    break;
                }
            }
            Event::Text(chunk) if in_header_hash => {
                text.push_str(chunk.as_ref());
            }
            Event::CData(chunk) if in_header_hash => {
                text.push_str(chunk.as_ref());
            }
            Event::Eof => break,
            _ => {}
        }
    }

    if !found || text.trim().is_empty() {
        return Ok(false);
    }

    let decoded = base64_engine::STANDARD
        .decode(text.trim())
        .map_err(|_| DatabaseOpenError::Format(DatabaseFormatError::Kdbx3(Kdbx3OpenError::HeaderHashMismatch)))?;
    if decoded.as_slice() != expected_sha256 {
        return Err(DatabaseOpenError::Format(DatabaseFormatError::Kdbx3(
            Kdbx3OpenError::HeaderHashMismatch,
        )));
    }
    Ok(true)
}

/// Errors related to opening a KDBX3 database
#[derive(Debug, Error)]
#[non_exhaustive]
pub enum Kdbx3OpenError {
    /// Errors related to parsing the outer header of the KDBX3 database
    #[error(transparent)]
    OuterHeader(#[from] Kdbx3OuterHeaderError),

    /// A data block had an unexpected sequential block index
    #[error("block index mismatch: expected {expected}, got {actual}")]
    BlockIndexMismatch {
        /// Expected zero-based sequential block index
        expected: u32,
        /// Observed block index in the stream
        actual: u32,
    },

    /// A data block has a hash that does not match the expected hash, indicating possible corruption
    #[error("block hash mismatch at block index {0}")]
    BlockHashMismatch(usize),

    /// The XML `<Meta><HeaderHash>` did not match the SHA-256 of the KDBX3 outer header
    #[error("Header hash mismatch - the KDBX3 header may be corrupted")]
    HeaderHashMismatch,

    /// Errors related to parsing the inner XML database of the KDBX3 file
    #[error(transparent)]
    Xml(#[from] crate::format::xml_db::ParseXmlError),
}

struct PayloadBlock<'a> {
    block_id: u32,
    hash: &'a [u8],
    data: &'a [u8],
    next_pos: usize,
}

fn parse_payload_block(payload: &[u8], pos: usize) -> Result<PayloadBlock<'_>, DatabaseOpenError> {
    let hash_start = pos.checked_add(4).ok_or(DatabaseOpenError::UnexpectedEof)?;
    let hash_end = pos.checked_add(36).ok_or(DatabaseOpenError::UnexpectedEof)?;
    let size_end = pos.checked_add(40).ok_or(DatabaseOpenError::UnexpectedEof)?;
    let block_id_bytes = payload
        .get(pos..hash_start)
        .ok_or(DatabaseOpenError::UnexpectedEof)?;
    let block_id = LittleEndian::read_u32(block_id_bytes);
    let hash = payload
        .get(hash_start..hash_end)
        .ok_or(DatabaseOpenError::UnexpectedEof)?;
    let block_size = payload
        .get(hash_end..size_end)
        .ok_or(DatabaseOpenError::UnexpectedEof)?;
    let block_size = usize::try_from(LittleEndian::read_u32(block_size))
        .map_err(|_| DatabaseOpenError::UnexpectedEof)?;

    let next_pos = size_end
        .checked_add(block_size)
        .ok_or(DatabaseOpenError::UnexpectedEof)?;
    let data = payload
        .get(size_end..next_pos)
        .ok_or(DatabaseOpenError::UnexpectedEof)?;
    Ok(PayloadBlock {
        block_id,
        hash,
        data,
        next_pos,
    })
}

#[cfg(test)]
#[allow(clippy::unwrap_used)]
mod tests {
    use super::*;

    fn push_tlv(out: &mut Vec<u8>, kind: u8, value: &[u8]) {
        out.push(kind);
        out.extend_from_slice(&(value.len() as u16).to_le_bytes());
        out.extend_from_slice(value);
    }

    fn minimal_kdbx3_header(
        compression: &[u8],
        rounds: &[u8],
        inner_stream: &[u8],
        stream_start: &[u8],
    ) -> Vec<u8> {
        let mut out = vec![0x03, 0xd9, 0xa2, 0x9a, 0x67, 0xfb, 0x4b, 0xb5, 0x01, 0x00, 0x03, 0x00];
        let aes256_uuid = [
            0x31, 0xc1, 0xf2, 0xe6, 0xbf, 0x71, 0x43, 0x50, 0xbe, 0x58, 0x05, 0x21, 0x6a, 0xfc, 0x5a, 0xff,
        ];
        push_tlv(&mut out, 2, &aes256_uuid);
        push_tlv(&mut out, 3, compression);
        push_tlv(&mut out, 4, &[1_u8; 32]);
        push_tlv(&mut out, 5, &[2_u8; 32]);
        push_tlv(&mut out, 6, rounds);
        push_tlv(&mut out, 7, &[3_u8; 16]);
        push_tlv(&mut out, 8, &[4_u8; 32]);
        push_tlv(&mut out, 9, stream_start);
        push_tlv(&mut out, 10, inner_stream);
        push_tlv(&mut out, 0, &[0x0d, 0x0a, 0x0d, 0x0a]);
        out
    }

    #[test]
    fn oversized_kdbx3_block_size_returns_unexpected_eof() {
        let mut payload = [0_u8; 44];
        payload[36..40].copy_from_slice(&u32::MAX.to_le_bytes());
        assert!(matches!(
            parse_payload_block(&payload, 0),
            Err(DatabaseOpenError::UnexpectedEof)
        ));
        assert!(matches!(
            parse_payload_block(&payload, usize::MAX - 2),
            Err(DatabaseOpenError::UnexpectedEof)
        ));
    }

    #[test]
    fn short_or_duplicate_kdbx3_header_fields_return_error_without_panicking() {
        let ok = minimal_kdbx3_header(&1_u32.to_le_bytes(), &10_u64.to_le_bytes(), &2_u32.to_le_bytes(), &[5_u8; 32]);
        assert!(parse_outer_header(&ok).is_ok());

        for bad_len in [0_usize, 1, 2, 3, 5, 8] {
            let bad_comp = minimal_kdbx3_header(
                &vec![1_u8; bad_len],
                &10_u64.to_le_bytes(),
                &2_u32.to_le_bytes(),
                &[5_u8; 32],
            );
            assert!(parse_outer_header(&bad_comp).is_err());

            let bad_inner = minimal_kdbx3_header(
                &1_u32.to_le_bytes(),
                &10_u64.to_le_bytes(),
                &vec![2_u8; bad_len],
                &[5_u8; 32],
            );
            assert!(parse_outer_header(&bad_inner).is_err());
        }
        for bad_len in [0_usize, 1, 4, 7, 9] {
            let bad_rounds = minimal_kdbx3_header(
                &1_u32.to_le_bytes(),
                &vec![10_u8; bad_len],
                &2_u32.to_le_bytes(),
                &[5_u8; 32],
            );
            assert!(parse_outer_header(&bad_rounds).is_err());
        }
        let bad_start = minimal_kdbx3_header(
            &1_u32.to_le_bytes(),
            &10_u64.to_le_bytes(),
            &2_u32.to_le_bytes(),
            &[5_u8; 16],
        );
        assert!(parse_outer_header(&bad_start).is_err());

        let mut dup = ok;
        let extra = vec![3, 4, 0, 1, 0, 0, 0];
        dup.splice(12..12, extra);
        assert!(matches!(
            parse_outer_header(&dup),
            Err(Kdbx3OuterHeaderError::DuplicateOuterHeaderEntry(3))
        ));
    }

    #[test]
    fn header_hash_verification_accepts_match_or_absent_and_rejects_mismatch() {
        let digest = [0xab_u8; 32];
        let encoded = base64_engine::STANDARD.encode(digest);
        let matching = format!("<KeePassFile><Meta><HeaderHash>{encoded}</HeaderHash></Meta><Root/></KeePassFile>");
        assert_eq!(verify_optional_header_hash(matching.as_bytes(), &digest).unwrap(), true);

        let absent = b"<KeePassFile><Meta><DatabaseName>Synthetic</DatabaseName></Meta><Root/></KeePassFile>";
        assert_eq!(verify_optional_header_hash(absent, &digest).unwrap(), false);

        let empty = b"<KeePassFile><Meta><HeaderHash/></Meta><Root/></KeePassFile>";
        assert_eq!(verify_optional_header_hash(empty, &digest).unwrap(), false);

        let wrong = format!(
            "<KeePassFile><Meta><HeaderHash>{}</HeaderHash></Meta><Root/></KeePassFile>",
            base64_engine::STANDARD.encode([0xcd_u8; 32])
        );
        assert!(matches!(
            verify_optional_header_hash(wrong.as_bytes(), &digest),
            Err(DatabaseOpenError::Format(DatabaseFormatError::Kdbx3(
                Kdbx3OpenError::HeaderHashMismatch
            )))
        ));
    }
}
