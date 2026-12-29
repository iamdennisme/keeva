//! Redacted main-flow diagnostic logging with bounded local JSONL rotation.
//!
//! Only strictly typed enums and whitelisted metadata are serialized; paths,
//! filenames, vault names, raw file identities, tokens, credentials, and raw
//! OS error text never cross into diagnostic records.

mod model;
mod sanitize;

use std::io;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex, MutexGuard};

use keeva_platform::{AppStorage, LogSlotStamp};

pub use model::{
    DIAGNOSTIC_EXPORT_EXTENSION, DIAGNOSTICS_DIR_NAME, DIAGNOSTICS_FILE_NAME, DiagnosticClearError,
    DiagnosticExportError, DiagnosticExportOutcome, DiagnosticLevel, DiagnosticMeta, DiagnosticOp,
    DiagnosticOutcome, DiagnosticReason, DiagnosticRecord, DiagnosticStage, DiagnosticStatus,
    MAX_DIAGNOSTIC_FILE_BYTES, MAX_DIAGNOSTIC_FILES,
};
pub(crate) use model::{
    DiagnosticEvent, diagnostic_export_suggested_name, identity_fingerprint,
    reason_from_file_error, reason_from_keychain_error, reason_from_open_error,
    reason_from_read_error, reason_from_remote_error,
};

use sanitize::{parse_complete_line, sanitize_record};

use crate::FileError;

/// Cached `has_logs` answer, valid while the files still match `stamp`.
struct LogsCache {
    stamp: Vec<LogSlotStamp>,
    state: Result<bool, FileError>,
}

struct LoggerInner {
    storage: Option<Arc<dyn AppStorage>>,
    enabled: bool,
    clearing: bool,
    logs: Option<LogsCache>,
}

/// Thread-safe redacted diagnostic logger coordinating local JSONL writes,
/// rotation, point-in-time export snapshots, and clears under one mutex.
pub(crate) struct DiagnosticLogger {
    clock: Arc<dyn crate::Clock>,
    inner: Mutex<LoggerInner>,
    clearing_active: AtomicBool,
    op_seq: AtomicU64,
    #[cfg(test)]
    clear_hook: Mutex<Option<Box<dyn Fn() + Send + Sync>>>,
}

impl Default for DiagnosticLogger {
    fn default() -> Self {
        Self::new()
    }
}

impl DiagnosticLogger {
    pub(crate) fn new() -> Self {
        Self::with_clock(Arc::new(crate::SystemClock::default()))
    }

    pub(crate) fn with_clock(clock: Arc<dyn crate::Clock>) -> Self {
        let random = u64::from_le_bytes(
            uuid::Uuid::new_v4().as_bytes()[..8]
                .try_into()
                .expect("8 bytes"),
        );
        // Keep within 53-bit integer range with 16-bit counter headroom and non-zero start.
        let initial_op_id = ((random & 0x001F_FFFF_FFFF_0000) | 0x0001_0000_0000_0000) + 1;
        Self {
            clock,
            inner: Mutex::new(LoggerInner {
                storage: None,
                enabled: false,
                clearing: false,
                logs: None,
            }),
            clearing_active: AtomicBool::new(false),
            op_seq: AtomicU64::new(initial_op_id),
            #[cfg(test)]
            clear_hook: Mutex::new(None),
        }
    }

    pub(crate) fn next_op_id(&self) -> u64 {
        self.op_seq.fetch_add(1, Ordering::Relaxed)
    }

    pub(crate) fn configure(&self, storage: Arc<dyn AppStorage>, enabled: bool) {
        let mut inner = self.lock();
        inner.storage = Some(storage);
        inner.enabled = enabled;
        inner.logs = None;
    }

    pub(crate) fn set_enabled(&self, enabled: bool) {
        let mut inner = self.lock();
        inner.enabled = enabled;
    }

    pub(crate) fn is_enabled(&self) -> bool {
        self.lock().enabled
    }

    pub(crate) fn is_clearing(&self) -> bool {
        self.clearing_active.load(Ordering::Acquire)
    }

    /// Writes a single redacted diagnostic event if logging is enabled.
    /// IO/rotation errors are swallowed silently so main flows are never blocked
    /// and never trigger recursive diagnostic writes.
    pub(crate) fn record(&self, event: DiagnosticEvent) {
        let mut inner = self.lock();
        let inner = &mut *inner;
        if !inner.enabled || inner.clearing {
            return;
        }
        let Some(storage) = inner.storage.as_ref() else {
            return;
        };
        let mut record = DiagnosticRecord {
            ts_ms: self.clock.wall_ms(),
            level: event.level,
            op: event.op,
            stage: event.stage,
            outcome: event.outcome,
            op_id: event.op_id,
            vault_id: event.vault_id,
            related_op_id: event.related_op_id,
            identity_fingerprint: event.identity_fingerprint,
            system_error: event.system_error,
            reason: event.reason,
            meta: event.meta,
        };
        sanitize_record(&mut record);
        let Ok(mut line) = serde_json::to_string(&record) else {
            return;
        };
        line.push('\n');
        let line_bytes = line.as_bytes();
        if line_bytes.len() > MAX_DIAGNOSTIC_FILE_BYTES {
            return;
        }
        match storage.append_log_line(
            DIAGNOSTICS_DIR_NAME,
            DIAGNOSTICS_FILE_NAME,
            MAX_DIAGNOSTIC_FILE_BYTES,
            MAX_DIAGNOSTIC_FILES,
            line_bytes,
        ) {
            Ok(()) => {
                inner.logs = Some(LogsCache {
                    stamp: storage.log_stamp(
                        DIAGNOSTICS_DIR_NAME,
                        DIAGNOSTICS_FILE_NAME,
                        MAX_DIAGNOSTIC_FILES,
                    ),
                    state: Ok(true),
                });
            }
            Err(_) => {
                inner.logs = None;
            }
        }
    }

    pub(crate) fn has_logs_state(&self) -> Result<bool, FileError> {
        let mut inner = self.lock();
        if inner.clearing {
            return Ok(false);
        }
        let Some(storage) = inner.storage.clone() else {
            return Ok(false);
        };
        let stamp = storage.log_stamp(
            DIAGNOSTICS_DIR_NAME,
            DIAGNOSTICS_FILE_NAME,
            MAX_DIAGNOSTIC_FILES,
        );
        if let Some(cache) = inner.logs.as_ref().filter(|cache| cache.stamp == stamp) {
            return cache.state;
        }
        let state = Self::scan_logs(&*storage);
        inner.logs = Some(LogsCache { stamp, state });
        state
    }

    fn scan_logs(storage: &dyn AppStorage) -> Result<bool, FileError> {
        let slots = storage
            .read_log_slots(
                DIAGNOSTICS_DIR_NAME,
                DIAGNOSTICS_FILE_NAME,
                MAX_DIAGNOSTIC_FILES,
            )
            .map_err(|err| match err.kind() {
                io::ErrorKind::PermissionDenied => FileError::PermissionDenied,
                _ => FileError::Io,
            })?;
        Ok(slots.into_iter().any(|bytes| {
            bytes
                .split_inclusive(|&b| b == b'\n')
                .any(|chunk| parse_complete_line(chunk).is_some())
        }))
    }

    /// Captures an atomic point-in-time snapshot of all valid complete JSON lines
    /// ordered oldest-to-newest, ignoring partial/corrupted lines.
    pub(crate) fn export_snapshot(&self) -> Result<Vec<u8>, DiagnosticExportError> {
        let inner = self.lock();
        if inner.clearing {
            return Err(DiagnosticExportError::Busy);
        }
        let Some(storage) = inner.storage.as_ref() else {
            return Err(DiagnosticExportError::Unavailable);
        };
        let slots = storage
            .read_log_slots(
                DIAGNOSTICS_DIR_NAME,
                DIAGNOSTICS_FILE_NAME,
                MAX_DIAGNOSTIC_FILES,
            )
            .map_err(|err| {
                DiagnosticExportError::File(match err.kind() {
                    io::ErrorKind::PermissionDenied => FileError::PermissionDenied,
                    _ => FileError::Io,
                })
            })?;
        let mut out = Vec::new();
        for bytes in slots {
            for chunk in bytes.split_inclusive(|&b| b == b'\n') {
                if let Some(record) = parse_complete_line(chunk)
                    && serde_json::to_writer(&mut out, &record).is_ok()
                {
                    out.push(b'\n');
                }
            }
        }
        if out.is_empty() {
            return Err(DiagnosticExportError::NoLogs);
        }
        Ok(out)
    }

    /// Removes current and rotated diagnostic files under the writer lock.
    /// Rejects concurrent duplicate clears while a clear is already running.
    pub(crate) fn clear(&self) -> Result<(), DiagnosticClearError> {
        if self
            .clearing_active
            .compare_exchange(false, true, Ordering::AcqRel, Ordering::Acquire)
            .is_err()
        {
            return Err(DiagnosticClearError::Busy);
        }
        let _active_guard = ClearActiveGuard(&self.clearing_active);

        #[cfg(test)]
        if let Some(hook) = self
            .clear_hook
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .as_ref()
        {
            hook();
        }

        let mut inner = self.lock();
        if inner.clearing {
            return Err(DiagnosticClearError::Busy);
        }
        inner.clearing = true;
        let storage = inner.storage.clone();
        inner.logs = None;
        let result = match &storage {
            Some(storage) => storage
                .clear_log_slots(
                    DIAGNOSTICS_DIR_NAME,
                    DIAGNOSTICS_FILE_NAME,
                    MAX_DIAGNOSTIC_FILES,
                )
                .map_err(|_| DiagnosticClearError::Io),
            None => Err(DiagnosticClearError::Unavailable),
        };
        if let (Ok(()), Some(storage)) = (&result, &storage) {
            inner.logs = Some(LogsCache {
                stamp: storage.log_stamp(
                    DIAGNOSTICS_DIR_NAME,
                    DIAGNOSTICS_FILE_NAME,
                    MAX_DIAGNOSTIC_FILES,
                ),
                state: Ok(false),
            });
        }
        inner.clearing = false;
        result
    }

    #[cfg(test)]
    pub(crate) fn set_clear_hook(&self, hook: Option<Box<dyn Fn() + Send + Sync>>) {
        *self.clear_hook.lock().unwrap_or_else(|e| e.into_inner()) = hook;
    }

    fn lock(&self) -> MutexGuard<'_, LoggerInner> {
        self.inner.lock().unwrap_or_else(|e| e.into_inner())
    }
}

struct ClearActiveGuard<'a>(&'a AtomicBool);

impl Drop for ClearActiveGuard<'_> {
    fn drop(&mut self) {
        self.0.store(false, Ordering::Release);
    }
}

#[cfg(test)]
mod tests;
