//! Hardened filesystem implementation of [`keeva_platform::AppStorage`].

use std::ffi::OsStr;
use std::fs::{self, File, OpenOptions};
use std::io::{self, Read as _, Seek as _, SeekFrom, Write as _};
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::UNIX_EPOCH;

use keeva_platform::{
    AppStorage, AppStorageWriteError, LogSlotStamp, log_slot_keys, validate_storage_key,
};
use zeroize::Zeroizing;

static NEXT_TEMP_ID: AtomicU64 = AtomicU64::new(0);

struct CachedLogHandle {
    dir_key: String,
    file_name: String,
    file: File,
    #[cfg(unix)]
    dev: u64,
    #[cfg(unix)]
    ino: u64,
    #[cfg(windows)]
    creation_time: u64,
    #[cfg(windows)]
    file_attributes: u32,
    len: u64,
}

impl CachedLogHandle {
    fn from_file(dir_key: String, file_name: String, file: File, len: u64) -> io::Result<Self> {
        let meta = file.metadata()?;
        check_regular_0600(&meta)?;
        #[cfg(unix)]
        {
            use std::os::unix::fs::MetadataExt as _;
            Ok(Self {
                dir_key,
                file_name,
                file,
                dev: meta.dev(),
                ino: meta.ino(),
                len,
            })
        }
        #[cfg(windows)]
        {
            use std::os::windows::fs::MetadataExt as _;
            Ok(Self {
                dir_key,
                file_name,
                file,
                creation_time: meta.creation_time(),
                file_attributes: meta.file_attributes(),
                len,
            })
        }
        #[cfg(not(any(unix, windows)))]
        {
            Ok(Self {
                dir_key,
                file_name,
                file,
                len,
            })
        }
    }

    fn matches(&self, dir_key: &str, file_name: &str, meta: &fs::Metadata) -> bool {
        if self.dir_key != dir_key || self.file_name != file_name {
            return false;
        }
        #[cfg(unix)]
        {
            use std::os::unix::fs::MetadataExt as _;
            self.dev == meta.dev() && self.ino == meta.ino()
        }
        #[cfg(windows)]
        {
            use std::os::windows::fs::MetadataExt as _;
            self.creation_time == meta.creation_time()
                && self.file_attributes == meta.file_attributes()
        }
        #[cfg(not(any(unix, windows)))]
        {
            let _ = meta;
            true
        }
    }
}

/// Filesystem-backed [`AppStorage`] rooted at a single application data directory.
pub struct FsAppStorage {
    root: PathBuf,
    log_writer: Mutex<Option<CachedLogHandle>>,
}

impl FsAppStorage {
    pub fn new(root: PathBuf) -> Self {
        Self {
            root,
            log_writer: Mutex::new(None),
        }
    }

    fn resolve_key(&self, key: &str) -> io::Result<PathBuf> {
        validate_storage_key(key)?;
        let mut path = self.root.clone();
        for segment in key.split('/') {
            path.push(segment);
        }
        Ok(path)
    }

    fn check_ancestors(&self, key: &str) -> io::Result<()> {
        let parts: Vec<&str> = key.split('/').collect();
        let mut current = self.root.clone();
        for segment in &parts[..parts.len().saturating_sub(1)] {
            current.push(segment);
            match fs::symlink_metadata(&current) {
                Ok(meta) if meta.is_dir() => {}
                Ok(_) => {
                    return Err(io::Error::new(
                        io::ErrorKind::NotADirectory,
                        "parent path is not a directory",
                    ));
                }
                Err(error) if error.kind() == io::ErrorKind::NotFound => break,
                Err(error) => return Err(error),
            }
        }
        Ok(())
    }
}

fn create_private_dir_all(dir: &Path) -> io::Result<()> {
    let mut builder = fs::DirBuilder::new();
    builder.recursive(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::DirBuilderExt as _;
        builder.mode(0o700);
    }
    builder.create(dir)
}

#[cfg(unix)]
fn set_dir_perms_0700(path: &Path) -> io::Result<()> {
    use std::os::unix::fs::PermissionsExt as _;
    fs::set_permissions(path, fs::Permissions::from_mode(0o700))
}

#[cfg(not(unix))]
fn set_dir_perms_0700(_path: &Path) -> io::Result<()> {
    Ok(())
}

#[cfg(unix)]
fn set_new_file_perms_0600(file: &File) -> io::Result<()> {
    use std::os::unix::fs::PermissionsExt as _;
    file.set_permissions(fs::Permissions::from_mode(0o600))
}

#[cfg(not(unix))]
fn set_new_file_perms_0600(_file: &File) -> io::Result<()> {
    Ok(())
}

fn check_dir(dir: &Path) -> io::Result<()> {
    if !fs::symlink_metadata(dir)?.is_dir() {
        return Err(io::Error::new(
            io::ErrorKind::NotADirectory,
            "path is not a directory",
        ));
    }
    Ok(())
}

fn ensure_dir_create_only(dir: &Path) -> io::Result<()> {
    match fs::symlink_metadata(dir) {
        Ok(meta) if meta.is_dir() => Ok(()),
        Ok(_) => Err(io::Error::new(
            io::ErrorKind::AlreadyExists,
            "path is not a directory",
        )),
        Err(error) if error.kind() == io::ErrorKind::NotFound => {
            create_private_dir_all(dir)?;
            set_dir_perms_0700(dir)
        }
        Err(error) => Err(error),
    }
}

fn ensure_parent_dir_for_write(parent: &Path) -> io::Result<()> {
    match fs::symlink_metadata(parent) {
        Ok(meta) if meta.is_dir() => Ok(()),
        Ok(_) => Err(io::Error::new(
            io::ErrorKind::NotADirectory,
            "parent path is not a directory",
        )),
        Err(error) if error.kind() == io::ErrorKind::NotFound => {
            create_private_dir_all(parent)?;
            set_dir_perms_0700(parent)
        }
        Err(error) => Err(error),
    }
}

fn check_regular_0600(meta: &fs::Metadata) -> io::Result<()> {
    if !meta.is_file() {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            "target is not a regular file",
        ));
    }
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt as _;
        if meta.permissions().mode() & 0o777 != 0o600 {
            return Err(io::Error::new(
                io::ErrorKind::PermissionDenied,
                "unsafe file permissions",
            ));
        }
    }
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt as _;
        const FILE_ATTRIBUTE_REPARSE_POINT: u32 = 0x0400;
        if meta.file_attributes() & FILE_ATTRIBUTE_REPARSE_POINT != 0 {
            return Err(io::Error::new(
                io::ErrorKind::PermissionDenied,
                "target is a reparse point",
            ));
        }
    }
    Ok(())
}

fn same_file_identity(expected: &fs::Metadata, opened: &fs::Metadata) -> bool {
    #[cfg(unix)]
    {
        use std::os::unix::fs::MetadataExt as _;
        expected.dev() == opened.dev() && expected.ino() == opened.ino()
    }
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt as _;
        expected.creation_time() == opened.creation_time()
            && expected.file_attributes() == opened.file_attributes()
    }
    #[cfg(not(any(unix, windows)))]
    {
        let _ = (expected, opened);
        true
    }
}

fn create_temp_0600(parent: &Path, base_name: &OsStr) -> io::Result<(PathBuf, File)> {
    let mut options = OpenOptions::new();
    options.write(true).create_new(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt as _;
        options.mode(0o600);
    }
    loop {
        let id = NEXT_TEMP_ID.fetch_add(1, Ordering::Relaxed);
        let mut temp_name = base_name.to_os_string();
        temp_name.push(format!(".{}.{id}.tmp", std::process::id()));
        let temp = parent.join(temp_name);
        match options.open(&temp) {
            Ok(file) => return Ok((temp, file)),
            Err(error) if error.kind() == io::ErrorKind::AlreadyExists => continue,
            Err(error) => return Err(error),
        }
    }
}

#[cfg(unix)]
fn sync_parent_dir(parent: &Path) -> io::Result<()> {
    File::open(parent)?.sync_all()
}

#[cfg(windows)]
fn sync_parent_dir(parent: &Path) -> io::Result<()> {
    use std::os::windows::fs::OpenOptionsExt as _;
    const FILE_FLAG_BACKUP_SEMANTICS: u32 = 0x0200_0000;
    const FILE_SHARE_ALL: u32 = 0x0000_0007;
    // On Win32, `FlushFileBuffers` (`File::sync_all`) fails with ERROR_ACCESS_DENIED on
    // read-only directory handles and NTFS does not reliably permit unprivileged callers to
    // flush directory buffers. The target file is already flushed before `fs::rename`, and
    // NTFS journals directory metadata updates atomically.
    let dir = OpenOptions::new()
        .read(true)
        .share_mode(FILE_SHARE_ALL)
        .custom_flags(FILE_FLAG_BACKUP_SEMANTICS)
        .open(parent)?;
    match dir.sync_all() {
        Ok(()) => Ok(()),
        Err(err) if err.kind() == io::ErrorKind::PermissionDenied => Ok(()),
        Err(err) => Err(err),
    }
}

#[cfg(not(any(unix, windows)))]
fn sync_parent_dir(_parent: &Path) -> io::Result<()> {
    Ok(())
}

fn write_atomic_with<F>(
    path: &Path,
    data: &[u8],
    sync_parent: F,
) -> Result<(), AppStorageWriteError>
where
    F: FnOnce(&Path) -> io::Result<()>,
{
    let name = path
        .file_name()
        .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "missing file name"))
        .map_err(AppStorageWriteError::NotPublished)?;
    let parent = path
        .parent()
        .filter(|parent| !parent.as_os_str().is_empty())
        .unwrap_or_else(|| Path::new("."));
    ensure_parent_dir_for_write(parent).map_err(AppStorageWriteError::NotPublished)?;

    let (temp, mut file) =
        create_temp_0600(parent, name).map_err(AppStorageWriteError::NotPublished)?;

    let written = file.write_all(data).and_then(|()| file.sync_all());
    drop(file);
    let published = written.and_then(|()| fs::rename(&temp, path));
    if let Err(error) = published {
        let _ = fs::remove_file(temp);
        return Err(AppStorageWriteError::NotPublished(error));
    }
    sync_parent(parent).map_err(AppStorageWriteError::PublishedUnsynced)
}

fn regular_private_metadata(path: &Path, max_bytes: usize) -> io::Result<Option<fs::Metadata>> {
    let meta = match fs::symlink_metadata(path) {
        Ok(meta) => meta,
        Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(None),
        Err(error) => return Err(error),
    };
    check_regular_0600(&meta)?;
    if meta.len() > max_bytes as u64 {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            "file exceeds size limit",
        ));
    }
    Ok(Some(meta))
}

fn check_new_target(path: &Path) -> io::Result<()> {
    match fs::symlink_metadata(path) {
        Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(()),
        Ok(_) => Err(io::Error::new(
            io::ErrorKind::AlreadyExists,
            "target already exists",
        )),
        Err(error) => Err(error),
    }
}

fn remove_file_if_exists(path: &Path) -> io::Result<()> {
    match fs::remove_file(path) {
        Ok(()) => Ok(()),
        Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(()),
        Err(error) => Err(error),
    }
}

fn open_verified_read(path: &Path, expected: &fs::Metadata) -> io::Result<File> {
    let file = File::open(path)?;
    let opened = file.metadata()?;
    check_regular_0600(&opened)?;
    if !same_file_identity(expected, &opened) {
        return Err(io::Error::other("file identity changed"));
    }
    Ok(file)
}

fn create_new_append_0600(
    dir_key: &str,
    file_name: &str,
    path: &Path,
) -> io::Result<CachedLogHandle> {
    let mut options = OpenOptions::new();
    options.write(true).create_new(true).append(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt as _;
        options.mode(0o600);
    }
    let file = options.open(path)?;
    set_new_file_perms_0600(&file)?;
    CachedLogHandle::from_file(dir_key.to_owned(), file_name.to_owned(), file, 0)
}

fn open_existing_append_0600(
    dir_key: &str,
    file_name: &str,
    path: &Path,
    expected: &fs::Metadata,
    len: u64,
) -> io::Result<CachedLogHandle> {
    let file = OpenOptions::new().append(true).open(path)?;
    let opened = file.metadata()?;
    check_regular_0600(&opened)?;
    if !same_file_identity(expected, &opened) {
        return Err(io::Error::other("log file identity changed"));
    }
    CachedLogHandle::from_file(dir_key.to_owned(), file_name.to_owned(), file, len)
}

fn ends_with_newline_checked(path: &Path, expected: &fs::Metadata, len: u64) -> io::Result<bool> {
    if len == 0 {
        return Ok(true);
    }
    let mut file = open_verified_read(path, expected)?;
    file.seek(SeekFrom::Start(len - 1))?;
    let mut last = [0u8; 1];
    file.read_exact(&mut last)?;
    Ok(last[0] == b'\n')
}

fn truncate_to_last_newline_checked(path: &Path, expected: &fs::Metadata) -> io::Result<u64> {
    let mut file = OpenOptions::new().read(true).write(true).open(path)?;
    let opened = file.metadata()?;
    check_regular_0600(&opened)?;
    if !same_file_identity(expected, &opened) {
        return Err(io::Error::other("log file identity changed"));
    }
    let len = opened.len();
    if len == 0 {
        return Ok(0);
    }
    let mut pos = len;
    let mut buf = [0u8; 8192];
    while pos > 0 {
        let chunk_len = pos.min(buf.len() as u64) as usize;
        pos -= chunk_len as u64;
        file.seek(SeekFrom::Start(pos))?;
        file.read_exact(&mut buf[..chunk_len])?;
        if let Some(rel) = buf[..chunk_len].iter().rposition(|&b| b == b'\n') {
            let new_len = pos + rel as u64 + 1;
            file.set_len(new_len)?;
            return Ok(new_len);
        }
    }
    file.set_len(0)?;
    Ok(0)
}

fn check_existing_log_if_present(path: &Path) -> io::Result<bool> {
    match fs::symlink_metadata(path) {
        Ok(meta) => {
            check_regular_0600(&meta)?;
            Ok(true)
        }
        Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(false),
        Err(error) => Err(error),
    }
}

fn rotate_log_slots(slots: &[PathBuf]) -> io::Result<()> {
    if slots.is_empty() {
        return Ok(());
    }
    let mut exists = Vec::with_capacity(slots.len());
    for slot in &slots[1..] {
        exists.push(check_existing_log_if_present(slot)?);
    }
    remove_file_if_exists(&slots[0])?;
    for (idx, present) in exists.into_iter().enumerate() {
        if present {
            fs::rename(&slots[idx + 1], &slots[idx])?;
        }
    }
    Ok(())
}

impl AppStorage for FsAppStorage {
    fn read_private(&self, key: &str, max_bytes: usize) -> io::Result<Option<Zeroizing<Vec<u8>>>> {
        let path = self.resolve_key(key)?;
        self.check_ancestors(key)?;
        let Some(entry) = regular_private_metadata(&path, max_bytes)? else {
            return Ok(None);
        };
        let file = File::open(&path)?;
        let opened = file.metadata()?;
        check_regular_0600(&opened)?;
        if opened.len() > max_bytes as u64 {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "file exceeds size limit",
            ));
        }
        if !same_file_identity(&entry, &opened) {
            return Err(io::Error::other("file identity changed"));
        }
        let mut bytes = Zeroizing::new(Vec::new());
        file.take(max_bytes as u64 + 1).read_to_end(&mut bytes)?;
        if bytes.len() > max_bytes || bytes.len() as u64 != entry.len() {
            return Err(io::Error::other("file size changed"));
        }
        Ok(Some(bytes))
    }

    fn read_bytes(&self, key: &str) -> io::Result<Option<Vec<u8>>> {
        let path = self.resolve_key(key)?;
        self.check_ancestors(key)?;
        match fs::read(&path) {
            Ok(bytes) => Ok(Some(bytes)),
            Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(None),
            Err(error) => Err(error),
        }
    }

    fn read_bounded(&self, key: &str, max_bytes: usize) -> io::Result<Option<Vec<u8>>> {
        let path = self.resolve_key(key)?;
        self.check_ancestors(key)?;
        let entry = match fs::symlink_metadata(&path) {
            Ok(meta) => meta,
            Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(None),
            Err(error) => return Err(error),
        };
        if !entry.is_file() || entry.len() > max_bytes as u64 {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "invalid bounded storage entry",
            ));
        }
        let file = File::open(&path)?;
        let opened = file.metadata()?;
        if !opened.is_file() || opened.len() > max_bytes as u64 {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "invalid opened storage file",
            ));
        }
        if !same_file_identity(&entry, &opened) {
            return Err(io::Error::other("file identity changed"));
        }
        let mut bytes = Vec::new();
        file.take(max_bytes as u64 + 1).read_to_end(&mut bytes)?;
        if bytes.len() > max_bytes {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "file exceeds size limit",
            ));
        }
        Ok(Some(bytes))
    }

    fn write_atomic(&self, key: &str, data: &[u8]) -> Result<(), AppStorageWriteError> {
        let path = self
            .resolve_key(key)
            .map_err(AppStorageWriteError::NotPublished)?;
        self.check_ancestors(key)
            .map_err(AppStorageWriteError::NotPublished)?;
        write_atomic_with(&path, data, sync_parent_dir)
    }

    fn write_new_private(&self, key: &str, data: &[u8]) -> io::Result<()> {
        let path = self.resolve_key(key)?;
        self.check_ancestors(key)?;
        let parent = path
            .parent()
            .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "missing parent dir"))?;
        let name = path
            .file_name()
            .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "missing file name"))?;
        ensure_dir_create_only(parent)?;
        check_new_target(&path)?;
        let (temp, mut file) = create_temp_0600(parent, name)?;
        let written = file.write_all(data).and_then(|()| file.sync_all());
        drop(file);
        let result = written.and_then(|()| {
            check_dir(parent)?;
            check_new_target(&path)?;
            fs::rename(&temp, &path)
        });
        if result.is_err() {
            let _ = fs::remove_file(temp);
        }
        result
    }

    fn prepare_private_dir(&self, dir_key: &str) -> io::Result<()> {
        let dir = self.resolve_key(dir_key)?;
        self.check_ancestors(dir_key)?;
        match fs::symlink_metadata(&dir) {
            Ok(meta) if !meta.is_dir() => {
                return Err(io::Error::new(
                    io::ErrorKind::NotADirectory,
                    "invalid private directory",
                ));
            }
            Ok(_) => {}
            Err(error) if error.kind() == io::ErrorKind::NotFound => {
                create_private_dir_all(&dir)?;
            }
            Err(error) => return Err(error),
        }
        check_dir(&dir)?;
        set_dir_perms_0700(&dir)
    }

    fn check_private_dir(&self, dir_key: &str) -> io::Result<()> {
        let dir = self.resolve_key(dir_key)?;
        self.check_ancestors(dir_key)?;
        check_dir(&dir)
    }

    fn check_private_file(&self, key: &str, max_bytes: usize) -> io::Result<bool> {
        let path = self.resolve_key(key)?;
        self.check_ancestors(key)?;
        Ok(regular_private_metadata(&path, max_bytes)?.is_some())
    }

    fn private_file_len(&self, key: &str, max_bytes: usize) -> io::Result<Option<u64>> {
        let path = self.resolve_key(key)?;
        self.check_ancestors(key)?;
        Ok(regular_private_metadata(&path, max_bytes)?.map(|meta| meta.len()))
    }

    fn exists(&self, key: &str) -> io::Result<bool> {
        let path = self.resolve_key(key)?;
        self.check_ancestors(key)?;
        match fs::symlink_metadata(&path) {
            Ok(_) => Ok(true),
            Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(false),
            Err(error) => Err(error),
        }
    }

    fn remove_file(&self, key: &str) -> io::Result<()> {
        let path = self.resolve_key(key)?;
        self.check_ancestors(key)?;
        if let Some(parent) = path.parent() {
            match fs::symlink_metadata(parent) {
                Ok(meta) if meta.is_dir() => {}
                Ok(_) => {
                    return Err(io::Error::new(
                        io::ErrorKind::NotADirectory,
                        "parent path is not a directory",
                    ));
                }
                Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(()),
                Err(error) => return Err(error),
            }
        }
        remove_file_if_exists(&path)
    }

    fn append_log_line(
        &self,
        dir_key: &str,
        file_name: &str,
        max_bytes: usize,
        max_files: usize,
        line_bytes: &[u8],
    ) -> io::Result<()> {
        let slot_keys = log_slot_keys(dir_key, file_name, max_files)?;
        if slot_keys.is_empty() {
            return Ok(());
        }
        let dir = self.resolve_key(dir_key)?;
        self.check_ancestors(dir_key)?;
        let slots: Vec<PathBuf> = slot_keys
            .iter()
            .map(|k| self.resolve_key(k))
            .collect::<io::Result<_>>()?;
        let current = slots.last().expect("nonempty");

        let mut cached = self.log_writer.lock().unwrap_or_else(|e| e.into_inner());
        ensure_dir_create_only(&dir)?;
        match fs::symlink_metadata(current) {
            Ok(meta) => {
                if let Err(err) = (|| {
                    check_regular_0600(&meta)?;
                    if !cached
                        .as_ref()
                        .is_some_and(|handle| handle.matches(dir_key, file_name, &meta))
                    {
                        *cached = None;
                    }
                    let current_len = match cached.as_ref() {
                        Some(handle) if handle.len == meta.len() => handle.len,
                        _ => {
                            *cached = None;
                            let len = meta.len();
                            if len > 0 && !ends_with_newline_checked(current, &meta, len)? {
                                truncate_to_last_newline_checked(current, &meta)?
                            } else {
                                len
                            }
                        }
                    };
                    if current_len > 0
                        && current_len.saturating_add(line_bytes.len() as u64) > max_bytes as u64
                    {
                        *cached = None;
                        rotate_log_slots(&slots)?;
                        *cached = Some(create_new_append_0600(dir_key, file_name, current)?);
                    } else if cached.is_none() {
                        *cached = Some(open_existing_append_0600(
                            dir_key,
                            file_name,
                            current,
                            &meta,
                            current_len,
                        )?);
                    }
                    Ok::<(), io::Error>(())
                })() {
                    *cached = None;
                    return Err(err);
                }
            }
            Err(error) if error.kind() == io::ErrorKind::NotFound => {
                *cached = None;
                *cached = Some(create_new_append_0600(dir_key, file_name, current)?);
            }
            Err(error) => {
                *cached = None;
                return Err(error);
            }
        }

        let Some(handle) = cached.as_mut() else {
            return Err(io::Error::other("missing log handle"));
        };
        if let Err(error) = handle
            .file
            .write_all(line_bytes)
            .and_then(|()| handle.file.flush())
        {
            *cached = None;
            return Err(error);
        }
        handle.len += line_bytes.len() as u64;
        Ok(())
    }

    fn read_log_slots(
        &self,
        dir_key: &str,
        file_name: &str,
        max_files: usize,
    ) -> io::Result<Vec<Vec<u8>>> {
        let slot_keys = log_slot_keys(dir_key, file_name, max_files)?;
        let dir = self.resolve_key(dir_key)?;
        self.check_ancestors(dir_key)?;
        match fs::symlink_metadata(&dir) {
            Ok(meta) if meta.is_dir() => {}
            Ok(_) => {
                return Err(io::Error::new(
                    io::ErrorKind::NotADirectory,
                    "log path is not a directory",
                ));
            }
            Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(Vec::new()),
            Err(error) => return Err(error),
        }
        let mut out = Vec::new();
        for key in slot_keys {
            let path = self.resolve_key(&key)?;
            let meta = match fs::symlink_metadata(&path) {
                Ok(meta) => meta,
                Err(error) if error.kind() == io::ErrorKind::NotFound => continue,
                Err(error) => return Err(error),
            };
            check_regular_0600(&meta)?;
            let mut file = open_verified_read(&path, &meta)?;
            let mut bytes = Vec::new();
            file.read_to_end(&mut bytes)?;
            out.push(bytes);
        }
        Ok(out)
    }

    fn log_stamp(&self, dir_key: &str, file_name: &str, max_files: usize) -> Vec<LogSlotStamp> {
        let Ok(slot_keys) = log_slot_keys(dir_key, file_name, max_files) else {
            return vec![None; max_files];
        };
        slot_keys
            .into_iter()
            .map(|key| {
                let path = self.resolve_key(&key).ok()?;
                let meta = fs::symlink_metadata(path).ok()?;
                let mtime_nanos = meta
                    .modified()
                    .ok()
                    .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
                    .map(|d| d.as_nanos().min(u64::MAX as u128) as u64)
                    .unwrap_or(0);
                #[cfg(unix)]
                let mode = {
                    use std::os::unix::fs::PermissionsExt as _;
                    meta.permissions().mode()
                };
                #[cfg(not(unix))]
                let mode = u32::from(meta.permissions().readonly());
                Some((meta.len(), mtime_nanos, mode))
            })
            .collect()
    }

    fn clear_log_slots(&self, dir_key: &str, file_name: &str, max_files: usize) -> io::Result<()> {
        let slot_keys = log_slot_keys(dir_key, file_name, max_files)?;
        let dir = self.resolve_key(dir_key)?;
        self.check_ancestors(dir_key)?;
        let mut cached = self.log_writer.lock().unwrap_or_else(|e| e.into_inner());
        if cached
            .as_ref()
            .is_some_and(|handle| handle.dir_key == dir_key && handle.file_name == file_name)
        {
            *cached = None;
        }
        match fs::symlink_metadata(&dir) {
            Ok(meta) if meta.is_dir() => {}
            Ok(_) => {
                return Err(io::Error::new(
                    io::ErrorKind::NotADirectory,
                    "log path is not a directory",
                ));
            }
            Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(()),
            Err(error) => return Err(error),
        }
        for key in slot_keys {
            let path = self.resolve_key(&key)?;
            remove_file_if_exists(&path)?;
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use keeva_platform::MemoryAppStorage;

    fn run_contract_checks(storage: &dyn AppStorage) {
        assert_eq!(storage.read_bytes("missing.json").unwrap(), None);
        assert_eq!(storage.read_private("missing.json", 16).unwrap(), None);
        assert_eq!(storage.read_bounded("missing.json", 16).unwrap(), None);
        assert!(!storage.exists("missing.json").unwrap());
        assert!(!storage.check_private_file("missing.json", 16).unwrap());
        assert_eq!(storage.private_file_len("missing.json", 16).unwrap(), None);
        storage.remove_file("missing.json").unwrap();

        storage.write_atomic("meta/state.json", b"v1").unwrap();
        assert!(storage.exists("meta/state.json").unwrap());
        assert_eq!(
            storage.read_bytes("meta/state.json").unwrap().as_deref(),
            Some(b"v1".as_slice())
        );
        assert_eq!(
            storage
                .read_bounded("meta/state.json", 2)
                .unwrap()
                .as_deref(),
            Some(b"v1".as_slice())
        );
        assert!(storage.read_bounded("meta/state.json", 1).is_err());
        assert_eq!(
            storage
                .read_private("meta/state.json", 2)
                .unwrap()
                .as_deref()
                .map(Vec::as_slice),
            Some(b"v1".as_slice())
        );
        assert_eq!(
            storage.private_file_len("meta/state.json", 2).unwrap(),
            Some(2)
        );
        assert!(storage.check_private_file("meta/state.json", 2).unwrap());
        assert!(storage.check_private_file("meta/state.json", 1).is_err());

        storage
            .write_new_private("cache/a.kdbx", b"cipher")
            .unwrap();
        assert_eq!(
            storage
                .write_new_private("cache/a.kdbx", b"other")
                .unwrap_err()
                .kind(),
            io::ErrorKind::AlreadyExists
        );
        assert_eq!(
            storage
                .read_private("cache/a.kdbx", 16)
                .unwrap()
                .as_deref()
                .map(Vec::as_slice),
            Some(b"cipher".as_slice())
        );

        storage.prepare_private_dir("logs").unwrap();
        storage.check_private_dir("logs").unwrap();
        storage
            .append_log_line("logs", "app.jsonl", 12, 3, b"line1\n")
            .unwrap();
        storage
            .append_log_line("logs", "app.jsonl", 12, 3, b"line2\n")
            .unwrap();
        storage
            .append_log_line("logs", "app.jsonl", 12, 3, b"line3\n")
            .unwrap();
        let slots = storage.read_log_slots("logs", "app.jsonl", 3).unwrap();
        assert_eq!(slots, vec![b"line1\nline2\n".to_vec(), b"line3\n".to_vec()]);
        let stamp = storage.log_stamp("logs", "app.jsonl", 3);
        assert_eq!(stamp.len(), 3);
        assert!(stamp[0].is_none());
        assert!(stamp[1].is_some());
        assert!(stamp[2].is_some());
        storage.clear_log_slots("logs", "app.jsonl", 3).unwrap();
        assert!(
            storage
                .read_log_slots("logs", "app.jsonl", 3)
                .unwrap()
                .is_empty()
        );

        for bad_key in [
            "",
            "/abs",
            "a//b",
            "a/",
            "../escape",
            "a/../b",
            "./a",
            "a\\b",
            "a\0b",
            "C:foo",
        ] {
            assert!(
                storage.read_bytes(bad_key).is_err(),
                "must reject invalid key {bad_key:?}"
            );
            assert!(
                storage.write_atomic(bad_key, b"x").is_err(),
                "must reject invalid write key {bad_key:?}"
            );
            assert!(
                storage.remove_file(bad_key).is_err(),
                "must reject invalid remove key {bad_key:?}"
            );
        }
    }

    #[test]
    fn fs_and_memory_storage_satisfy_the_same_contract() {
        let dir = tempfile::tempdir().unwrap();
        let fs_store = FsAppStorage::new(dir.path().to_owned());
        run_contract_checks(&fs_store);

        let mem_store = MemoryAppStorage::new();
        run_contract_checks(&mem_store);
    }

    #[cfg(unix)]
    #[test]
    fn parent_dir_sync_permission_failure_is_propagated_without_forging_success() {
        use std::os::unix::fs::PermissionsExt as _;

        let root = tempfile::tempdir().unwrap();
        let store = FsAppStorage::new(root.path().to_owned());
        let dir = root.path().join("meta");
        fs::create_dir(&dir).unwrap();
        let path = dir.join("state.json");
        store
            .write_atomic("meta/state.json", b"synthetic-v1")
            .unwrap();
        assert_eq!(
            fs::metadata(&path).unwrap().permissions().mode() & 0o777,
            0o600
        );

        fs::set_permissions(&dir, fs::Permissions::from_mode(0o300)).unwrap();
        let checked = store.write_atomic("meta/state.json", b"synthetic-v2");
        fs::set_permissions(&dir, fs::Permissions::from_mode(0o700)).unwrap();

        assert!(matches!(
            checked,
            Err(AppStorageWriteError::PublishedUnsynced(ref err)) if err.kind() == io::ErrorKind::PermissionDenied
        ));
        assert_eq!(fs::read(&path).unwrap(), b"synthetic-v2");
    }

    #[test]
    fn write_atomic_with_distinguishes_not_published_and_published_unsynced() {
        let root = tempfile::tempdir().unwrap();
        let path = root.path().join("state.json");
        write_atomic_with(&path, b"synthetic-v1", sync_parent_dir).unwrap();

        let pre_err = write_atomic_with(&root.path().join(""), b"synthetic-v2", |_| {
            panic!("sync_parent must not run when publication fails before rename");
        });
        assert!(matches!(
            pre_err,
            Err(AppStorageWriteError::NotPublished(_))
        ));
        assert_eq!(fs::read(&path).unwrap(), b"synthetic-v1");

        let post_err = write_atomic_with(&path, b"synthetic-v2", |_| {
            Err(io::Error::other("synthetic post-rename fsync failure"))
        });
        assert!(matches!(
            post_err,
            Err(AppStorageWriteError::PublishedUnsynced(_))
        ));
        assert_eq!(fs::read(&path).unwrap(), b"synthetic-v2");
    }

    #[test]
    fn same_file_identity_matches_after_inplace_write_and_detects_distinct_files() {
        let root = tempfile::tempdir().unwrap();
        let a = root.path().join("a.json");
        let b = root.path().join("b.json");
        write_atomic_with(&a, b"synthetic-a", sync_parent_dir).unwrap();
        let meta_a = fs::metadata(&a).unwrap();
        fs::OpenOptions::new()
            .write(true)
            .open(&a)
            .unwrap()
            .set_len(4)
            .unwrap();
        let meta_a_truncated = fs::metadata(&a).unwrap();
        assert!(same_file_identity(&meta_a, &meta_a_truncated));
        std::thread::sleep(std::time::Duration::from_millis(20));
        write_atomic_with(&b, b"synthetic-b", sync_parent_dir).unwrap();
        let meta_b = fs::metadata(&b).unwrap();
        assert!(!same_file_identity(&meta_a, &meta_b));
    }

    #[cfg(unix)]
    #[test]
    fn write_atomic_preserves_0600_and_does_not_follow_target_symlink() {
        use std::os::unix::fs::{PermissionsExt as _, symlink};

        let root = tempfile::tempdir().unwrap();
        let store = FsAppStorage::new(root.path().to_owned());
        let outside = root.path().join("outside.json");
        fs::write(&outside, b"outside-sentinel").unwrap();
        fs::set_permissions(&outside, fs::Permissions::from_mode(0o644)).unwrap();

        let target = root.path().join("state.json");
        symlink(&outside, &target).unwrap();

        store
            .write_atomic("state.json", b"synthetic-inner")
            .unwrap();

        assert_eq!(fs::read(&outside).unwrap(), b"outside-sentinel");
        let meta = fs::symlink_metadata(&target).unwrap();
        assert!(!meta.file_type().is_symlink());
        assert_eq!(meta.permissions().mode() & 0o777, 0o600);
        assert_eq!(fs::read(&target).unwrap(), b"synthetic-inner");
    }

    #[cfg(unix)]
    #[test]
    fn private_dir_and_log_reject_symlinks_and_unsafe_modes() {
        use std::os::unix::fs::{PermissionsExt as _, symlink};

        let root = tempfile::tempdir().unwrap();
        let store = FsAppStorage::new(root.path().to_owned());
        let outside_dir = root.path().join("outside-dir");
        fs::create_dir(&outside_dir).unwrap();
        fs::set_permissions(&outside_dir, fs::Permissions::from_mode(0o777)).unwrap();
        symlink(&outside_dir, root.path().join("remote-cache")).unwrap();

        assert!(store.prepare_private_dir("remote-cache").is_err());
        assert!(store.check_private_dir("remote-cache").is_err());
        assert!(
            store
                .write_new_private("remote-cache/a.kdbx", b"x")
                .is_err()
        );
        assert_eq!(
            fs::metadata(&outside_dir).unwrap().permissions().mode() & 0o777,
            0o777
        );

        let log_dir = root.path().join("logs");
        fs::create_dir(&log_dir).unwrap();
        let log_path = log_dir.join("diag.jsonl");
        fs::write(&log_path, b"partial-no-newline").unwrap();
        fs::set_permissions(&log_path, fs::Permissions::from_mode(0o600)).unwrap();
        store
            .append_log_line("logs", "diag.jsonl", 1024, 3, b"fresh\n")
            .unwrap();
        assert_eq!(fs::read(&log_path).unwrap(), b"fresh\n");

        fs::set_permissions(&log_path, fs::Permissions::from_mode(0o644)).unwrap();
        assert_eq!(
            store
                .append_log_line("logs", "diag.jsonl", 1024, 3, b"blocked\n")
                .unwrap_err()
                .kind(),
            io::ErrorKind::PermissionDenied
        );
        assert_eq!(
            fs::metadata(&log_path).unwrap().permissions().mode() & 0o777,
            0o644
        );
        assert_eq!(
            store
                .read_log_slots("logs", "diag.jsonl", 3)
                .unwrap_err()
                .kind(),
            io::ErrorKind::PermissionDenied
        );
    }

    #[cfg(unix)]
    #[test]
    fn cached_log_handle_reopens_on_inode_replacement_delete_and_clear() {
        use std::os::unix::fs::{MetadataExt as _, PermissionsExt as _};

        let root = tempfile::tempdir().unwrap();
        let store = FsAppStorage::new(root.path().to_owned());
        store
            .append_log_line("logs", "diag.jsonl", 1024, 3, b"a\n")
            .unwrap();
        let log_path = root.path().join("logs/diag.jsonl");
        let ino_1 = fs::metadata(&log_path).unwrap().ino();
        assert_eq!(
            fs::metadata(root.path().join("logs"))
                .unwrap()
                .permissions()
                .mode()
                & 0o777,
            0o700
        );

        let replacement = root.path().join("logs/ext.tmp");
        fs::write(&replacement, b"replaced\n").unwrap();
        fs::set_permissions(&replacement, fs::Permissions::from_mode(0o600)).unwrap();
        fs::rename(&replacement, &log_path).unwrap();
        let ino_2 = fs::metadata(&log_path).unwrap().ino();
        assert_ne!(ino_1, ino_2);

        store
            .append_log_line("logs", "diag.jsonl", 1024, 3, b"b\n")
            .unwrap();
        assert_eq!(fs::read(&log_path).unwrap(), b"replaced\nb\n");

        fs::remove_file(&log_path).unwrap();
        store
            .append_log_line("logs", "diag.jsonl", 1024, 3, b"c\n")
            .unwrap();
        assert_eq!(fs::read(&log_path).unwrap(), b"c\n");

        store.clear_log_slots("logs", "diag.jsonl", 3).unwrap();
        assert!(!log_path.exists());
        store
            .append_log_line("logs", "diag.jsonl", 1024, 3, b"d\n")
            .unwrap();
        assert_eq!(fs::read(&log_path).unwrap(), b"d\n");
    }

    #[test]
    fn memory_storage_failure_injection_distinguishes_published_unsynced() {
        let store = MemoryAppStorage::new();
        store.write_atomic("state.json", b"v1").unwrap();
        store.set_fail_next_write(Some(AppStorageWriteError::NotPublished(io::Error::other(
            "pre",
        ))));
        assert!(matches!(
            store.write_atomic("state.json", b"v2"),
            Err(AppStorageWriteError::NotPublished(_))
        ));
        assert_eq!(
            store.read_raw("state.json").as_deref(),
            Some(b"v1".as_slice())
        );

        store.set_fail_next_write(Some(AppStorageWriteError::PublishedUnsynced(
            io::Error::other("post"),
        )));
        assert!(matches!(
            store.write_atomic("state.json", b"v3"),
            Err(AppStorageWriteError::PublishedUnsynced(_))
        ));
        assert_eq!(
            store.read_raw("state.json").as_deref(),
            Some(b"v3".as_slice())
        );
    }
}
