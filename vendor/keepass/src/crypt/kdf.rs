use std::convert::{TryFrom, TryInto};

use aes::Aes256;
use cipher::{BlockCipherEncrypt, KeyInit};
use hybrid_array::Array as GenericArray;
use zeroize::{Zeroize, Zeroizing};

use super::CryptographyError;

pub(crate) trait Kdf {
    fn transform_key(
        &self,
        composite_key: &[u8; 32],
    ) -> Result<Zeroizing<[u8; 32]>, CryptographyError>;
}

pub struct AesKdf {
    pub seed: Vec<u8>,
    pub rounds: u64,
}

impl Kdf for AesKdf {
    #[allow(clippy::indexing_slicing)] // Slicing is safe because composite_key is always 32 bytes
    fn transform_key(
        &self,
        composite_key: &[u8; 32],
    ) -> Result<Zeroizing<[u8; 32]>, CryptographyError> {
        let seed_arr: Zeroizing<[u8; 32]> = Zeroizing::new(
            self.seed
                .as_slice()
                .try_into()
                .map_err(|_| CryptographyError::InvalidLength(cipher::InvalidLength))?,
        );
        let cipher = Aes256::new((&*seed_arr).into());
        let mut block1 = Zeroizing::new([0_u8; 16]);
        block1.copy_from_slice(&composite_key[..16]);
        let mut block2 = Zeroizing::new([0_u8; 16]);
        block2.copy_from_slice(&composite_key[16..]);
        let mut blocks = [GenericArray::from(*block1), GenericArray::from(*block2)];
        for _ in 0..self.rounds {
            cipher.encrypt_blocks(&mut blocks);
        }
        let [mut g1, mut g2] = blocks;
        block1.copy_from_slice(&g1);
        block2.copy_from_slice(&g2);
        g1.as_mut_slice().zeroize();
        g2.as_mut_slice().zeroize();

        Ok(super::calculate_sha256(&[&*block1, &*block2]))
    }
}

const _: () = {
    assert!(std::mem::size_of::<argon2::Block>() == 1024);
    assert!(std::mem::align_of::<argon2::Block>() <= 4096);
};

/// Backing storage for Argon2 working memory backed directly by anonymous OS pages on Unix/Windows
/// so large (e.g. 64 MiB) derivations are zeroized and returned to the OS immediately on drop,
/// avoiding deferred heap retention.
#[cfg(any(unix, windows))]
struct OsMappedBlocks {
    ptr: std::ptr::NonNull<argon2::Block>,
    len: usize,
    byte_len: usize,
}

#[cfg(any(unix, windows))]
impl OsMappedBlocks {
    fn new(block_count: usize) -> Result<Self, CryptographyError> {
        if block_count == 0 {
            return Ok(Self {
                ptr: std::ptr::NonNull::dangling(),
                len: 0,
                byte_len: 0,
            });
        }
        let byte_len = block_count
            .checked_mul(std::mem::size_of::<argon2::Block>())
            .filter(|&len| len <= isize::MAX as usize)
            .ok_or(argon2::Error::MemoryTooMuch)?;

        #[cfg(unix)]
        let raw = {
            // SAFETY: Requesting anonymous private read/write pages with a non-zero checked length.
            let mapped = unsafe {
                libc::mmap(
                    std::ptr::null_mut(),
                    byte_len,
                    libc::PROT_READ | libc::PROT_WRITE,
                    libc::MAP_PRIVATE | libc::MAP_ANON,
                    -1,
                    0,
                )
            };
            if mapped == libc::MAP_FAILED || mapped.is_null() {
                return Err(CryptographyError::from(argon2::Error::MemoryTooMuch));
            }
            #[cfg(any(target_os = "linux", target_os = "android"))]
            // SAFETY: `mapped` and `byte_len` describe a live anonymous mapping; best-effort
            // exclusion from core dumps ignores failures on older kernels.
            unsafe {
                let _ = libc::madvise(mapped, byte_len, libc::MADV_DONTDUMP);
            }
            mapped
        };

        #[cfg(windows)]
        let raw = {
            use windows_sys::Win32::System::Memory::{
                VirtualAlloc, MEM_COMMIT, MEM_RESERVE, PAGE_READWRITE,
            };
            // SAFETY: Requesting committed anonymous private read/write pages with non-zero length.
            let mapped = unsafe {
                VirtualAlloc(
                    std::ptr::null(),
                    byte_len,
                    MEM_COMMIT | MEM_RESERVE,
                    PAGE_READWRITE,
                )
            };
            if mapped.is_null() {
                return Err(CryptographyError::from(argon2::Error::MemoryTooMuch));
            }
            mapped
        };

        if !(raw as usize).is_multiple_of(std::mem::align_of::<argon2::Block>()) {
            #[cfg(unix)]
            // SAFETY: `raw` and `byte_len` came from a successful `mmap` call above.
            unsafe {
                let _ = libc::munmap(raw, byte_len);
            }
            #[cfg(windows)]
            // SAFETY: `raw` came from a successful `VirtualAlloc` call above.
            unsafe {
                let _ = windows_sys::Win32::System::Memory::VirtualFree(
                    raw,
                    0,
                    windows_sys::Win32::System::Memory::MEM_RELEASE,
                );
            }
            return Err(CryptographyError::from(argon2::Error::MemoryTooMuch));
        }

        let ptr = std::ptr::NonNull::new(raw.cast::<argon2::Block>())
            .ok_or(argon2::Error::MemoryTooMuch)?;
        Ok(Self {
            ptr,
            len: block_count,
            byte_len,
        })
    }
}

#[cfg(any(unix, windows))]
impl AsMut<[argon2::Block]> for OsMappedBlocks {
    fn as_mut(&mut self) -> &mut [argon2::Block] {
        if self.len == 0 {
            &mut []
        } else {
            // SAFETY: `self.ptr` points to `self.len` OS-zeroed, properly aligned, exclusively owned
            // `argon2::Block` elements valid for the lifetime of `self`.
            unsafe { std::slice::from_raw_parts_mut(self.ptr.as_ptr(), self.len) }
        }
    }
}

#[cfg(any(unix, windows))]
impl Drop for OsMappedBlocks {
    fn drop(&mut self) {
        if self.byte_len == 0 {
            return;
        }
        for block in self.as_mut().iter_mut() {
            block.zeroize();
        }
        let raw = self.ptr.as_ptr().cast();
        #[cfg(unix)]
        // SAFETY: `raw` and `self.byte_len` match the live `mmap` allocation owned by `self`.
        unsafe {
            let _ = libc::munmap(raw, self.byte_len);
        }
        #[cfg(windows)]
        // SAFETY: `raw` matches the live `VirtualAlloc` allocation owned by `self`.
        unsafe {
            let _ = windows_sys::Win32::System::Memory::VirtualFree(
                raw,
                0,
                windows_sys::Win32::System::Memory::MEM_RELEASE,
            );
        }
    }
}

#[cfg(not(any(unix, windows)))]
struct OsMappedBlocks(Vec<argon2::Block>);

#[cfg(not(any(unix, windows)))]
impl OsMappedBlocks {
    fn new(block_count: usize) -> Result<Self, CryptographyError> {
        Ok(Self(vec![argon2::Block::default(); block_count]))
    }
}

#[cfg(not(any(unix, windows)))]
impl AsMut<[argon2::Block]> for OsMappedBlocks {
    fn as_mut(&mut self) -> &mut [argon2::Block] {
        self.0.as_mut_slice()
    }
}

#[cfg(not(any(unix, windows)))]
impl Drop for OsMappedBlocks {
    fn drop(&mut self) {
        for block in self.0.iter_mut() {
            block.zeroize();
        }
    }
}

pub struct Argon2Kdf {
    pub memory: u64,
    pub salt: Vec<u8>,
    pub iterations: u64,
    pub parallelism: u32,
    pub version: argon2::Version,
    pub variant: argon2::Algorithm,
}

impl Kdf for Argon2Kdf {
    fn transform_key(
        &self,
        composite_key: &[u8; 32],
    ) -> Result<Zeroizing<[u8; 32]>, CryptographyError> {
        let mem_cost =
            u32::try_from(self.memory / 1024).map_err(|_| argon2::Error::MemoryTooMuch)?;
        let time_cost = u32::try_from(self.iterations).map_err(|_| argon2::Error::TimeTooSmall)?;
        let params = argon2::Params::new(mem_cost, time_cost, self.parallelism, Some(32))?;
        let mut blocks = OsMappedBlocks::new(params.block_count())?;
        let mut out = Zeroizing::new([0_u8; 32]);
        #[cfg(not(target_arch = "wasm32"))]
        if self.parallelism > 1 {
            parallel::argon2_hash_into(
                self.variant,
                self.version,
                &params,
                composite_key,
                &self.salt,
                &mut *out,
                blocks.as_mut(),
            )?;
            drop(blocks);
            return Ok(out);
        }
        argon2::Argon2::new(self.variant, self.version, params).hash_password_into_with_memory(
            composite_key,
            &self.salt,
            &mut *out,
            &mut blocks,
        )?;
        drop(blocks);
        Ok(out)
    }
}

#[cfg(not(target_arch = "wasm32"))]
mod parallel {
    use std::convert::TryFrom;
    use std::num::Wrapping;

    use argon2::{Algorithm, Block, Error, Params, Version};
    use zeroize::{Zeroize, Zeroizing};

    use crate::crypt::CryptographyError;

    const SYNC_POINTS: usize = 4;
    const ADDRESSES_IN_BLOCK: usize = 128;
    const BLAKE2B_BLOCKBYTES: usize = 128;
    const BLAKE2B_OUTBYTES: usize = 64;
    const TRUNC: u64 = u32::MAX as u64;

    const BLAKE2B_IV: [u64; 8] = [
        0x6a09e667f3bcc908,
        0xbb67ae8584caa73b,
        0x3c6ef372fe94f82b,
        0xa54ff53a5f1d36f1,
        0x510e527fade682d1,
        0x9b05688c2b3e6c1f,
        0x1f83d9abfb41bd6b,
        0x5be0cd19137e2179,
    ];

    const BLAKE2B_SIGMA: [[usize; 16]; 12] = [
        [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15],
        [14, 10, 4, 8, 9, 15, 13, 6, 1, 12, 0, 2, 11, 7, 5, 3],
        [11, 8, 12, 0, 5, 2, 15, 13, 10, 14, 3, 6, 7, 1, 9, 4],
        [7, 9, 3, 1, 13, 12, 11, 14, 2, 6, 5, 10, 4, 0, 15, 8],
        [9, 0, 5, 7, 2, 4, 10, 15, 14, 1, 11, 12, 6, 8, 3, 13],
        [2, 12, 6, 10, 0, 11, 8, 3, 4, 13, 7, 5, 15, 14, 1, 9],
        [12, 5, 1, 15, 14, 13, 4, 10, 0, 7, 6, 3, 9, 2, 8, 11],
        [13, 11, 7, 14, 12, 1, 3, 9, 5, 0, 15, 4, 8, 6, 2, 10],
        [6, 15, 14, 9, 11, 3, 0, 8, 12, 2, 13, 7, 1, 4, 10, 5],
        [10, 2, 8, 4, 7, 6, 1, 5, 15, 11, 9, 14, 3, 12, 13, 0],
        [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15],
        [14, 10, 4, 8, 9, 15, 13, 6, 1, 12, 0, 2, 11, 7, 5, 3],
    ];

    struct Blake2b {
        h: [u64; 8],
        t: [u64; 2],
        buf: [u8; BLAKE2B_BLOCKBYTES],
        buflen: usize,
        outlen: usize,
    }

    impl Drop for Blake2b {
        fn drop(&mut self) {
            self.h.zeroize();
            self.buf.zeroize();
        }
    }

    impl Blake2b {
        fn new(outlen: usize) -> Result<Self, Error> {
            if outlen == 0 || outlen > BLAKE2B_OUTBYTES {
                return Err(Error::OutputTooLong);
            }
            let mut h = BLAKE2B_IV;
            h[0] ^= 0x0101_0000 ^ (outlen as u64);
            Ok(Self {
                h,
                t: [0; 2],
                buf: [0; BLAKE2B_BLOCKBYTES],
                buflen: 0,
                outlen,
            })
        }

        fn add_counter(&mut self, inc: usize) {
            let inc = inc as u64;
            let (new_t0, carry) = self.t[0].overflowing_add(inc);
            self.t[0] = new_t0;
            if carry {
                self.t[1] = self.t[1].wrapping_add(1);
            }
        }

        #[allow(clippy::indexing_slicing)]
        fn compress(&mut self, block: &[u8; BLAKE2B_BLOCKBYTES], last: bool) {
            let mut m = [0_u64; 16];
            for (word, chunk) in m.iter_mut().zip(block.chunks_exact(8)) {
                let mut arr = [0_u8; 8];
                arr.copy_from_slice(chunk);
                *word = u64::from_le_bytes(arr);
            }
            let mut v = [0_u64; 16];
            v[..8].copy_from_slice(&self.h);
            v[8..].copy_from_slice(&BLAKE2B_IV);
            v[12] ^= self.t[0];
            v[13] ^= self.t[1];
            if last {
                v[14] = !v[14];
            }

            #[inline(always)]
            fn g(v: &mut [u64; 16], a: usize, b: usize, c: usize, d: usize, x: u64, y: u64) {
                v[a] = v[a].wrapping_add(v[b]).wrapping_add(x);
                v[d] = (v[d] ^ v[a]).rotate_right(32);
                v[c] = v[c].wrapping_add(v[d]);
                v[b] = (v[b] ^ v[c]).rotate_right(24);
                v[a] = v[a].wrapping_add(v[b]).wrapping_add(y);
                v[d] = (v[d] ^ v[a]).rotate_right(16);
                v[c] = v[c].wrapping_add(v[d]);
                v[b] = (v[b] ^ v[c]).rotate_right(63);
            }

            for s in &BLAKE2B_SIGMA {
                g(&mut v, 0, 4, 8, 12, m[s[0]], m[s[1]]);
                g(&mut v, 1, 5, 9, 13, m[s[2]], m[s[3]]);
                g(&mut v, 2, 6, 10, 14, m[s[4]], m[s[5]]);
                g(&mut v, 3, 7, 11, 15, m[s[6]], m[s[7]]);
                g(&mut v, 0, 5, 10, 15, m[s[8]], m[s[9]]);
                g(&mut v, 1, 6, 11, 12, m[s[10]], m[s[11]]);
                g(&mut v, 2, 7, 8, 13, m[s[12]], m[s[13]]);
                g(&mut v, 3, 4, 9, 14, m[s[14]], m[s[15]]);
            }

            for i in 0..8 {
                self.h[i] ^= v[i] ^ v[i + 8];
            }
            m.zeroize();
            v.zeroize();
        }

        #[allow(clippy::indexing_slicing)]
        fn update(&mut self, mut input: &[u8]) {
            while !input.is_empty() {
                if self.buflen == BLAKE2B_BLOCKBYTES {
                    let block = self.buf;
                    self.add_counter(BLAKE2B_BLOCKBYTES);
                    self.compress(&block, false);
                    self.buflen = 0;
                }
                let take = input.len().min(BLAKE2B_BLOCKBYTES - self.buflen);
                self.buf[self.buflen..self.buflen + take].copy_from_slice(&input[..take]);
                self.buflen += take;
                input = &input[take..];
            }
        }

        #[allow(clippy::indexing_slicing)]
        fn finalize_into(mut self, out: &mut [u8]) {
            self.add_counter(self.buflen);
            self.buf[self.buflen..].fill(0);
            let block = self.buf;
            self.compress(&block, true);
            let mut full = Zeroizing::new([0_u8; BLAKE2B_OUTBYTES]);
            for (chunk, word) in full.chunks_exact_mut(8).zip(self.h.iter()) {
                chunk.copy_from_slice(&word.to_le_bytes());
            }
            let n = self.outlen.min(out.len());
            out[..n].copy_from_slice(&full[..n]);
        }
    }

    fn blake2b_512(inputs: &[&[u8]]) -> Result<Zeroizing<[u8; BLAKE2B_OUTBYTES]>, Error> {
        let mut state = Blake2b::new(BLAKE2B_OUTBYTES)?;
        for input in inputs {
            state.update(input);
        }
        let mut out = Zeroizing::new([0_u8; BLAKE2B_OUTBYTES]);
        state.finalize_into(&mut *out);
        Ok(out)
    }

    fn blake2b_long(inputs: &[&[u8]], out: &mut [u8]) -> Result<(), Error> {
        if out.is_empty() {
            return Err(Error::OutputTooShort);
        }
        let len_bytes = u32::try_from(out.len())
            .map(u32::to_le_bytes)
            .map_err(|_| Error::OutputTooLong)?;

        if out.len() <= BLAKE2B_OUTBYTES {
            let mut state = Blake2b::new(out.len())?;
            state.update(&len_bytes);
            for input in inputs {
                state.update(input);
            }
            state.finalize_into(out);
            return Ok(());
        }

        let half = BLAKE2B_OUTBYTES / 2;
        let mut state = Blake2b::new(BLAKE2B_OUTBYTES)?;
        state.update(&len_bytes);
        for input in inputs {
            state.update(input);
        }
        let mut last = Zeroizing::new([0_u8; BLAKE2B_OUTBYTES]);
        state.finalize_into(&mut *last);

        let first = out.get_mut(..half).ok_or(Error::OutputTooShort)?;
        let last_first = last.get(..half).ok_or(Error::OutputTooShort)?;
        first.copy_from_slice(last_first);

        let mut counter = 0_usize;
        let out_len = out.len();
        if let Some(tail) = out.get_mut(half..) {
            for chunk in tail.chunks_exact_mut(half).take_while(|_| {
                counter += half;
                out_len.saturating_sub(counter) > BLAKE2B_OUTBYTES
            }) {
                last = blake2b_512(&[&*last])?;
                let half_src = last.get(..half).ok_or(Error::OutputTooShort)?;
                chunk.copy_from_slice(half_src);
            }
        }

        let rem = out.get_mut(counter..).ok_or(Error::OutputTooShort)?;
        let mut last_state = Blake2b::new(rem.len())?;
        last_state.update(&*last);
        last_state.finalize_into(rem);
        Ok(())
    }

    #[allow(clippy::indexing_slicing)]
    macro_rules! permute_step {
        ($a:expr, $b:expr, $c:expr, $d:expr) => {
            $a = (Wrapping($a) + Wrapping($b) + (Wrapping(2) * Wrapping(($a & TRUNC) * ($b & TRUNC)))).0;
            $d = ($d ^ $a).rotate_right(32);
            $c = (Wrapping($c) + Wrapping($d) + (Wrapping(2) * Wrapping(($c & TRUNC) * ($d & TRUNC)))).0;
            $b = ($b ^ $c).rotate_right(24);

            $a = (Wrapping($a) + Wrapping($b) + (Wrapping(2) * Wrapping(($a & TRUNC) * ($b & TRUNC)))).0;
            $d = ($d ^ $a).rotate_right(16);
            $c = (Wrapping($c) + Wrapping($d) + (Wrapping(2) * Wrapping(($c & TRUNC) * ($d & TRUNC)))).0;
            $b = ($b ^ $c).rotate_right(63);
        };
    }

    macro_rules! permute {
        (
            $v0:expr, $v1:expr, $v2:expr, $v3:expr,
            $v4:expr, $v5:expr, $v6:expr, $v7:expr,
            $v8:expr, $v9:expr, $v10:expr, $v11:expr,
            $v12:expr, $v13:expr, $v14:expr, $v15:expr,
        ) => {
            permute_step!($v0, $v4, $v8, $v12);
            permute_step!($v1, $v5, $v9, $v13);
            permute_step!($v2, $v6, $v10, $v14);
            permute_step!($v3, $v7, $v11, $v15);
            permute_step!($v0, $v5, $v10, $v15);
            permute_step!($v1, $v6, $v11, $v12);
            permute_step!($v2, $v7, $v8, $v13);
            permute_step!($v3, $v4, $v9, $v14);
        };
    }

    #[inline(always)]
    #[allow(clippy::indexing_slicing)]
    fn argon2_compress(rhs: &Block, lhs: &Block) -> Block {
        let mut r = *rhs;
        r ^= lhs;
        let mut q = r;
        let words = q.as_mut();
        for chunk in words.chunks_exact_mut(16) {
            #[rustfmt::skip]
            permute!(
                chunk[0], chunk[1], chunk[2], chunk[3],
                chunk[4], chunk[5], chunk[6], chunk[7],
                chunk[8], chunk[9], chunk[10], chunk[11],
                chunk[12], chunk[13], chunk[14], chunk[15],
            );
        }
        for i in 0..8 {
            let b = i * 2;
            #[rustfmt::skip]
            permute!(
                words[b], words[b + 1],
                words[b + 16], words[b + 17],
                words[b + 32], words[b + 33],
                words[b + 48], words[b + 49],
                words[b + 64], words[b + 65],
                words[b + 80], words[b + 81],
                words[b + 96], words[b + 97],
                words[b + 112], words[b + 113],
            );
        }
        q ^= &r;
        q
    }

    #[inline]
    fn update_address_block(
        address_block: &mut Block,
        input_block: &mut Block,
        zero_block: &Block,
    ) {
        if let Some(counter) = input_block.as_mut().get_mut(6) {
            *counter = counter.wrapping_add(1);
        }
        *address_block = argon2_compress(zero_block, input_block);
        *address_block = argon2_compress(zero_block, address_block);
    }

    fn initial_hash(
        algorithm: Algorithm,
        version: Version,
        params: &Params,
        pwd: &[u8],
        salt: &[u8],
        out_len: usize,
    ) -> Result<Zeroizing<[u8; BLAKE2B_OUTBYTES]>, Error> {
        let pwd_len = u32::try_from(pwd.len()).map_err(|_| Error::PwdTooLong)?;
        let salt_len = u32::try_from(salt.len()).map_err(|_| Error::SaltTooLong)?;
        let out_len_u32 = u32::try_from(out_len).map_err(|_| Error::OutputTooLong)?;
        let mut state = Blake2b::new(BLAKE2B_OUTBYTES)?;
        state.update(&params.p_cost().to_le_bytes());
        state.update(&out_len_u32.to_le_bytes());
        state.update(&params.m_cost().to_le_bytes());
        state.update(&params.t_cost().to_le_bytes());
        state.update(&(version as u32).to_le_bytes());
        state.update(&(algorithm as u32).to_le_bytes());
        state.update(&pwd_len.to_le_bytes());
        state.update(pwd);
        state.update(&salt_len.to_le_bytes());
        state.update(salt);
        state.update(&0_u32.to_le_bytes());
        state.update(&0_u32.to_le_bytes());
        let mut h0 = Zeroizing::new([0_u8; BLAKE2B_OUTBYTES]);
        state.finalize_into(&mut *h0);
        Ok(h0)
    }

    #[allow(clippy::too_many_arguments)]
    fn fill_segment(
        algorithm: Algorithm,
        version: Version,
        block_count: usize,
        iterations: usize,
        lanes: usize,
        lane_length: usize,
        segment_length: usize,
        pass: usize,
        slice: usize,
        lane: usize,
        active: &mut [Block],
        readonly: &[[&[Block]; SYNC_POINTS]],
    ) -> Result<(), Error> {
        let data_independent = algorithm == Algorithm::Argon2i
            || (algorithm == Algorithm::Argon2id && pass == 0 && slice < SYNC_POINTS / 2);

        let mut address_block = Block::default();
        let mut input_block = Block::default();
        let zero_block = Block::default();

        if data_independent {
            let header = [
                pass as u64,
                lane as u64,
                slice as u64,
                block_count as u64,
                iterations as u64,
                algorithm as u64,
            ];
            let target = input_block.as_mut().get_mut(..6).ok_or(Error::MemoryTooLittle)?;
            target.copy_from_slice(&header);
        }

        let first_block = if pass == 0 && slice == 0 {
            if data_independent {
                update_address_block(&mut address_block, &mut input_block, &zero_block);
            }
            2
        } else {
            0
        };

        let prev_slice = if slice == 0 { SYNC_POINTS - 1 } else { slice - 1 };

        for block_idx in first_block..segment_length {
            let prev_block = if block_idx == 0 {
                readonly
                    .get(lane)
                    .and_then(|segs| segs.get(prev_slice))
                    .and_then(|seg| seg.last())
                    .copied()
                    .ok_or(Error::MemoryTooLittle)?
            } else {
                active.get(block_idx - 1).copied().ok_or(Error::MemoryTooLittle)?
            };

            let rand = if data_independent {
                let address_index = block_idx % ADDRESSES_IN_BLOCK;
                if address_index == 0 {
                    update_address_block(&mut address_block, &mut input_block, &zero_block);
                }
                address_block
                    .as_ref()
                    .get(address_index)
                    .copied()
                    .ok_or(Error::MemoryTooLittle)?
            } else {
                prev_block.as_ref().first().copied().ok_or(Error::MemoryTooLittle)?
            };

            let ref_lane = if pass == 0 && slice == 0 {
                lane
            } else {
                ((rand >> 32) as usize) % lanes
            };

            let reference_area_size = if pass == 0 {
                if slice == 0 {
                    block_idx - 1
                } else if ref_lane == lane {
                    slice * segment_length + block_idx - 1
                } else {
                    slice * segment_length - usize::from(block_idx == 0)
                }
            } else if ref_lane == lane {
                lane_length - segment_length + block_idx - 1
            } else {
                lane_length - segment_length - usize::from(block_idx == 0)
            };

            let mut map = rand & 0xffff_ffff;
            map = (map * map) >> 32;
            let relative_position = reference_area_size
                - 1
                - (((reference_area_size as u64) * map) >> 32) as usize;

            let start_position = if pass != 0 && slice != SYNC_POINTS - 1 {
                (slice + 1) * segment_length
            } else {
                0
            };

            let lane_index = (start_position + relative_position) % lane_length;
            let ref_slice = lane_index / segment_length;
            let ref_offset = lane_index % segment_length;

            let ref_block = if ref_lane == lane && ref_slice == slice {
                active.get(ref_offset).ok_or(Error::MemoryTooLittle)?
            } else {
                readonly
                    .get(ref_lane)
                    .and_then(|segs| segs.get(ref_slice))
                    .and_then(|seg| seg.get(ref_offset))
                    .ok_or(Error::MemoryTooLittle)?
            };

            let result = argon2_compress(&prev_block, ref_block);
            let dst = active.get_mut(block_idx).ok_or(Error::MemoryTooLittle)?;
            if version == Version::V0x10 || pass == 0 {
                *dst = result;
            } else {
                *dst ^= &result;
            }
        }

        address_block.zeroize();
        input_block.zeroize();
        Ok(())
    }

    pub(super) fn argon2_hash_into(
        algorithm: Algorithm,
        version: Version,
        params: &Params,
        pwd: &[u8],
        salt: &[u8],
        out: &mut [u8],
        memory_blocks: &mut [Block],
    ) -> Result<(), CryptographyError> {
        if out.len() < params.output_len().unwrap_or(Params::MIN_OUTPUT_LEN) {
            return Err(Error::OutputTooShort.into());
        }
        if out.len() > params.output_len().unwrap_or(Params::MAX_OUTPUT_LEN) {
            return Err(Error::OutputTooLong.into());
        }
        if pwd.len() > argon2::MAX_PWD_LEN {
            return Err(Error::PwdTooLong.into());
        }
        if salt.len() < argon2::MIN_SALT_LEN {
            return Err(Error::SaltTooShort.into());
        }
        if salt.len() > argon2::MAX_SALT_LEN {
            return Err(Error::SaltTooLong.into());
        }

        let block_count = params.block_count();
        let memory_blocks = memory_blocks
            .get_mut(..block_count)
            .ok_or(Error::MemoryTooLittle)?;
        let lanes = params.p_cost() as usize;
        if lanes == 0 {
            return Err(Error::ThreadsTooFew.into());
        }
        let lane_length = block_count / lanes;
        let segment_length = lane_length / SYNC_POINTS;
        let iterations = params.t_cost() as usize;

        let h0 = initial_hash(algorithm, version, params, pwd, salt, out.len())?;

        let mut hash = Zeroizing::new([0_u8; Block::SIZE]);
        for (l, lane_blocks) in memory_blocks.chunks_exact_mut(lane_length).enumerate() {
            let l_bytes = (l as u32).to_le_bytes();
            let first_two = lane_blocks.get_mut(..2).ok_or(Error::MemoryTooLittle)?;
            for (i, block) in first_two.iter_mut().enumerate() {
                let i_bytes = (i as u32).to_le_bytes();
                blake2b_long(&[h0.as_ref(), &i_bytes, &l_bytes], &mut *hash)?;
                for (word, chunk) in block.as_mut().iter_mut().zip(hash.chunks_exact(8)) {
                    let mut arr = [0_u8; 8];
                    arr.copy_from_slice(chunk);
                    *word = u64::from_le_bytes(arr);
                }
            }
        }
        drop(h0);
        drop(hash);

        let mut segments: Vec<[std::sync::RwLock<&mut [Block]>; SYNC_POINTS]> =
            Vec::with_capacity(lanes);
        for lane_blocks in memory_blocks.chunks_exact_mut(lane_length) {
            let mut iter = lane_blocks.chunks_exact_mut(segment_length);
            let s0 = iter.next().ok_or(Error::MemoryTooLittle)?;
            let s1 = iter.next().ok_or(Error::MemoryTooLittle)?;
            let s2 = iter.next().ok_or(Error::MemoryTooLittle)?;
            let s3 = iter.next().ok_or(Error::MemoryTooLittle)?;
            segments.push([
                std::sync::RwLock::new(s0),
                std::sync::RwLock::new(s1),
                std::sync::RwLock::new(s2),
                std::sync::RwLock::new(s3),
            ]);
        }

        let target_workers = lanes
            .min(
                std::thread::available_parallelism()
                    .map(|n| n.get())
                    .unwrap_or(1),
            )
            .max(1);

        struct PoolStart {
            ready: std::sync::Mutex<Option<usize>>,
            cvar: std::sync::Condvar,
            barrier: std::sync::OnceLock<std::sync::Barrier>,
        }

        let start = PoolStart {
            ready: std::sync::Mutex::new(None),
            cvar: std::sync::Condvar::new(),
            barrier: std::sync::OnceLock::new(),
        };
        let failed = std::sync::atomic::AtomicBool::new(false);
        let first_error: std::sync::Mutex<Option<Error>> = std::sync::Mutex::new(None);
        let segments_ref = segments.as_slice();

        let run_worker = |worker_id: usize,
                          actual_workers: usize,
                          barrier: Option<&std::sync::Barrier>| {
            for pass in 0..iterations {
                for slice in 0..SYNC_POINTS {
                    let slice_res = (|| -> Result<(), Error> {
                        if failed.load(std::sync::atomic::Ordering::Acquire) {
                            return Ok(());
                        }
                        let mut ro_guards = Vec::with_capacity(lanes * (SYNC_POINTS - 1));
                        for s in 0..SYNC_POINTS {
                            if s == slice {
                                continue;
                            }
                            for (l, row) in segments_ref.iter().enumerate() {
                                if let Some(lock) = row.get(s) {
                                    let guard = lock.read().map_err(|_| Error::ThreadsTooFew)?;
                                    ro_guards.push((l, s, guard));
                                }
                            }
                        }
                        let mut ro_refs: Vec<[&[Block]; SYNC_POINTS]> =
                            vec![[&[]; SYNC_POINTS]; lanes];
                        for (l, s, guard) in &ro_guards {
                            if let Some(slot) = ro_refs.get_mut(*l).and_then(|row| row.get_mut(*s))
                            {
                                *slot = **guard;
                            }
                        }
                        for lane in (worker_id..lanes).step_by(actual_workers) {
                            let mut active_guard = segments_ref
                                .get(lane)
                                .and_then(|row| row.get(slice))
                                .ok_or(Error::MemoryTooLittle)?
                                .write()
                                .map_err(|_| Error::ThreadsTooFew)?;
                            fill_segment(
                                algorithm,
                                version,
                                block_count,
                                iterations,
                                lanes,
                                lane_length,
                                segment_length,
                                pass,
                                slice,
                                lane,
                                &mut active_guard,
                                &ro_refs,
                            )?;
                        }
                        Ok(())
                    })();
                    if let Err(err) = slice_res {
                        let mut slot = first_error.lock().unwrap_or_else(|e| e.into_inner());
                        if slot.is_none() {
                            *slot = Some(err);
                        }
                        failed.store(true, std::sync::atomic::Ordering::Release);
                    }
                    if let Some(barrier) = barrier {
                        barrier.wait();
                    }
                    if failed.load(std::sync::atomic::Ordering::Acquire) {
                        return;
                    }
                }
            }
        };

        std::thread::scope(|scope| {
            let mut spawned = Vec::with_capacity(target_workers.saturating_sub(1));
            for worker_id in 1..target_workers {
                let start_ref = &start;
                let spawned_thread = std::thread::Builder::new().spawn_scoped(scope, move || {
                    let mut ready = start_ref.ready.lock().unwrap_or_else(|e| e.into_inner());
                    while ready.is_none() {
                        ready = start_ref
                            .cvar
                            .wait(ready)
                            .unwrap_or_else(|e| e.into_inner());
                    }
                    let actual_workers = ready.unwrap_or(1);
                    drop(ready);
                    if let Some(barrier) = start_ref.barrier.get() {
                        run_worker(worker_id, actual_workers, Some(barrier));
                    }
                });
                match spawned_thread {
                    Ok(handle) => spawned.push(handle),
                    Err(_) => break,
                }
            }

            let actual_workers = 1 + spawned.len();
            if actual_workers == 1 {
                run_worker(0, 1, None);
            } else {
                let _ = start.barrier.set(std::sync::Barrier::new(actual_workers));
                {
                    let mut ready = start.ready.lock().unwrap_or_else(|e| e.into_inner());
                    *ready = Some(actual_workers);
                }
                start.cvar.notify_all();
                run_worker(0, actual_workers, start.barrier.get());
            }
            for handle in spawned {
                if handle.join().is_err() {
                    let mut slot = first_error.lock().unwrap_or_else(|e| e.into_inner());
                    if slot.is_none() {
                        *slot = Some(Error::ThreadsTooFew);
                    }
                }
            }
        });
        drop(segments);
        if let Some(err) = first_error.into_inner().unwrap_or_else(|e| e.into_inner()) {
            return Err(err.into());
        }

        let mut blockhash = Zeroizing::new(
            memory_blocks
                .get(lane_length.saturating_sub(1))
                .copied()
                .ok_or(Error::MemoryTooLittle)?,
        );
        for l in 1..lanes {
            let last = memory_blocks
                .get(l * lane_length + lane_length - 1)
                .ok_or(Error::MemoryTooLittle)?;
            *blockhash ^= last;
        }
        let mut blockhash_bytes = Zeroizing::new([0_u8; Block::SIZE]);
        for (chunk, word) in blockhash_bytes
            .chunks_exact_mut(8)
            .zip(blockhash.as_ref().iter())
        {
            chunk.copy_from_slice(&word.to_le_bytes());
        }
        blake2b_long(&[blockhash_bytes.as_slice()], out)?;
        Ok(())
    }
}

#[allow(clippy::expect_used)]
#[cfg(test)]
mod tests {
    use argon2::{Algorithm, Argon2, Block, Params, Version};

    use super::{Argon2Kdf, Kdf, OsMappedBlocks};

    #[test]
    fn argon2_memory_is_interpreted_as_bytes() {
        let composite_key = [7_u8; 32];
        let salt = vec![9_u8; 32];
        let kdf = Argon2Kdf {
            memory: 64 * 1024,
            salt: salt.clone(),
            iterations: 1,
            parallelism: 1,
            version: Version::V0x13,
            variant: Algorithm::Argon2id,
        };

        let params = Params::new(64, 1, 1, Some(32)).expect("valid params");
        let mut ref_blocks = vec![Block::default(); params.block_count()];
        let mut expected = [0_u8; 32];
        Argon2::new(Algorithm::Argon2id, Version::V0x13, params)
            .hash_password_into_with_memory(&composite_key, &salt, &mut expected, &mut ref_blocks)
            .expect("argon2 test vector should derive successfully");

        let actual: zeroize::Zeroizing<[u8; 32]> = kdf
            .transform_key(&composite_key)
            .expect("argon2 kdf should derive successfully");

        assert_eq!(actual.as_slice(), expected.as_slice());

        let invalid_salt_kdf = Argon2Kdf {
            memory: 64 * 1024,
            salt: Vec::new(),
            iterations: 1,
            parallelism: 1,
            version: Version::V0x13,
            variant: Algorithm::Argon2id,
        };
        assert!(invalid_salt_kdf.transform_key(&[7_u8; 32]).is_err());
    }

    #[test]
    fn argon2_multi_lane_variants_and_versions_match_reference() {
        let composite_key = [0x3c_u8; 32];
        let salt = vec![0xa5_u8; 32];
        for parallelism in [1_u32, 2, 4] {
            for iterations in [1_u64, 2, 3] {
                for mem_kib in [
                    (parallelism * 8).max(32),
                    (parallelism * 8).max(32) + 1,
                    131,
                ] {
                    let mut seen = Vec::new();
                    for variant in [Algorithm::Argon2id, Algorithm::Argon2d, Algorithm::Argon2i] {
                        for version in [Version::V0x13, Version::V0x10] {
                            let kdf = Argon2Kdf {
                                memory: u64::from(mem_kib) * 1024,
                                salt: salt.clone(),
                                iterations,
                                parallelism,
                                version,
                                variant,
                            };
                            let params = Params::new(mem_kib, iterations as u32, parallelism, Some(32))
                                .expect("valid params");
                            let mut ref_blocks = vec![Block::default(); params.block_count()];
                            let mut expected = [0_u8; 32];
                            Argon2::new(variant, version, params)
                                .hash_password_into_with_memory(
                                    &composite_key,
                                    &salt,
                                    &mut expected,
                                    &mut ref_blocks,
                                )
                                .expect("reference derivation should succeed");
                            let actual = kdf
                                .transform_key(&composite_key)
                                .expect("mapped derivation should succeed");
                            assert_eq!(
                                actual.as_slice(),
                                expected.as_slice(),
                                "mismatch for p={} t={} m={}KiB {:?} {:?}",
                                parallelism,
                                iterations,
                                mem_kib,
                                variant,
                                version,
                            );
                            assert!(
                                !seen.contains(&*actual),
                                "distinct variant/version outputs for p={} t={} m={}KiB",
                                parallelism,
                                iterations,
                                mem_kib,
                            );
                            seen.push(*actual);
                        }
                    }
                }
            }
        }
    }

    #[test]
    fn os_mapped_blocks_handles_empty_and_aligned_allocations() {
        let mut empty = OsMappedBlocks::new(0).expect("empty mapping should succeed");
        assert!(empty.as_mut().is_empty());
        drop(empty);

        let mut mapped = OsMappedBlocks::new(64).expect("64-block mapping should succeed");
        let slice = mapped.as_mut();
        assert_eq!(slice.len(), 64);
        let addr = slice.as_ptr() as usize;
        assert_eq!(addr % std::mem::align_of::<Block>(), 0);
        for (idx, block) in slice.iter_mut().enumerate() {
            let words = block.as_mut();
            if let Some(first) = words.first_mut() {
                *first = idx as u64 + 1;
            }
        }
        drop(mapped);
    }

    #[test]
    fn aes_kdf_pipelined_blocks_match_single_block_rounds() {
        use aes::Aes256;
        use cipher::{BlockCipherEncrypt, KeyInit};
        use hybrid_array::Array as GenericArray;

        let seed = [0x42_u8; 32];
        let left = [0x17_u8; 16];
        let right = [0x29_u8; 16];
        let mut composite_key = [0_u8; 32];
        for (dst, &src) in composite_key.iter_mut().zip(left.iter().chain(right.iter())) {
            *dst = src;
        }
        let rounds = 17_u64;
        let actual = super::AesKdf {
            seed: seed.to_vec(),
            rounds,
        }
        .transform_key(&composite_key)
        .expect("aes kdf should derive successfully");

        let cipher = Aes256::new((&seed).into());
        let mut b1 = GenericArray::from(left);
        let mut b2 = GenericArray::from(right);
        for _ in 0..rounds {
            cipher.encrypt_block(&mut b1);
            cipher.encrypt_block(&mut b2);
        }
        let expected = super::super::calculate_sha256(&[b1.as_slice(), b2.as_slice()]);
        assert_eq!(actual.as_slice(), expected.as_slice());
    }

    #[test]
    fn argon2_parallel_boundary_inputs_match_reference() {
        let key = [0_u8; 32];
        let salt = vec![0x42_u8; 8];
        let params = Params::new(32, 1, 4, Some(32)).expect("valid params");
        let mut ref_blocks = vec![Block::default(); params.block_count()];
        let mut expected = [0_u8; 32];
        Argon2::new(Algorithm::Argon2id, Version::V0x13, params)
            .hash_password_into_with_memory(&key, &salt, &mut expected, &mut ref_blocks)
            .expect("ref ok");
        let kdf = Argon2Kdf {
            memory: 32 * 1024,
            salt,
            iterations: 1,
            parallelism: 4,
            version: Version::V0x13,
            variant: Algorithm::Argon2id,
        };
        let actual = kdf.transform_key(&key).expect("parallel ok");
        assert_eq!(actual.as_slice(), expected.as_slice());

        let short_salt = Argon2Kdf {
            memory: 32 * 1024,
            salt: vec![0x42_u8; 7],
            iterations: 1,
            parallelism: 4,
            version: Version::V0x13,
            variant: Algorithm::Argon2id,
        };
        assert!(short_salt.transform_key(&key).is_err());
    }

    #[test]
    fn argon2_parallel_pool_matches_reference_across_lanes_and_high_iterations() {
        let key = [0x5a_u8; 32];
        let salt = vec![0xc3_u8; 16];
        for parallelism in [1_u32, 2, 4, 12] {
            let mem_kib = (parallelism * 8).max(32);
            let params = Params::new(mem_kib, 10, parallelism, Some(32)).expect("valid params");
            let mut ref_blocks = vec![Block::default(); params.block_count()];
            let mut expected = [0_u8; 32];
            Argon2::new(Algorithm::Argon2id, Version::V0x13, params)
                .hash_password_into_with_memory(&key, &salt, &mut expected, &mut ref_blocks)
                .expect("sequential reference derivation should succeed");
            let actual = Argon2Kdf {
                memory: u64::from(mem_kib) * 1024,
                salt: salt.clone(),
                iterations: 10,
                parallelism,
                version: Version::V0x13,
                variant: Algorithm::Argon2id,
            }
            .transform_key(&key)
            .expect("parallel pool derivation should succeed");
            assert_eq!(
                actual.as_slice(),
                expected.as_slice(),
                "mismatch for p={} t=10 m={}KiB",
                parallelism,
                mem_kib,
            );
        }
    }

    #[test]
    fn os_mapped_blocks_rejects_lengths_exceeding_isize_max() {
        assert!(OsMappedBlocks::new(usize::MAX).is_err());
        let over_isize_max = (isize::MAX as usize / std::mem::size_of::<Block>()) + 1;
        assert!(OsMappedBlocks::new(over_isize_max).is_err());
    }
}
