//! Pure-Rust synthetic KDBX 3.1 fixture encoder for KeePassXC interop tests.
//! Uses zero external crates so `tests/interop/Cargo.toml` stays minimal.

const SHA256_K: [u32; 64] = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

fn sha256(data: &[u8]) -> [u8; 32] {
    let mut h: [u32; 8] = [
        0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab,
        0x5be0cd19,
    ];
    let bit_len = (data.len() as u64) * 8;
    let mut msg = data.to_vec();
    msg.push(0x80);
    while (msg.len() % 64) != 56 {
        msg.push(0);
    }
    msg.extend_from_slice(&bit_len.to_be_bytes());
    for chunk in msg.as_chunks::<64>().0 {
        let mut w = [0u32; 64];
        for i in 0..16 {
            w[i] = u32::from_be_bytes(chunk[i * 4..i * 4 + 4].try_into().unwrap());
        }
        for i in 16..64 {
            let s0 = w[i - 15].rotate_right(7) ^ w[i - 15].rotate_right(18) ^ (w[i - 15] >> 3);
            let s1 = w[i - 2].rotate_right(17) ^ w[i - 2].rotate_right(19) ^ (w[i - 2] >> 10);
            w[i] = w[i - 16]
                .wrapping_add(s0)
                .wrapping_add(w[i - 7])
                .wrapping_add(s1);
        }
        let [mut a, mut b, mut c, mut d, mut e, mut f, mut g, mut hh] = h;
        for i in 0..64 {
            let s1 = e.rotate_right(6) ^ e.rotate_right(11) ^ e.rotate_right(25);
            let ch = (e & f) ^ ((!e) & g);
            let temp1 = hh
                .wrapping_add(s1)
                .wrapping_add(ch)
                .wrapping_add(SHA256_K[i])
                .wrapping_add(w[i]);
            let s0 = a.rotate_right(2) ^ a.rotate_right(13) ^ a.rotate_right(22);
            let maj = (a & b) ^ (a & c) ^ (b & c);
            let temp2 = s0.wrapping_add(maj);
            hh = g;
            g = f;
            f = e;
            e = d.wrapping_add(temp1);
            d = c;
            c = b;
            b = a;
            a = temp1.wrapping_add(temp2);
        }
        for (slot, delta) in h.iter_mut().zip([a, b, c, d, e, f, g, hh]) {
            *slot = slot.wrapping_add(delta);
        }
    }
    let mut out = [0u8; 32];
    for (i, word) in h.iter().enumerate() {
        out[i * 4..i * 4 + 4].copy_from_slice(&word.to_be_bytes());
    }
    out
}

fn base64_encode(input: &[u8]) -> String {
    const TABLE: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::with_capacity(input.len().div_ceil(3) * 4);
    for chunk in input.chunks(3) {
        let b0 = chunk[0] as u32;
        let b1 = chunk.get(1).copied().unwrap_or(0) as u32;
        let b2 = chunk.get(2).copied().unwrap_or(0) as u32;
        let n = (b0 << 16) | (b1 << 8) | b2;
        out.push(TABLE[((n >> 18) & 0x3f) as usize] as char);
        out.push(TABLE[((n >> 12) & 0x3f) as usize] as char);
        out.push(if chunk.len() > 1 {
            TABLE[((n >> 6) & 0x3f) as usize] as char
        } else {
            '='
        });
        out.push(if chunk.len() > 2 {
            TABLE[(n & 0x3f) as usize] as char
        } else {
            '='
        });
    }
    out
}

#[rustfmt::skip]
const AES_SBOX: [u8; 256] = [
    0x63,0x7c,0x77,0x7b,0xf2,0x6b,0x6f,0xc5,0x30,0x01,0x67,0x2b,0xfe,0xd7,0xab,0x76,
    0xca,0x82,0xc9,0x7d,0xfa,0x59,0x47,0xf0,0xad,0xd4,0xa2,0xaf,0x9c,0xa4,0x72,0xc0,
    0xb7,0xfd,0x93,0x26,0x36,0x3f,0xf7,0xcc,0x34,0xa5,0xe5,0xf1,0x71,0xd8,0x31,0x15,
    0x04,0xc7,0x23,0xc3,0x18,0x96,0x05,0x9a,0x07,0x12,0x80,0xe2,0xeb,0x27,0xb2,0x75,
    0x09,0x83,0x2c,0x1a,0x1b,0x6e,0x5a,0xa0,0x52,0x3b,0xd6,0xb3,0x29,0xe3,0x2f,0x84,
    0x53,0xd1,0x00,0xed,0x20,0xfc,0xb1,0x5b,0x6a,0xcb,0xbe,0x39,0x4a,0x4c,0x58,0xcf,
    0xd0,0xef,0xaa,0xfb,0x43,0x4d,0x33,0x85,0x45,0xf9,0x02,0x7f,0x50,0x3c,0x9f,0xa8,
    0x51,0xa3,0x40,0x8f,0x92,0x9d,0x38,0xf5,0xbc,0xb6,0xda,0x21,0x10,0xff,0xf3,0xd2,
    0xcd,0x0c,0x13,0xec,0x5f,0x97,0x44,0x17,0xc4,0xa7,0x7e,0x3d,0x64,0x5d,0x19,0x73,
    0x60,0x81,0x4f,0xdc,0x22,0x2a,0x90,0x88,0x46,0xee,0xb8,0x14,0xde,0x5e,0x0b,0xdb,
    0xe0,0x32,0x3a,0x0a,0x49,0x06,0x24,0x5c,0xc2,0xd3,0xac,0x62,0x91,0x95,0xe4,0x79,
    0xe7,0xc8,0x37,0x6d,0x8d,0xd5,0x4e,0xa9,0x6c,0x56,0xf4,0xea,0x65,0x7a,0xae,0x08,
    0xba,0x78,0x25,0x2e,0x1c,0xa6,0xb4,0xc6,0xe8,0xdd,0x74,0x1f,0x4b,0xbd,0x8b,0x8a,
    0x70,0x3e,0xb5,0x66,0x48,0x03,0xf6,0x0e,0x61,0x35,0x57,0xb9,0x86,0xc1,0x1d,0x9e,
    0xe1,0xf8,0x98,0x11,0x69,0xd9,0x8e,0x94,0x9b,0x1e,0x87,0xe9,0xce,0x55,0x28,0xdf,
    0x8c,0xa1,0x89,0x0d,0xbf,0xe6,0x42,0x68,0x41,0x99,0x2d,0x0f,0xb0,0x54,0xbb,0x16,
];

fn xtime(x: u8) -> u8 {
    (x << 1) ^ (if x & 0x80 != 0 { 0x1b } else { 0 })
}

fn aes256_expand_key(key: &[u8; 32]) -> [[u8; 16]; 15] {
    let mut w = [[0u8; 4]; 60];
    for i in 0..8 {
        w[i].copy_from_slice(&key[i * 4..i * 4 + 4]);
    }
    let mut rcon = 1u8;
    for i in 8..60 {
        let mut t = w[i - 1];
        if i % 8 == 0 {
            t = [
                AES_SBOX[t[1] as usize] ^ rcon,
                AES_SBOX[t[2] as usize],
                AES_SBOX[t[3] as usize],
                AES_SBOX[t[0] as usize],
            ];
            rcon = xtime(rcon);
        } else if i % 8 == 4 {
            t = [
                AES_SBOX[t[0] as usize],
                AES_SBOX[t[1] as usize],
                AES_SBOX[t[2] as usize],
                AES_SBOX[t[3] as usize],
            ];
        }
        for b in 0..4 {
            w[i][b] = w[i - 8][b] ^ t[b];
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

pub struct Salsa20Stream {
    key: [u8; 32],
    iv: [u8; 8],
    counter: u64,
    buf: [u8; 64],
    pos: usize,
}

impl Salsa20Stream {
    fn from_protected_stream_key(stream_key: &[u8]) -> Self {
        Self {
            key: sha256(stream_key),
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

    pub fn encrypt_b64(&mut self, plaintext: &[u8]) -> String {
        let mut out = plaintext.to_vec();
        for b in &mut out {
            if self.pos == 64 {
                self.next_block();
            }
            *b ^= self.buf[self.pos];
            self.pos += 1;
        }
        base64_encode(&out)
    }
}

fn push_tlv(out: &mut Vec<u8>, kind: u8, value: &[u8]) {
    out.push(kind);
    out.extend_from_slice(&(value.len() as u16).to_le_bytes());
    out.extend_from_slice(value);
}

/// Builds a standards-compliant uncompressed KDBX 3.1 file (AES-256-CBC, AES-KDF, Salsa20).
pub fn build_kdbx31(
    password: &str,
    build_xml: impl FnOnce(&str, &mut Salsa20Stream) -> String,
) -> Vec<u8> {
    let master_seed = [0x11_u8; 32];
    let transform_seed = [0x22_u8; 32];
    let iv = [0x33_u8; 16];
    let protected_stream_key = [0x44_u8; 32];
    let stream_start_bytes = [0x55_u8; 32];
    let aes_cipher_uuid: [u8; 16] = [
        0x31, 0xC1, 0xF2, 0xE6, 0xBF, 0x71, 0x43, 0x50, 0xBE, 0x58, 0x05, 0x21, 0x6A, 0xFC, 0x5A,
        0xFF,
    ];
    let rounds: u64 = 100;

    let mut header = Vec::new();
    header.extend_from_slice(&[0x03, 0xD9, 0xA2, 0x9A, 0x67, 0xFB, 0x4B, 0xB5]);
    header.extend_from_slice(&1u16.to_le_bytes()); // minor 1
    header.extend_from_slice(&3u16.to_le_bytes()); // major 3
    push_tlv(&mut header, 2, &aes_cipher_uuid);
    push_tlv(&mut header, 3, &0u32.to_le_bytes()); // uncompressed
    push_tlv(&mut header, 4, &master_seed);
    push_tlv(&mut header, 5, &transform_seed);
    push_tlv(&mut header, 6, &rounds.to_le_bytes());
    push_tlv(&mut header, 7, &iv);
    push_tlv(&mut header, 8, &protected_stream_key);
    push_tlv(&mut header, 9, &stream_start_bytes);
    push_tlv(&mut header, 10, &2u32.to_le_bytes()); // Salsa20
    push_tlv(&mut header, 0, &[0x0D, 0x0A, 0x0D, 0x0A]);

    let header_hash_b64 = base64_encode(&sha256(&header));
    let mut salsa = Salsa20Stream::from_protected_stream_key(&protected_stream_key);
    let xml = build_xml(&header_hash_b64, &mut salsa);
    let xml_bytes = xml.as_bytes();

    // Hashed block stream (1 data block + empty zero-hash terminator)
    let mut inner = Vec::new();
    inner.extend_from_slice(&stream_start_bytes);
    inner.extend_from_slice(&0u32.to_le_bytes());
    inner.extend_from_slice(&sha256(xml_bytes));
    inner.extend_from_slice(&(xml_bytes.len() as u32).to_le_bytes());
    inner.extend_from_slice(xml_bytes);
    inner.extend_from_slice(&1u32.to_le_bytes());
    inner.extend_from_slice(&[0u8; 32]);
    inner.extend_from_slice(&0u32.to_le_bytes());

    let pw_hash = sha256(password.as_bytes());
    let composite = sha256(&pw_hash);
    let rk = aes256_expand_key(&transform_seed);
    let mut left: [u8; 16] = composite[..16].try_into().unwrap();
    let mut right: [u8; 16] = composite[16..].try_into().unwrap();
    for _ in 0..rounds {
        aes256_encrypt_block(&rk, &mut left);
        aes256_encrypt_block(&rk, &mut right);
    }
    let mut transformed_raw = [0u8; 32];
    transformed_raw[..16].copy_from_slice(&left);
    transformed_raw[16..].copy_from_slice(&right);
    let transformed = sha256(&transformed_raw);

    let mut master_input = [0u8; 64];
    master_input[..32].copy_from_slice(&master_seed);
    master_input[32..].copy_from_slice(&transformed);
    let master_key = sha256(&master_input);

    let ciphertext = aes256_cbc_encrypt(&master_key, &iv, &inner);
    let mut file = header;
    file.extend_from_slice(&ciphertext);
    file
}
