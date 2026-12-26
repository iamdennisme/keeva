//! Process-wide update check, bounded streaming download, verification, and install coordination.

use std::fs::{self, File, OpenOptions};
use std::io::{Read as _, Write as _};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use keeva_core::http::{
    DEFAULT_UPDATE_MAX_BYTES, HttpError, StreamError, StreamGetRequest, StreamSinkError,
    execute_streaming_get,
};
use keeva_core::update::{
    ALLOWED_UPDATE_HOSTS, DEFAULT_MANIFEST_URL, MAX_MANIFEST_BYTES, PRODUCTION_KEYS,
    REMIND_LATER_MS, UPDATE_CHECK_TIMEOUT_MS, UPDATE_DOWNLOAD_TIMEOUT_MS, UpdateErrorKind,
    UpdateMachine, UpdatePhase, UpdateSnapshot, UpdateTarget, map_manifest_error,
    verify_manifest_with_keys,
};
use keeva_core::{APP_VERSION, CloseCoordinationKind, SystemClock, app_build_number};
use keeva_platform::{InstallPackageError, InstallPackageOutcome, PackageKind};
use sha2::{Digest as _, Sha256};

use super::HostRuntime;
use super::ui_hub::UiDomain;
use super::wake::now_wall_ms;
use crate::http::transport;

const PROGRESS_THROTTLE: Duration = Duration::from_millis(100);
const UPDATES_SUBDIR: &str = "updates";
const HASH_READ_BUF_BYTES: usize = 64 * 1024;

#[derive(Debug, Clone)]
pub(crate) struct PendingInstall {
    pub(crate) path: String,
    pub(crate) kind: PackageKind,
    pub(crate) expected_size: u64,
    pub(crate) expected_sha256: String,
}

pub(crate) fn detect_update_target() -> UpdateTarget {
    #[cfg(all(target_os = "macos", target_arch = "aarch64"))]
    {
        UpdateTarget::MacosArm64
    }
    #[cfg(target_os = "windows")]
    {
        UpdateTarget::WindowsX64
    }
    #[cfg(target_os = "android")]
    {
        UpdateTarget::AndroidArm64
    }
    #[cfg(target_os = "linux")]
    {
        detect_linux_target()
    }
    #[cfg(not(any(
        all(target_os = "macos", target_arch = "aarch64"),
        target_os = "windows",
        target_os = "android",
        target_os = "linux"
    )))]
    {
        UpdateTarget::MacosArm64
    }
}

#[cfg(target_os = "linux")]
fn detect_linux_target() -> UpdateTarget {
    let exe = std::env::current_exe()
        .ok()
        .and_then(|path| path.canonicalize().ok());
    let Some(exe) = exe else {
        return UpdateTarget::LinuxX64Deb;
    };
    let user_base = std::env::var_os("XDG_DATA_HOME")
        .filter(|value| !value.is_empty())
        .map(PathBuf::from)
        .or_else(|| std::env::var_os("HOME").map(|h| PathBuf::from(h).join(".local/share")));
    if let Some(base) = user_base {
        let user_install = base.join("keeva-app");
        let canonical_install = user_install
            .canonicalize()
            .unwrap_or_else(|_| user_install.clone());
        if exe.starts_with(&canonical_install) || exe.starts_with(&user_install) {
            return UpdateTarget::LinuxX64Tar;
        }
    }
    if exe.starts_with("/opt/keeva") {
        return UpdateTarget::LinuxX64Deb;
    }
    UpdateTarget::LinuxX64Deb
}

pub(crate) struct UpdateService {
    target: UpdateTarget,
    manifest_url: String,
    machine: Mutex<UpdateMachine>,
    download_generation: AtomicU64,
    cancel_flag: Mutex<Option<(u64, Arc<AtomicBool>)>>,
    pending_install: Mutex<Option<PendingInstall>>,
    updates_dir: Mutex<Option<PathBuf>>,
}

impl UpdateService {
    pub(crate) fn new() -> Self {
        Self {
            target: detect_update_target(),
            manifest_url: DEFAULT_MANIFEST_URL.to_owned(),
            machine: Mutex::new(UpdateMachine::new(APP_VERSION, app_build_number())),
            download_generation: AtomicU64::new(0),
            cancel_flag: Mutex::new(None),
            pending_install: Mutex::new(None),
            updates_dir: Mutex::new(None),
        }
    }

    pub(crate) fn set_updates_dir(&self, app_data_dir: &Path) {
        *self.updates_dir.lock().unwrap_or_else(|e| e.into_inner()) =
            Some(app_data_dir.join(UPDATES_SUBDIR));
    }

    pub(crate) fn snapshot(&self, rt: &HostRuntime) -> UpdateSnapshot {
        let settings = rt.core().settings();
        let now_ms = now_wall_ms();
        self.machine
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .snapshot(
                settings.skipped_update_version.as_deref(),
                settings.remind_update_after_ms,
                now_ms,
            )
    }

    pub(crate) fn take_pending_install(&self) -> Option<PendingInstall> {
        self.pending_install
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .take()
    }

    pub(crate) fn abort_pending_install(&self, rt: &HostRuntime) {
        let had = self
            .pending_install
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .take()
            .is_some();
        if had {
            self.machine
                .lock()
                .unwrap_or_else(|e| e.into_inner())
                .revert_install_to_ready();
            rt.publish_domain(UiDomain::Update);
        }
    }

    #[cfg(test)]
    pub(crate) fn seed_available_for_test(&self, info: keeva_core::update::UpdateReleaseInfo) {
        let mut machine = self.machine.lock().unwrap_or_else(|e| e.into_inner());
        let mut artifacts = std::collections::BTreeMap::new();
        artifacts.insert(self.target.artifact_key().to_owned(), info.artifact);
        machine.begin_check(false);
        machine.apply_manifest(
            keeva_core::update::ManifestPayload {
                schema_version: 1,
                channel: "stable".to_owned(),
                version: info.version,
                build_number: info.build_number,
                published_at: info.published_at,
                release_url: info.release_url,
                notes: info.notes,
                artifacts,
            },
            self.target,
            1_000,
            false,
        );
    }

    #[cfg(test)]
    pub(crate) fn seed_ready_for_test(
        &self,
        info: keeva_core::update::UpdateReleaseInfo,
        bytes: &[u8],
    ) {
        let dir = self
            .updates_dir
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .clone()
            .expect("updates_dir set in test");
        fs::create_dir_all(&dir).unwrap();
        let path = dir.join(&info.artifact.filename);
        fs::write(&path, bytes).unwrap();
        let mut machine = self.machine.lock().unwrap_or_else(|e| e.into_inner());
        let mut artifacts = std::collections::BTreeMap::new();
        artifacts.insert(self.target.artifact_key().to_owned(), info.artifact);
        machine.begin_check(false);
        machine.apply_manifest(
            keeva_core::update::ManifestPayload {
                schema_version: 1,
                channel: "stable".to_owned(),
                version: info.version,
                build_number: info.build_number,
                published_at: info.published_at,
                release_url: info.release_url,
                notes: info.notes,
                artifacts,
            },
            self.target,
            1_000,
            false,
        );
        machine.begin_download();
        machine.begin_verifying();
        machine.mark_ready_to_install();
    }

    pub(crate) fn check(&self, rt: &HostRuntime, manual: bool) -> UpdateSnapshot {
        let settings = rt.core().settings();
        let now_ms = now_wall_ms();
        if !manual
            && !UpdateMachine::should_auto_check(
                settings.auto_check_updates,
                settings.last_update_check_ms,
                now_ms,
            )
        {
            return self.snapshot(rt);
        }
        if !keeva_core::update::keys::has_configured_production_keys() {
            if !manual {
                return self.snapshot(rt);
            }
            let mut machine = self.machine.lock().unwrap_or_else(|e| e.into_inner());
            if !machine.begin_check(true) {
                return machine.snapshot(
                    settings.skipped_update_version.as_deref(),
                    settings.remind_update_after_ms,
                    now_ms,
                );
            }
            machine.fail(UpdateErrorKind::KeyNotConfigured);
            drop(machine);
            rt.publish_domain(UiDomain::Update);
            return self.snapshot(rt);
        }
        {
            let mut machine = self.machine.lock().unwrap_or_else(|e| e.into_inner());
            if !machine.begin_check(manual) {
                return machine.snapshot(
                    settings.skipped_update_version.as_deref(),
                    settings.remind_update_after_ms,
                    now_ms,
                );
            }
        }
        rt.publish_domain(UiDomain::Update);

        let clock = SystemClock::default();
        let cancel = AtomicBool::new(false);
        let req = StreamGetRequest {
            url: self.manifest_url.clone(),
            headers: Vec::new(),
            allowed_hosts: ALLOWED_UPDATE_HOSTS
                .iter()
                .map(|s| (*s).to_owned())
                .collect(),
            max_response_bytes: MAX_MANIFEST_BYTES as u64,
            connect_timeout_ms: 10_000,
            total_timeout_ms: UPDATE_CHECK_TIMEOUT_MS,
        };
        let mut raw = Vec::new();
        let (outcome, _) =
            execute_streaming_get(req, transport(), &clock, &cancel, &mut |chunk, _| {
                if raw.len().saturating_add(chunk.len()) > MAX_MANIFEST_BYTES {
                    return Err(StreamSinkError::Io);
                }
                raw.extend_from_slice(chunk);
                Ok(())
            });
        match outcome {
            Ok(resp) if (200..300).contains(&resp.status) => {
                match verify_manifest_with_keys(&raw, PRODUCTION_KEYS) {
                    Ok(payload) => {
                        let checked_at = now_wall_ms();
                        let _ = rt.core().set_last_update_check_ms(Some(checked_at));
                        self.machine
                            .lock()
                            .unwrap_or_else(|e| e.into_inner())
                            .apply_manifest(payload, self.target, checked_at, manual);
                    }
                    Err(err) => {
                        let mut machine = self.machine.lock().unwrap_or_else(|e| e.into_inner());
                        if manual {
                            machine.fail(map_manifest_error(err));
                        } else {
                            machine.cancel_silent_check();
                        }
                    }
                }
            }
            Ok(_) => {
                let mut machine = self.machine.lock().unwrap_or_else(|e| e.into_inner());
                if manual {
                    machine.fail(UpdateErrorKind::Network);
                } else {
                    machine.cancel_silent_check();
                }
            }
            Err(err) => {
                let mut machine = self.machine.lock().unwrap_or_else(|e| e.into_inner());
                if manual {
                    machine.fail(map_stream_error(err));
                } else {
                    machine.cancel_silent_check();
                }
            }
        }
        rt.publish_domain(UiDomain::Update);
        self.snapshot(rt)
    }

    pub(crate) fn download(&self, rt: &Arc<HostRuntime>) -> UpdateSnapshot {
        let Some(info) = self
            .machine
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .begin_download()
        else {
            return self.snapshot(rt);
        };
        let Some(updates_dir) = self
            .updates_dir
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .clone()
        else {
            self.machine
                .lock()
                .unwrap_or_else(|e| e.into_inner())
                .fail(UpdateErrorKind::Io);
            rt.publish_domain(UiDomain::Update);
            return self.snapshot(rt);
        };
        if prepare_updates_dir(&updates_dir).is_err() {
            self.machine
                .lock()
                .unwrap_or_else(|e| e.into_inner())
                .fail(UpdateErrorKind::Io);
            rt.publish_domain(UiDomain::Update);
            return self.snapshot(rt);
        }
        let generation = self.download_generation.fetch_add(1, Ordering::AcqRel) + 1;
        let cancel = Arc::new(AtomicBool::new(false));
        *self.cancel_flag.lock().unwrap_or_else(|e| e.into_inner()) =
            Some((generation, Arc::clone(&cancel)));
        rt.publish_domain(UiDomain::Update);

        let rt_bg = Arc::clone(rt);
        let spawned = std::thread::Builder::new()
            .name("keeva-update-download".into())
            .spawn(move || {
                rt_bg
                    .updates()
                    .run_download_task(&rt_bg, generation, info, updates_dir, cancel);
            });
        if spawned.is_err() {
            self.clear_cancel_flag_for_generation(generation);
            self.machine
                .lock()
                .unwrap_or_else(|e| e.into_inner())
                .fail(UpdateErrorKind::Io);
            rt.publish_domain(UiDomain::Update);
        }
        self.snapshot(rt)
    }

    fn is_download_generation_current(&self, generation: u64) -> bool {
        self.download_generation.load(Ordering::Acquire) == generation
    }

    fn clear_cancel_flag_for_generation(&self, generation: u64) {
        let mut guard = self.cancel_flag.lock().unwrap_or_else(|e| e.into_inner());
        if guard
            .as_ref()
            .is_some_and(|(stored, _)| *stored == generation)
        {
            guard.take();
        }
    }

    fn run_download_task(
        &self,
        rt: &HostRuntime,
        generation: u64,
        info: keeva_core::update::UpdateReleaseInfo,
        updates_dir: PathBuf,
        cancel: Arc<AtomicBool>,
    ) {
        let dest_path = updates_dir.join(&info.artifact.filename);
        let part_path = updates_dir.join(format!("{}.part", info.artifact.filename));
        let _ = fs::remove_file(&part_path);
        let Ok(mut part_file) = open_private_part_file(&part_path) else {
            self.clear_cancel_flag_for_generation(generation);
            if self.is_download_generation_current(generation) {
                self.machine
                    .lock()
                    .unwrap_or_else(|e| e.into_inner())
                    .fail(UpdateErrorKind::Io);
                rt.publish_domain(UiDomain::Update);
            }
            return;
        };

        let clock = SystemClock::default();
        let cap = info.artifact.size.min(DEFAULT_UPDATE_MAX_BYTES);
        let req = StreamGetRequest {
            url: info.artifact.url.clone(),
            headers: Vec::new(),
            allowed_hosts: ALLOWED_UPDATE_HOSTS
                .iter()
                .map(|s| (*s).to_owned())
                .collect(),
            max_response_bytes: cap,
            connect_timeout_ms: 15_000,
            total_timeout_ms: UPDATE_DOWNLOAD_TIMEOUT_MS,
        };

        let mut hasher = Sha256::new();
        let mut written: u64 = 0;
        let expected_size = info.artifact.size;
        let mut last_push = Instant::now();
        let mut last_pct: u64 = 0;

        let (outcome, _) =
            execute_streaming_get(req, transport(), &clock, &cancel, &mut |chunk, _| {
                if cancel.load(Ordering::Acquire)
                    || !self.is_download_generation_current(generation)
                {
                    return Err(StreamSinkError::Cancelled);
                }
                if part_file.write_all(chunk).is_err() {
                    return Err(StreamSinkError::Io);
                }
                hasher.update(chunk);
                written = written.saturating_add(chunk.len() as u64);
                let pct = written
                    .saturating_mul(100)
                    .checked_div(expected_size)
                    .unwrap_or(0);
                if last_push.elapsed() >= PROGRESS_THROTTLE
                    || pct >= last_pct.saturating_add(1)
                    || written == expected_size
                {
                    last_push = Instant::now();
                    last_pct = pct;
                    if self.is_download_generation_current(generation) {
                        self.machine
                            .lock()
                            .unwrap_or_else(|e| e.into_inner())
                            .set_progress(written, expected_size);
                        rt.publish_domain(UiDomain::Update);
                    }
                }
                Ok(())
            });

        self.clear_cancel_flag_for_generation(generation);
        if !self.is_download_generation_current(generation) || cancel.load(Ordering::Acquire) {
            drop(part_file);
            let _ = fs::remove_file(&part_path);
            return;
        }

        let finalize_result = match outcome {
            Ok(resp) if (200..300).contains(&resp.status) => {
                self.machine
                    .lock()
                    .unwrap_or_else(|e| e.into_inner())
                    .begin_verifying();
                rt.publish_domain(UiDomain::Update);
                let flushed = part_file.sync_all();
                drop(part_file);
                if flushed.is_err() {
                    Err(UpdateErrorKind::Io)
                } else if cancel.load(Ordering::Acquire)
                    || !self.is_download_generation_current(generation)
                {
                    Err(UpdateErrorKind::Cancelled)
                } else if written != expected_size {
                    Err(UpdateErrorKind::ChecksumMismatch)
                } else {
                    let digest_hex = hex_lower(&hasher.finalize());
                    if digest_hex != info.artifact.sha256 {
                        Err(UpdateErrorKind::ChecksumMismatch)
                    } else if cancel.load(Ordering::Acquire)
                        || !self.is_download_generation_current(generation)
                        || self
                            .machine
                            .lock()
                            .unwrap_or_else(|e| e.into_inner())
                            .phase()
                            != UpdatePhase::Verifying
                    {
                        Err(UpdateErrorKind::Cancelled)
                    } else if fs::rename(&part_path, &dest_path).is_err() {
                        Err(UpdateErrorKind::Io)
                    } else {
                        cleanup_stale_files(&updates_dir, &info.artifact.filename);
                        Ok(())
                    }
                }
            }
            Ok(_) => {
                drop(part_file);
                Err(UpdateErrorKind::Network)
            }
            Err(StreamError::Cancelled) => {
                drop(part_file);
                let _ = fs::remove_file(&part_path);
                if self.is_download_generation_current(generation) {
                    self.machine
                        .lock()
                        .unwrap_or_else(|e| e.into_inner())
                        .cancel_download();
                    rt.publish_domain(UiDomain::Update);
                }
                return;
            }
            Err(err) => {
                drop(part_file);
                Err(map_stream_error(err))
            }
        };

        if !self.is_download_generation_current(generation) {
            let _ = fs::remove_file(&part_path);
            let _ = fs::remove_file(&dest_path);
            return;
        }
        match finalize_result {
            Ok(()) => {
                let transitioned = self
                    .machine
                    .lock()
                    .unwrap_or_else(|e| e.into_inner())
                    .mark_ready_to_install();
                if !transitioned {
                    let _ = fs::remove_file(&dest_path);
                }
            }
            Err(UpdateErrorKind::Cancelled) => {
                let _ = fs::remove_file(&part_path);
                self.machine
                    .lock()
                    .unwrap_or_else(|e| e.into_inner())
                    .cancel_download();
            }
            Err(err) => {
                let _ = fs::remove_file(&part_path);
                self.machine
                    .lock()
                    .unwrap_or_else(|e| e.into_inner())
                    .fail(err);
            }
        }
        rt.publish_domain(UiDomain::Update);
    }

    pub(crate) fn cancel_download(&self, rt: &HostRuntime) -> UpdateSnapshot {
        self.download_generation.fetch_add(1, Ordering::AcqRel);
        if let Some((_, flag)) = self
            .cancel_flag
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .take()
        {
            flag.store(true, Ordering::Release);
        }
        self.machine
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .cancel_download();
        rt.publish_domain(UiDomain::Update);
        self.snapshot(rt)
    }

    pub(crate) fn install(&self, rt: &HostRuntime) -> UpdateSnapshot {
        let info = {
            let machine = self.machine.lock().unwrap_or_else(|e| e.into_inner());
            if !matches!(
                machine.phase(),
                UpdatePhase::ReadyToInstall | UpdatePhase::PermissionRequired
            ) {
                return machine.snapshot(
                    rt.core().settings().skipped_update_version.as_deref(),
                    rt.core().settings().remind_update_after_ms,
                    now_wall_ms(),
                );
            }
            let Some(info) = machine.available().cloned() else {
                return self.snapshot(rt);
            };
            info
        };
        let Some(updates_dir) = self
            .updates_dir
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .clone()
        else {
            self.machine
                .lock()
                .unwrap_or_else(|e| e.into_inner())
                .fail(UpdateErrorKind::Io);
            rt.publish_domain(UiDomain::Update);
            return self.snapshot(rt);
        };
        let package_path = updates_dir.join(&info.artifact.filename);
        match verify_file_sha256(&package_path, info.artifact.size, &info.artifact.sha256) {
            Ok(true) => {}
            Ok(false) => {
                self.machine
                    .lock()
                    .unwrap_or_else(|e| e.into_inner())
                    .fail(UpdateErrorKind::ChecksumMismatch);
                rt.publish_domain(UiDomain::Update);
                return self.snapshot(rt);
            }
            Err(_) => {
                self.machine
                    .lock()
                    .unwrap_or_else(|e| e.into_inner())
                    .fail(UpdateErrorKind::Io);
                rt.publish_domain(UiDomain::Update);
                return self.snapshot(rt);
            }
        }
        let path_str = package_path.to_string_lossy().into_owned();
        let kind = self.target.package_kind();

        if self.target.requires_termination_before_install() {
            *self
                .pending_install
                .lock()
                .unwrap_or_else(|e| e.into_inner()) = Some(PendingInstall {
                path: path_str,
                kind,
                expected_size: info.artifact.size,
                expected_sha256: info.artifact.sha256.clone(),
            });
            self.machine
                .lock()
                .unwrap_or_else(|e| e.into_inner())
                .begin_install();
            rt.publish_domain(UiDomain::Update);
            let _ = rt.begin_close_coordination(CloseCoordinationKind::Termination);
            return self.snapshot(rt);
        }

        match rt.platform.install_package(&path_str, kind) {
            Ok(InstallPackageOutcome::Launched { needs_termination }) => {
                let mut machine = self.machine.lock().unwrap_or_else(|e| e.into_inner());
                if needs_termination {
                    machine.begin_install();
                } else {
                    machine.revert_install_to_ready();
                }
            }
            Ok(InstallPackageOutcome::FallbackOpened { hint }) => {
                self.machine
                    .lock()
                    .unwrap_or_else(|e| e.into_inner())
                    .mark_fallback_opened(hint);
            }
            Ok(InstallPackageOutcome::PermissionRequired) => {
                self.machine
                    .lock()
                    .unwrap_or_else(|e| e.into_inner())
                    .mark_permission_required();
            }
            Err(failure) => {
                let err = match failure.error {
                    InstallPackageError::Unsupported => UpdateErrorKind::Unsupported,
                    InstallPackageError::VerificationFailed => UpdateErrorKind::SignatureInvalid,
                    InstallPackageError::NotFound
                    | InstallPackageError::PermissionDenied
                    | InstallPackageError::Failed => UpdateErrorKind::InstallFailed,
                };
                self.machine
                    .lock()
                    .unwrap_or_else(|e| e.into_inner())
                    .fail(err);
            }
        }
        rt.publish_domain(UiDomain::Update);
        self.snapshot(rt)
    }

    pub(crate) fn fail_pending_install(&self, rt: &HostRuntime, err: UpdateErrorKind) {
        self.machine
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .fail(err);
        rt.publish_domain(UiDomain::Update);
    }

    pub(crate) fn verify_pending_install(
        &self,
        pending: &PendingInstall,
    ) -> Result<(), UpdateErrorKind> {
        match verify_file_sha256(
            Path::new(&pending.path),
            pending.expected_size,
            &pending.expected_sha256,
        ) {
            Ok(true) => Ok(()),
            Ok(false) => Err(UpdateErrorKind::ChecksumMismatch),
            Err(_) => Err(UpdateErrorKind::Io),
        }
    }

    pub(crate) fn remind_later(&self, rt: &HostRuntime) -> UpdateSnapshot {
        let remind_after = now_wall_ms().saturating_add(REMIND_LATER_MS);
        let _ = rt.core().set_remind_update_after_ms(Some(remind_after));
        self.machine
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .mark_reminded_later();
        rt.publish_domain(UiDomain::Update);
        self.snapshot(rt)
    }

    pub(crate) fn skip_version(&self, rt: &HostRuntime) -> UpdateSnapshot {
        let version = self
            .machine
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .available()
            .map(|info| format!("{}+{}", info.version, info.build_number));
        if version.is_some() {
            let _ = rt.core().set_skipped_update_version(version);
            self.machine
                .lock()
                .unwrap_or_else(|e| e.into_inner())
                .mark_skipped();
            rt.publish_domain(UiDomain::Update);
        }
        self.snapshot(rt)
    }
}

fn map_stream_error(err: StreamError) -> UpdateErrorKind {
    match err {
        StreamError::Cancelled => UpdateErrorKind::Cancelled,
        StreamError::HostNotAllowed => UpdateErrorKind::HostNotAllowed,
        StreamError::Io => UpdateErrorKind::Io,
        StreamError::Http(HttpError::Timeout) => UpdateErrorKind::Timeout,
        StreamError::Http(HttpError::TooLarge) => UpdateErrorKind::DownloadTooLarge,
        StreamError::Http(_) => UpdateErrorKind::Network,
    }
}

fn prepare_updates_dir(dir: &Path) -> std::io::Result<()> {
    let mut builder = fs::DirBuilder::new();
    builder.recursive(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::DirBuilderExt as _;
        builder.mode(0o700);
    }
    builder.create(dir)
}

fn open_private_part_file(path: &Path) -> std::io::Result<File> {
    let mut opts = OpenOptions::new();
    opts.write(true).create(true).truncate(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt as _;
        opts.mode(0o600);
    }
    opts.open(path)
}

fn cleanup_stale_files(dir: &Path, keep_filename: &str) {
    let Ok(entries) = fs::read_dir(dir) else {
        return;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        if path.file_name().and_then(|n| n.to_str()) == Some(keep_filename) {
            continue;
        }
        if path.is_file() {
            let _ = fs::remove_file(path);
        }
    }
}

fn verify_file_sha256(
    path: &Path,
    expected_size: u64,
    expected_hex: &str,
) -> std::io::Result<bool> {
    let mut file = File::open(path)?;
    let meta = file.metadata()?;
    if !meta.is_file() || meta.len() != expected_size {
        return Ok(false);
    }
    let mut hasher = Sha256::new();
    let mut buf = vec![0u8; HASH_READ_BUF_BYTES];
    let mut total: u64 = 0;
    loop {
        let count = file.read(&mut buf)?;
        if count == 0 {
            break;
        }
        total = total.saturating_add(count as u64);
        if total > expected_size {
            return Ok(false);
        }
        hasher.update(&buf[..count]);
    }
    Ok(total == expected_size && hex_lower(&hasher.finalize()) == expected_hex)
}

pub(crate) fn hex_lower(bytes: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut out = String::with_capacity(bytes.len() * 2);
    for &b in bytes {
        out.push(HEX[(b >> 4) as usize] as char);
        out.push(HEX[(b & 0x0f) as usize] as char);
    }
    out
}

#[derive(serde::Deserialize)]
struct InstallPackageOutcomeWire {
    status: String,
    #[serde(default)]
    needs_termination: bool,
    #[serde(default)]
    hint: Option<String>,
}

pub(crate) fn parse_install_package_outcome(
    payload: &[u8],
) -> Result<InstallPackageOutcome, InstallPackageError> {
    let parsed: InstallPackageOutcomeWire =
        serde_json::from_slice(payload).map_err(|_| InstallPackageError::Failed)?;
    match parsed.status.as_str() {
        "launched" => Ok(InstallPackageOutcome::Launched {
            needs_termination: parsed.needs_termination,
        }),
        "fallback_opened" => Ok(InstallPackageOutcome::FallbackOpened { hint: parsed.hint }),
        "permission_required" => Ok(InstallPackageOutcome::PermissionRequired),
        _ => Err(InstallPackageError::Failed),
    }
}
