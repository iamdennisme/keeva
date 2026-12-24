//! Device-local application storage trait and in-memory test double.

use std::collections::{BTreeMap, BTreeSet};
use std::io;
use std::sync::Mutex;

use zeroize::Zeroizing;

/// Failure returned by [`AppStorage::write_atomic`].
#[derive(Debug)]
pub enum AppStorageWriteError {
    /// Target key was not replaced; prior bytes remain intact.
    NotPublished(io::Error),
    /// Target key was replaced, but parent directory synchronization failed.
    PublishedUnsynced(io::Error),
}

impl AppStorageWriteError {
    pub fn into_io(self) -> io::Error {
        match self {
            Self::NotPublished(error) | Self::PublishedUnsynced(error) => error,
        }
    }
}

/// Cheap per-slot identity: `(byte_len, modified_nanos, mode_or_readonly)`.
pub type LogSlotStamp = Option<(u64, u64, u32)>;

/// Validates a relative `/`-separated storage key and rejects traversal or control forms.
pub fn validate_storage_key(key: &str) -> io::Result<&str> {
    if key.is_empty()
        || key.contains('\0')
        || key.starts_with('/')
        || key.ends_with('/')
        || key.contains('\\')
    {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            "invalid storage key",
        ));
    }
    for (index, segment) in key.split('/').enumerate() {
        if segment.is_empty()
            || segment == "."
            || segment == ".."
            || (index == 0 && segment.contains(':'))
        {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "invalid storage key segment",
            ));
        }
    }
    Ok(key)
}

/// Computes slot keys ordered oldest-to-newest for a rotating log file.
pub fn log_slot_keys(dir_key: &str, file_name: &str, max_files: usize) -> io::Result<Vec<String>> {
    validate_storage_key(dir_key)?;
    validate_storage_key(file_name)?;
    if file_name.contains('/') {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            "log file name must be a single segment",
        ));
    }
    let mut keys = Vec::with_capacity(max_files);
    for idx in (1..max_files).rev() {
        keys.push(format!("{dir_key}/{file_name}.{idx}"));
    }
    if max_files > 0 {
        keys.push(format!("{dir_key}/{file_name}"));
    }
    Ok(keys)
}

/// Device-local storage interface for application metadata, private ciphertext caches,
/// and bounded rotating logs.
pub trait AppStorage: Send + Sync {
    /// Reads a regular private (`0o600` / non-reparse) file up to `max_bytes`,
    /// verifying identity across open. Returns `Ok(None)` when missing.
    fn read_private(&self, key: &str, max_bytes: usize) -> io::Result<Option<Zeroizing<Vec<u8>>>>;

    /// Reads raw bytes for JSON metadata files. Returns `Ok(None)` when missing.
    fn read_bytes(&self, key: &str) -> io::Result<Option<Vec<u8>>>;

    /// Reads a regular file up to `max_bytes` without requiring `0o600` permissions.
    /// Returns `Ok(None)` when missing.
    fn read_bounded(&self, key: &str, max_bytes: usize) -> io::Result<Option<Vec<u8>>>;

    /// Atomically replaces `key`, creating a private parent directory if needed.
    fn write_atomic(&self, key: &str, data: &[u8]) -> Result<(), AppStorageWriteError>;

    /// Atomically creates a new private (`0o600`) file, failing with `AlreadyExists`
    /// if the target already exists.
    fn write_new_private(&self, key: &str, data: &[u8]) -> io::Result<()>;

    /// Ensures `dir_key` exists as a private (`0o700`) directory, refusing non-directories.
    fn prepare_private_dir(&self, dir_key: &str) -> io::Result<()>;

    /// Verifies `dir_key` currently exists as a directory (not a file or link).
    fn check_private_dir(&self, dir_key: &str) -> io::Result<()>;

    /// Returns `Ok(true)` if `key` is a valid regular private file within `max_bytes`,
    /// `Ok(false)` if missing, and `Err` if invalid or oversized.
    fn check_private_file(&self, key: &str, max_bytes: usize) -> io::Result<bool>;

    /// Returns `Ok(Some(len))` if `key` is a valid regular private file within `max_bytes`,
    /// `Ok(None)` if missing, and `Err` if invalid or oversized.
    fn private_file_len(&self, key: &str, max_bytes: usize) -> io::Result<Option<u64>>;

    /// Returns whether an entry currently exists at `key`.
    fn exists(&self, key: &str) -> io::Result<bool>;

    /// Removes `key`, succeeding if absent and failing if its parent is not a directory.
    fn remove_file(&self, key: &str) -> io::Result<()>;

    /// Appends one complete line (ending in `\n`) to a rotating private log file.
    fn append_log_line(
        &self,
        dir_key: &str,
        file_name: &str,
        max_bytes: usize,
        max_files: usize,
        line_bytes: &[u8],
    ) -> io::Result<()>;

    /// Reads all existing log slots ordered oldest-to-newest.
    fn read_log_slots(
        &self,
        dir_key: &str,
        file_name: &str,
        max_files: usize,
    ) -> io::Result<Vec<Vec<u8>>>;

    /// Returns cheap per-slot metadata stamps ordered oldest-to-newest.
    fn log_stamp(&self, dir_key: &str, file_name: &str, max_files: usize) -> Vec<LogSlotStamp>;

    /// Removes all log slots under `dir_key`, succeeding if absent.
    fn clear_log_slots(&self, dir_key: &str, file_name: &str, max_files: usize) -> io::Result<()>;
}

#[derive(Default)]
struct MemoryState {
    files: BTreeMap<String, Vec<u8>>,
    dirs: BTreeSet<String>,
    file_modes: BTreeMap<String, u32>,
    file_versions: BTreeMap<String, u64>,
    invalid_dirs: BTreeSet<String>,
    next_version: u64,
    fail_next_write: Option<AppStorageWriteError>,
    fail_next_write_new: Option<io::Error>,
    fail_log_append: Option<io::ErrorKind>,
    fail_log_read: Option<io::ErrorKind>,
    fail_log_clear: Option<io::ErrorKind>,
    fail_remove_keys: BTreeMap<String, io::ErrorKind>,
}

impl MemoryState {
    fn bump_version(&mut self, key: &str) {
        self.next_version = self.next_version.wrapping_add(1);
        self.file_versions.insert(key.to_owned(), self.next_version);
    }

    fn ensure_ancestors(&mut self, key: &str) {
        let mut prefix = String::new();
        let parts: Vec<&str> = key.split('/').collect();
        for part in &parts[..parts.len().saturating_sub(1)] {
            if !prefix.is_empty() {
                prefix.push('/');
            }
            prefix.push_str(part);
            self.dirs.insert(prefix.clone());
        }
    }

    fn parent_dir(key: &str) -> Option<&str> {
        key.rsplit_once('/').map(|(parent, _)| parent)
    }

    fn check_ancestors_not_blocked(&self, key: &str) -> io::Result<()> {
        let parts: Vec<&str> = key.split('/').collect();
        let mut prefix = String::new();
        for part in &parts[..parts.len().saturating_sub(1)] {
            if !prefix.is_empty() {
                prefix.push('/');
            }
            prefix.push_str(part);
            if self.invalid_dirs.contains(&prefix) || self.files.contains_key(&prefix) {
                return Err(io::Error::new(
                    io::ErrorKind::NotADirectory,
                    "parent path is not a directory",
                ));
            }
        }
        Ok(())
    }

    fn check_dir(&self, dir_key: &str) -> io::Result<()> {
        let parts: Vec<&str> = dir_key.split('/').collect();
        let mut prefix = String::new();
        for (idx, part) in parts.iter().enumerate() {
            if !prefix.is_empty() {
                prefix.push('/');
            }
            prefix.push_str(part);
            if self.invalid_dirs.contains(&prefix) || self.files.contains_key(&prefix) {
                return Err(io::Error::new(
                    io::ErrorKind::NotADirectory,
                    "path is not a directory",
                ));
            }
            if idx + 1 == parts.len() && !self.dirs.contains(&prefix) {
                return Err(io::Error::new(
                    io::ErrorKind::NotFound,
                    "directory not found",
                ));
            }
        }
        Ok(())
    }

    fn file_mode(&self, key: &str) -> u32 {
        self.file_modes.get(key).copied().unwrap_or(0o600)
    }

    fn check_private_regular(&self, key: &str, max_bytes: usize) -> io::Result<Option<usize>> {
        self.check_ancestors_not_blocked(key)?;
        if self.dirs.contains(key) || self.invalid_dirs.contains(key) {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "target is not a regular file",
            ));
        }
        let Some(data) = self.files.get(key) else {
            return Ok(None);
        };
        if self.file_mode(key) != 0o600 {
            return Err(io::Error::new(
                io::ErrorKind::PermissionDenied,
                "unsafe file permissions",
            ));
        }
        if data.len() > max_bytes {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "file exceeds size limit",
            ));
        }
        Ok(Some(data.len()))
    }
}

/// Thread-safe pure in-memory [`AppStorage`] implementation for unit and contract tests.
#[derive(Default)]
pub struct MemoryAppStorage {
    state: Mutex<MemoryState>,
}

impl MemoryAppStorage {
    pub fn new() -> Self {
        Self::default()
    }

    fn lock(&self) -> std::sync::MutexGuard<'_, MemoryState> {
        self.state.lock().unwrap_or_else(|e| e.into_inner())
    }

    /// Seeds raw bytes directly into storage without triggering write-failure injection.
    pub fn seed_bytes(&self, key: &str, data: impl Into<Vec<u8>>) {
        validate_storage_key(key).expect("valid synthetic storage key");
        let mut state = self.lock();
        state.ensure_ancestors(key);
        state.dirs.remove(key);
        state.files.insert(key.to_owned(), data.into());
        state.file_modes.entry(key.to_owned()).or_insert(0o600);
        state.bump_version(key);
    }

    /// Reads raw bytes bypassing permission and failure checks (for test assertions).
    pub fn read_raw(&self, key: &str) -> Option<Vec<u8>> {
        self.lock().files.get(key).cloned()
    }

    /// Returns all currently stored file keys in sorted order.
    pub fn list_keys(&self) -> Vec<String> {
        self.lock().files.keys().cloned().collect()
    }

    /// Returns file keys strictly inside `dir_key`.
    pub fn list_dir(&self, dir_key: &str) -> Vec<String> {
        let prefix = format!("{dir_key}/");
        self.lock()
            .files
            .keys()
            .filter(|k| k.starts_with(&prefix))
            .cloned()
            .collect()
    }

    /// Overrides the simulated POSIX mode for `key` (default `0o600`).
    pub fn set_file_mode(&self, key: &str, mode: u32) {
        let mut state = self.lock();
        state.file_modes.insert(key.to_owned(), mode);
        state.bump_version(key);
    }

    /// Marks `dir_key` as invalid (e.g. replaced by a symlink or non-directory).
    pub fn set_dir_invalid(&self, dir_key: &str, invalid: bool) {
        let mut state = self.lock();
        if invalid {
            state.invalid_dirs.insert(dir_key.to_owned());
        } else {
            state.invalid_dirs.remove(dir_key);
        }
    }

    /// Places or removes a directory placeholder at `key` so file operations fail like EISDIR.
    pub fn set_file_is_dir(&self, key: &str, is_dir: bool) {
        let mut state = self.lock();
        if is_dir {
            state.files.remove(key);
            state.file_modes.remove(key);
            state.ensure_ancestors(key);
            state.dirs.insert(key.to_owned());
            state.bump_version(key);
        } else {
            state.dirs.remove(key);
        }
    }

    /// Forces the next `write_atomic` call to fail with `error`.
    pub fn set_fail_next_write(&self, error: Option<AppStorageWriteError>) {
        self.lock().fail_next_write = error;
    }

    /// Forces the next `write_new_private` call to fail with `error`.
    pub fn set_fail_next_write_new(&self, error: Option<io::Error>) {
        self.lock().fail_next_write_new = error;
    }

    /// Forces subsequent `append_log_line` calls to fail with `kind`.
    pub fn set_fail_log_append(&self, kind: Option<io::ErrorKind>) {
        self.lock().fail_log_append = kind;
    }

    /// Forces subsequent `read_log_slots` calls to fail with `kind`.
    pub fn set_fail_log_read(&self, kind: Option<io::ErrorKind>) {
        self.lock().fail_log_read = kind;
    }

    /// Forces subsequent `clear_log_slots` calls to fail with `kind`.
    pub fn set_fail_log_clear(&self, kind: Option<io::ErrorKind>) {
        self.lock().fail_log_clear = kind;
    }

    /// Forces `remove_file(key)` to fail with `kind` until cleared.
    pub fn set_fail_remove(&self, key: &str, kind: Option<io::ErrorKind>) {
        let mut state = self.lock();
        if let Some(kind) = kind {
            state.fail_remove_keys.insert(key.to_owned(), kind);
        } else {
            state.fail_remove_keys.remove(key);
        }
    }

    /// Truncates a stored file in place without changing permissions.
    pub fn set_len(&self, key: &str, len: usize) {
        let mut state = self.lock();
        if let Some(data) = state.files.get_mut(key) {
            data.resize(len, 0);
            state.bump_version(key);
        }
    }
}

fn truncate_to_last_newline(data: &mut Vec<u8>) {
    if data.is_empty() || data.last() == Some(&b'\n') {
        return;
    }
    if let Some(pos) = data.iter().rposition(|&b| b == b'\n') {
        data.truncate(pos + 1);
    } else {
        data.clear();
    }
}

impl AppStorage for MemoryAppStorage {
    fn read_private(&self, key: &str, max_bytes: usize) -> io::Result<Option<Zeroizing<Vec<u8>>>> {
        validate_storage_key(key)?;
        let state = self.lock();
        if state.check_private_regular(key, max_bytes)?.is_none() {
            return Ok(None);
        }
        Ok(state
            .files
            .get(key)
            .map(|data| Zeroizing::new(data.clone())))
    }

    fn read_bytes(&self, key: &str) -> io::Result<Option<Vec<u8>>> {
        validate_storage_key(key)?;
        let state = self.lock();
        state.check_ancestors_not_blocked(key)?;
        if state.dirs.contains(key) || state.invalid_dirs.contains(key) {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "target is not a regular file",
            ));
        }
        let Some(data) = state.files.get(key) else {
            return Ok(None);
        };
        if state.file_mode(key) & 0o400 == 0 {
            return Err(io::Error::new(
                io::ErrorKind::PermissionDenied,
                "file is not readable",
            ));
        }
        Ok(Some(data.clone()))
    }

    fn read_bounded(&self, key: &str, max_bytes: usize) -> io::Result<Option<Vec<u8>>> {
        validate_storage_key(key)?;
        let state = self.lock();
        state.check_ancestors_not_blocked(key)?;
        if state.dirs.contains(key) || state.invalid_dirs.contains(key) {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "target is not a regular file",
            ));
        }
        let Some(data) = state.files.get(key) else {
            return Ok(None);
        };
        if state.file_mode(key) & 0o400 == 0 {
            return Err(io::Error::new(
                io::ErrorKind::PermissionDenied,
                "file is not readable",
            ));
        }
        if data.len() > max_bytes {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "file exceeds size limit",
            ));
        }
        Ok(Some(data.clone()))
    }

    fn write_atomic(&self, key: &str, data: &[u8]) -> Result<(), AppStorageWriteError> {
        validate_storage_key(key).map_err(AppStorageWriteError::NotPublished)?;
        let mut state = self.lock();
        state
            .check_ancestors_not_blocked(key)
            .map_err(AppStorageWriteError::NotPublished)?;
        if state.dirs.contains(key) || state.invalid_dirs.contains(key) {
            return Err(AppStorageWriteError::NotPublished(io::Error::new(
                io::ErrorKind::IsADirectory,
                "target is a directory",
            )));
        }
        if let Some(error) = state.fail_next_write.take() {
            match error {
                AppStorageWriteError::NotPublished(err) => {
                    return Err(AppStorageWriteError::NotPublished(err));
                }
                AppStorageWriteError::PublishedUnsynced(err) => {
                    state.ensure_ancestors(key);
                    state.files.insert(key.to_owned(), data.to_vec());
                    state.file_modes.insert(key.to_owned(), 0o600);
                    state.bump_version(key);
                    return Err(AppStorageWriteError::PublishedUnsynced(err));
                }
            }
        }
        state.ensure_ancestors(key);
        state.files.insert(key.to_owned(), data.to_vec());
        state.file_modes.insert(key.to_owned(), 0o600);
        state.bump_version(key);
        Ok(())
    }

    fn write_new_private(&self, key: &str, data: &[u8]) -> io::Result<()> {
        validate_storage_key(key)?;
        let mut state = self.lock();
        state.check_ancestors_not_blocked(key)?;
        if let Some(error) = state.fail_next_write_new.take() {
            return Err(error);
        }
        if state.files.contains_key(key)
            || state.dirs.contains(key)
            || state.invalid_dirs.contains(key)
        {
            return Err(io::Error::new(
                io::ErrorKind::AlreadyExists,
                "target already exists",
            ));
        }
        state.ensure_ancestors(key);
        state.files.insert(key.to_owned(), data.to_vec());
        state.file_modes.insert(key.to_owned(), 0o600);
        state.bump_version(key);
        Ok(())
    }

    fn prepare_private_dir(&self, dir_key: &str) -> io::Result<()> {
        validate_storage_key(dir_key)?;
        let mut state = self.lock();
        if state.invalid_dirs.contains(dir_key) || state.files.contains_key(dir_key) {
            return Err(io::Error::new(
                io::ErrorKind::NotADirectory,
                "invalid directory",
            ));
        }
        state.check_ancestors_not_blocked(dir_key)?;
        state.ensure_ancestors(dir_key);
        state.dirs.insert(dir_key.to_owned());
        Ok(())
    }

    fn check_private_dir(&self, dir_key: &str) -> io::Result<()> {
        validate_storage_key(dir_key)?;
        self.lock().check_dir(dir_key)
    }

    fn check_private_file(&self, key: &str, max_bytes: usize) -> io::Result<bool> {
        validate_storage_key(key)?;
        Ok(self.lock().check_private_regular(key, max_bytes)?.is_some())
    }

    fn private_file_len(&self, key: &str, max_bytes: usize) -> io::Result<Option<u64>> {
        validate_storage_key(key)?;
        Ok(self
            .lock()
            .check_private_regular(key, max_bytes)?
            .map(|len| len as u64))
    }

    fn exists(&self, key: &str) -> io::Result<bool> {
        validate_storage_key(key)?;
        let state = self.lock();
        state.check_ancestors_not_blocked(key)?;
        Ok(state.files.contains_key(key)
            || state.dirs.contains(key)
            || state.invalid_dirs.contains(key))
    }

    fn remove_file(&self, key: &str) -> io::Result<()> {
        validate_storage_key(key)?;
        let mut state = self.lock();
        if let Some(parent) = MemoryState::parent_dir(key) {
            match state.check_dir(parent) {
                Ok(()) => {}
                Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(()),
                Err(error) => return Err(error),
            }
        }
        if let Some(&kind) = state.fail_remove_keys.get(key) {
            return Err(io::Error::new(kind, "injected remove failure"));
        }
        if state.dirs.contains(key) || state.invalid_dirs.contains(key) {
            return Err(io::Error::new(
                io::ErrorKind::IsADirectory,
                "cannot remove directory as file",
            ));
        }
        state.files.remove(key);
        state.file_modes.remove(key);
        state.bump_version(key);
        Ok(())
    }

    fn append_log_line(
        &self,
        dir_key: &str,
        file_name: &str,
        max_bytes: usize,
        max_files: usize,
        line_bytes: &[u8],
    ) -> io::Result<()> {
        let slots = log_slot_keys(dir_key, file_name, max_files)?;
        if slots.is_empty() {
            return Ok(());
        }
        let mut state = self.lock();
        if let Some(kind) = state.fail_log_append {
            return Err(io::Error::new(kind, "injected log append failure"));
        }
        if state.invalid_dirs.contains(dir_key) || state.files.contains_key(dir_key) {
            return Err(io::Error::new(
                io::ErrorKind::AlreadyExists,
                "log path is not a directory",
            ));
        }
        state.check_ancestors_not_blocked(dir_key)?;
        state.ensure_ancestors(dir_key);
        state.dirs.insert(dir_key.to_owned());

        let current_key = slots.last().expect("nonempty").clone();
        if state.dirs.contains(&current_key) || state.invalid_dirs.contains(&current_key) {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "log target is not a regular file",
            ));
        }
        if state.files.contains_key(&current_key) && state.file_mode(&current_key) != 0o600 {
            return Err(io::Error::new(
                io::ErrorKind::PermissionDenied,
                "unsafe file permissions",
            ));
        }
        let current_len = if let Some(existing) = state.files.get_mut(&current_key) {
            let before = existing.len();
            truncate_to_last_newline(existing);
            let after = existing.len();
            if after != before {
                state.bump_version(&current_key);
            }
            after
        } else {
            0
        };

        if current_len > 0 && current_len.saturating_add(line_bytes.len()) > max_bytes {
            for slot in &slots[1..] {
                if state.dirs.contains(slot) || state.invalid_dirs.contains(slot) {
                    return Err(io::Error::new(
                        io::ErrorKind::InvalidInput,
                        "log slot is not a regular file",
                    ));
                }
                if state.files.contains_key(slot) && state.file_mode(slot) != 0o600 {
                    return Err(io::Error::new(
                        io::ErrorKind::PermissionDenied,
                        "unsafe file permissions",
                    ));
                }
            }
            if state.dirs.contains(&slots[0]) || state.invalid_dirs.contains(&slots[0]) {
                return Err(io::Error::new(
                    io::ErrorKind::IsADirectory,
                    "cannot remove directory log slot",
                ));
            }
            state.files.remove(&slots[0]);
            state.file_modes.remove(&slots[0]);
            state.bump_version(&slots[0]);
            for pair_idx in 0..slots.len() - 1 {
                let dst = &slots[pair_idx];
                let src = &slots[pair_idx + 1];
                if let Some(data) = state.files.remove(src) {
                    let mode = state.file_modes.remove(src).unwrap_or(0o600);
                    state.files.insert(dst.clone(), data);
                    state.file_modes.insert(dst.clone(), mode);
                    state.bump_version(dst);
                }
                state.bump_version(src);
            }
        }

        let entry = state.files.entry(current_key.clone()).or_default();
        entry.extend_from_slice(line_bytes);
        state.file_modes.insert(current_key.clone(), 0o600);
        state.bump_version(&current_key);
        Ok(())
    }

    fn read_log_slots(
        &self,
        dir_key: &str,
        file_name: &str,
        max_files: usize,
    ) -> io::Result<Vec<Vec<u8>>> {
        let slots = log_slot_keys(dir_key, file_name, max_files)?;
        let state = self.lock();
        if let Some(kind) = state.fail_log_read {
            return Err(io::Error::new(kind, "injected log read failure"));
        }
        match state.check_dir(dir_key) {
            Ok(()) => {}
            Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(Vec::new()),
            Err(error) => return Err(error),
        }
        let mut out = Vec::new();
        for key in slots {
            if state.dirs.contains(&key) || state.invalid_dirs.contains(&key) {
                return Err(io::Error::new(
                    io::ErrorKind::InvalidInput,
                    "log slot is not a regular file",
                ));
            }
            if let Some(data) = state.files.get(&key) {
                if state.file_mode(&key) != 0o600 {
                    return Err(io::Error::new(
                        io::ErrorKind::PermissionDenied,
                        "unsafe file permissions",
                    ));
                }
                out.push(data.clone());
            }
        }
        Ok(out)
    }

    fn log_stamp(&self, dir_key: &str, file_name: &str, max_files: usize) -> Vec<LogSlotStamp> {
        let Ok(slots) = log_slot_keys(dir_key, file_name, max_files) else {
            return vec![None; max_files];
        };
        let state = self.lock();
        slots
            .into_iter()
            .map(|key| {
                let data = state.files.get(&key)?;
                let version = state.file_versions.get(&key).copied().unwrap_or(0);
                let mode = state.file_mode(&key);
                Some((data.len() as u64, version, mode))
            })
            .collect()
    }

    fn clear_log_slots(&self, dir_key: &str, file_name: &str, max_files: usize) -> io::Result<()> {
        let slots = log_slot_keys(dir_key, file_name, max_files)?;
        let mut state = self.lock();
        if let Some(kind) = state.fail_log_clear {
            return Err(io::Error::new(kind, "injected log clear failure"));
        }
        match state.check_dir(dir_key) {
            Ok(()) => {}
            Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(()),
            Err(error) => return Err(error),
        }
        for key in slots {
            if state.dirs.contains(&key) || state.invalid_dirs.contains(&key) {
                return Err(io::Error::new(
                    io::ErrorKind::IsADirectory,
                    "cannot remove directory log slot",
                ));
            }
            state.files.remove(&key);
            state.file_modes.remove(&key);
            state.bump_version(&key);
        }
        Ok(())
    }
}
