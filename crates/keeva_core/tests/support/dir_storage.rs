//! Test-only filesystem [`AppStorage`] adapter for `keeva_core` integration tests.

use std::fs::{self, File, OpenOptions};
use std::io::{self, Read as _, Seek as _, SeekFrom, Write as _};
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::UNIX_EPOCH;

use keeva_platform::{
    AppStorage, AppStorageWriteError, LogSlotStamp, log_slot_keys, validate_storage_key,
};
use zeroize::Zeroizing;

static NEXT_TEMP_ID: AtomicU64 = AtomicU64::new(0);

pub fn dir_storage(root: impl Into<PathBuf>) -> Arc<dyn AppStorage> {
    Arc::new(DirAppStorage { root: root.into() })
}

struct DirAppStorage {
    root: PathBuf,
}

impl DirAppStorage {
    fn resolve(&self, key: &str) -> io::Result<PathBuf> {
        validate_storage_key(key)?;
        let mut path = self.root.clone();
        for part in key.split('/') {
            path.push(part);
        }
        Ok(path)
    }
}

fn check_private_meta(meta: &fs::Metadata, max_bytes: usize) -> io::Result<()> {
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
    if meta.len() > max_bytes as u64 {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            "file exceeds size limit",
        ));
    }
    Ok(())
}

fn ensure_dir_0700(dir: &Path) -> io::Result<()> {
    match fs::symlink_metadata(dir) {
        Ok(meta) if meta.is_dir() => Ok(()),
        Ok(_) => Err(io::Error::new(
            io::ErrorKind::NotADirectory,
            "path is not a directory",
        )),
        Err(error) if error.kind() == io::ErrorKind::NotFound => {
            fs::create_dir_all(dir)?;
            #[cfg(unix)]
            {
                use std::os::unix::fs::PermissionsExt as _;
                fs::set_permissions(dir, fs::Permissions::from_mode(0o700))?;
            }
            Ok(())
        }
        Err(error) => Err(error),
    }
}

fn create_temp(parent: &Path, base: &str) -> io::Result<(PathBuf, File)> {
    let mut options = OpenOptions::new();
    options.write(true).create_new(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt as _;
        options.mode(0o600);
    }
    loop {
        let id = NEXT_TEMP_ID.fetch_add(1, Ordering::Relaxed);
        let temp = parent.join(format!("{base}.{}.{id}.tmp", std::process::id()));
        match options.open(&temp) {
            Ok(file) => return Ok((temp, file)),
            Err(error) if error.kind() == io::ErrorKind::AlreadyExists => continue,
            Err(error) => return Err(error),
        }
    }
}

fn remove_if_exists(path: &Path) -> io::Result<()> {
    match fs::remove_file(path) {
        Ok(()) => Ok(()),
        Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(()),
        Err(error) => Err(error),
    }
}

fn truncate_to_last_newline(path: &Path) -> io::Result<u64> {
    let mut file = OpenOptions::new().read(true).write(true).open(path)?;
    let len = file.metadata()?.len();
    if len == 0 {
        return Ok(0);
    }
    file.seek(SeekFrom::Start(len - 1))?;
    let mut last = [0u8; 1];
    file.read_exact(&mut last)?;
    if last[0] == b'\n' {
        return Ok(len);
    }
    let mut pos = len;
    let mut buf = [0u8; 8192];
    while pos > 0 {
        let chunk = pos.min(buf.len() as u64) as usize;
        pos -= chunk as u64;
        file.seek(SeekFrom::Start(pos))?;
        file.read_exact(&mut buf[..chunk])?;
        if let Some(rel) = buf[..chunk].iter().rposition(|&b| b == b'\n') {
            let next = pos + rel as u64 + 1;
            file.set_len(next)?;
            return Ok(next);
        }
    }
    file.set_len(0)?;
    Ok(0)
}

impl AppStorage for DirAppStorage {
    fn read_private(&self, key: &str, max_bytes: usize) -> io::Result<Option<Zeroizing<Vec<u8>>>> {
        let path = self.resolve(key)?;
        let meta = match fs::symlink_metadata(&path) {
            Ok(meta) => meta,
            Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(None),
            Err(error) => return Err(error),
        };
        check_private_meta(&meta, max_bytes)?;
        let file = File::open(&path)?;
        let mut bytes = Zeroizing::new(Vec::new());
        file.take(max_bytes as u64 + 1).read_to_end(&mut bytes)?;
        if bytes.len() > max_bytes || bytes.len() as u64 != meta.len() {
            return Err(io::Error::other("file size changed"));
        }
        Ok(Some(bytes))
    }

    fn read_bytes(&self, key: &str) -> io::Result<Option<Vec<u8>>> {
        let path = self.resolve(key)?;
        match fs::read(&path) {
            Ok(bytes) => Ok(Some(bytes)),
            Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(None),
            Err(error) => Err(error),
        }
    }

    fn read_bounded(&self, key: &str, max_bytes: usize) -> io::Result<Option<Vec<u8>>> {
        let path = self.resolve(key)?;
        let meta = match fs::symlink_metadata(&path) {
            Ok(meta) => meta,
            Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(None),
            Err(error) => return Err(error),
        };
        if !meta.is_file() || meta.len() > max_bytes as u64 {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "invalid bounded entry",
            ));
        }
        let file = File::open(&path)?;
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
            .resolve(key)
            .map_err(AppStorageWriteError::NotPublished)?;
        let parent = path
            .parent()
            .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "missing parent"))
            .map_err(AppStorageWriteError::NotPublished)?;
        ensure_dir_0700(parent).map_err(AppStorageWriteError::NotPublished)?;
        let base = path.file_name().and_then(|n| n.to_str()).unwrap_or("file");
        let (temp, mut file) =
            create_temp(parent, base).map_err(AppStorageWriteError::NotPublished)?;
        let res = file
            .write_all(data)
            .and_then(|()| file.sync_all())
            .and_then(|()| fs::rename(&temp, &path));
        if let Err(error) = res {
            let _ = fs::remove_file(temp);
            return Err(AppStorageWriteError::NotPublished(error));
        }
        Ok(())
    }

    fn write_new_private(&self, key: &str, data: &[u8]) -> io::Result<()> {
        let path = self.resolve(key)?;
        let parent = path
            .parent()
            .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "missing parent"))?;
        ensure_dir_0700(parent)?;
        if fs::symlink_metadata(&path).is_ok() {
            return Err(io::Error::new(
                io::ErrorKind::AlreadyExists,
                "target already exists",
            ));
        }
        let base = path.file_name().and_then(|n| n.to_str()).unwrap_or("file");
        let (temp, mut file) = create_temp(parent, base)?;
        let res = file.write_all(data).and_then(|()| file.sync_all());
        drop(file);
        let res = res.and_then(|()| {
            if fs::symlink_metadata(&path).is_ok() {
                Err(io::Error::new(
                    io::ErrorKind::AlreadyExists,
                    "target already exists",
                ))
            } else {
                fs::rename(&temp, &path)
            }
        });
        if res.is_err() {
            let _ = fs::remove_file(temp);
        }
        res
    }

    fn prepare_private_dir(&self, dir_key: &str) -> io::Result<()> {
        let dir = self.resolve(dir_key)?;
        ensure_dir_0700(&dir)?;
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt as _;
            fs::set_permissions(&dir, fs::Permissions::from_mode(0o700))?;
        }
        Ok(())
    }

    fn check_private_dir(&self, dir_key: &str) -> io::Result<()> {
        let dir = self.resolve(dir_key)?;
        if !fs::symlink_metadata(dir)?.is_dir() {
            return Err(io::Error::new(
                io::ErrorKind::NotADirectory,
                "path is not a directory",
            ));
        }
        Ok(())
    }

    fn check_private_file(&self, key: &str, max_bytes: usize) -> io::Result<bool> {
        let path = self.resolve(key)?;
        match fs::symlink_metadata(&path) {
            Ok(meta) => {
                check_private_meta(&meta, max_bytes)?;
                Ok(true)
            }
            Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(false),
            Err(error) => Err(error),
        }
    }

    fn private_file_len(&self, key: &str, max_bytes: usize) -> io::Result<Option<u64>> {
        let path = self.resolve(key)?;
        match fs::symlink_metadata(&path) {
            Ok(meta) => {
                check_private_meta(&meta, max_bytes)?;
                Ok(Some(meta.len()))
            }
            Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(None),
            Err(error) => Err(error),
        }
    }

    fn exists(&self, key: &str) -> io::Result<bool> {
        let path = self.resolve(key)?;
        match fs::symlink_metadata(&path) {
            Ok(_) => Ok(true),
            Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(false),
            Err(error) => Err(error),
        }
    }

    fn remove_file(&self, key: &str) -> io::Result<()> {
        let path = self.resolve(key)?;
        if let Some(parent) = path.parent() {
            match fs::symlink_metadata(parent) {
                Ok(meta) if meta.is_dir() => {}
                Ok(_) => {
                    return Err(io::Error::new(
                        io::ErrorKind::NotADirectory,
                        "parent is not a directory",
                    ));
                }
                Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(()),
                Err(error) => return Err(error),
            }
        }
        remove_if_exists(&path)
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
        let dir = self.resolve(dir_key)?;
        ensure_dir_0700(&dir)?;
        let slots: Vec<PathBuf> = slot_keys
            .iter()
            .map(|k| self.resolve(k))
            .collect::<io::Result<_>>()?;
        let current = slots.last().expect("nonempty");
        let len = match fs::symlink_metadata(current) {
            Ok(meta) => {
                check_private_meta(&meta, usize::MAX)?;
                truncate_to_last_newline(current)?
            }
            Err(error) if error.kind() == io::ErrorKind::NotFound => 0,
            Err(error) => return Err(error),
        };
        if len > 0 && len.saturating_add(line_bytes.len() as u64) > max_bytes as u64 {
            remove_if_exists(&slots[0])?;
            for idx in 0..slots.len() - 1 {
                if fs::symlink_metadata(&slots[idx + 1]).is_ok() {
                    fs::rename(&slots[idx + 1], &slots[idx])?;
                }
            }
        }
        let mut options = OpenOptions::new();
        options.write(true).create(true).append(true);
        #[cfg(unix)]
        {
            use std::os::unix::fs::OpenOptionsExt as _;
            options.mode(0o600);
        }
        let mut file = options.open(current)?;
        file.write_all(line_bytes)?;
        file.flush()
    }

    fn read_log_slots(
        &self,
        dir_key: &str,
        file_name: &str,
        max_files: usize,
    ) -> io::Result<Vec<Vec<u8>>> {
        let slot_keys = log_slot_keys(dir_key, file_name, max_files)?;
        let dir = self.resolve(dir_key)?;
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
            let path = self.resolve(&key)?;
            let meta = match fs::symlink_metadata(&path) {
                Ok(meta) => meta,
                Err(error) if error.kind() == io::ErrorKind::NotFound => continue,
                Err(error) => return Err(error),
            };
            check_private_meta(&meta, usize::MAX)?;
            out.push(fs::read(&path)?);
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
                let path = self.resolve(&key).ok()?;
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
        let dir = self.resolve(dir_key)?;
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
            remove_if_exists(&self.resolve(&key)?)?;
        }
        Ok(())
    }
}
