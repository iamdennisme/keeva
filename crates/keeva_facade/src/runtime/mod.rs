//! Process-wide background runtime replacing Dart `EffectHost`, `LocalIpcRelay`,
//! and `CloseCoordinator`. Owns effect dispatch, wake scheduling, local IPC,
//! background tray projection, close coordination, and UI push subscriptions.

pub(crate) mod close_driver;
pub(crate) mod labels;
pub(crate) mod loopback_auth;
pub(crate) mod secure_store;
pub(crate) mod ui_hub;
pub(crate) mod update;
pub(crate) mod wake;
pub(crate) mod window_bounds;

use std::collections::{HashMap, VecDeque};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Condvar, Mutex, OnceLock, mpsc};
use std::thread;

use keeva_core::menu::Context as MenuContext;
use keeva_core::{
    CloseCoordinationKind, CloseCoordinationStep, Core, Event, HttpTaskSpec, LocalIpcEvent,
    MenuItemAction, Reply, SystemEvent,
};
use keeva_platform::{
    AppStorage, Effect, EffectClass, KeychainPolicy, KeychainPromptKind, Outcome, Platform,
    PlatformFailure,
};

use crate::api::ui::GlobalNoticeView;
use crate::http::transport;
use crate::local_ipc::{LocalIpcServer, MAX_PENDING_EVENTS};
use close_driver::{CloseHostCallbacks, CloseRuntimeDriver, CloseStepHooks};
use ui_hub::{MAIN_WINDOW_ID, UiDomain, UiLaunchIntent, UiSink, UiSubscriptionHub};
use wake::{WakeScheduler, now_wall_ms};

fn push_domain(out: &mut Vec<UiDomain>, domain: UiDomain) {
    if !out.contains(&domain) {
        out.push(domain);
    }
}

#[cfg(target_os = "macos")]
fn sync_macos_browser_host(register: bool) {
    use keeva_native_host::browser_host::{
        BrowserHostRegistry, DEFAULT_HOST_ID, HostRegistrationTarget, resolve_current_macos_helper,
    };

    let Some(helper) = resolve_current_macos_helper() else {
        return;
    };
    let registry = BrowserHostRegistry::default_desktop();
    if register {
        let target = HostRegistrationTarget::default_for_helper(helper);
        let _ = registry.register_all(&target);
    } else {
        let _ = registry.unregister_all(DEFAULT_HOST_ID);
    }
}

#[cfg(not(target_os = "macos"))]
fn sync_macos_browser_host(_register: bool) {}

pub(crate) fn event_domains(event: &Event, out: &mut Vec<UiDomain>) {
    match event {
        Event::ConnectionsChanged
        | Event::ConnectionAdded { .. }
        | Event::ConnectionUpdated { .. }
        | Event::RemoteReauthorized { .. }
        | Event::RemoteVaultOpened { .. }
        | Event::RemoteBrowseChanged
        | Event::RemoteBrowseFailed(_)
        | Event::OAuthAuthCancelled
        | Event::ConnectionFailed(_) => push_domain(out, UiDomain::Access),
        Event::AutofillChanged
        | Event::AutoTypeChanged
        | Event::WebTotpBindChanged
        | Event::CredentialSaveChanged => {
            push_domain(out, UiDomain::Autofill);
        }
        Event::AccessChanged
        | Event::BackupChanged
        | Event::Unlocked
        | Event::Locked(_)
        | Event::RecentSaveFailed
        | Event::Created
        | Event::CreateFailed { .. }
        | Event::QuickUnlockEnabled
        | Event::QuickUnlockEnableFailed(_)
        | Event::QuickUnlockDisabled
        | Event::QuickUnlockFailed(_) => {
            push_domain(out, UiDomain::Access);
            if matches!(
                event,
                Event::Unlocked | Event::Locked(_) | Event::BackupChanged
            ) {
                push_domain(out, UiDomain::Workspace);
                if matches!(event, Event::Unlocked | Event::Locked(_)) {
                    push_domain(out, UiDomain::Autofill);
                }
            }
        }
        Event::Save(keeva_core::save::Event::RecentSaveFailed) => {}
        Event::ImportChanged
        | Event::ImportFailed(_)
        | Event::VaultExported(_)
        | Event::VaultExportFailed(_)
        | Event::Save(_)
        | Event::CloseSaveSettled { .. } => {
            push_domain(out, UiDomain::Workspace);
        }
        Event::ClipboardCleared
        | Event::ClipboardCopied(_)
        | Event::ClipboardCopyFailed
        | Event::WebsiteOpenFailed
        | Event::AttachmentExported
        | Event::AttachmentExportFailed(_)
        | Event::AttachmentPicker(_)
        | Event::TotpSetup(_)
        | Event::CreateKeyFilePicked { .. }
        | Event::CreateKeyFileFailed { .. }
        | Event::CreateKeyFileCancelled
        | Event::BackupQueued
        | Event::BackupConfigured { .. }
        | Event::BackupConfigureCancelled { .. }
        | Event::BackupConfigureFailed { .. }
        | Event::BackupCompleted { .. }
        | Event::BackupFailed { .. } => {}
    }
}

pub(crate) fn map_global_notice(event: &Event) -> Option<GlobalNoticeView> {
    Some(match event {
        Event::Locked(reason) => GlobalNoticeView::Locked {
            reason: (*reason).into(),
        },
        Event::ClipboardCopied(info) => GlobalNoticeView::ClipboardCopied {
            source: info.source.into(),
            field: match &info.field {
                keeva_core::ClipboardField::Username => {
                    crate::api::session_views::ClipboardFieldView::Username
                }
                keeva_core::ClipboardField::Password => {
                    crate::api::session_views::ClipboardFieldView::Password
                }
                keeva_core::ClipboardField::Url => {
                    crate::api::session_views::ClipboardFieldView::Url
                }
                keeva_core::ClipboardField::Notes => {
                    crate::api::session_views::ClipboardFieldView::Notes
                }
                keeva_core::ClipboardField::Totp => {
                    crate::api::session_views::ClipboardFieldView::Totp
                }
                keeva_core::ClipboardField::GeneratedPassword => {
                    crate::api::session_views::ClipboardFieldView::GeneratedPassword
                }
                keeva_core::ClipboardField::Custom(name) => {
                    crate::api::session_views::ClipboardFieldView::Custom(name.clone())
                }
            },
            clear_after_ms: info.clear_after_ms,
        },
        Event::ClipboardCopyFailed => GlobalNoticeView::ClipboardCopyFailed,
        Event::ClipboardCleared => GlobalNoticeView::ClipboardCleared,
        Event::WebsiteOpenFailed => GlobalNoticeView::WebsiteOpenFailed,
        Event::AttachmentExported => GlobalNoticeView::AttachmentExported,
        Event::AttachmentExportFailed(error) => GlobalNoticeView::AttachmentExportFailed {
            error: (*error).into(),
        },
        Event::RecentSaveFailed | Event::Save(keeva_core::save::Event::RecentSaveFailed) => {
            GlobalNoticeView::RecentSaveFailed
        }
        Event::ConnectionFailed(error) => GlobalNoticeView::ConnectionFailed {
            error: (*error).into(),
        },
        Event::RemoteBrowseFailed(error) => GlobalNoticeView::RemoteBrowseFailed {
            error: (*error).into(),
        },
        Event::CloseSaveSettled { request_id } => GlobalNoticeView::CloseSaveSettled {
            request_id: request_id.clone(),
        },
        Event::Save(
            keeva_core::save::Event::WebTotpSaved { .. }
            | keeva_core::save::Event::AutoTypeAssociationSaved { .. }
            | keeva_core::save::Event::SystemAppAssociationSaved { .. }
            | keeva_core::save::Event::FillPolicySaved { .. }
            | keeva_core::save::Event::CredentialSaved { .. }
            | keeva_core::save::Event::PasskeyCreated { .. }
            | keeva_core::save::Event::ImportSaved { .. },
        ) => GlobalNoticeView::VaultEntriesUpdated,
        Event::BackupCompleted {
            vault_id,
            manual: true,
        } => GlobalNoticeView::BackupCompleted {
            vault_id: vault_id.clone(),
        },
        Event::BackupFailed {
            vault_id,
            reason,
            manual,
            newly_failed,
        } if *manual || *newly_failed => GlobalNoticeView::BackupFailed {
            vault_id: vault_id.clone(),
            reason: (*reason).into(),
        },
        _ => return None,
    })
}

fn process_reply_events(events: &[Event]) -> (bool, bool, Vec<UiDomain>, Vec<GlobalNoticeView>) {
    let mut has_lock = false;
    let mut has_unlock = false;
    let mut domains = Vec::new();
    let mut notices = Vec::new();
    for event in events {
        event_domains(event, &mut domains);
        if let Some(notice) = map_global_notice(event) {
            notices.push(notice);
        }
        if matches!(event, Event::Locked(_)) {
            has_lock = true;
        } else if matches!(event, Event::Unlocked) {
            has_unlock = true;
        }
    }
    (has_lock, has_unlock, domains, notices)
}

enum WorkItem {
    Effect(Effect),
    Http(HttpTaskSpec),
}

struct IpcQueues {
    senders: HashMap<String, mpsc::SyncSender<LocalIpcEvent>>,
}

fn route_ipc_event<H>(
    queues: &Arc<Mutex<IpcQueues>>,
    event: LocalIpcEvent,
    mut spawn_worker: impl FnMut(String, mpsc::Receiver<LocalIpcEvent>),
    sync_dispatch: H,
) where
    H: FnOnce(LocalIpcEvent),
{
    match event {
        LocalIpcEvent::Connected { .. } => sync_dispatch(event),
        LocalIpcEvent::Disconnected { connection_id } => {
            let tx = queues
                .lock()
                .unwrap_or_else(|e| e.into_inner())
                .senders
                .remove(&connection_id);
            if let Some(tx) = tx {
                let _ = tx.send(LocalIpcEvent::Disconnected { connection_id });
            } else {
                sync_dispatch(LocalIpcEvent::Disconnected { connection_id });
            }
        }
        msg @ LocalIpcEvent::Message { .. } => {
            let LocalIpcEvent::Message {
                ref connection_id, ..
            } = msg
            else {
                unreachable!();
            };
            let conn_id = connection_id.clone();
            let tx = {
                let mut q = queues.lock().unwrap_or_else(|e| e.into_inner());
                q.senders
                    .entry(conn_id.clone())
                    .or_insert_with(|| {
                        let (tx, rx) = mpsc::sync_channel::<LocalIpcEvent>(MAX_PENDING_EVENTS);
                        spawn_worker(conn_id, rx);
                        tx
                    })
                    .clone()
            };
            let _ = tx.send(msg);
        }
    }
}

const SYNC_EFFECT_QUEUE_CAPACITY: usize = 256;

struct SyncEffectJob {
    effects: Vec<Effect>,
    http_tasks: Vec<HttpTaskSpec>,
    refresh_status: bool,
}

struct SyncEffectQueue {
    jobs: VecDeque<SyncEffectJob>,
    refresh_status_only: bool,
    closed: bool,
}

enum NextSyncWork {
    Job(SyncEffectJob),
    RefreshStatus,
}

/// Bounded single-thread worker executing side effects queued from `submit_sync_events`.
/// Preserves FIFO order, coalesces background status refreshes, and drains on shutdown.
struct SyncEffectWorker {
    shared: Arc<(Mutex<SyncEffectQueue>, Condvar)>,
    thread: Mutex<Option<thread::JoinHandle<()>>>,
}

impl SyncEffectWorker {
    fn new() -> Self {
        Self {
            shared: Arc::new((
                Mutex::new(SyncEffectQueue {
                    jobs: VecDeque::new(),
                    refresh_status_only: false,
                    closed: false,
                }),
                Condvar::new(),
            )),
            thread: Mutex::new(None),
        }
    }

    fn ensure_started(&self, weak: std::sync::Weak<HostRuntime>) {
        let mut handle_guard = self.thread.lock().unwrap_or_else(|e| e.into_inner());
        if handle_guard.is_some() {
            return;
        }
        let shared = Arc::clone(&self.shared);
        let spawned = thread::Builder::new()
            .name("keeva-eff".to_owned())
            .spawn(move || {
                let (lock, cv) = &*shared;
                loop {
                    let next = {
                        let mut queue = lock.lock().unwrap_or_else(|e| e.into_inner());
                        loop {
                            if let Some(job) = queue.jobs.pop_front() {
                                cv.notify_all();
                                break Some(NextSyncWork::Job(job));
                            }
                            if queue.refresh_status_only {
                                queue.refresh_status_only = false;
                                break Some(NextSyncWork::RefreshStatus);
                            }
                            if queue.closed {
                                break None;
                            }
                            queue = cv.wait(queue).unwrap_or_else(|e| e.into_inner());
                        }
                    };
                    let Some(work) = next else {
                        return;
                    };
                    let Some(rt) = weak.upgrade() else {
                        return;
                    };
                    match work {
                        NextSyncWork::Job(job) => {
                            rt.drain_work(job.effects, job.http_tasks);
                            if job.refresh_status
                                && !rt.stopped.load(Ordering::Acquire)
                                && !rt.ui_hub.is_main_attached()
                            {
                                rt.refresh_background_status();
                            }
                        }
                        NextSyncWork::RefreshStatus => {
                            if !rt.stopped.load(Ordering::Acquire) {
                                rt.refresh_background_status();
                            }
                        }
                    }
                }
            });
        if let Ok(handle) = spawned {
            *handle_guard = Some(handle);
        }
    }

    fn is_current_thread(&self) -> bool {
        self.thread
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .as_ref()
            .is_some_and(|handle| handle.thread().id() == thread::current().id())
    }

    fn enqueue_drain(&self, weak: std::sync::Weak<HostRuntime>, job: SyncEffectJob) -> bool {
        let on_worker = self.is_current_thread();
        let (lock, cv) = &*self.shared;
        let mut queue = lock.lock().unwrap_or_else(|e| e.into_inner());
        if queue.closed {
            return false;
        }
        if !on_worker {
            while queue.jobs.len() >= SYNC_EFFECT_QUEUE_CAPACITY && !queue.closed {
                queue = cv.wait(queue).unwrap_or_else(|e| e.into_inner());
            }
            if queue.closed {
                return false;
            }
        }
        queue.jobs.push_back(job);
        drop(queue);
        self.ensure_started(weak);
        cv.notify_one();
        true
    }

    fn enqueue_refresh_status(&self, weak: std::sync::Weak<HostRuntime>) {
        let (lock, cv) = &*self.shared;
        let mut queue = lock.lock().unwrap_or_else(|e| e.into_inner());
        if queue.closed {
            return;
        }
        queue.refresh_status_only = true;
        drop(queue);
        self.ensure_started(weak);
        cv.notify_one();
    }

    fn shutdown(&self) {
        let (lock, cv) = &*self.shared;
        {
            let mut queue = lock.lock().unwrap_or_else(|e| e.into_inner());
            queue.closed = true;
            queue.refresh_status_only = false;
            cv.notify_all();
        }
        if self.is_current_thread() {
            return;
        }
        if let Some(handle) = self.thread.lock().unwrap_or_else(|e| e.into_inner()).take() {
            let _ = handle.join();
        }
    }
}

impl Drop for SyncEffectWorker {
    fn drop(&mut self) {
        let (lock, cv) = &*self.shared;
        let mut queue = lock.lock().unwrap_or_else(|e| e.into_inner());
        queue.closed = true;
        queue.refresh_status_only = false;
        cv.notify_all();
    }
}

/// Dedicated single-thread worker executing automatic post-save backups off the save path.
struct BackupWorker {
    shared: Arc<(Mutex<BackupQueue>, Condvar)>,
    thread: Mutex<Option<thread::JoinHandle<()>>>,
}

struct BackupQueue {
    jobs: VecDeque<Reply>,
    closed: bool,
}

impl BackupWorker {
    fn new() -> Self {
        Self {
            shared: Arc::new((
                Mutex::new(BackupQueue {
                    jobs: VecDeque::new(),
                    closed: false,
                }),
                Condvar::new(),
            )),
            thread: Mutex::new(None),
        }
    }

    fn ensure_started(&self, weak: std::sync::Weak<HostRuntime>) {
        let mut handle_guard = self.thread.lock().unwrap_or_else(|e| e.into_inner());
        if handle_guard.is_some() {
            return;
        }
        let shared = Arc::clone(&self.shared);
        let spawned = thread::Builder::new()
            .name("keeva-backup".to_owned())
            .spawn(move || {
                let (lock, cv) = &*shared;
                loop {
                    let next = {
                        let mut queue = lock.lock().unwrap_or_else(|e| e.into_inner());
                        loop {
                            if let Some(reply) = queue.jobs.pop_front() {
                                break Some(reply);
                            }
                            if queue.closed {
                                break None;
                            }
                            queue = cv.wait(queue).unwrap_or_else(|e| e.into_inner());
                        }
                    };
                    let Some(reply) = next else {
                        return;
                    };
                    let Some(rt) = weak.upgrade() else {
                        return;
                    };
                    rt.drive_reply_events(reply);
                }
            });
        if let Ok(handle) = spawned {
            *handle_guard = Some(handle);
        }
    }

    fn enqueue(&self, weak: std::sync::Weak<HostRuntime>, reply: Reply) {
        let (lock, cv) = &*self.shared;
        let mut queue = lock.lock().unwrap_or_else(|e| e.into_inner());
        if queue.closed {
            return;
        }
        if queue.jobs.len() >= 64 {
            queue.jobs.pop_front();
        }
        queue.jobs.push_back(reply);
        drop(queue);
        self.ensure_started(weak);
        cv.notify_one();
    }

    fn is_current_thread(&self) -> bool {
        self.thread
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .as_ref()
            .is_some_and(|handle| handle.thread().id() == thread::current().id())
    }

    fn shutdown(&self) {
        let (lock, cv) = &*self.shared;
        {
            let mut queue = lock.lock().unwrap_or_else(|e| e.into_inner());
            queue.closed = true;
            queue.jobs.clear();
            cv.notify_all();
        }
        if self.is_current_thread() {
            return;
        }
        if let Some(handle) = self.thread.lock().unwrap_or_else(|e| e.into_inner()).take() {
            let _ = handle.join();
        }
    }
}

impl Drop for BackupWorker {
    fn drop(&mut self) {
        let (lock, cv) = &*self.shared;
        let mut queue = lock.lock().unwrap_or_else(|e| e.into_inner());
        queue.closed = true;
        queue.jobs.clear();
        cv.notify_all();
    }
}

pub(crate) struct HostRuntime {
    core: Arc<Core>,
    platform: Arc<dyn Platform>,
    close_callbacks: Arc<dyn CloseHostCallbacks>,
    storage: Mutex<Option<Arc<dyn AppStorage>>>,
    locale: Mutex<String>,
    ipc: Arc<LocalIpcServer>,
    ipc_queues: Arc<Mutex<IpcQueues>>,
    wake: WakeScheduler,
    sync_worker: SyncEffectWorker,
    backup_worker: BackupWorker,
    ui_hub: UiSubscriptionHub,
    updates: update::UpdateService,
    close_driver: CloseRuntimeDriver,
    stopped: AtomicBool,
    support_dir_started: AtomicBool,
    runtime_self: OnceLock<std::sync::Weak<HostRuntime>>,
}

static GLOBAL_RUNTIME: OnceLock<Arc<HostRuntime>> = OnceLock::new();

#[derive(Default)]
struct LocalSystemClock(keeva_core::SystemClock);

impl keeva_core::Clock for LocalSystemClock {
    fn wall_ms(&self) -> u64 {
        self.0.wall_ms()
    }

    fn monotonic_ms(&self) -> u64 {
        self.0.monotonic_ms()
    }

    fn local_utc_offset_secs(&self, wall_ms: u64) -> i32 {
        local_utc_offset_secs(wall_ms)
    }
}

#[cfg(unix)]
fn local_utc_offset_secs(wall_ms: u64) -> i32 {
    let Ok(secs) = libc::time_t::try_from(wall_ms / 1000) else {
        return 0;
    };
    let mut tm = std::mem::MaybeUninit::<libc::tm>::uninit();
    // SAFETY: `secs` is a valid `time_t` pointer and `tm` is writable storage.
    let ptr = unsafe { libc::localtime_r(&secs, tm.as_mut_ptr()) };
    if ptr.is_null() {
        return 0;
    }
    // SAFETY: `localtime_r` returned non-null, so `tm` is initialized.
    let tm = unsafe { tm.assume_init() };
    i32::try_from(tm.tm_gmtoff).unwrap_or(0)
}

#[cfg(windows)]
fn local_utc_offset_secs(_wall_ms: u64) -> i32 {
    #[repr(C)]
    struct SystemTimeWin {
        year: u16,
        month: u16,
        day_of_week: u16,
        day: u16,
        hour: u16,
        minute: u16,
        second: u16,
        milliseconds: u16,
    }

    #[repr(C)]
    struct TimeZoneInformation {
        bias: i32,
        standard_name: [u16; 32],
        standard_date: SystemTimeWin,
        standard_bias: i32,
        daylight_name: [u16; 32],
        daylight_date: SystemTimeWin,
        daylight_bias: i32,
    }

    const TIME_ZONE_ID_UNKNOWN: u32 = 0;
    const TIME_ZONE_ID_STANDARD: u32 = 1;
    const TIME_ZONE_ID_DAYLIGHT: u32 = 2;

    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn GetTimeZoneInformation(lp_time_zone_information: *mut TimeZoneInformation) -> u32;
    }

    let mut info = std::mem::MaybeUninit::<TimeZoneInformation>::zeroed();
    // SAFETY: `info` matches Win32 `TIME_ZONE_INFORMATION` layout and is writable.
    let id = unsafe { GetTimeZoneInformation(info.as_mut_ptr()) };
    // SAFETY: `info` was zero-initialized before the FFI call.
    let info = unsafe { info.assume_init() };
    let active_bias = match id {
        TIME_ZONE_ID_DAYLIGHT => info.daylight_bias,
        TIME_ZONE_ID_STANDARD => info.standard_bias,
        TIME_ZONE_ID_UNKNOWN => 0,
        _ => return 0,
    };
    info.bias
        .checked_add(active_bias)
        .and_then(|total_mins| total_mins.checked_neg())
        .and_then(|offset_mins| offset_mins.checked_mul(60))
        .unwrap_or(0)
}

#[cfg(not(any(unix, windows)))]
fn local_utc_offset_secs(_wall_ms: u64) -> i32 {
    0
}

#[cfg(any(target_os = "windows", target_os = "linux"))]
pub(crate) fn platform_dropbox_redirect_uri() -> &'static str {
    keeva_core::DROPBOX_LOOPBACK_REDIRECT_URI
}

#[cfg(not(any(target_os = "windows", target_os = "linux")))]
pub(crate) fn platform_dropbox_redirect_uri() -> &'static str {
    keeva_core::DROPBOX_REDIRECT_URI
}

#[cfg(any(target_os = "windows", target_os = "linux"))]
pub(crate) fn platform_onedrive_redirect_uri() -> &'static str {
    keeva_core::ONEDRIVE_LOOPBACK_REDIRECT_URI
}

#[cfg(not(any(target_os = "windows", target_os = "linux")))]
pub(crate) fn platform_onedrive_redirect_uri() -> &'static str {
    keeva_core::ONEDRIVE_REDIRECT_URI
}

pub(crate) fn build_host_core_config() -> keeva_core::CoreConfig {
    let mut config = keeva_core::CoreConfig::from_env();
    config.dropbox_redirect_uri = Some(platform_dropbox_redirect_uri().to_owned());
    config.onedrive_redirect_uri = Some(platform_onedrive_redirect_uri().to_owned());
    let mut forbidden = Vec::new();
    if let Ok(exe) = std::env::current_exe()
        && let Some(exe_dir) = exe.parent()
    {
        forbidden.push(exe_dir.to_string_lossy().into_owned());
        #[cfg(target_os = "macos")]
        {
            for ancestor in exe.ancestors() {
                if ancestor
                    .extension()
                    .is_some_and(|ext| ext.eq_ignore_ascii_case("app"))
                {
                    forbidden.push(ancestor.to_string_lossy().into_owned());
                    break;
                }
            }
        }
    }
    #[cfg(target_os = "windows")]
    {
        for key in ["ProgramFiles", "ProgramFiles(x86)"] {
            if let Ok(val) = std::env::var(key)
                && !val.trim().is_empty()
            {
                forbidden.push(val);
            }
        }
        if let Ok(home) = std::env::var("USERPROFILE")
            && !home.trim().is_empty()
        {
            config.default_local_vault_dir = Some(
                std::path::Path::new(&home)
                    .join("Documents")
                    .join("Keeva")
                    .to_string_lossy()
                    .into_owned(),
            );
        }
    }
    #[cfg(target_os = "macos")]
    {
        if let Ok(home) = std::env::var("HOME")
            && !home.trim().is_empty()
        {
            config.default_local_vault_dir = Some(
                std::path::Path::new(&home)
                    .join("Documents")
                    .join("Keeva")
                    .to_string_lossy()
                    .into_owned(),
            );
        }
    }
    #[cfg(target_os = "linux")]
    {
        forbidden.push("/opt".into());
        forbidden.push("/usr".into());
        if let Ok(appdir) = std::env::var("APPDIR")
            && !appdir.trim().is_empty()
        {
            forbidden.push(appdir);
        }
        if let Ok(home) = std::env::var("HOME")
            && !home.trim().is_empty()
        {
            config.default_local_vault_dir = Some(
                std::path::Path::new(&home)
                    .join("Documents")
                    .join("Keeva")
                    .to_string_lossy()
                    .into_owned(),
            );
        }
    }
    config.forbidden_vault_dirs = forbidden;
    config
}

pub(crate) fn shared_core() -> Arc<Core> {
    static CORE: OnceLock<Arc<Core>> = OnceLock::new();
    Arc::clone(CORE.get_or_init(|| {
        Arc::new(Core::with_config_and_clock(
            build_host_core_config(),
            Arc::new(LocalSystemClock::default()),
        ))
    }))
}

pub(crate) fn parse_biometric_capability(raw: &str) -> Option<keeva_platform::BiometricMethod> {
    match raw {
        "touchId" => Some(keeva_platform::BiometricMethod::TouchId),
        "faceId" => Some(keeva_platform::BiometricMethod::FaceId),
        "fingerprint" => Some(keeva_platform::BiometricMethod::Fingerprint),
        "device" | "other" => Some(keeva_platform::BiometricMethod::Device),
        "windowsHello" => Some(keeva_platform::BiometricMethod::WindowsHello),
        _ => None,
    }
}

pub(crate) fn background_menu_context() -> MenuContext {
    MenuContext {
        window: "background".to_owned(),
        ..MenuContext::default()
    }
}

fn is_read_only_work(item: &WorkItem) -> bool {
    match item {
        WorkItem::Effect(effect) => {
            matches!(effect.execution_class(), EffectClass::HeadlessReadOnly)
                || matches!(
                    effect,
                    Effect::ClipboardReadImage { .. } | Effect::CaptureScreenImage { .. }
                )
        }
        WorkItem::Http(task) => !task.mutating,
    }
}

fn platform_result_to_outcome<T, E>(
    result: Result<T, PlatformFailure<E>>,
    build: impl FnOnce(Result<T, E>) -> Outcome,
) -> Outcome {
    let (res, detail) = match result {
        Ok(value) => (Ok(value), None),
        Err(PlatformFailure {
            error,
            system_error,
        }) => (Err(error), system_error),
    };
    build(res).with_system_error(detail)
}

impl HostRuntime {
    pub(crate) fn global() -> Option<&'static Arc<HostRuntime>> {
        GLOBAL_RUNTIME.get()
    }

    pub(crate) fn init(
        platform: Arc<dyn Platform>,
        close_callbacks: Arc<dyn CloseHostCallbacks>,
        support_dir: String,
        locale: String,
    ) -> Arc<HostRuntime> {
        let mut created = false;
        let rt = Arc::clone(GLOBAL_RUNTIME.get_or_init(|| {
            created = true;
            Self::construct(shared_core(), platform, close_callbacks, locale.clone())
        }));
        if !locale.trim().is_empty() {
            rt.set_locale(locale);
        }
        if (created || !rt.support_dir_started.load(Ordering::Acquire))
            && !support_dir.is_empty()
            && !rt.support_dir_started.swap(true, Ordering::AcqRel)
        {
            let app_data_dir =
                keeva_core::app_data_dir_from_support(std::path::Path::new(&support_dir));
            rt.updates.set_updates_dir(&app_data_dir);
            let storage: Arc<dyn AppStorage> =
                Arc::new(crate::app_storage::FsAppStorage::new(app_data_dir));
            *rt.storage.lock().unwrap_or_else(|e| e.into_inner()) = Some(Arc::clone(&storage));
            let reply = rt.core.start(Arc::clone(&storage));
            rt.submit_sync_events(reply);
            if let Ok(Some(bytes)) = storage.read_bytes("autotype_settings.json")
                && let Ok(settings) = serde_json::from_slice::<keeva_core::AutoTypeSettings>(&bytes)
            {
                let reply = rt.core.restore_autotype_settings(settings);
                rt.submit_sync_events(reply);
            }
            let cap_reply = rt.core.request_autotype_capability();
            rt.submit_sync_events(cap_reply);
            rt.refresh_background_status();
        }
        rt
    }

    #[cfg(test)]
    pub(crate) fn new_for_test(
        core: Arc<Core>,
        platform: Arc<dyn Platform>,
        close_callbacks: Arc<dyn CloseHostCallbacks>,
        locale: String,
    ) -> Arc<Self> {
        Self::construct_with_delivery(
            core,
            platform,
            close_callbacks,
            locale,
            update::detect_update_delivery(),
        )
    }

    #[cfg(test)]
    pub(crate) fn new_for_test_with_update_delivery(
        core: Arc<Core>,
        platform: Arc<dyn Platform>,
        close_callbacks: Arc<dyn CloseHostCallbacks>,
        locale: String,
        delivery: keeva_core::update::UpdateDelivery,
    ) -> Arc<Self> {
        Self::construct_with_delivery(core, platform, close_callbacks, locale, delivery)
    }

    fn construct(
        core: Arc<Core>,
        platform: Arc<dyn Platform>,
        close_callbacks: Arc<dyn CloseHostCallbacks>,
        locale: String,
    ) -> Arc<Self> {
        Self::construct_with_delivery(
            core,
            platform,
            close_callbacks,
            locale,
            update::detect_update_delivery(),
        )
    }

    fn construct_with_delivery(
        core: Arc<Core>,
        platform: Arc<dyn Platform>,
        close_callbacks: Arc<dyn CloseHostCallbacks>,
        locale: String,
        delivery: keeva_core::update::UpdateDelivery,
    ) -> Arc<Self> {
        let weak_holder: Arc<OnceLock<std::sync::Weak<HostRuntime>>> = Arc::new(OnceLock::new());
        let ipc_weak = Arc::clone(&weak_holder);
        let ipc = Arc::new(LocalIpcServer::new(Arc::new(move |event| {
            if let Some(weak) = ipc_weak.get()
                && let Some(rt) = weak.upgrade()
            {
                rt.handle_local_ipc_event(event);
            }
        })));
        let wake_weak = Arc::clone(&weak_holder);
        let wake = WakeScheduler::new(move |now_ms| {
            if let Some(weak) = wake_weak.get()
                && let Some(rt) = weak.upgrade()
            {
                rt.handle_wake(now_ms);
            }
        });
        let rt = Arc::new(Self {
            core,
            platform,
            close_callbacks,
            storage: Mutex::new(None),
            locale: Mutex::new(locale),
            ipc,
            ipc_queues: Arc::new(Mutex::new(IpcQueues {
                senders: HashMap::new(),
            })),
            wake,
            sync_worker: SyncEffectWorker::new(),
            backup_worker: BackupWorker::new(),
            ui_hub: UiSubscriptionHub::new(),
            updates: update::UpdateService::new_with_delivery(delivery),
            close_driver: CloseRuntimeDriver::new(),
            stopped: AtomicBool::new(false),
            support_dir_started: AtomicBool::new(false),
            runtime_self: OnceLock::new(),
        });
        let _ = rt.runtime_self.set(Arc::downgrade(&rt));
        let _ = weak_holder.set(Arc::downgrade(&rt));
        rt
    }

    #[allow(dead_code)]
    pub(crate) fn core(&self) -> &Core {
        &self.core
    }

    pub(crate) fn platform(&self) -> &Arc<dyn Platform> {
        &self.platform
    }

    pub(crate) fn updates(&self) -> &update::UpdateService {
        &self.updates
    }

    #[cfg(test)]
    pub(crate) fn set_storage_for_test(&self, storage: Arc<dyn AppStorage>) {
        *self.storage.lock().unwrap_or_else(|e| e.into_inner()) = Some(storage);
    }

    pub(crate) fn keychain_put(
        &self,
        account: &str,
        bytes: &[u8],
        policy: KeychainPolicy,
        prompt: Option<KeychainPromptKind>,
    ) -> keeva_platform::PlatformResult<(), keeva_platform::KeychainError> {
        let storage = self
            .storage
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .clone();
        if let Some(storage) = storage {
            secure_store::keychain_put(&*storage, &*self.platform, account, bytes, policy, prompt)
        } else {
            self.platform.keychain_put(account, bytes, policy, prompt)
        }
    }

    pub(crate) fn keychain_get(
        &self,
        account: &str,
        interaction: keeva_platform::KeychainInteraction,
        prompt: Option<KeychainPromptKind>,
    ) -> keeva_platform::PlatformResult<zeroize::Zeroizing<Vec<u8>>, keeva_platform::KeychainError>
    {
        let storage = self
            .storage
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .clone();
        if let Some(storage) = storage {
            secure_store::keychain_get(&*storage, &*self.platform, account, interaction, prompt)
        } else {
            self.platform.keychain_get(account, interaction, prompt)
        }
    }

    #[cfg_attr(target_os = "android", allow(dead_code))]
    pub(crate) fn load_window_bounds(&self) -> Option<window_bounds::WindowBounds> {
        let storage = self
            .storage
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .clone()?;
        window_bounds::load_window_bounds(&*storage)
    }

    #[cfg_attr(target_os = "android", allow(dead_code))]
    pub(crate) fn save_window_bounds(&self, bounds: window_bounds::WindowBounds) -> bool {
        let Some(storage) = self
            .storage
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .clone()
        else {
            return false;
        };
        window_bounds::save_window_bounds(&*storage, bounds)
    }

    pub(crate) fn locale(&self) -> String {
        match self.core.settings().app_language {
            keeva_core::AppLanguage::En => "en".to_owned(),
            keeva_core::AppLanguage::ZhHans => "zh-Hans".to_owned(),
            keeva_core::AppLanguage::System => self
                .locale
                .lock()
                .unwrap_or_else(|e| e.into_inner())
                .clone(),
        }
    }

    pub(crate) fn set_locale(&self, locale: String) {
        if locale.trim().is_empty() {
            return;
        }
        *self.locale.lock().unwrap_or_else(|e| e.into_inner()) = locale;
        if !self.stopped.load(Ordering::Acquire)
            && self.core.settings().app_language == keeva_core::AppLanguage::System
        {
            self.refresh_background_status();
        }
    }

    pub(crate) fn attach_ui(&self, window_id: String, sink: UiSink) {
        self.ui_hub.attach(window_id, sink);
    }

    pub(crate) fn detach_ui(&self, window_id: &str) {
        let detached = self.ui_hub.detach(window_id);
        if window_id == MAIN_WINDOW_ID && !self.stopped.load(Ordering::Acquire) {
            let reply = self
                .core
                .report_window_visibility(keeva_core::WindowVisibility::Hidden, true);
            self.submit_sync_events(reply);
            if detached {
                self.refresh_background_status_async();
            }
        }
    }

    pub(crate) fn wake_now(&self) {
        if !self.stopped.load(Ordering::Acquire) {
            self.wake.wake_now();
        }
    }

    #[cfg_attr(target_os = "android", allow(dead_code))]
    pub(crate) fn trigger_autotype_from_host(&self, target_json: &str) {
        if self.stopped.load(Ordering::Acquire) {
            return;
        }
        let Ok(target) = serde_json::from_str::<keeva_core::DesktopWindowTarget>(target_json)
        else {
            return;
        };
        let reply = self.core.trigger_autotype(target, wake::now_wall_ms());
        if reply
            .effects
            .iter()
            .any(|e| matches!(e, Effect::PerformInputSequence { .. }))
            && let Some(weak) = self.runtime_self.get().cloned()
        {
            let spawned = thread::Builder::new()
                .name("keeva-autotype".into())
                .spawn(move || {
                    if let Some(rt) = weak.upgrade() {
                        rt.drive_reply_events(reply);
                    }
                });
            if spawned.is_ok() {
                return;
            }
            return;
        }
        self.submit_sync_events(reply);
    }

    pub(crate) fn persist_autotype_settings(&self, settings: &keeva_core::AutoTypeSettings) {
        let storage = self
            .storage
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .clone();
        if let Some(storage) = storage
            && let Ok(bytes) = serde_json::to_vec(settings)
        {
            let _ = storage.write_atomic("autotype_settings.json", &bytes);
        }
    }

    pub(crate) fn report_system_event(&self, event: SystemEvent) {
        if self.stopped.load(Ordering::Acquire) {
            return;
        }
        let reply = self.core.system_event(event);
        self.submit_sync_events(reply);
        if matches!(event, SystemEvent::DidWake) {
            self.wake.wake_now();
        }
    }

    #[cfg_attr(target_os = "android", allow(dead_code))]
    pub(crate) fn file_dropped(&self, handle: String) {
        if self.stopped.load(Ordering::Acquire) {
            self.platform.discard_handle(&handle);
            return;
        }
        let reply = self.core.file_dropped(handle);
        self.submit_sync_events(reply);
    }

    #[cfg_attr(target_os = "android", allow(dead_code))]
    pub(crate) fn execute_status_action(&self, reference: &str) {
        if self.stopped.load(Ordering::Acquire) || reference.is_empty() {
            return;
        }
        let exec = self.core.execute_status_action(reference);
        let command = exec.command;
        match command {
            Some(MenuItemAction::OpenMain) => {
                self.ui_hub.set_launch_intent(UiLaunchIntent::OpenMain);
            }
            Some(MenuItemAction::Generator) => {
                self.ui_hub.set_launch_intent(UiLaunchIntent::OpenGenerator);
            }
            Some(MenuItemAction::AppSettings) => {
                self.ui_hub.set_launch_intent(UiLaunchIntent::OpenSettings);
            }
            _ => {}
        }
        let has_activate = exec
            .reply
            .effects
            .iter()
            .any(|e| matches!(e, Effect::ActivateWindow));
        let has_terminate = exec
            .reply
            .effects
            .iter()
            .any(|e| matches!(e, Effect::RequestApplicationTermination));
        self.submit_sync_events(exec.reply);
        match command {
            Some(MenuItemAction::OpenMain | MenuItemAction::Generator) if !has_activate => {
                self.platform.activate_window();
            }
            Some(MenuItemAction::AppSettings) => {
                self.platform.activate_window();
            }
            Some(MenuItemAction::Quit) if !has_terminate => {
                self.platform.request_application_termination();
            }
            _ => {}
        }
    }

    fn commit_termination_for_close(&self) -> bool {
        let Some(pending) = self.updates.take_pending_install() else {
            self.shutdown();
            return true;
        };
        if let Err(err) = self.updates.verify_pending_install(&pending) {
            self.updates.fail_pending_install(self, err);
            return false;
        }
        if let Some(rt) = self.runtime_self.get().and_then(std::sync::Weak::upgrade) {
            let pending_bg = pending.clone();
            let spawned = thread::Builder::new()
                .name("keeva-update-install".to_owned())
                .spawn(move || {
                    rt.shutdown();
                    let _ = rt
                        .platform
                        .install_package(&pending_bg.path, pending_bg.kind);
                    rt.close_callbacks.complete_termination();
                });
            if spawned.is_ok() {
                return false;
            }
        }
        self.shutdown();
        let _ = self.platform.install_package(&pending.path, pending.kind);
        true
    }

    #[cfg_attr(target_os = "android", allow(dead_code))]
    pub(crate) fn begin_close_coordination(
        &self,
        kind: CloseCoordinationKind,
    ) -> CloseCoordinationStep {
        let now_ms = now_wall_ms();
        let step = self.close_driver.begin(
            &self.core,
            &*self.close_callbacks,
            kind,
            now_ms,
            CloseStepHooks {
                on_commit: || self.commit_termination_for_close(),
                on_abort: || self.updates.abort_pending_install(self),
            },
        );
        if let CloseCoordinationStep::PromptWindow { timeout_ms, .. } = &step {
            self.wake.schedule(now_ms.saturating_add(*timeout_ms));
        }
        step
    }

    #[cfg_attr(target_os = "android", allow(dead_code))]
    pub(crate) fn report_window_close_result(
        &self,
        request_id: &str,
        approved: bool,
    ) -> CloseCoordinationStep {
        let now_ms = now_wall_ms();
        let step = self.close_driver.report_window_result(
            &self.core,
            &*self.close_callbacks,
            request_id,
            approved,
            now_ms,
            CloseStepHooks {
                on_commit: || self.commit_termination_for_close(),
                on_abort: || self.updates.abort_pending_install(self),
            },
        );
        if let CloseCoordinationStep::PromptWindow { timeout_ms, .. } = &step {
            self.wake.schedule(now_ms.saturating_add(*timeout_ms));
        }
        step
    }

    pub(crate) fn refresh_background_status(&self) {
        if self.stopped.load(Ordering::Acquire) {
            return;
        }
        let snapshot = self.core.menu_snapshot(background_menu_context());
        self.drive_reply_events(snapshot.reply);
    }

    pub(crate) fn refresh_background_status_async(&self) {
        if self.stopped.load(Ordering::Acquire) {
            return;
        }
        if let Some(weak) = self.runtime_self.get() {
            self.sync_worker.enqueue_refresh_status(weak.clone());
        } else {
            self.refresh_background_status();
        }
    }

    pub(crate) fn publish_domain(&self, domain: UiDomain) {
        self.ui_hub.publish_domain(domain);
    }

    fn maybe_dispatch_pending_backups(&self, events: &[Event]) {
        if events.iter().any(|e| matches!(e, Event::BackupQueued))
            && !self.stopped.load(Ordering::Acquire)
        {
            let backup_reply = self.core.drain_pending_backup_work(now_wall_ms());
            if (!backup_reply.effects.is_empty()
                || !backup_reply.http_tasks.is_empty()
                || !backup_reply.events.is_empty())
                && let Some(weak) = self.runtime_self.get()
            {
                self.backup_worker.enqueue(weak.clone(), backup_reply);
            }
        }
    }

    pub(crate) fn submit_sync_events(&self, reply: Reply) -> Vec<Event> {
        let changed = reply.changed();
        let (has_lock, has_unlock, domains, notices) = process_reply_events(&reply.events);
        let refresh_status = (has_lock || has_unlock || changed) && !self.ui_hub.is_main_attached();
        self.ui_hub.publish_domains_and_notices(&domains, notices);
        self.maybe_dispatch_pending_backups(&reply.events);
        let has_work = !reply.effects.is_empty() || !reply.http_tasks.is_empty();
        if has_work {
            if reply.http_tasks.is_empty()
                && reply
                    .effects
                    .iter()
                    .all(|effect| matches!(effect, Effect::WakeAt { .. }))
            {
                for effect in reply.effects {
                    if let Effect::WakeAt { at_ms } = effect {
                        self.wake.schedule(at_ms);
                    }
                }
                if refresh_status {
                    self.refresh_background_status_async();
                }
            } else if let Some(weak) = self.runtime_self.get() {
                let job = SyncEffectJob {
                    effects: reply.effects,
                    http_tasks: reply.http_tasks,
                    refresh_status,
                };
                if !self.sync_worker.enqueue_drain(weak.clone(), job) {
                    // Worker already closed; ignore non-cleanup work after shutdown starts.
                }
            } else {
                self.drain_work(reply.effects, reply.http_tasks);
            }
        } else if refresh_status {
            self.refresh_background_status_async();
        }
        reply.events
    }

    pub(crate) fn submit_and_wait_events(&self, reply: Reply) -> Vec<Event> {
        self.drive_reply_events(reply)
    }

    fn drive_reply_events(&self, reply: Reply) -> Vec<Event> {
        let changed = reply.changed();
        let (has_lock, has_unlock, domains, notices) = process_reply_events(&reply.events);
        let mut all_events = reply.events;
        let mut should_refresh_status = changed || has_lock || has_unlock;
        self.ui_hub.publish_domains_and_notices(&domains, notices);
        self.maybe_dispatch_pending_backups(&all_events);

        let (more_changed, more_events, more_lock_or_unlock) =
            self.drain_work(reply.effects, reply.http_tasks);
        if more_changed || more_lock_or_unlock {
            should_refresh_status = true;
        }
        if !more_events.is_empty() {
            all_events.extend(more_events);
        }
        if should_refresh_status
            && !self.stopped.load(Ordering::Acquire)
            && !self.ui_hub.is_main_attached()
        {
            let snapshot = self.core.menu_snapshot(background_menu_context());
            self.drain_work(snapshot.reply.effects, snapshot.reply.http_tasks);
        }
        all_events
    }

    fn drain_work(
        &self,
        initial_effects: Vec<Effect>,
        initial_http: Vec<HttpTaskSpec>,
    ) -> (bool, Vec<Event>, bool) {
        let mut queue = VecDeque::new();
        for effect in initial_effects {
            queue.push_back(WorkItem::Effect(effect));
        }
        for task in initial_http {
            queue.push_back(WorkItem::Http(task));
        }

        let mut any_changed = false;
        let mut any_lock_or_unlock = false;
        let mut all_events = Vec::new();

        while let Some(front) = queue.front() {
            if self.stopped.load(Ordering::Acquire) {
                let item = queue.pop_front().unwrap();
                if let WorkItem::Effect(effect) = item
                    && effect.is_cleanup()
                {
                    let (outcome, _) = self.execute_single_effect(effect, true);
                    if let Some(outcome) = outcome {
                        let r = self.core.report(outcome, now_wall_ms());
                        self.enqueue_followup(
                            r,
                            &mut queue,
                            &mut any_changed,
                            &mut any_lock_or_unlock,
                            &mut all_events,
                        );
                    }
                }
                continue;
            }
            if is_read_only_work(front) {
                let mut batch = Vec::new();
                while queue.front().is_some_and(is_read_only_work) {
                    batch.push(queue.pop_front().unwrap());
                }
                let replies = self.run_read_only_batch(batch);
                for reply in replies {
                    self.enqueue_followup(
                        reply,
                        &mut queue,
                        &mut any_changed,
                        &mut any_lock_or_unlock,
                        &mut all_events,
                    );
                }
                continue;
            }
            let item = queue.pop_front().unwrap();
            let reply = match item {
                WorkItem::Http(task) => {
                    if task.mutating && !self.core.claim_effect(task.token) {
                        None
                    } else {
                        Some(
                            self.core
                                .run_http_task(task.token, transport(), now_wall_ms()),
                        )
                    }
                }
                WorkItem::Effect(effect) => {
                    let (outcome, next_wake) = self.execute_single_effect(effect, false);
                    if let Some(at_ms) = next_wake {
                        self.wake.schedule(at_ms);
                    }
                    outcome.map(|out| self.core.report(out, now_wall_ms()))
                }
            };
            if let Some(reply) = reply {
                self.enqueue_followup(
                    reply,
                    &mut queue,
                    &mut any_changed,
                    &mut any_lock_or_unlock,
                    &mut all_events,
                );
            }
        }
        (any_changed, all_events, any_lock_or_unlock)
    }

    fn enqueue_followup(
        &self,
        reply: Reply,
        queue: &mut VecDeque<WorkItem>,
        any_changed: &mut bool,
        any_lock_or_unlock: &mut bool,
        all_events: &mut Vec<Event>,
    ) {
        if reply.changed() {
            *any_changed = true;
        }
        let (has_lock, has_unlock, domains, notices) = process_reply_events(&reply.events);
        if has_lock || has_unlock {
            *any_lock_or_unlock = true;
        }
        if !domains.is_empty() || !notices.is_empty() {
            self.ui_hub.publish_domains_and_notices(&domains, notices);
        }
        self.maybe_dispatch_pending_backups(&reply.events);
        all_events.extend(reply.events);
        for effect in reply.effects {
            queue.push_back(WorkItem::Effect(effect));
        }
        for task in reply.http_tasks {
            queue.push_back(WorkItem::Http(task));
        }
    }

    fn run_read_only_batch(&self, batch: Vec<WorkItem>) -> Vec<Reply> {
        if batch.len() == 1 {
            let item = batch.into_iter().next().unwrap();
            return self.exec_read_only_item(item).into_iter().collect();
        }
        let mut replies = Vec::with_capacity(batch.len());
        thread::scope(|scope| {
            let handles: Vec<_> = batch
                .into_iter()
                .map(|item| scope.spawn(move || self.exec_read_only_item(item)))
                .collect();
            for handle in handles {
                if let Ok(Some(reply)) = handle.join() {
                    replies.push(reply);
                }
            }
        });
        replies
    }

    fn exec_read_only_item(&self, item: WorkItem) -> Option<Reply> {
        match item {
            WorkItem::Http(task) => Some(self.core.run_http_task(
                task.token,
                transport(),
                now_wall_ms(),
            )),
            WorkItem::Effect(effect) => {
                let (outcome, next_wake) = self.execute_single_effect(effect, false);
                if let Some(at_ms) = next_wake {
                    self.wake.schedule(at_ms);
                }
                outcome.map(|out| self.core.report(out, now_wall_ms()))
            }
        }
    }

    fn execute_single_effect(
        &self,
        effect: Effect,
        is_cleanup_drain: bool,
    ) -> (Option<Outcome>, Option<u64>) {
        if !is_cleanup_drain && effect.requires_claim() {
            let token = effect_token(&effect);
            if let Some(tok) = token
                && !self.core.claim_effect(tok)
            {
                return (None, None);
            }
        }
        match effect {
            Effect::WakeAt { at_ms } => (None, Some(at_ms)),
            Effect::LocalIpcListen { token, endpoint } => {
                let res = self.ipc.listen(&endpoint);
                if res.is_ok() {
                    sync_macos_browser_host(true);
                }
                (
                    Some(Outcome::LocalIpcListening { token, result: res }),
                    None,
                )
            }
            Effect::LocalIpcStop { token, endpoint } => {
                let res = self.ipc.stop(&endpoint);
                if !is_cleanup_drain && !self.core.autofill_view().enabled {
                    sync_macos_browser_host(false);
                }
                (Some(Outcome::LocalIpcStopped { token, result: res }), None)
            }
            Effect::LocalIpcSend {
                token,
                connection_id,
                bytes,
            } => {
                let res = self.ipc.send(&connection_id, bytes);
                (Some(Outcome::LocalIpcSent { token, result: res }), None)
            }
            Effect::LocalIpcClose {
                token,
                connection_id,
            } => {
                let res = self.ipc.close(&connection_id);
                (Some(Outcome::LocalIpcClosed { token, result: res }), None)
            }
            Effect::SetStatusItem { item } => {
                let locale = self.locale();
                let formatted = item.map(|raw| labels::format_status_item(raw, &locale));
                self.platform.set_status_item(formatted.as_ref());
                (None, None)
            }
            Effect::PickSaveFile {
                token,
                suggested_name,
                extensions,
                initial_directory,
            } => {
                let locale = self.locale();
                let effective = if suggested_name.trim().is_empty() {
                    labels::fallback_save_name(&extensions, &locale).to_owned()
                } else {
                    suggested_name
                };
                let outcome = platform_result_to_outcome(
                    self.platform.pick_save_file(
                        &effective,
                        &extensions,
                        initial_directory.as_deref(),
                    ),
                    |result| Outcome::SaveFilePicked { token, result },
                );
                (Some(outcome), None)
            }
            Effect::KeychainPut {
                token,
                account,
                policy,
                bytes,
            } => {
                let prompt = match policy {
                    KeychainPolicy::BiometricProtected => Some(KeychainPromptKind::Enroll),
                    KeychainPolicy::DeviceUnlocked => None,
                };
                let result = self.keychain_put(&account, &bytes, policy, prompt);
                let outcome = platform_result_to_outcome(result, |result| {
                    Outcome::KeychainStored { token, result }
                });
                (Some(outcome), None)
            }
            Effect::KeychainGet {
                token,
                account,
                interaction,
            } => {
                let prompt = interaction
                    .is_interactive()
                    .then_some(KeychainPromptKind::Access);
                let result = self.keychain_get(&account, interaction, prompt);
                let outcome = platform_result_to_outcome(result, |result| Outcome::KeychainRead {
                    token,
                    result,
                });
                (Some(outcome), None)
            }
            Effect::KeychainDelete { token, account } => {
                let storage = self
                    .storage
                    .lock()
                    .unwrap_or_else(|e| e.into_inner())
                    .clone();
                let result = if let Some(storage) = storage {
                    secure_store::keychain_delete(&*storage, &*self.platform, &account)
                } else {
                    self.platform.keychain_delete(&account)
                };
                let outcome = platform_result_to_outcome(result, |result| {
                    Outcome::KeychainDeleted { token, result }
                });
                (Some(outcome), None)
            }
            Effect::KeychainList { token } => {
                let storage = self
                    .storage
                    .lock()
                    .unwrap_or_else(|e| e.into_inner())
                    .clone();
                let result = if let Some(storage) = storage {
                    secure_store::keychain_list(&*storage, &*self.platform)
                } else {
                    self.platform.keychain_list()
                };
                let outcome = platform_result_to_outcome(result, |result| {
                    Outcome::KeychainListed { token, result }
                });
                (Some(outcome), None)
            }
            Effect::ClipboardClearIfToken {
                token,
                clipboard_token,
            } => {
                let (result, detail) = self.platform.clipboard_clear_if_token(&clipboard_token);
                let outcome = Outcome::ClipboardCleared { token, result }.with_system_error(
                    (result == keeva_platform::ClipboardClearResult::Failed)
                        .then_some(detail)
                        .flatten(),
                );
                (Some(outcome), None)
            }
            Effect::OpenWebAuth {
                token,
                auth_url,
                callback_scheme,
            } => {
                let Some(expected_redirect_uri) = self.core.oauth_auth_expected_redirect_uri(token)
                else {
                    return (
                        Some(Outcome::WebAuthOpened {
                            token,
                            result: Err(keeva_platform::WebAuthError::Cancelled),
                        }),
                        None,
                    );
                };
                let outcome = if let Some(target) =
                    loopback_auth::match_loopback_target(&auth_url, expected_redirect_uri)
                {
                    let locale = self.locale();
                    let result = loopback_auth::run(
                        &target,
                        &locale,
                        now_wall_ms().saturating_add(keeva_core::OAUTH_WEB_AUTH_TIMEOUT_MS),
                        || self.platform.open_url(&auth_url),
                        || self.platform.activate_window(),
                        || {
                            self.stopped.load(Ordering::Acquire)
                                || !self.core.oauth_auth_token_active(token)
                        },
                        now_wall_ms,
                    );
                    platform_result_to_outcome(result.map_err(PlatformFailure::new), |result| {
                        Outcome::WebAuthOpened { token, result }
                    })
                } else {
                    platform_result_to_outcome(
                        self.platform.open_web_auth(&auth_url, &callback_scheme),
                        |result| Outcome::WebAuthOpened { token, result },
                    )
                };
                (Some(outcome), None)
            }
            other => keeva_platform::execute_effect(&*self.platform, other),
        }
    }

    fn handle_wake(&self, now_ms: u64) {
        if self.stopped.load(Ordering::Acquire) {
            return;
        }
        let reply = self.core.report(Outcome::Woke, now_ms);
        self.submit_sync_events(reply);
        if let Some(deadline) = self.close_driver.check_timeout(
            &self.core,
            &*self.close_callbacks,
            now_ms,
            CloseStepHooks {
                on_commit: || self.commit_termination_for_close(),
                on_abort: || self.updates.abort_pending_install(self),
            },
        ) {
            self.wake.schedule(deadline);
        }
    }

    fn handle_local_ipc_event(&self, event: LocalIpcEvent) {
        if self.stopped.load(Ordering::Acquire) {
            return;
        }
        route_ipc_event(
            &self.ipc_queues,
            event,
            |conn_id, rx| {
                if let Some(weak) = self.runtime_self.get() {
                    let worker_weak = weak.clone();
                    let q_ref = Arc::clone(&self.ipc_queues);
                    let _ = thread::Builder::new()
                        .name(format!("keeva-ipc-disp-{conn_id}"))
                        .spawn(move || {
                            let mut saw_disconnect = false;
                            while let Ok(ev) = rx.recv() {
                                let Some(rt) = worker_weak.upgrade() else {
                                    break;
                                };
                                if rt.stopped.load(Ordering::Acquire) {
                                    break;
                                }
                                let is_disconnect =
                                    matches!(ev, LocalIpcEvent::Disconnected { .. });
                                let reply = rt.core.autofill_local_event(ev, now_wall_ms());
                                rt.drive_reply_events(reply);
                                if is_disconnect {
                                    saw_disconnect = true;
                                    break;
                                }
                            }
                            if !saw_disconnect {
                                q_ref
                                    .lock()
                                    .unwrap_or_else(|e| e.into_inner())
                                    .senders
                                    .remove(&conn_id);
                            }
                        });
                }
            },
            |ev| {
                let reply = self.core.autofill_local_event(ev, now_wall_ms());
                self.drive_reply_events(reply);
            },
        );
    }

    pub(crate) fn shutdown(&self) {
        if self.stopped.swap(true, Ordering::AcqRel) {
            return;
        }
        self.sync_worker.shutdown();
        self.backup_worker.shutdown();
        let reply = self.core.shutdown();
        self.drain_work(reply.effects, reply.http_tasks);
        self.ipc_queues
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .senders
            .clear();
        self.ipc.shutdown();
        self.wake.shutdown();
        self.platform.set_status_item(None);
    }
}

fn effect_token(effect: &Effect) -> Option<u64> {
    match effect {
        Effect::AtomicReplace { token, .. }
        | Effect::WriteNewFile { token, .. }
        | Effect::KeychainPut { token, .. }
        | Effect::ClipboardWrite { token, .. }
        | Effect::LocalIpcSend { token, .. }
        | Effect::OpenUrl { token, .. }
        | Effect::PerformInputSequence { token, .. } => Some(*token),
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use keeva_core::LockReason;
    use keeva_platform::{
        BiometricMethod, ClipboardClearResult, CreatedFile, FileError, FileIdentity, FileRead,
        FileSelection, ImageReadError, KeychainError, PlatformResult, SaveGrant, StatusItem,
        SystemErrorDetail, WebAuthError,
    };
    use zeroize::Zeroizing;

    #[derive(Default)]
    struct MockState {
        status_items: Vec<Option<StatusItem>>,
        activated: usize,
        termination_requested: usize,
        prompted: Vec<(String, String, keeva_core::CloseScope)>,
        committed: usize,
    }

    #[derive(Default)]
    struct MockHost {
        state: Mutex<MockState>,
    }

    impl Platform for MockHost {
        fn pick_open_file(&self, _: &[String]) -> PlatformResult<Option<FileSelection>, FileError> {
            Ok(None)
        }
        fn pick_save_file(
            &self,
            _: &str,
            _: &[String],
            _: Option<&str>,
        ) -> PlatformResult<Option<SaveGrant>, FileError> {
            Ok(None)
        }
        fn application_support_directory(&self) -> PlatformResult<String, FileError> {
            Ok("/synthetic".into())
        }
        fn create_reference(&self, _: &str) -> PlatformResult<FileSelection, FileError> {
            Err(PlatformFailure::new(FileError::InvalidReference))
        }
        fn release_reference(&self, _: &str) {}
        fn discard_handle(&self, _: &str) {}
        fn read_file(&self, _: &str, _: u64) -> PlatformResult<FileRead, FileError> {
            Err(PlatformFailure::new(FileError::NotFound))
        }
        fn atomic_replace(
            &self,
            _: &str,
            _: &[u8],
        ) -> PlatformResult<Option<FileIdentity>, FileError> {
            Err(PlatformFailure::new(FileError::NotFound))
        }
        fn write_new_file(&self, _: &str, _: &[u8]) -> PlatformResult<CreatedFile, FileError> {
            Err(PlatformFailure::new(FileError::InvalidReference))
        }
        fn discard_save_grant(&self, _: &str) {}
        fn keychain_put(
            &self,
            _: &str,
            _: &[u8],
            _: KeychainPolicy,
            _: Option<KeychainPromptKind>,
        ) -> PlatformResult<(), KeychainError> {
            Ok(())
        }
        fn keychain_get(
            &self,
            _: &str,
            _: keeva_platform::KeychainInteraction,
            _: Option<KeychainPromptKind>,
        ) -> PlatformResult<Zeroizing<Vec<u8>>, KeychainError> {
            Err(PlatformFailure::new(KeychainError::NotFound))
        }
        fn keychain_delete(&self, _: &str) -> PlatformResult<(), KeychainError> {
            Ok(())
        }
        fn keychain_list(&self) -> PlatformResult<Vec<String>, KeychainError> {
            Ok(Vec::new())
        }
        fn biometric_capability(&self) -> Option<BiometricMethod> {
            None
        }
        fn clipboard_write(&self, _: &str, _: bool) -> Option<String> {
            Some("clip-1".into())
        }
        fn clipboard_clear_if_token(
            &self,
            _: &str,
        ) -> (ClipboardClearResult, Option<SystemErrorDetail>) {
            (ClipboardClearResult::Cleared, None)
        }
        fn clipboard_read_image(
            &self,
            _: u32,
            _: u64,
        ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
            Err(PlatformFailure::new(ImageReadError::Empty))
        }
        fn capture_screen_image(
            &self,
            _: Option<u32>,
            _: bool,
            _: u32,
            _: u64,
        ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
            Err(PlatformFailure::new(ImageReadError::Unavailable))
        }
        fn pick_photo_image(
            &self,
            _: u32,
            _: u64,
        ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
            Err(PlatformFailure::new(ImageReadError::Cancelled))
        }
        fn capture_camera_image(
            &self,
            _: u32,
            _: u64,
        ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
            Err(PlatformFailure::new(ImageReadError::Unavailable))
        }
        fn set_status_item(&self, item: Option<&StatusItem>) {
            self.state.lock().unwrap().status_items.push(item.cloned());
        }
        fn activate_window(&self) {
            self.state.lock().unwrap().activated += 1;
        }
        fn hide_window(&self) {}
        fn request_application_termination(&self) {
            self.state.lock().unwrap().termination_requested += 1;
        }
        fn open_url(&self, _: &str) -> bool {
            true
        }
        fn open_web_auth(
            &self,
            _: &str,
            _: &str,
        ) -> PlatformResult<Zeroizing<String>, WebAuthError> {
            Err(PlatformFailure::new(WebAuthError::Unsupported))
        }
        fn reveal_in_file_manager(&self, _: &str) {}
    }

    impl CloseHostCallbacks for MockHost {
        fn prompt_window_close(
            &self,
            request_id: &str,
            window_id: &str,
            scope: keeva_core::CloseScope,
        ) {
            self.state.lock().unwrap().prompted.push((
                request_id.to_owned(),
                window_id.to_owned(),
                scope,
            ));
        }
        fn complete_termination(&self) {
            self.state.lock().unwrap().committed += 1;
        }
    }

    #[test]
    fn headless_status_projection_and_actions_run_without_ui() {
        let host = Arc::new(MockHost::default());
        let rt = HostRuntime::new_for_test(
            Arc::new(Core::new()),
            host.clone(),
            host.clone(),
            "zh-CN".into(),
        );
        rt.refresh_background_status();
        let item = host
            .state
            .lock()
            .unwrap()
            .status_items
            .last()
            .cloned()
            .flatten()
            .expect("background status item");
        assert_eq!(item.header, "未选择密码库");

        let gen_ref = item
            .actions
            .iter()
            .find(|a| a.id == "generator")
            .unwrap()
            .reference
            .clone();
        rt.execute_status_action(&gen_ref);
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(2);
        while host.state.lock().unwrap().activated < 1 && std::time::Instant::now() < deadline {
            thread::sleep(std::time::Duration::from_millis(5));
        }
        assert_eq!(host.state.lock().unwrap().activated, 1);

        let frames1 = Arc::new(Mutex::new(Vec::<ui_hub::UiPushFrame>::new()));
        let frames1_sink = Arc::clone(&frames1);
        rt.attach_ui(
            MAIN_WINDOW_ID.into(),
            Box::new(move |frame| {
                frames1_sink.lock().unwrap().push(frame);
                true
            }),
        );
        match frames1.lock().unwrap().first().expect("bootstrap 1") {
            ui_hub::UiPushFrame::Bootstrap { initial_intent, .. } => {
                assert_eq!(*initial_intent, Some(UiLaunchIntent::OpenGenerator));
            }
            ui_hub::UiPushFrame::Delta { .. } => panic!("expected bootstrap frame"),
        }
        let status_before_detach = host.state.lock().unwrap().status_items.len();
        rt.detach_ui(MAIN_WINDOW_ID);
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(2);
        while host.state.lock().unwrap().status_items.len() <= status_before_detach
            && std::time::Instant::now() < deadline
        {
            thread::sleep(std::time::Duration::from_millis(5));
        }

        let s_item = host
            .state
            .lock()
            .unwrap()
            .status_items
            .last()
            .cloned()
            .flatten()
            .unwrap();
        let settings_ref = s_item
            .actions
            .iter()
            .find(|a| a.id == "appSettings")
            .unwrap()
            .reference
            .clone();
        rt.execute_status_action(&settings_ref);
        assert_eq!(host.state.lock().unwrap().activated, 2);

        rt.submit_and_wait_events(Reply {
            effects: Vec::new(),
            http_tasks: Vec::new(),
            events: vec![Event::Locked(LockReason::ScreenLocked)],
        });

        let frames2 = Arc::new(Mutex::new(Vec::<ui_hub::UiPushFrame>::new()));
        let frames2_sink = Arc::clone(&frames2);
        rt.attach_ui(
            MAIN_WINDOW_ID.into(),
            Box::new(move |frame| {
                frames2_sink.lock().unwrap().push(frame);
                true
            }),
        );
        match frames2.lock().unwrap().first().expect("bootstrap 2") {
            ui_hub::UiPushFrame::Bootstrap {
                is_reattach,
                initial_intent,
                pending_notices,
                ..
            } => {
                assert!(*is_reattach);
                assert_eq!(*initial_intent, Some(UiLaunchIntent::OpenSettings));
                assert_eq!(
                    pending_notices,
                    &vec![GlobalNoticeView::Locked {
                        reason: crate::api::session_views::LockReasonView::ScreenLocked,
                    }]
                );
            }
            ui_hub::UiPushFrame::Delta { .. } => panic!("expected bootstrap frame"),
        }

        rt.shutdown();
        assert!(
            host.state
                .lock()
                .unwrap()
                .status_items
                .last()
                .unwrap()
                .is_none()
        );
    }

    #[test]
    fn status_actions_from_main_window_snapshot_execute_and_refresh_references() {
        let host = Arc::new(MockHost::default());
        let rt = HostRuntime::new_for_test(
            Arc::new(Core::new()),
            host.clone(),
            host.clone(),
            "zh-CN".into(),
        );
        let snap = rt.core.menu_snapshot(MenuContext {
            window: "main".into(),
            ..Default::default()
        });
        rt.submit_and_wait_events(snap.reply);

        let initial_item = host
            .state
            .lock()
            .unwrap()
            .status_items
            .last()
            .cloned()
            .flatten()
            .expect("main status item");
        let quit_ref = initial_item
            .actions
            .iter()
            .find(|a| a.id == "quit")
            .unwrap()
            .reference
            .clone();
        let before_refresh = host.state.lock().unwrap().status_items.len();

        rt.execute_status_action(&quit_ref);
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(2);
        while host.state.lock().unwrap().termination_requested < 1
            && std::time::Instant::now() < deadline
        {
            thread::sleep(std::time::Duration::from_millis(5));
        }
        assert_eq!(
            host.state.lock().unwrap().termination_requested,
            1,
            "quit from main-window status item must request termination"
        );

        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(2);
        while host.state.lock().unwrap().status_items.len() <= before_refresh
            && std::time::Instant::now() < deadline
        {
            thread::sleep(std::time::Duration::from_millis(5));
        }
        let refreshed_item = host
            .state
            .lock()
            .unwrap()
            .status_items
            .last()
            .cloned()
            .flatten()
            .expect("refreshed status item");
        let quit_ref_2 = refreshed_item
            .actions
            .iter()
            .find(|a| a.id == "quit")
            .unwrap()
            .reference
            .clone();
        assert!(!quit_ref_2.is_empty());
        assert_ne!(quit_ref_2, quit_ref);

        rt.execute_status_action(&quit_ref);
        thread::sleep(std::time::Duration::from_millis(30));
        assert_eq!(host.state.lock().unwrap().termination_requested, 1);

        rt.execute_status_action(&quit_ref_2);
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(2);
        while host.state.lock().unwrap().termination_requested < 2
            && std::time::Instant::now() < deadline
        {
            thread::sleep(std::time::Duration::from_millis(5));
        }
        assert_eq!(host.state.lock().unwrap().termination_requested, 2);

        let open_item = host
            .state
            .lock()
            .unwrap()
            .status_items
            .last()
            .cloned()
            .flatten()
            .expect("refreshed status item for openMain");
        let open_ref = open_item
            .actions
            .iter()
            .find(|a| a.id == "openMain")
            .unwrap()
            .reference
            .clone();
        rt.execute_status_action(&open_ref);
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(2);
        while host.state.lock().unwrap().activated < 1 && std::time::Instant::now() < deadline {
            thread::sleep(std::time::Duration::from_millis(5));
        }
        assert!(host.state.lock().unwrap().activated >= 1);

        rt.shutdown();
    }

    #[test]
    fn close_driver_coordinates_main_termination() {
        let host = Arc::new(MockHost::default());
        let rt = HostRuntime::new_for_test(
            Arc::new(Core::new()),
            host.clone(),
            host.clone(),
            "en-US".into(),
        );
        let step1 = rt.begin_close_coordination(CloseCoordinationKind::Termination);
        let CloseCoordinationStep::PromptWindow {
            request_id: r1,
            window_id: w1,
            ..
        } = step1
        else {
            panic!("expected PromptWindow");
        };
        assert_eq!(w1, "main");
        let step2 = rt.report_window_close_result(&r1, true);
        assert!(matches!(step2, CloseCoordinationStep::CommitTerminate));
        assert_eq!(host.state.lock().unwrap().committed, 1);
    }

    #[test]
    fn update_install_aborts_on_cancelled_close_and_shuts_down_before_install_when_approved() {
        use keeva_core::update::{
            ArtifactEntry, UpdateDelivery, UpdatePhase, UpdateReleaseInfo, UpdateTarget,
        };
        use keeva_platform::{InstallPackageError, InstallPackageOutcome, PackageKind};
        use std::time::Duration;

        struct OrderHost {
            inner: MockHost,
            events: Arc<Mutex<Vec<&'static str>>>,
            done_tx: Mutex<Option<mpsc::Sender<()>>>,
        }

        impl Platform for OrderHost {
            fn pick_open_file(
                &self,
                e: &[String],
            ) -> PlatformResult<Option<FileSelection>, FileError> {
                self.inner.pick_open_file(e)
            }
            fn pick_save_file(
                &self,
                s: &str,
                e: &[String],
                initial_directory: Option<&str>,
            ) -> PlatformResult<Option<SaveGrant>, FileError> {
                self.inner.pick_save_file(s, e, initial_directory)
            }
            fn application_support_directory(&self) -> PlatformResult<String, FileError> {
                self.inner.application_support_directory()
            }
            fn create_reference(&self, h: &str) -> PlatformResult<FileSelection, FileError> {
                self.inner.create_reference(h)
            }
            fn release_reference(&self, r: &str) {
                self.inner.release_reference(r);
            }
            fn discard_handle(&self, h: &str) {
                self.inner.discard_handle(h);
            }
            fn read_file(&self, r: &str, m: u64) -> PlatformResult<FileRead, FileError> {
                self.inner.read_file(r, m)
            }
            fn atomic_replace(
                &self,
                r: &str,
                b: &[u8],
            ) -> PlatformResult<Option<FileIdentity>, FileError> {
                self.inner.atomic_replace(r, b)
            }
            fn write_new_file(&self, g: &str, b: &[u8]) -> PlatformResult<CreatedFile, FileError> {
                self.inner.write_new_file(g, b)
            }
            fn discard_save_grant(&self, g: &str) {
                self.inner.discard_save_grant(g);
            }
            fn keychain_put(
                &self,
                a: &str,
                b: &[u8],
                p: KeychainPolicy,
                k: Option<KeychainPromptKind>,
            ) -> PlatformResult<(), KeychainError> {
                self.inner.keychain_put(a, b, p, k)
            }
            fn keychain_get(
                &self,
                a: &str,
                i: keeva_platform::KeychainInteraction,
                k: Option<KeychainPromptKind>,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, KeychainError> {
                self.inner.keychain_get(a, i, k)
            }
            fn keychain_delete(&self, a: &str) -> PlatformResult<(), KeychainError> {
                self.inner.keychain_delete(a)
            }
            fn keychain_list(&self) -> PlatformResult<Vec<String>, KeychainError> {
                self.inner.keychain_list()
            }
            fn biometric_capability(&self) -> Option<BiometricMethod> {
                self.inner.biometric_capability()
            }
            fn clipboard_write(&self, t: &str, c: bool) -> Option<String> {
                self.inner.clipboard_write(t, c)
            }
            fn clipboard_clear_if_token(
                &self,
                t: &str,
            ) -> (ClipboardClearResult, Option<SystemErrorDetail>) {
                self.inner.clipboard_clear_if_token(t)
            }
            fn clipboard_read_image(
                &self,
                e: u32,
                m: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.clipboard_read_image(e, m)
            }
            fn capture_screen_image(
                &self,
                d: Option<u32>,
                x: bool,
                e: u32,
                m: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.capture_screen_image(d, x, e, m)
            }
            fn pick_photo_image(
                &self,
                e: u32,
                m: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.pick_photo_image(e, m)
            }
            fn capture_camera_image(
                &self,
                e: u32,
                m: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.capture_camera_image(e, m)
            }
            fn set_status_item(&self, item: Option<&StatusItem>) {
                if item.is_none() {
                    self.events.lock().unwrap().push("shutdown_status_cleared");
                }
                self.inner.set_status_item(item);
            }
            fn activate_window(&self) {
                self.inner.activate_window();
            }
            fn hide_window(&self) {
                self.inner.hide_window();
            }
            fn request_application_termination(&self) {
                self.inner.request_application_termination();
            }
            fn open_url(&self, u: &str) -> bool {
                self.inner.open_url(u)
            }
            fn open_web_auth(
                &self,
                u: &str,
                s: &str,
            ) -> PlatformResult<Zeroizing<String>, WebAuthError> {
                self.inner.open_web_auth(u, s)
            }
            fn install_package(
                &self,
                _path: &str,
                _kind: PackageKind,
            ) -> PlatformResult<InstallPackageOutcome, InstallPackageError> {
                self.events.lock().unwrap().push("install_package");
                Ok(InstallPackageOutcome::Launched {
                    needs_termination: true,
                })
            }
            fn reveal_in_file_manager(&self, r: &str) {
                self.inner.reveal_in_file_manager(r);
            }
        }

        impl CloseHostCallbacks for OrderHost {
            fn prompt_window_close(
                &self,
                request_id: &str,
                window_id: &str,
                scope: keeva_core::CloseScope,
            ) {
                self.inner.prompt_window_close(request_id, window_id, scope);
            }
            fn complete_termination(&self) {
                self.events.lock().unwrap().push("complete_termination");
                if let Some(tx) = self.done_tx.lock().unwrap().take() {
                    let _ = tx.send(());
                }
            }
        }

        let payload = b"synthetic-installer-bytes";
        let sha = {
            use sha2::Digest as _;
            update::hex_lower(&sha2::Sha256::digest(payload))
        };
        let target = UpdateTarget::MacosArm64;
        let delivery = UpdateDelivery::InApp(target);
        let make_info = || UpdateReleaseInfo {
            version: "9.9.9".to_owned(),
            build_number: 99,
            published_at: "2026-12-26T00:00:00Z".to_owned(),
            release_url: "https://github.com/iamdennisme/keeva/releases/tag/v9.9.9".to_owned(),
            notes: "Synthetic update".to_owned(),
            artifact: Some(ArtifactEntry {
                url: format!(
                    "https://github.com/iamdennisme/keeva/releases/download/v9.9.9/{}",
                    target.expected_filename("9.9.9")
                ),
                filename: target.expected_filename("9.9.9"),
                size: payload.len() as u64,
                sha256: sha.clone(),
            }),
        };

        // 1. User cancels close prompt -> no install_package, phase reverts to ReadyToInstall.
        let dir1 = tempfile::tempdir().unwrap();
        let events1 = Arc::new(Mutex::new(Vec::new()));
        let host1 = Arc::new(OrderHost {
            inner: MockHost::default(),
            events: Arc::clone(&events1),
            done_tx: Mutex::new(None),
        });
        let rt1 = HostRuntime::new_for_test_with_update_delivery(
            Arc::new(Core::new()),
            host1.clone(),
            host1.clone(),
            "en-US".into(),
            delivery,
        );
        rt1.updates().set_updates_dir(dir1.path());
        rt1.updates().seed_ready_for_test(make_info(), payload);
        let snap = rt1.updates().install(&rt1);
        assert_eq!(snap.phase, UpdatePhase::Installing);
        let req1 = host1.inner.state.lock().unwrap().prompted[0].0.clone();
        let step_abort = rt1.report_window_close_result(&req1, false);
        assert!(matches!(step_abort, CloseCoordinationStep::AbortTerminate));
        assert_eq!(
            rt1.updates().snapshot(&rt1).phase,
            UpdatePhase::ReadyToInstall
        );
        assert!(events1.lock().unwrap().is_empty());

        // 2. User approves close -> shutdown() runs BEFORE install_package(), which runs BEFORE complete_termination().
        let dir2 = tempfile::tempdir().unwrap();
        let events2 = Arc::new(Mutex::new(Vec::new()));
        let (done_tx, done_rx) = mpsc::channel();
        let host2 = Arc::new(OrderHost {
            inner: MockHost::default(),
            events: Arc::clone(&events2),
            done_tx: Mutex::new(Some(done_tx)),
        });
        let rt2 = HostRuntime::new_for_test_with_update_delivery(
            Arc::new(Core::new()),
            host2.clone(),
            host2.clone(),
            "en-US".into(),
            delivery,
        );
        rt2.updates().set_updates_dir(dir2.path());
        rt2.updates().seed_ready_for_test(make_info(), payload);
        let _ = rt2.updates().install(&rt2);
        let req2 = host2.inner.state.lock().unwrap().prompted[0].0.clone();
        let step_commit = rt2.report_window_close_result(&req2, true);
        assert!(matches!(
            step_commit,
            CloseCoordinationStep::CommitTerminate
        ));
        done_rx
            .recv_timeout(Duration::from_secs(5))
            .expect("install thread must complete termination");
        let events = events2.lock().unwrap();
        let last_shutdown = events
            .iter()
            .rposition(|&e| e == "shutdown_status_cleared")
            .expect("shutdown must clear status item");
        let install_idx = events
            .iter()
            .position(|&e| e == "install_package")
            .expect("install_package must run");
        let terminate_idx = events
            .iter()
            .position(|&e| e == "complete_termination")
            .expect("complete_termination must run");
        assert!(
            last_shutdown < install_idx && install_idx < terminate_idx,
            "{events:?}"
        );

        // 3. Denying a Window close with queued update termination aborts pending_install.
        let dir3 = tempfile::tempdir().unwrap();
        let events3 = Arc::new(Mutex::new(Vec::new()));
        let host3 = Arc::new(OrderHost {
            inner: MockHost::default(),
            events: Arc::clone(&events3),
            done_tx: Mutex::new(None),
        });
        let rt3 = HostRuntime::new_for_test_with_update_delivery(
            Arc::new(Core::new()),
            host3.clone(),
            host3.clone(),
            "en-US".into(),
            delivery,
        );
        rt3.updates().set_updates_dir(dir3.path());
        rt3.updates().seed_ready_for_test(make_info(), payload);
        let win_step = rt3.begin_close_coordination(CloseCoordinationKind::Window);
        let CloseCoordinationStep::PromptWindow {
            request_id: win_req,
            ..
        } = win_step
        else {
            panic!("expected window close prompt");
        };
        assert_eq!(rt3.updates().install(&rt3).phase, UpdatePhase::Installing);
        let denied = rt3.report_window_close_result(&win_req, false);
        assert!(matches!(denied, CloseCoordinationStep::NoOp));
        assert_eq!(
            rt3.updates().snapshot(&rt3).phase,
            UpdatePhase::ReadyToInstall
        );
        assert!(events3.lock().unwrap().is_empty());

        // 4. Tampering the package after install() fails with ChecksumMismatch before shutdown().
        let dir4 = tempfile::tempdir().unwrap();
        let events4 = Arc::new(Mutex::new(Vec::new()));
        let host4 = Arc::new(OrderHost {
            inner: MockHost::default(),
            events: Arc::clone(&events4),
            done_tx: Mutex::new(None),
        });
        let rt4 = HostRuntime::new_for_test_with_update_delivery(
            Arc::new(Core::new()),
            host4.clone(),
            host4.clone(),
            "en-US".into(),
            delivery,
        );
        rt4.updates().set_updates_dir(dir4.path());
        let info4 = make_info();
        let filename4 = info4.artifact.as_ref().unwrap().filename.clone();
        rt4.updates().seed_ready_for_test(info4, payload);
        let _ = rt4.updates().install(&rt4);
        std::fs::write(
            dir4.path().join("updates").join(&filename4),
            b"tampered-after-verify",
        )
        .unwrap();
        let req4 = host4.inner.state.lock().unwrap().prompted[0].0.clone();
        let _ = rt4.report_window_close_result(&req4, true);
        let snap4 = rt4.updates().snapshot(&rt4);
        assert_eq!(snap4.phase, UpdatePhase::Error);
        assert_eq!(
            snap4.error,
            Some(keeva_core::update::UpdateErrorKind::ChecksumMismatch)
        );
        assert!(events4.lock().unwrap().is_empty());

        // 5. install() from Available phase is a no-op.
        let dir5 = tempfile::tempdir().unwrap();
        let host5 = Arc::new(OrderHost {
            inner: MockHost::default(),
            events: Arc::new(Mutex::new(Vec::new())),
            done_tx: Mutex::new(None),
        });
        let rt5 = HostRuntime::new_for_test_with_update_delivery(
            Arc::new(Core::new()),
            host5.clone(),
            host5.clone(),
            "en-US".into(),
            delivery,
        );
        rt5.updates().set_updates_dir(dir5.path());
        rt5.updates().seed_available_for_test(make_info());
        assert_eq!(rt5.updates().install(&rt5).phase, UpdatePhase::Available);
        assert!(host5.inner.state.lock().unwrap().prompted.is_empty());
    }

    #[test]
    fn release_page_update_opens_release_url_without_downloading() {
        use keeva_core::update::{UpdateDelivery, UpdateErrorKind, UpdatePhase, UpdateReleaseInfo};
        use keeva_platform::{InstallPackageError, InstallPackageOutcome, PackageKind};
        use std::sync::atomic::AtomicBool;

        struct ReleasePageHost {
            inner: MockHost,
            opened_urls: Mutex<Vec<String>>,
            open_ok: AtomicBool,
            install_calls: Mutex<usize>,
        }

        impl Platform for ReleasePageHost {
            fn pick_open_file(
                &self,
                e: &[String],
            ) -> PlatformResult<Option<FileSelection>, FileError> {
                self.inner.pick_open_file(e)
            }
            fn pick_save_file(
                &self,
                s: &str,
                e: &[String],
                initial_directory: Option<&str>,
            ) -> PlatformResult<Option<SaveGrant>, FileError> {
                self.inner.pick_save_file(s, e, initial_directory)
            }
            fn application_support_directory(&self) -> PlatformResult<String, FileError> {
                self.inner.application_support_directory()
            }
            fn create_reference(&self, h: &str) -> PlatformResult<FileSelection, FileError> {
                self.inner.create_reference(h)
            }
            fn release_reference(&self, r: &str) {
                self.inner.release_reference(r);
            }
            fn discard_handle(&self, h: &str) {
                self.inner.discard_handle(h);
            }
            fn read_file(&self, r: &str, m: u64) -> PlatformResult<FileRead, FileError> {
                self.inner.read_file(r, m)
            }
            fn atomic_replace(
                &self,
                r: &str,
                b: &[u8],
            ) -> PlatformResult<Option<FileIdentity>, FileError> {
                self.inner.atomic_replace(r, b)
            }
            fn write_new_file(&self, g: &str, b: &[u8]) -> PlatformResult<CreatedFile, FileError> {
                self.inner.write_new_file(g, b)
            }
            fn discard_save_grant(&self, g: &str) {
                self.inner.discard_save_grant(g);
            }
            fn keychain_put(
                &self,
                a: &str,
                b: &[u8],
                p: KeychainPolicy,
                k: Option<KeychainPromptKind>,
            ) -> PlatformResult<(), KeychainError> {
                self.inner.keychain_put(a, b, p, k)
            }
            fn keychain_get(
                &self,
                a: &str,
                i: keeva_platform::KeychainInteraction,
                k: Option<KeychainPromptKind>,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, KeychainError> {
                self.inner.keychain_get(a, i, k)
            }
            fn keychain_delete(&self, a: &str) -> PlatformResult<(), KeychainError> {
                self.inner.keychain_delete(a)
            }
            fn keychain_list(&self) -> PlatformResult<Vec<String>, KeychainError> {
                self.inner.keychain_list()
            }
            fn biometric_capability(&self) -> Option<BiometricMethod> {
                self.inner.biometric_capability()
            }
            fn clipboard_write(&self, t: &str, c: bool) -> Option<String> {
                self.inner.clipboard_write(t, c)
            }
            fn clipboard_clear_if_token(
                &self,
                t: &str,
            ) -> (ClipboardClearResult, Option<SystemErrorDetail>) {
                self.inner.clipboard_clear_if_token(t)
            }
            fn clipboard_read_image(
                &self,
                e: u32,
                m: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.clipboard_read_image(e, m)
            }
            fn capture_screen_image(
                &self,
                d: Option<u32>,
                x: bool,
                e: u32,
                m: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.capture_screen_image(d, x, e, m)
            }
            fn pick_photo_image(
                &self,
                e: u32,
                m: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.pick_photo_image(e, m)
            }
            fn capture_camera_image(
                &self,
                e: u32,
                m: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.capture_camera_image(e, m)
            }
            fn set_status_item(&self, item: Option<&StatusItem>) {
                self.inner.set_status_item(item);
            }
            fn activate_window(&self) {
                self.inner.activate_window();
            }
            fn hide_window(&self) {
                self.inner.hide_window();
            }
            fn request_application_termination(&self) {
                self.inner.request_application_termination();
            }
            fn open_url(&self, u: &str) -> bool {
                self.opened_urls.lock().unwrap().push(u.to_owned());
                self.open_ok.load(Ordering::Acquire)
            }
            fn open_web_auth(
                &self,
                u: &str,
                s: &str,
            ) -> PlatformResult<Zeroizing<String>, WebAuthError> {
                self.inner.open_web_auth(u, s)
            }
            fn install_package(
                &self,
                _path: &str,
                _kind: PackageKind,
            ) -> PlatformResult<InstallPackageOutcome, InstallPackageError> {
                *self.install_calls.lock().unwrap() += 1;
                Err(keeva_platform::PlatformFailure::new(
                    InstallPackageError::Unsupported,
                ))
            }
            fn reveal_in_file_manager(&self, r: &str) {
                self.inner.reveal_in_file_manager(r);
            }
        }

        impl CloseHostCallbacks for ReleasePageHost {
            fn prompt_window_close(
                &self,
                request_id: &str,
                window_id: &str,
                scope: keeva_core::CloseScope,
            ) {
                self.inner.prompt_window_close(request_id, window_id, scope);
            }
            fn complete_termination(&self) {
                self.inner.complete_termination();
            }
        }

        let release_url = "https://github.com/iamdennisme/keeva/releases/tag/v9.9.9";
        let host = Arc::new(ReleasePageHost {
            inner: MockHost::default(),
            opened_urls: Mutex::new(Vec::new()),
            open_ok: AtomicBool::new(true),
            install_calls: Mutex::new(0),
        });
        let rt = HostRuntime::new_for_test_with_update_delivery(
            Arc::new(Core::new()),
            host.clone(),
            host.clone(),
            "zh-CN".into(),
            UpdateDelivery::ReleasePage,
        );
        rt.updates().seed_available_for_test(UpdateReleaseInfo {
            version: "9.9.9".to_owned(),
            build_number: 99,
            published_at: "2026-12-26T00:00:00Z".to_owned(),
            release_url: release_url.to_owned(),
            notes: "Synthetic release".to_owned(),
            artifact: None,
        });

        let opened = rt.updates().download(&rt);
        assert_eq!(opened.phase, UpdatePhase::FallbackOpened);
        assert_eq!(opened.fallback_hint, None);
        assert_eq!(opened.total_bytes, 0);
        assert_eq!(*host.opened_urls.lock().unwrap(), vec![release_url]);
        assert_eq!(*host.install_calls.lock().unwrap(), 0);

        // install() from FallbackOpened is a no-op.
        let noop = rt.updates().install(&rt);
        assert_eq!(noop.phase, UpdatePhase::FallbackOpened);
        assert_eq!(host.opened_urls.lock().unwrap().len(), 1);

        // Failure opening URL reports InstallFailed, and install() retries open_url.
        host.open_ok.store(false, Ordering::Release);
        let failed = rt.updates().download(&rt);
        assert_eq!(failed.phase, UpdatePhase::Error);
        assert_eq!(failed.error, Some(UpdateErrorKind::InstallFailed));
        assert_eq!(host.opened_urls.lock().unwrap().len(), 2);

        host.open_ok.store(true, Ordering::Release);
        let retried = rt.updates().install(&rt);
        assert_eq!(retried.phase, UpdatePhase::FallbackOpened);
        assert_eq!(retried.fallback_hint, None);
        assert_eq!(host.opened_urls.lock().unwrap().len(), 3);
        assert_eq!(*host.install_calls.lock().unwrap(), 0);
    }

    #[test]
    fn report_system_event_returns_without_blocking_on_biometric_capability() {
        use std::time::Duration;

        struct BlockingBioHost {
            inner: MockHost,
            started_tx: Mutex<Option<mpsc::Sender<()>>>,
            gate_rx: Mutex<mpsc::Receiver<()>>,
            done_tx: Mutex<Option<mpsc::Sender<()>>>,
        }

        impl Platform for BlockingBioHost {
            fn pick_open_file(
                &self,
                exts: &[String],
            ) -> PlatformResult<Option<FileSelection>, FileError> {
                self.inner.pick_open_file(exts)
            }
            fn pick_save_file(
                &self,
                name: &str,
                exts: &[String],
                dir: Option<&str>,
            ) -> PlatformResult<Option<SaveGrant>, FileError> {
                self.inner.pick_save_file(name, exts, dir)
            }
            fn application_support_directory(&self) -> PlatformResult<String, FileError> {
                self.inner.application_support_directory()
            }
            fn create_reference(&self, p: &str) -> PlatformResult<FileSelection, FileError> {
                self.inner.create_reference(p)
            }
            fn release_reference(&self, r: &str) {
                self.inner.release_reference(r)
            }
            fn discard_handle(&self, h: &str) {
                self.inner.discard_handle(h)
            }
            fn read_file(&self, r: &str, m: u64) -> PlatformResult<FileRead, FileError> {
                self.inner.read_file(r, m)
            }
            fn atomic_replace(
                &self,
                r: &str,
                b: &[u8],
            ) -> PlatformResult<Option<FileIdentity>, FileError> {
                self.inner.atomic_replace(r, b)
            }
            fn write_new_file(&self, g: &str, b: &[u8]) -> PlatformResult<CreatedFile, FileError> {
                self.inner.write_new_file(g, b)
            }
            fn discard_save_grant(&self, g: &str) {
                self.inner.discard_save_grant(g)
            }
            fn keychain_put(
                &self,
                a: &str,
                b: &[u8],
                p: KeychainPolicy,
                k: Option<KeychainPromptKind>,
            ) -> PlatformResult<(), KeychainError> {
                self.inner.keychain_put(a, b, p, k)
            }
            fn keychain_get(
                &self,
                a: &str,
                i: keeva_platform::KeychainInteraction,
                k: Option<KeychainPromptKind>,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, KeychainError> {
                self.inner.keychain_get(a, i, k)
            }
            fn keychain_delete(&self, a: &str) -> PlatformResult<(), KeychainError> {
                self.inner.keychain_delete(a)
            }
            fn keychain_list(&self) -> PlatformResult<Vec<String>, KeychainError> {
                self.inner.keychain_list()
            }
            fn biometric_capability(&self) -> Option<BiometricMethod> {
                if let Some(tx) = self.started_tx.lock().unwrap().take() {
                    let _ = tx.send(());
                }
                let _ = self
                    .gate_rx
                    .lock()
                    .unwrap()
                    .recv_timeout(Duration::from_secs(5));
                if let Some(tx) = self.done_tx.lock().unwrap().take() {
                    let _ = tx.send(());
                }
                None
            }
            fn clipboard_write(&self, t: &str, c: bool) -> Option<String> {
                self.inner.clipboard_write(t, c)
            }
            fn clipboard_clear_if_token(
                &self,
                t: &str,
            ) -> (ClipboardClearResult, Option<SystemErrorDetail>) {
                self.inner.clipboard_clear_if_token(t)
            }
            fn clipboard_read_image(
                &self,
                e: u32,
                b: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.clipboard_read_image(e, b)
            }
            fn capture_screen_image(
                &self,
                d: Option<u32>,
                i: bool,
                e: u32,
                b: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.capture_screen_image(d, i, e, b)
            }
            fn pick_photo_image(
                &self,
                e: u32,
                b: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.pick_photo_image(e, b)
            }
            fn capture_camera_image(
                &self,
                e: u32,
                b: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.capture_camera_image(e, b)
            }
            fn set_status_item(&self, item: Option<&StatusItem>) {
                self.inner.set_status_item(item)
            }
            fn activate_window(&self) {
                self.inner.activate_window()
            }
            fn hide_window(&self) {
                self.inner.hide_window()
            }
            fn request_application_termination(&self) {
                self.inner.request_application_termination()
            }
            fn open_url(&self, u: &str) -> bool {
                self.inner.open_url(u)
            }
            fn open_web_auth(
                &self,
                a: &str,
                c: &str,
            ) -> PlatformResult<Zeroizing<String>, WebAuthError> {
                self.inner.open_web_auth(a, c)
            }
            fn reveal_in_file_manager(&self, p: &str) {
                self.inner.reveal_in_file_manager(p)
            }
        }

        let (started_tx, started_rx) = mpsc::channel();
        let (gate_tx, gate_rx) = mpsc::channel();
        let (done_tx, done_rx) = mpsc::channel();
        let host = Arc::new(BlockingBioHost {
            inner: MockHost::default(),
            started_tx: Mutex::new(Some(started_tx)),
            gate_rx: Mutex::new(gate_rx),
            done_tx: Mutex::new(Some(done_tx)),
        });
        let close = Arc::new(MockHost::default());
        let rt = HostRuntime::new_for_test(Arc::new(Core::new()), host, close, "zh-CN".into());
        let _ = rt
            .core()
            .start(Arc::new(keeva_platform::MemoryAppStorage::new()));
        rt.report_system_event(SystemEvent::AppActivated);
        started_rx
            .recv_timeout(Duration::from_secs(2))
            .expect("biometric_capability should start on background worker");
        gate_tx.send(()).unwrap();
        done_rx
            .recv_timeout(Duration::from_secs(2))
            .expect("biometric_capability should complete after gate opens");
    }

    #[test]
    fn parse_biometric_capability_maps_all_supported_variants_and_other() {
        assert_eq!(
            parse_biometric_capability("touchId"),
            Some(BiometricMethod::TouchId)
        );
        assert_eq!(
            parse_biometric_capability("faceId"),
            Some(BiometricMethod::FaceId)
        );
        assert_eq!(
            parse_biometric_capability("fingerprint"),
            Some(BiometricMethod::Fingerprint)
        );
        assert_eq!(
            parse_biometric_capability("device"),
            Some(BiometricMethod::Device)
        );
        assert_eq!(
            parse_biometric_capability("other"),
            Some(BiometricMethod::Device)
        );
        assert_eq!(
            parse_biometric_capability("windowsHello"),
            Some(BiometricMethod::WindowsHello)
        );
        assert_eq!(parse_biometric_capability("unavailable"), None);
        assert_eq!(parse_biometric_capability(""), None);
    }

    #[test]
    fn credential_key_file_pick_and_generate_return_selection_events_via_submit_and_wait() {
        use keepass::{
            Database, DatabaseKey,
            config::{DatabaseVersion, KdfConfig},
        };
        use keeva_core::AccessIntent;
        use std::collections::HashMap;

        struct CredentialKeyHost {
            inner: MockHost,
            files: Mutex<HashMap<String, (Vec<u8>, FileIdentity)>>,
            grants: Mutex<HashMap<String, (String, FileIdentity)>>,
        }

        impl Platform for CredentialKeyHost {
            fn pick_open_file(
                &self,
                _: &[String],
            ) -> PlatformResult<Option<FileSelection>, FileError> {
                Ok(Some(FileSelection {
                    reference: "existing-key-ref".into(),
                    display_name: Some("existing.keyx".into()),
                    directory: None,
                    writable: Some(true),
                }))
            }
            fn pick_save_file(
                &self,
                suggested_name: &str,
                _: &[String],
                _: Option<&str>,
            ) -> PlatformResult<Option<SaveGrant>, FileError> {
                let id = FileIdentity {
                    scope: "dev".into(),
                    value: "generated-key-ino".into(),
                };
                self.grants
                    .lock()
                    .unwrap()
                    .insert("save-grant-1".into(), (suggested_name.to_owned(), id));
                Ok(Some(SaveGrant {
                    token: "save-grant-1".into(),
                    display_name: Some(suggested_name.to_owned()),
                    directory: None,
                    destination_identity: None,
                }))
            }
            fn application_support_directory(&self) -> PlatformResult<String, FileError> {
                self.inner.application_support_directory()
            }
            fn create_reference(&self, p: &str) -> PlatformResult<FileSelection, FileError> {
                self.inner.create_reference(p)
            }
            fn release_reference(&self, r: &str) {
                self.inner.release_reference(r)
            }
            fn discard_handle(&self, h: &str) {
                self.inner.discard_handle(h)
            }
            fn read_file(&self, reference: &str, _: u64) -> PlatformResult<FileRead, FileError> {
                let guard = self.files.lock().unwrap();
                let (bytes, identity) = guard
                    .get(reference)
                    .ok_or_else(|| PlatformFailure::new(FileError::NotFound))?;
                Ok(FileRead {
                    bytes: Zeroizing::new(bytes.clone()),
                    identity: Some(identity.clone()),
                    writable: Some(true),
                })
            }
            fn atomic_replace(
                &self,
                r: &str,
                b: &[u8],
            ) -> PlatformResult<Option<FileIdentity>, FileError> {
                self.inner.atomic_replace(r, b)
            }
            fn write_new_file(
                &self,
                grant: &str,
                bytes: &[u8],
            ) -> PlatformResult<CreatedFile, FileError> {
                let (name, identity) = self
                    .grants
                    .lock()
                    .unwrap()
                    .remove(grant)
                    .ok_or_else(|| PlatformFailure::new(FileError::NotFound))?;
                let reference = "generated-key-ref".to_owned();
                self.files
                    .lock()
                    .unwrap()
                    .insert(reference.clone(), (bytes.to_vec(), identity.clone()));
                Ok(CreatedFile {
                    reference,
                    display_name: Some(name),
                    directory: None,
                    identity: Some(identity),
                })
            }
            fn discard_save_grant(&self, g: &str) {
                self.grants.lock().unwrap().remove(g);
            }
            fn keychain_put(
                &self,
                a: &str,
                b: &[u8],
                p: KeychainPolicy,
                k: Option<KeychainPromptKind>,
            ) -> PlatformResult<(), KeychainError> {
                self.inner.keychain_put(a, b, p, k)
            }
            fn keychain_get(
                &self,
                a: &str,
                i: keeva_platform::KeychainInteraction,
                k: Option<KeychainPromptKind>,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, KeychainError> {
                self.inner.keychain_get(a, i, k)
            }
            fn keychain_delete(&self, a: &str) -> PlatformResult<(), KeychainError> {
                self.inner.keychain_delete(a)
            }
            fn keychain_list(&self) -> PlatformResult<Vec<String>, KeychainError> {
                self.inner.keychain_list()
            }
            fn biometric_capability(&self) -> Option<BiometricMethod> {
                self.inner.biometric_capability()
            }
            fn clipboard_write(&self, t: &str, c: bool) -> Option<String> {
                self.inner.clipboard_write(t, c)
            }
            fn clipboard_clear_if_token(
                &self,
                t: &str,
            ) -> (ClipboardClearResult, Option<SystemErrorDetail>) {
                self.inner.clipboard_clear_if_token(t)
            }
            fn clipboard_read_image(
                &self,
                e: u32,
                b: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.clipboard_read_image(e, b)
            }
            fn capture_screen_image(
                &self,
                d: Option<u32>,
                i: bool,
                e: u32,
                b: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.capture_screen_image(d, i, e, b)
            }
            fn pick_photo_image(
                &self,
                e: u32,
                b: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.pick_photo_image(e, b)
            }
            fn capture_camera_image(
                &self,
                e: u32,
                b: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.capture_camera_image(e, b)
            }
            fn set_status_item(&self, item: Option<&StatusItem>) {
                self.inner.set_status_item(item)
            }
            fn activate_window(&self) {
                self.inner.activate_window()
            }
            fn hide_window(&self) {
                self.inner.hide_window()
            }
            fn request_application_termination(&self) {
                self.inner.request_application_termination()
            }
            fn open_url(&self, u: &str) -> bool {
                self.inner.open_url(u)
            }
            fn open_web_auth(
                &self,
                a: &str,
                c: &str,
            ) -> PlatformResult<Zeroizing<String>, WebAuthError> {
                self.inner.open_web_auth(a, c)
            }
            fn reveal_in_file_manager(&self, p: &str) {
                self.inner.reveal_in_file_manager(p)
            }
        }

        let mut db = Database::new();
        db.config.version = DatabaseVersion::KDB4(0);
        db.config.kdf_config = KdfConfig::Aes { rounds: 10 };
        db.meta.database_name = Some("SyntheticVault".into());
        let mut vault_bytes = Vec::new();
        db.save(
            &mut vault_bytes,
            DatabaseKey::new().with_password("synthetic-pw"),
        )
        .unwrap();

        let mut files = HashMap::new();
        files.insert(
            "vault-ref".into(),
            (
                vault_bytes,
                FileIdentity {
                    scope: "dev".into(),
                    value: "vault-ino".into(),
                },
            ),
        );
        files.insert(
            "existing-key-ref".into(),
            (
                vec![0x42; 32],
                FileIdentity {
                    scope: "dev".into(),
                    value: "existing-key-ino".into(),
                },
            ),
        );

        let host = Arc::new(CredentialKeyHost {
            inner: MockHost::default(),
            files: Mutex::new(files),
            grants: Mutex::new(HashMap::new()),
        });
        let close = Arc::new(MockHost::default());
        let core = Arc::new(Core::new());
        let rt = HostRuntime::new_for_test(Arc::clone(&core), host, close, "zh-CN".into());

        let dir = tempfile::tempdir().unwrap();
        core.start(Arc::new(crate::app_storage::FsAppStorage::new(
            dir.path().to_owned(),
        )));

        // Override open-file selection to point at the synthetic vault reference.
        let pick_vault = core.submit_access_at(AccessIntent::OpenFile, 1);
        let pick_token = match pick_vault.effects.as_slice() {
            [Effect::PickOpenFile { token, .. }] => *token,
            other => panic!("unexpected pick effects: {other:?}"),
        };
        let inspect_reply = core.report(
            Outcome::OpenFilePicked {
                token: pick_token,
                result: Ok(Some(FileSelection {
                    reference: "vault-ref".into(),
                    display_name: Some("SyntheticVault.kdbx".into()),
                    directory: None,
                    writable: Some(true),
                })),
            },
            2,
        );
        rt.submit_and_wait_events(inspect_reply);

        let vault_id = core.access_view().target.expect("selected target").id;
        let unlock_reply = core.submit_access_at(
            AccessIntent::UnlockWithPassword {
                id: vault_id,
                secret: Zeroizing::new("synthetic-pw".into()),
            },
            3,
        );
        rt.submit_and_wait_events(unlock_reply);

        let session = core.workspace_start(1).unwrap().session;

        let pick_events =
            rt.submit_and_wait_events(core.pick_credential_key_file(&session).unwrap());
        assert!(
            pick_events.iter().any(|event| matches!(
                event,
                keeva_core::Event::Save(keeva_core::save::Event::CredentialKeyFilePicked(selection))
                    if selection.reference > 0
                        && selection.display_name.as_deref() == Some("existing.keyx")
            )),
            "expected CredentialKeyFilePicked for existing.keyx"
        );

        let gen_events =
            rt.submit_and_wait_events(core.generate_credential_key_file(&session).unwrap());
        assert!(
            gen_events.iter().any(|event| matches!(
                event,
                keeva_core::Event::Save(keeva_core::save::Event::CredentialKeyFilePicked(selection))
                    if selection.reference > 0
                        && selection.display_name.as_deref() == Some("SyntheticVault.keyx")
            )),
            "expected CredentialKeyFilePicked for SyntheticVault.keyx"
        );
    }

    #[test]
    fn decide_draft_attachment_replace_awaits_read_file_via_submit_and_wait() {
        use keepass::{
            Database, DatabaseKey,
            config::{DatabaseVersion, KdfConfig},
            db::{Value, fields},
        };
        use keeva_core::{
            AccessIntent,
            draft::{AttachmentPickerStatus, AttachmentState, Target},
        };
        use std::collections::HashMap;

        struct AttachmentReplaceHost {
            inner: MockHost,
            files: Mutex<HashMap<String, (Vec<u8>, FileIdentity)>>,
        }

        impl Platform for AttachmentReplaceHost {
            fn pick_open_file(
                &self,
                _: &[String],
            ) -> PlatformResult<Option<FileSelection>, FileError> {
                Ok(Some(FileSelection {
                    reference: "replacement-ref".into(),
                    display_name: Some("same.bin".into()),
                    directory: None,
                    writable: Some(true),
                }))
            }
            fn pick_save_file(
                &self,
                n: &str,
                e: &[String],
                d: Option<&str>,
            ) -> PlatformResult<Option<SaveGrant>, FileError> {
                self.inner.pick_save_file(n, e, d)
            }
            fn application_support_directory(&self) -> PlatformResult<String, FileError> {
                self.inner.application_support_directory()
            }
            fn create_reference(&self, p: &str) -> PlatformResult<FileSelection, FileError> {
                self.inner.create_reference(p)
            }
            fn release_reference(&self, r: &str) {
                self.inner.release_reference(r)
            }
            fn discard_handle(&self, h: &str) {
                self.inner.discard_handle(h)
            }
            fn read_file(&self, reference: &str, _: u64) -> PlatformResult<FileRead, FileError> {
                let guard = self.files.lock().unwrap();
                let (bytes, identity) = guard
                    .get(reference)
                    .ok_or_else(|| PlatformFailure::new(FileError::NotFound))?;
                Ok(FileRead {
                    bytes: Zeroizing::new(bytes.clone()),
                    identity: Some(identity.clone()),
                    writable: Some(true),
                })
            }
            fn atomic_replace(
                &self,
                r: &str,
                b: &[u8],
            ) -> PlatformResult<Option<FileIdentity>, FileError> {
                self.inner.atomic_replace(r, b)
            }
            fn write_new_file(&self, g: &str, b: &[u8]) -> PlatformResult<CreatedFile, FileError> {
                self.inner.write_new_file(g, b)
            }
            fn discard_save_grant(&self, g: &str) {
                self.inner.discard_save_grant(g)
            }
            fn keychain_put(
                &self,
                a: &str,
                b: &[u8],
                p: KeychainPolicy,
                k: Option<KeychainPromptKind>,
            ) -> PlatformResult<(), KeychainError> {
                self.inner.keychain_put(a, b, p, k)
            }
            fn keychain_get(
                &self,
                a: &str,
                i: keeva_platform::KeychainInteraction,
                k: Option<KeychainPromptKind>,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, KeychainError> {
                self.inner.keychain_get(a, i, k)
            }
            fn keychain_delete(&self, a: &str) -> PlatformResult<(), KeychainError> {
                self.inner.keychain_delete(a)
            }
            fn keychain_list(&self) -> PlatformResult<Vec<String>, KeychainError> {
                self.inner.keychain_list()
            }
            fn biometric_capability(&self) -> Option<BiometricMethod> {
                self.inner.biometric_capability()
            }
            fn clipboard_write(&self, t: &str, c: bool) -> Option<String> {
                self.inner.clipboard_write(t, c)
            }
            fn clipboard_clear_if_token(
                &self,
                t: &str,
            ) -> (ClipboardClearResult, Option<SystemErrorDetail>) {
                self.inner.clipboard_clear_if_token(t)
            }
            fn clipboard_read_image(
                &self,
                e: u32,
                b: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.clipboard_read_image(e, b)
            }
            fn capture_screen_image(
                &self,
                d: Option<u32>,
                i: bool,
                e: u32,
                b: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.capture_screen_image(d, i, e, b)
            }
            fn pick_photo_image(
                &self,
                e: u32,
                b: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.pick_photo_image(e, b)
            }
            fn capture_camera_image(
                &self,
                e: u32,
                b: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.capture_camera_image(e, b)
            }
            fn set_status_item(&self, item: Option<&StatusItem>) {
                self.inner.set_status_item(item)
            }
            fn activate_window(&self) {
                self.inner.activate_window()
            }
            fn hide_window(&self) {
                self.inner.hide_window()
            }
            fn request_application_termination(&self) {
                self.inner.request_application_termination()
            }
            fn open_url(&self, u: &str) -> bool {
                self.inner.open_url(u)
            }
            fn open_web_auth(
                &self,
                a: &str,
                c: &str,
            ) -> PlatformResult<Zeroizing<String>, WebAuthError> {
                self.inner.open_web_auth(a, c)
            }
            fn reveal_in_file_manager(&self, p: &str) {
                self.inner.reveal_in_file_manager(p)
            }
        }

        let mut db = Database::new();
        db.config.version = DatabaseVersion::KDB4(0);
        db.config.kdf_config = KdfConfig::Aes { rounds: 10 };
        db.meta.database_name = Some("SyntheticVault".into());
        let entry_uuid = {
            let mut root = db.root_mut();
            let mut entry = root.add_entry();
            entry.set_unprotected(fields::TITLE, "Synthetic Entry");
            entry.add_attachment("same.bin", Value::unprotected(vec![1, 2, 3]));
            entry.id().uuid()
        };
        let mut vault_bytes = Vec::new();
        db.save(
            &mut vault_bytes,
            DatabaseKey::new().with_password("synthetic-pw"),
        )
        .unwrap();

        let mut files = HashMap::new();
        files.insert(
            "vault-ref".into(),
            (
                vault_bytes,
                FileIdentity {
                    scope: "dev".into(),
                    value: "vault-ino".into(),
                },
            ),
        );
        files.insert(
            "replacement-ref".into(),
            (
                vec![9, 8, 7, 6],
                FileIdentity {
                    scope: "dev".into(),
                    value: "replacement-ino".into(),
                },
            ),
        );

        let host = Arc::new(AttachmentReplaceHost {
            inner: MockHost::default(),
            files: Mutex::new(files),
        });
        let close = Arc::new(MockHost::default());
        let core = Arc::new(Core::new());
        let rt = HostRuntime::new_for_test(Arc::clone(&core), host, close, "zh-CN".into());

        let dir = tempfile::tempdir().unwrap();
        core.start(Arc::new(crate::app_storage::FsAppStorage::new(
            dir.path().to_owned(),
        )));

        let pick_vault = core.submit_access_at(AccessIntent::OpenFile, 1);
        let pick_token = match pick_vault.effects.as_slice() {
            [Effect::PickOpenFile { token, .. }] => *token,
            other => panic!("unexpected pick effects: {other:?}"),
        };
        let inspect_reply = core.report(
            Outcome::OpenFilePicked {
                token: pick_token,
                result: Ok(Some(FileSelection {
                    reference: "vault-ref".into(),
                    display_name: Some("SyntheticVault.kdbx".into()),
                    directory: None,
                    writable: Some(true),
                })),
            },
            2,
        );
        rt.submit_and_wait_events(inspect_reply);

        let vault_id = core.access_view().target.expect("selected target").id;
        let unlock_reply = core.submit_access_at(
            AccessIntent::UnlockWithPassword {
                id: vault_id,
                secret: Zeroizing::new("synthetic-pw".into()),
            },
            3,
        );
        rt.submit_and_wait_events(unlock_reply);

        let session = core.workspace_start(1).unwrap().session;
        let draft = core
            .begin_draft(
                &session,
                Target::Existing(format!("{session}/{entry_uuid}")),
            )
            .unwrap();

        let pick_events = rt.submit_and_wait_events(
            core.pick_draft_attachment(&session, &draft.revision, 1)
                .unwrap(),
        );
        let confirm_token = pick_events
            .into_iter()
            .find_map(|event| match event {
                Event::AttachmentPicker(AttachmentPickerStatus::ConfirmReplacement {
                    token,
                    name,
                }) => {
                    assert_eq!(name.as_str(), "same.bin");
                    Some(token)
                }
                _ => None,
            })
            .expect("expected ConfirmReplacement event for duplicate attachment");

        let decide_events =
            rt.submit_and_wait_events(core.decide_draft_attachment(confirm_token, true));
        assert!(
            decide_events.iter().any(|event| matches!(
                event,
                Event::AttachmentPicker(AttachmentPickerStatus::Accepted(view))
                    if view.form.attachments.iter().any(|a| {
                        a.name.as_str() == "same.bin"
                            && a.size == 4
                            && a.state == AttachmentState::Replacement
                    })
            )),
            "expected Accepted attachment replacement event after awaiting ReadFile"
        );
    }

    #[test]
    fn detach_ui_marks_main_hidden_and_env_change_event_refreshes_capability() {
        use keepass::config::KdfConfig;
        use keepass::db::Database;
        use keepass::{DatabaseKey, DatabaseVersion};
        use keeva_core::AccessIntent;
        use keeva_platform::{
            ClipboardClearResult, FileRead, ImageReadError, KeychainPolicy, KeychainPromptKind,
            WebAuthError,
        };
        use std::sync::atomic::AtomicBool;
        use std::time::{Duration, Instant};

        struct BiometricHost {
            inner: MockHost,
            available: AtomicBool,
            vault_bytes: Vec<u8>,
        }

        impl Platform for BiometricHost {
            fn pick_open_file(
                &self,
                exts: &[String],
            ) -> PlatformResult<Option<FileSelection>, FileError> {
                self.inner.pick_open_file(exts)
            }
            fn pick_save_file(
                &self,
                n: &str,
                exts: &[String],
                d: Option<&str>,
            ) -> PlatformResult<Option<SaveGrant>, FileError> {
                self.inner.pick_save_file(n, exts, d)
            }
            fn application_support_directory(&self) -> PlatformResult<String, FileError> {
                self.inner.application_support_directory()
            }
            fn create_reference(&self, h: &str) -> PlatformResult<FileSelection, FileError> {
                self.inner.create_reference(h)
            }
            fn release_reference(&self, p: &str) {
                self.inner.release_reference(p)
            }
            fn discard_handle(&self, h: &str) {
                self.inner.discard_handle(h)
            }
            fn read_file(&self, _r: &str, _m: u64) -> PlatformResult<FileRead, FileError> {
                Ok(FileRead {
                    bytes: Zeroizing::new(self.vault_bytes.clone()),
                    identity: Some(FileIdentity {
                        scope: "test".into(),
                        value: "detach-vault".into(),
                    }),
                    writable: Some(true),
                })
            }
            fn atomic_replace(
                &self,
                r: &str,
                b: &[u8],
            ) -> PlatformResult<Option<FileIdentity>, FileError> {
                self.inner.atomic_replace(r, b)
            }
            fn write_new_file(&self, g: &str, b: &[u8]) -> PlatformResult<CreatedFile, FileError> {
                self.inner.write_new_file(g, b)
            }
            fn discard_save_grant(&self, g: &str) {
                self.inner.discard_save_grant(g)
            }
            fn keychain_put(
                &self,
                _a: &str,
                _b: &[u8],
                _p: KeychainPolicy,
                _k: Option<KeychainPromptKind>,
            ) -> PlatformResult<(), KeychainError> {
                Ok(())
            }
            fn keychain_get(
                &self,
                a: &str,
                i: keeva_platform::KeychainInteraction,
                k: Option<KeychainPromptKind>,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, KeychainError> {
                self.inner.keychain_get(a, i, k)
            }
            fn keychain_delete(&self, a: &str) -> PlatformResult<(), KeychainError> {
                self.inner.keychain_delete(a)
            }
            fn keychain_list(&self) -> PlatformResult<Vec<String>, KeychainError> {
                Ok(vec![])
            }
            fn biometric_capability(&self) -> Option<BiometricMethod> {
                self.available
                    .load(Ordering::SeqCst)
                    .then_some(BiometricMethod::WindowsHello)
            }
            fn clipboard_write(&self, t: &str, c: bool) -> Option<String> {
                self.inner.clipboard_write(t, c)
            }
            fn clipboard_clear_if_token(
                &self,
                t: &str,
            ) -> (ClipboardClearResult, Option<SystemErrorDetail>) {
                self.inner.clipboard_clear_if_token(t)
            }
            fn clipboard_read_image(
                &self,
                m: u32,
                b: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.clipboard_read_image(m, b)
            }
            fn capture_screen_image(
                &self,
                d: Option<u32>,
                e: bool,
                m: u32,
                b: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.capture_screen_image(d, e, m, b)
            }
            fn pick_photo_image(
                &self,
                m: u32,
                b: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.pick_photo_image(m, b)
            }
            fn capture_camera_image(
                &self,
                m: u32,
                b: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.capture_camera_image(m, b)
            }
            fn set_status_item(&self, item: Option<&StatusItem>) {
                self.inner.set_status_item(item)
            }
            fn activate_window(&self) {
                self.inner.activate_window()
            }
            fn hide_window(&self) {
                self.inner.hide_window()
            }
            fn request_application_termination(&self) {
                self.inner.request_application_termination()
            }
            fn open_url(&self, u: &str) -> bool {
                self.inner.open_url(u)
            }
            fn open_web_auth(
                &self,
                a: &str,
                c: &str,
            ) -> PlatformResult<Zeroizing<String>, WebAuthError> {
                self.inner.open_web_auth(a, c)
            }
            fn reveal_in_file_manager(&self, p: &str) {
                self.inner.reveal_in_file_manager(p)
            }
        }

        let mut db = Database::new();
        db.config.version = DatabaseVersion::KDB4(0);
        db.config.kdf_config = KdfConfig::Aes { rounds: 10 };
        let mut vault_bytes = Vec::new();
        db.save(
            &mut vault_bytes,
            DatabaseKey::new().with_password("synthetic-pw"),
        )
        .unwrap();

        let dir = tempfile::tempdir().unwrap();
        let host = Arc::new(BiometricHost {
            inner: MockHost::default(),
            available: AtomicBool::new(true),
            vault_bytes,
        });
        let close = Arc::new(MockHost::default());
        let core = Arc::new(Core::new());
        let rt = HostRuntime::new_for_test(core.clone(), host.clone(), close, "en-US".into());

        rt.submit_and_wait_events(core.start(Arc::new(crate::app_storage::FsAppStorage::new(
            dir.path().to_owned(),
        ))));
        let pick_vault = core.submit_access_at(AccessIntent::OpenFile, 1);
        let pick_token = match pick_vault.effects.as_slice() {
            [Effect::PickOpenFile { token, .. }] => *token,
            other => panic!("unexpected pick effects: {other:?}"),
        };
        let inspect = core.report(
            Outcome::OpenFilePicked {
                token: pick_token,
                result: Ok(Some(FileSelection {
                    reference: "detach-ref".into(),
                    display_name: Some("Detach.kdbx".into()),
                    directory: None,
                    writable: Some(true),
                })),
            },
            2,
        );
        rt.submit_and_wait_events(inspect);
        let vault_id = core.access_view().target.expect("target").id;
        rt.submit_and_wait_events(core.submit_access_at(
            AccessIntent::UnlockWithPassword {
                id: vault_id.clone(),
                secret: Zeroizing::new("synthetic-pw".into()),
            },
            3,
        ));
        rt.submit_and_wait_events(core.set_quick_unlock(&vault_id, true, 4));
        rt.submit_and_wait_events(core.lock());
        core.arm_auto_quick_unlock_for_autofill();
        assert_eq!(
            core.access_view().biometric,
            Some(BiometricMethod::WindowsHello)
        );
        assert!(core.access_view().auto_quick_unlock_ready);

        rt.attach_ui(MAIN_WINDOW_ID.into(), Box::new(|_| true));
        rt.detach_ui(MAIN_WINDOW_ID);
        assert!(!core.access_view().auto_quick_unlock_ready);

        host.available.store(false, Ordering::SeqCst);
        rt.report_system_event(SystemEvent::BiometricEnvironmentChanged);
        let deadline = Instant::now() + Duration::from_secs(2);
        while core.access_view().biometric.is_some() && Instant::now() < deadline {
            std::thread::sleep(Duration::from_millis(10));
        }
        assert!(core.access_view().biometric.is_none());
    }

    #[test]
    fn biometric_environment_events_push_access_updates_on_loss_and_recovery() {
        use keepass::config::KdfConfig;
        use keepass::db::Database;
        use keepass::{DatabaseKey, DatabaseVersion};
        use keeva_core::{AccessActionKind, AccessIntent, BiometricMethod, SystemEvent};
        use std::sync::atomic::{AtomicBool, Ordering};
        use std::time::{Duration, Instant};

        struct ToggleBiometricHost {
            inner: MockHost,
            available: AtomicBool,
            vault_bytes: Vec<u8>,
        }
        impl Platform for ToggleBiometricHost {
            fn pick_open_file(
                &self,
                a: &[String],
            ) -> PlatformResult<Option<FileSelection>, FileError> {
                self.inner.pick_open_file(a)
            }
            fn pick_save_file(
                &self,
                n: &str,
                a: &[String],
                d: Option<&str>,
            ) -> PlatformResult<Option<SaveGrant>, FileError> {
                self.inner.pick_save_file(n, a, d)
            }
            fn application_support_directory(&self) -> PlatformResult<String, FileError> {
                self.inner.application_support_directory()
            }
            fn create_reference(&self, h: &str) -> PlatformResult<FileSelection, FileError> {
                self.inner.create_reference(h)
            }
            fn read_file(&self, _: &str, _: u64) -> PlatformResult<FileRead, FileError> {
                Ok(FileRead {
                    bytes: Zeroizing::new(self.vault_bytes.clone()),
                    identity: Some(FileIdentity {
                        scope: "test".into(),
                        value: "toggle-bio".into(),
                    }),
                    writable: Some(true),
                })
            }
            fn atomic_replace(
                &self,
                p: &str,
                b: &[u8],
            ) -> PlatformResult<Option<FileIdentity>, FileError> {
                self.inner.atomic_replace(p, b)
            }
            fn write_new_file(&self, g: &str, b: &[u8]) -> PlatformResult<CreatedFile, FileError> {
                self.inner.write_new_file(g, b)
            }
            fn release_reference(&self, p: &str) {
                self.inner.release_reference(p)
            }
            fn discard_handle(&self, h: &str) {
                self.inner.discard_handle(h)
            }
            fn discard_save_grant(&self, g: &str) {
                self.inner.discard_save_grant(g)
            }
            fn keychain_put(
                &self,
                a: &str,
                b: &[u8],
                p: KeychainPolicy,
                k: Option<KeychainPromptKind>,
            ) -> PlatformResult<(), KeychainError> {
                self.inner.keychain_put(a, b, p, k)
            }
            fn keychain_get(
                &self,
                a: &str,
                i: keeva_platform::KeychainInteraction,
                k: Option<KeychainPromptKind>,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, KeychainError> {
                self.inner.keychain_get(a, i, k)
            }
            fn keychain_delete(&self, a: &str) -> PlatformResult<(), KeychainError> {
                self.inner.keychain_delete(a)
            }
            fn keychain_list(&self) -> PlatformResult<Vec<String>, KeychainError> {
                Ok(vec![])
            }
            fn biometric_capability(&self) -> Option<BiometricMethod> {
                self.available
                    .load(Ordering::SeqCst)
                    .then_some(BiometricMethod::TouchId)
            }
            fn clipboard_write(&self, t: &str, c: bool) -> Option<String> {
                self.inner.clipboard_write(t, c)
            }
            fn clipboard_clear_if_token(
                &self,
                t: &str,
            ) -> (ClipboardClearResult, Option<SystemErrorDetail>) {
                self.inner.clipboard_clear_if_token(t)
            }
            fn clipboard_read_image(
                &self,
                m: u32,
                b: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.clipboard_read_image(m, b)
            }
            fn capture_screen_image(
                &self,
                d: Option<u32>,
                e: bool,
                m: u32,
                b: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.capture_screen_image(d, e, m, b)
            }
            fn pick_photo_image(
                &self,
                m: u32,
                b: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.pick_photo_image(m, b)
            }
            fn capture_camera_image(
                &self,
                m: u32,
                b: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.capture_camera_image(m, b)
            }
            fn set_status_item(&self, item: Option<&StatusItem>) {
                self.inner.set_status_item(item)
            }
            fn activate_window(&self) {
                self.inner.activate_window()
            }
            fn hide_window(&self) {
                self.inner.hide_window()
            }
            fn request_application_termination(&self) {
                self.inner.request_application_termination()
            }
            fn open_url(&self, u: &str) -> bool {
                self.inner.open_url(u)
            }
            fn open_web_auth(
                &self,
                a: &str,
                c: &str,
            ) -> PlatformResult<Zeroizing<String>, WebAuthError> {
                self.inner.open_web_auth(a, c)
            }
            fn reveal_in_file_manager(&self, p: &str) {
                self.inner.reveal_in_file_manager(p)
            }
        }

        let mut db = Database::new();
        db.config.version = DatabaseVersion::KDB4(0);
        db.config.kdf_config = KdfConfig::Aes { rounds: 10 };
        let mut vault_bytes = Vec::new();
        db.save(
            &mut vault_bytes,
            DatabaseKey::new().with_password("synthetic-pw"),
        )
        .unwrap();

        let dir = tempfile::tempdir().unwrap();
        let host = Arc::new(ToggleBiometricHost {
            inner: MockHost::default(),
            available: AtomicBool::new(true),
            vault_bytes,
        });
        let close = Arc::new(MockHost::default());
        let core = Arc::new(Core::new());
        let rt = HostRuntime::new_for_test(core.clone(), host.clone(), close, "en-US".into());

        rt.submit_and_wait_events(core.start(Arc::new(crate::app_storage::FsAppStorage::new(
            dir.path().to_owned(),
        ))));
        let pick_token = match core
            .submit_access_at(AccessIntent::OpenFile, 1)
            .effects
            .as_slice()
        {
            [Effect::PickOpenFile { token, .. }] => *token,
            other => panic!("unexpected pick effects: {other:?}"),
        };
        rt.submit_and_wait_events(core.report(
            Outcome::OpenFilePicked {
                token: pick_token,
                result: Ok(Some(FileSelection {
                    reference: "toggle-ref".into(),
                    display_name: Some("Toggle.kdbx".into()),
                    directory: None,
                    writable: Some(true),
                })),
            },
            2,
        ));
        let vault_id = core.access_view().target.expect("target").id;
        rt.submit_and_wait_events(core.submit_access_at(
            AccessIntent::UnlockWithPassword {
                id: vault_id.clone(),
                secret: Zeroizing::new("synthetic-pw".into()),
            },
            3,
        ));
        rt.submit_and_wait_events(core.set_quick_unlock(&vault_id, true, 4));
        rt.submit_and_wait_events(core.lock());

        let seen = Arc::new(Mutex::new(Vec::<ui_hub::DomainRevisions>::new()));
        let seen_clone = seen.clone();
        rt.attach_ui(
            MAIN_WINDOW_ID.into(),
            Box::new(move |frame| {
                if let ui_hub::UiPushFrame::Delta { revisions, .. } = frame {
                    seen_clone.lock().unwrap().push(revisions);
                }
                true
            }),
        );
        seen.lock().unwrap().clear();

        let wait_for = |pred: &dyn Fn() -> bool| {
            let deadline = Instant::now() + Duration::from_secs(2);
            while !pred() && Instant::now() < deadline {
                std::thread::sleep(Duration::from_millis(10));
            }
            assert!(pred(), "timed out waiting for runtime state transition");
        };
        let quick_enabled = || {
            core.access_view()
                .actions
                .iter()
                .find(|a| a.kind == AccessActionKind::QuickUnlock)
                .map(|a| a.enabled)
        };

        // Clamshell lost -> Access push, biometric None, QuickUnlock present but disabled.
        let base_access = seen.lock().unwrap().last().map(|r| r.access).unwrap_or(0);
        host.available.store(false, Ordering::SeqCst);
        rt.report_system_event(SystemEvent::BiometricEnvironmentChanged);
        wait_for(&|| core.access_view().biometric.is_none());
        assert_eq!(quick_enabled(), Some(false));
        assert!(!core.access_view().auto_quick_unlock_ready);
        wait_for(&|| seen.lock().unwrap().iter().any(|r| r.access > base_access));

        // Recover via AppActivated -> Access push, biometric TouchId, QuickUnlock enabled.
        let prev_access = seen.lock().unwrap().last().map(|r| r.access).unwrap_or(0);
        seen.lock().unwrap().clear();
        host.available.store(true, Ordering::SeqCst);
        rt.report_system_event(SystemEvent::AppActivated);
        wait_for(&|| core.access_view().biometric == Some(BiometricMethod::TouchId));
        assert_eq!(quick_enabled(), Some(true));
        wait_for(&|| seen.lock().unwrap().iter().any(|r| r.access > prev_access));

        // Lose again, recover via DidWake -> QuickUnlock enabled.
        host.available.store(false, Ordering::SeqCst);
        rt.report_system_event(SystemEvent::BiometricEnvironmentChanged);
        wait_for(&|| quick_enabled() == Some(false));
        host.available.store(true, Ordering::SeqCst);
        rt.report_system_event(SystemEvent::DidWake);
        wait_for(&|| quick_enabled() == Some(true));
    }

    #[test]
    fn settings_side_effects_emit_only_settings_domain_and_reschedule_wake() {
        use keepass::config::KdfConfig;
        use keepass::db::Database;
        use keepass::{DatabaseKey, DatabaseVersion};
        use keeva_core::AccessIntent;

        let mut db = Database::new();
        db.config.version = DatabaseVersion::KDB4(0);
        db.config.kdf_config = KdfConfig::Aes { rounds: 10 };
        let mut vault_bytes = Vec::new();
        db.save(
            &mut vault_bytes,
            DatabaseKey::new().with_password("synthetic-pw"),
        )
        .unwrap();

        struct VaultBytesHost {
            inner: MockHost,
            vault_bytes: Vec<u8>,
        }
        impl Platform for VaultBytesHost {
            fn pick_open_file(
                &self,
                a: &[String],
            ) -> PlatformResult<Option<FileSelection>, FileError> {
                self.inner.pick_open_file(a)
            }
            fn pick_save_file(
                &self,
                n: &str,
                a: &[String],
                d: Option<&str>,
            ) -> PlatformResult<Option<SaveGrant>, FileError> {
                self.inner.pick_save_file(n, a, d)
            }
            fn application_support_directory(&self) -> PlatformResult<String, FileError> {
                self.inner.application_support_directory()
            }
            fn create_reference(&self, r: &str) -> PlatformResult<FileSelection, FileError> {
                self.inner.create_reference(r)
            }
            fn release_reference(&self, r: &str) {
                self.inner.release_reference(r)
            }
            fn discard_handle(&self, h: &str) {
                self.inner.discard_handle(h)
            }
            fn read_file(&self, _: &str, _: u64) -> PlatformResult<FileRead, FileError> {
                Ok(FileRead {
                    bytes: Zeroizing::new(self.vault_bytes.clone()),
                    identity: Some(FileIdentity {
                        scope: "test".into(),
                        value: "settings-vault".into(),
                    }),
                    writable: Some(true),
                })
            }
            fn atomic_replace(
                &self,
                r: &str,
                b: &[u8],
            ) -> PlatformResult<Option<FileIdentity>, FileError> {
                self.inner.atomic_replace(r, b)
            }
            fn write_new_file(&self, g: &str, b: &[u8]) -> PlatformResult<CreatedFile, FileError> {
                self.inner.write_new_file(g, b)
            }
            fn discard_save_grant(&self, g: &str) {
                self.inner.discard_save_grant(g)
            }
            fn keychain_put(
                &self,
                k: &str,
                v: &[u8],
                p: KeychainPolicy,
                pr: Option<KeychainPromptKind>,
            ) -> PlatformResult<(), KeychainError> {
                self.inner.keychain_put(k, v, p, pr)
            }
            fn keychain_get(
                &self,
                k: &str,
                a: keeva_platform::KeychainInteraction,
                pr: Option<KeychainPromptKind>,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, KeychainError> {
                self.inner.keychain_get(k, a, pr)
            }
            fn keychain_delete(&self, k: &str) -> PlatformResult<(), KeychainError> {
                self.inner.keychain_delete(k)
            }
            fn keychain_list(&self) -> PlatformResult<Vec<String>, KeychainError> {
                self.inner.keychain_list()
            }
            fn biometric_capability(&self) -> Option<BiometricMethod> {
                None
            }
            fn clipboard_write(&self, t: &str, c: bool) -> Option<String> {
                self.inner.clipboard_write(t, c)
            }
            fn clipboard_clear_if_token(
                &self,
                t: &str,
            ) -> (ClipboardClearResult, Option<SystemErrorDetail>) {
                self.inner.clipboard_clear_if_token(t)
            }
            fn clipboard_read_image(
                &self,
                m: u32,
                b: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.clipboard_read_image(m, b)
            }
            fn capture_screen_image(
                &self,
                d: Option<u32>,
                e: bool,
                m: u32,
                b: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.capture_screen_image(d, e, m, b)
            }
            fn pick_photo_image(
                &self,
                m: u32,
                b: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.pick_photo_image(m, b)
            }
            fn capture_camera_image(
                &self,
                m: u32,
                b: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.capture_camera_image(m, b)
            }
            fn set_status_item(&self, item: Option<&StatusItem>) {
                self.inner.set_status_item(item)
            }
            fn activate_window(&self) {
                self.inner.activate_window()
            }
            fn hide_window(&self) {
                self.inner.hide_window()
            }
            fn request_application_termination(&self) {
                self.inner.request_application_termination()
            }
            fn open_url(&self, u: &str) -> bool {
                self.inner.open_url(u)
            }
            fn open_web_auth(
                &self,
                a: &str,
                c: &str,
            ) -> PlatformResult<Zeroizing<String>, WebAuthError> {
                self.inner.open_web_auth(a, c)
            }
            fn reveal_in_file_manager(&self, p: &str) {
                self.inner.reveal_in_file_manager(p)
            }
        }

        let dir = tempfile::tempdir().unwrap();
        let host = Arc::new(VaultBytesHost {
            inner: MockHost::default(),
            vault_bytes,
        });
        let close = Arc::new(MockHost::default());
        let core = Arc::new(Core::new());
        let rt = HostRuntime::new_for_test(core.clone(), host, close, "en-US".into());

        rt.submit_and_wait_events(core.start(Arc::new(crate::app_storage::FsAppStorage::new(
            dir.path().to_owned(),
        ))));
        let pick_vault = core.submit_access_at(AccessIntent::OpenFile, 1);
        let pick_token = match pick_vault.effects.as_slice() {
            [Effect::PickOpenFile { token, .. }] => *token,
            other => panic!("unexpected pick effects: {other:?}"),
        };
        rt.submit_and_wait_events(core.report(
            Outcome::OpenFilePicked {
                token: pick_token,
                result: Ok(Some(FileSelection {
                    reference: "settings-ref".into(),
                    display_name: Some("Settings.kdbx".into()),
                    directory: None,
                    writable: Some(true),
                })),
            },
            2,
        ));
        let vault_id = core.access_view().target.expect("target").id;
        rt.submit_and_wait_events(core.submit_access_at(
            AccessIntent::UnlockWithPassword {
                id: vault_id,
                secret: Zeroizing::new("synthetic-pw".into()),
            },
            3,
        ));

        let seen = Arc::new(Mutex::new(Vec::<ui_hub::DomainRevisions>::new()));
        let seen_clone = seen.clone();
        let initial_revs = Arc::new(Mutex::new(ui_hub::DomainRevisions::default()));
        let initial_clone = initial_revs.clone();
        rt.attach_ui(
            MAIN_WINDOW_ID.into(),
            Box::new(move |frame| {
                match frame {
                    ui_hub::UiPushFrame::Bootstrap { revisions, .. } => {
                        *initial_clone.lock().unwrap() = revisions;
                    }
                    ui_hub::UiPushFrame::Delta { revisions, .. } => {
                        seen_clone.lock().unwrap().push(revisions);
                    }
                }
                true
            }),
        );
        let base = *initial_revs.lock().unwrap();
        seen.lock().unwrap().clear();

        // Appearance mutation triggers autofill appearance sync and emits only Settings.
        assert!(core.set_color_style(keeva_core::ColorStyle::Violet));
        #[cfg(not(target_os = "android"))]
        rt.submit_and_wait_events(core.autofill_sync_appearance());
        rt.publish_domain(UiDomain::Settings);

        // Idle timeout mutation shortens active wake deadline and emits only Settings.
        let _ = core.activity(10_000);
        assert!(core.set_idle_timeout(keeva_core::IdleTimeout::OneMinute));
        let reschedule = core.reschedule_settings_timers();
        assert_eq!(reschedule.effects, vec![Effect::WakeAt { at_ms: 70_000 }]);
        rt.submit_and_wait_events(reschedule);
        rt.publish_domain(UiDomain::Settings);

        let updates = seen.lock().unwrap().clone();
        assert_eq!(
            updates,
            vec![
                ui_hub::DomainRevisions {
                    settings: base.settings + 1,
                    ..base
                },
                ui_hub::DomainRevisions {
                    settings: base.settings + 2,
                    ..base
                },
            ]
        );
    }

    #[test]
    fn noop_submit_sends_no_frames_and_bumps_zero_revisions_after_domain_publish() {
        let core = Arc::new(Core::new());
        let host = Arc::new(MockHost::default());
        let close = Arc::new(MockHost::default());
        let rt = HostRuntime::new_for_test(core, host, close, "zh-CN".into());
        let frames = Arc::new(Mutex::new(Vec::<ui_hub::UiPushFrame>::new()));
        let rec = Arc::clone(&frames);
        rt.attach_ui(
            MAIN_WINDOW_ID.into(),
            Box::new(move |frame| {
                rec.lock().unwrap().push(frame);
                true
            }),
        );
        rt.publish_domain(UiDomain::Settings);
        assert!(rt.submit_sync_events(Reply::default()).is_empty());
        assert!(rt.submit_and_wait_events(Reply::default()).is_empty());
        let recorded = frames.lock().unwrap().clone();
        assert_eq!(recorded.len(), 2, "expected bootstrap + 1 settings delta");
        match &recorded[1] {
            ui_hub::UiPushFrame::Delta {
                revisions,
                notices,
                intent,
            } => {
                assert_eq!(
                    *revisions,
                    ui_hub::DomainRevisions {
                        settings: 1,
                        ..Default::default()
                    }
                );
                assert!(notices.is_empty());
                assert!(intent.is_none());
            }
            ui_hub::UiPushFrame::Bootstrap { .. } => panic!("expected delta"),
        }
    }

    #[test]
    fn detach_reattach_buffers_both_recent_save_failed_variants_and_intent() {
        let core = Arc::new(Core::new());
        let host = Arc::new(MockHost::default());
        let rt = HostRuntime::new_for_test(core, host.clone(), host, "zh-CN".into());

        rt.attach_ui(MAIN_WINDOW_ID.into(), Box::new(|_| true));
        rt.detach_ui(MAIN_WINDOW_ID);

        rt.submit_and_wait_events(Reply {
            effects: Vec::new(),
            http_tasks: Vec::new(),
            events: vec![
                Event::Locked(LockReason::Idle),
                Event::ClipboardCleared,
                Event::RecentSaveFailed,
                Event::Save(keeva_core::save::Event::RecentSaveFailed),
                Event::ConnectionFailed(keeva_core::RemoteError::NetworkUnavailable),
            ],
        });
        rt.ui_hub.set_launch_intent(UiLaunchIntent::OpenGenerator);

        let frames = Arc::new(Mutex::new(Vec::<ui_hub::UiPushFrame>::new()));
        let rec = Arc::clone(&frames);
        rt.attach_ui(
            MAIN_WINDOW_ID.into(),
            Box::new(move |frame| {
                rec.lock().unwrap().push(frame);
                true
            }),
        );
        match frames.lock().unwrap().first().expect("reattach bootstrap") {
            ui_hub::UiPushFrame::Bootstrap {
                revisions,
                initial_intent,
                pending_notices,
                is_reattach,
            } => {
                assert!(*is_reattach);
                assert_eq!(*initial_intent, Some(UiLaunchIntent::OpenGenerator));
                assert_eq!(revisions.access, 1);
                assert_eq!(revisions.workspace, 1);
                assert_eq!(revisions.autofill, 1);
                assert_eq!(
                    pending_notices,
                    &vec![
                        GlobalNoticeView::Locked {
                            reason: crate::api::session_views::LockReasonView::Idle,
                        },
                        GlobalNoticeView::ClipboardCleared,
                        GlobalNoticeView::RecentSaveFailed,
                        GlobalNoticeView::RecentSaveFailed,
                        GlobalNoticeView::ConnectionFailed {
                            error: crate::api::remote::RemoteErrorView::NetworkUnavailable,
                        },
                    ]
                );
            }
            ui_hub::UiPushFrame::Delta { .. } => panic!("expected bootstrap frame"),
        }

        // Verify Event::Save(RecentSaveFailed) alone does not bump workspace or any domain.
        let mut save_recent_domains = Vec::new();
        event_domains(
            &Event::Save(keeva_core::save::Event::RecentSaveFailed),
            &mut save_recent_domains,
        );
        assert!(save_recent_domains.is_empty());

        // Second reattach has empty pending_notices and None intent.
        rt.detach_ui(MAIN_WINDOW_ID);
        let frames2 = Arc::new(Mutex::new(Vec::<ui_hub::UiPushFrame>::new()));
        let rec2 = Arc::clone(&frames2);
        rt.attach_ui(
            MAIN_WINDOW_ID.into(),
            Box::new(move |frame| {
                rec2.lock().unwrap().push(frame);
                true
            }),
        );
        match frames2.lock().unwrap().first().expect("second bootstrap") {
            ui_hub::UiPushFrame::Bootstrap {
                initial_intent,
                pending_notices,
                is_reattach,
                ..
            } => {
                assert!(*is_reattach);
                assert!(initial_intent.is_none());
                assert!(pending_notices.is_empty());
            }
            ui_hub::UiPushFrame::Delta { .. } => panic!("expected bootstrap frame"),
        }
    }

    #[test]
    fn duplicate_detach_ui_refreshes_background_status_only_once() {
        let core = Arc::new(Core::new());
        let host = Arc::new(MockHost::default());
        let rt = HostRuntime::new_for_test(core, host.clone(), host.clone(), "zh-CN".into());

        rt.attach_ui(MAIN_WINDOW_ID.into(), Box::new(|_| true));
        let before = host.state.lock().unwrap().status_items.len();

        rt.detach_ui(MAIN_WINDOW_ID);
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(2);
        while host.state.lock().unwrap().status_items.len() <= before
            && std::time::Instant::now() < deadline
        {
            thread::sleep(std::time::Duration::from_millis(5));
        }
        let after_first = host.state.lock().unwrap().status_items.len();
        assert_eq!(after_first, before + 1);

        rt.detach_ui(MAIN_WINDOW_ID);
        thread::sleep(std::time::Duration::from_millis(50));
        assert_eq!(host.state.lock().unwrap().status_items.len(), after_first);
        rt.shutdown();
    }

    #[test]
    fn multistep_command_emits_each_global_notice_once_and_clipboard_bumps_zero_domains() {
        let core = Arc::new(Core::new());
        let host = Arc::new(MockHost::default());
        let rt = HostRuntime::new_for_test(Arc::clone(&core), host.clone(), host, "zh-CN".into());

        let frames = Arc::new(Mutex::new(Vec::<ui_hub::UiPushFrame>::new()));
        let rec = Arc::clone(&frames);
        rt.attach_ui(
            MAIN_WINDOW_ID.into(),
            Box::new(move |frame| {
                rec.lock().unwrap().push(frame);
                true
            }),
        );
        frames.lock().unwrap().clear();

        let mut reply = core.copy_dropbox_redirect_uri();
        reply.events.push(Event::AttachmentExported);
        rt.drive_reply_events(reply);

        let recorded = frames.lock().unwrap().clone();
        let mut all_notices = Vec::new();
        for frame in &recorded {
            match frame {
                ui_hub::UiPushFrame::Delta {
                    revisions, notices, ..
                } => {
                    assert_eq!(*revisions, ui_hub::DomainRevisions::default());
                    all_notices.extend(notices.iter().cloned());
                }
                ui_hub::UiPushFrame::Bootstrap { .. } => panic!("unexpected bootstrap"),
            }
        }
        assert_eq!(all_notices.len(), 2);
        assert_eq!(all_notices[0], GlobalNoticeView::AttachmentExported);
        assert!(matches!(
            all_notices[1],
            GlobalNoticeView::ClipboardCopied { .. }
        ));
    }

    #[test]
    fn backup_queued_event_dispatches_via_backup_worker_without_blocking() {
        let core = Arc::new(Core::new());
        let host = Arc::new(MockHost::default());
        let rt = HostRuntime::new_for_test(Arc::clone(&core), host.clone(), host, "en-US".into());

        let (tx, rx) = mpsc::channel();
        let thread_tx = tx.clone();
        rt.attach_ui(
            MAIN_WINDOW_ID.into(),
            Box::new(move |frame| {
                if let ui_hub::UiPushFrame::Delta { notices, .. } = &frame
                    && notices
                        .iter()
                        .any(|n| matches!(n, GlobalNoticeView::BackupCompleted { .. }))
                {
                    let _ = thread_tx.send(thread::current().id());
                }
                true
            }),
        );
        let main_thread_id = thread::current().id();
        let reply = Reply {
            events: vec![Event::BackupQueued, Event::BackupChanged],
            ..Default::default()
        };
        let events = rt.submit_sync_events(reply);
        assert!(events.contains(&Event::BackupQueued));
        rt.backup_worker.enqueue(
            Arc::downgrade(&rt),
            Reply {
                events: vec![Event::BackupCompleted {
                    vault_id: "synthetic-v1".into(),
                    manual: true,
                }],
                ..Default::default()
            },
        );
        let worker_thread_id = rx
            .recv_timeout(std::time::Duration::from_secs(2))
            .expect("backup worker must deliver manual completion notice");
        assert_ne!(worker_thread_id, main_thread_id);
        rt.shutdown();
    }

    #[test]
    fn ipc_queue_enforces_bounded_backpressure() {
        use std::time::Duration;
        use zeroize::Zeroizing;

        let queues = Arc::new(Mutex::new(IpcQueues {
            senders: HashMap::new(),
        }));
        let (first_started_tx, first_started_rx) = mpsc::channel();
        let (release_tx, release_rx) = mpsc::channel();
        let release_rx = Arc::new(Mutex::new(release_rx));
        let received = Arc::new(Mutex::new(Vec::<u8>::new()));
        let worker_handle = Arc::new(Mutex::new(None));

        let spawn = |conn_id: String, rx: mpsc::Receiver<LocalIpcEvent>| {
            let started = first_started_tx.clone();
            let release = Arc::clone(&release_rx);
            let recv_log = Arc::clone(&received);
            let h = thread::spawn(move || {
                let mut first = true;
                while let Ok(ev) = rx.recv() {
                    if let LocalIpcEvent::Message { bytes, .. } = ev {
                        if first {
                            first = false;
                            let _ = started.send(());
                            let _ = release.lock().unwrap().recv_timeout(Duration::from_secs(5));
                        }
                        recv_log.lock().unwrap().push(bytes[0]);
                    }
                }
                let _ = conn_id;
            });
            *worker_handle.lock().unwrap() = Some(h);
        };

        // Message 0 is popped immediately by the worker and blocks on `release_rx`.
        let mut spawn_opt = Some(spawn);
        route_ipc_event(
            &queues,
            LocalIpcEvent::Message {
                connection_id: "c1".into(),
                bytes: Zeroizing::new(vec![0]),
            },
            |id, rx| {
                if let Some(f) = spawn_opt.take() {
                    f(id, rx);
                }
            },
            |_| panic!("unexpected sync dispatch"),
        );
        first_started_rx
            .recv_timeout(Duration::from_secs(2))
            .expect("worker started first message");

        // Next MAX_PENDING_EVENTS messages fill the bounded channel without blocking.
        for i in 1..=MAX_PENDING_EVENTS {
            route_ipc_event(
                &queues,
                LocalIpcEvent::Message {
                    connection_id: "c1".into(),
                    bytes: Zeroizing::new(vec![i as u8]),
                },
                |_, _| panic!("worker already spawned"),
                |_| panic!("unexpected sync dispatch"),
            );
        }

        // Message MAX_PENDING_EVENTS + 1 must block until the worker consumes an item.
        let queues_bg = Arc::clone(&queues);
        let (overflow_done_tx, overflow_done_rx) = mpsc::channel();
        let extra = (MAX_PENDING_EVENTS + 1) as u8;
        let producer = thread::spawn(move || {
            route_ipc_event(
                &queues_bg,
                LocalIpcEvent::Message {
                    connection_id: "c1".into(),
                    bytes: Zeroizing::new(vec![extra]),
                },
                |_, _| panic!("worker already spawned"),
                |_| panic!("unexpected sync dispatch"),
            );
            let _ = overflow_done_tx.send(());
        });

        assert!(
            overflow_done_rx
                .recv_timeout(Duration::from_millis(60))
                .is_err(),
            "send beyond MAX_PENDING_EVENTS must block for backpressure"
        );

        release_tx.send(()).unwrap();
        overflow_done_rx
            .recv_timeout(Duration::from_secs(2))
            .expect("blocked send must complete after worker consumes");
        producer.join().unwrap();
        queues.lock().unwrap().senders.clear();
        if let Some(h) = worker_handle.lock().unwrap().take() {
            h.join().unwrap();
        }
        let expected: Vec<u8> = (0..=extra).collect();
        assert_eq!(*received.lock().unwrap(), expected);
    }

    #[test]
    fn sync_worker_preserves_fifo_order_and_drains_on_shutdown() {
        struct RecordingHost {
            inner: MockHost,
            seen: Mutex<Vec<String>>,
        }
        impl Platform for RecordingHost {
            fn pick_open_file(
                &self,
                exts: &[String],
            ) -> PlatformResult<Option<FileSelection>, FileError> {
                self.inner.pick_open_file(exts)
            }
            fn pick_save_file(
                &self,
                name: &str,
                exts: &[String],
                dir: Option<&str>,
            ) -> PlatformResult<Option<SaveGrant>, FileError> {
                self.inner.pick_save_file(name, exts, dir)
            }
            fn application_support_directory(&self) -> PlatformResult<String, FileError> {
                self.inner.application_support_directory()
            }
            fn create_reference(&self, p: &str) -> PlatformResult<FileSelection, FileError> {
                self.inner.create_reference(p)
            }
            fn release_reference(&self, r: &str) {
                self.seen.lock().unwrap().push(r.to_owned());
            }
            fn discard_handle(&self, h: &str) {
                self.inner.discard_handle(h)
            }
            fn read_file(&self, r: &str, m: u64) -> PlatformResult<FileRead, FileError> {
                self.inner.read_file(r, m)
            }
            fn atomic_replace(
                &self,
                r: &str,
                b: &[u8],
            ) -> PlatformResult<Option<FileIdentity>, FileError> {
                self.inner.atomic_replace(r, b)
            }
            fn write_new_file(&self, g: &str, b: &[u8]) -> PlatformResult<CreatedFile, FileError> {
                self.inner.write_new_file(g, b)
            }
            fn discard_save_grant(&self, g: &str) {
                self.inner.discard_save_grant(g)
            }
            fn keychain_put(
                &self,
                a: &str,
                b: &[u8],
                p: KeychainPolicy,
                k: Option<KeychainPromptKind>,
            ) -> PlatformResult<(), KeychainError> {
                self.inner.keychain_put(a, b, p, k)
            }
            fn keychain_get(
                &self,
                a: &str,
                i: keeva_platform::KeychainInteraction,
                k: Option<KeychainPromptKind>,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, KeychainError> {
                self.inner.keychain_get(a, i, k)
            }
            fn keychain_delete(&self, a: &str) -> PlatformResult<(), KeychainError> {
                self.inner.keychain_delete(a)
            }
            fn keychain_list(&self) -> PlatformResult<Vec<String>, KeychainError> {
                self.inner.keychain_list()
            }
            fn biometric_capability(&self) -> Option<BiometricMethod> {
                self.inner.biometric_capability()
            }
            fn clipboard_write(&self, t: &str, c: bool) -> Option<String> {
                self.inner.clipboard_write(t, c)
            }
            fn clipboard_clear_if_token(
                &self,
                t: &str,
            ) -> (ClipboardClearResult, Option<SystemErrorDetail>) {
                self.inner.clipboard_clear_if_token(t)
            }
            fn clipboard_read_image(
                &self,
                e: u32,
                b: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.clipboard_read_image(e, b)
            }
            fn capture_screen_image(
                &self,
                d: Option<u32>,
                i: bool,
                e: u32,
                b: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.capture_screen_image(d, i, e, b)
            }
            fn pick_photo_image(
                &self,
                e: u32,
                b: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.pick_photo_image(e, b)
            }
            fn capture_camera_image(
                &self,
                e: u32,
                b: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.capture_camera_image(e, b)
            }
            fn set_status_item(&self, item: Option<&StatusItem>) {
                self.inner.set_status_item(item)
            }
            fn activate_window(&self) {
                self.inner.activate_window()
            }
            fn hide_window(&self) {
                self.inner.hide_window()
            }
            fn request_application_termination(&self) {
                self.inner.request_application_termination()
            }
            fn open_url(&self, u: &str) -> bool {
                self.inner.open_url(u)
            }
            fn open_web_auth(
                &self,
                a: &str,
                c: &str,
            ) -> PlatformResult<Zeroizing<String>, WebAuthError> {
                self.inner.open_web_auth(a, c)
            }
            fn reveal_in_file_manager(&self, p: &str) {
                self.inner.reveal_in_file_manager(p)
            }
        }

        let host = Arc::new(RecordingHost {
            inner: MockHost::default(),
            seen: Mutex::new(Vec::new()),
        });
        let close = Arc::new(MockHost::default());
        let rt =
            HostRuntime::new_for_test(Arc::new(Core::new()), host.clone(), close, "en-US".into());
        for i in 0..8 {
            rt.submit_sync_events(Reply {
                effects: vec![Effect::ReleaseReference {
                    reference: format!("ref-{i}"),
                }],
                http_tasks: Vec::new(),
                events: Vec::new(),
            });
        }
        rt.shutdown();
        let expected: Vec<String> = (0..8).map(|i| format!("ref-{i}")).collect();
        assert_eq!(*host.seen.lock().unwrap(), expected);
    }

    #[test]
    fn ipc_queue_delivers_messages_before_disconnected() {
        use std::time::Duration;
        use zeroize::Zeroizing;

        let queues = Arc::new(Mutex::new(IpcQueues {
            senders: HashMap::new(),
        }));
        let (first_started_tx, first_started_rx) = mpsc::channel();
        let (release_tx, release_rx) = mpsc::channel();
        let release_rx = Arc::new(Mutex::new(release_rx));
        let log = Arc::new(Mutex::new(Vec::<String>::new()));
        let worker_handle = Arc::new(Mutex::new(None));

        let mut spawn_opt = Some(|_id: String, rx: mpsc::Receiver<LocalIpcEvent>| {
            let started = first_started_tx.clone();
            let release = Arc::clone(&release_rx);
            let ev_log = Arc::clone(&log);
            let h = thread::spawn(move || {
                let mut first = true;
                while let Ok(ev) = rx.recv() {
                    match ev {
                        LocalIpcEvent::Message { bytes, .. } => {
                            if first {
                                first = false;
                                let _ = started.send(());
                                let _ =
                                    release.lock().unwrap().recv_timeout(Duration::from_secs(5));
                            }
                            ev_log.lock().unwrap().push(format!("msg:{}", bytes[0]));
                        }
                        LocalIpcEvent::Disconnected { .. } => {
                            ev_log.lock().unwrap().push("disc".into());
                            break;
                        }
                        LocalIpcEvent::Connected { .. } => {}
                    }
                }
            });
            *worker_handle.lock().unwrap() = Some(h);
        });

        for i in 0u8..=3 {
            route_ipc_event(
                &queues,
                LocalIpcEvent::Message {
                    connection_id: "c-order".into(),
                    bytes: Zeroizing::new(vec![i]),
                },
                |id, rx| {
                    if let Some(f) = spawn_opt.take() {
                        f(id, rx);
                    }
                },
                |_| panic!("unexpected sync dispatch"),
            );
            if i == 0 {
                first_started_rx
                    .recv_timeout(Duration::from_secs(2))
                    .expect("worker started first message");
            }
        }

        let sync_log = Arc::clone(&log);
        route_ipc_event(
            &queues,
            LocalIpcEvent::Disconnected {
                connection_id: "c-order".into(),
            },
            |_, _| panic!("worker already spawned"),
            |_| sync_log.lock().unwrap().push("sync-disc".into()),
        );
        assert!(
            log.lock().unwrap().is_empty(),
            "Disconnected must wait behind queued Messages"
        );
        assert!(queues.lock().unwrap().senders.is_empty());

        release_tx.send(()).unwrap();
        if let Some(h) = worker_handle.lock().unwrap().take() {
            h.join().unwrap();
        }
        assert_eq!(
            *log.lock().unwrap(),
            vec!["msg:0", "msg:1", "msg:2", "msg:3", "disc"]
        );
    }

    #[test]
    fn local_system_clock_offset_is_within_valid_timezone_range() {
        use keeva_core::Clock;

        let clock = LocalSystemClock::default();
        let wall_ms = clock.wall_ms();
        let offset = clock.local_utc_offset_secs(wall_ms);
        assert!(
            (-18 * 3600..=18 * 3600).contains(&offset),
            "unexpected UTC offset: {offset}"
        );
        let extreme = clock.local_utc_offset_secs(u64::MAX);
        assert!(
            (-18 * 3600..=18 * 3600).contains(&extreme),
            "unexpected extreme UTC offset: {extreme}"
        );
    }

    #[test]
    fn import_saved_event_emits_vault_entries_updated_notice() {
        let notice = map_global_notice(&Event::Save(keeva_core::save::Event::ImportSaved {
            reference: 1,
            imported_entries: 54,
            imported_groups: 1,
            target_group_id: "g-import".into(),
            target_group_name: "导入 · 2026-12-26".into(),
        }));
        assert_eq!(notice, Some(GlobalNoticeView::VaultEntriesUpdated));
    }

    #[test]
    fn effective_locale_respects_app_language_override_over_os_locale() {
        let storage = Arc::new(keeva_platform::MemoryAppStorage::new());
        let core = Arc::new(keeva_core::Core::new());
        core.start(storage);
        let host = Arc::new(MockHost::default());
        let close = Arc::new(MockHost::default());
        let rt = HostRuntime::new_for_test(Arc::clone(&core), host, close, "en-US".to_owned());
        assert_eq!(rt.locale(), "en-US");
        rt.set_locale("zh-CN".to_owned());
        assert_eq!(rt.locale(), "zh-CN");

        assert!(core.set_app_language(keeva_core::AppLanguage::En));
        assert_eq!(rt.locale(), "en");
        rt.set_locale("zh-CN".to_owned());
        assert_eq!(rt.locale(), "en");

        assert!(core.set_app_language(keeva_core::AppLanguage::ZhHans));
        assert_eq!(rt.locale(), "zh-Hans");
        rt.set_locale("en-US".to_owned());
        assert_eq!(rt.locale(), "zh-Hans");

        assert!(core.set_app_language(keeva_core::AppLanguage::System));
        assert_eq!(rt.locale(), "en-US");
    }

    #[test]
    fn runtime_keychain_helpers_round_trip_plaintext_via_secure_store() {
        use std::collections::HashMap;

        struct MapKeychainHost {
            inner: MockHost,
            items: Mutex<HashMap<String, Vec<u8>>>,
        }

        impl Platform for MapKeychainHost {
            fn pick_open_file(
                &self,
                exts: &[String],
            ) -> PlatformResult<Option<FileSelection>, FileError> {
                self.inner.pick_open_file(exts)
            }
            fn pick_save_file(
                &self,
                name: &str,
                exts: &[String],
                dir: Option<&str>,
            ) -> PlatformResult<Option<SaveGrant>, FileError> {
                self.inner.pick_save_file(name, exts, dir)
            }
            fn application_support_directory(&self) -> PlatformResult<String, FileError> {
                self.inner.application_support_directory()
            }
            fn create_reference(&self, path: &str) -> PlatformResult<FileSelection, FileError> {
                self.inner.create_reference(path)
            }
            fn release_reference(&self, r: &str) {
                self.inner.release_reference(r)
            }
            fn discard_handle(&self, h: &str) {
                self.inner.discard_handle(h)
            }
            fn read_file(&self, r: &str, max: u64) -> PlatformResult<FileRead, FileError> {
                self.inner.read_file(r, max)
            }
            fn atomic_replace(
                &self,
                r: &str,
                b: &[u8],
            ) -> PlatformResult<Option<FileIdentity>, FileError> {
                self.inner.atomic_replace(r, b)
            }
            fn write_new_file(&self, g: &str, b: &[u8]) -> PlatformResult<CreatedFile, FileError> {
                self.inner.write_new_file(g, b)
            }
            fn discard_save_grant(&self, g: &str) {
                self.inner.discard_save_grant(g)
            }
            fn keychain_put(
                &self,
                account: &str,
                bytes: &[u8],
                _: KeychainPolicy,
                _: Option<KeychainPromptKind>,
            ) -> PlatformResult<(), KeychainError> {
                self.items
                    .lock()
                    .unwrap()
                    .insert(account.to_owned(), bytes.to_vec());
                Ok(())
            }
            fn keychain_get(
                &self,
                account: &str,
                _: keeva_platform::KeychainInteraction,
                _: Option<KeychainPromptKind>,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, KeychainError> {
                self.items
                    .lock()
                    .unwrap()
                    .get(account)
                    .cloned()
                    .map(Zeroizing::new)
                    .ok_or_else(|| PlatformFailure::new(KeychainError::NotFound))
            }
            fn keychain_delete(&self, account: &str) -> PlatformResult<(), KeychainError> {
                self.items.lock().unwrap().remove(account);
                Ok(())
            }
            fn keychain_list(&self) -> PlatformResult<Vec<String>, KeychainError> {
                Ok(self.items.lock().unwrap().keys().cloned().collect())
            }
            fn biometric_capability(&self) -> Option<BiometricMethod> {
                self.inner.biometric_capability()
            }
            fn clipboard_write(&self, text: &str, concealed: bool) -> Option<String> {
                self.inner.clipboard_write(text, concealed)
            }
            fn clipboard_clear_if_token(
                &self,
                token: &str,
            ) -> (ClipboardClearResult, Option<SystemErrorDetail>) {
                self.inner.clipboard_clear_if_token(token)
            }
            fn clipboard_read_image(
                &self,
                max_edge: u32,
                max_bytes: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.clipboard_read_image(max_edge, max_bytes)
            }
            fn capture_screen_image(
                &self,
                window_id: Option<u32>,
                interactive: bool,
                max_edge: u32,
                max_bytes: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner
                    .capture_screen_image(window_id, interactive, max_edge, max_bytes)
            }
            fn pick_photo_image(
                &self,
                max_edge: u32,
                max_bytes: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.pick_photo_image(max_edge, max_bytes)
            }
            fn capture_camera_image(
                &self,
                max_edge: u32,
                max_bytes: u64,
            ) -> PlatformResult<Zeroizing<Vec<u8>>, ImageReadError> {
                self.inner.capture_camera_image(max_edge, max_bytes)
            }
            fn set_status_item(&self, item: Option<&StatusItem>) {
                self.inner.set_status_item(item)
            }
            fn activate_window(&self) {
                self.inner.activate_window()
            }
            fn hide_window(&self) {
                self.inner.hide_window()
            }
            fn request_application_termination(&self) {
                self.inner.request_application_termination()
            }
            fn open_url(&self, url: &str) -> bool {
                self.inner.open_url(url)
            }
            fn open_web_auth(
                &self,
                url: &str,
                scheme: &str,
            ) -> PlatformResult<Zeroizing<String>, WebAuthError> {
                self.inner.open_web_auth(url, scheme)
            }
            fn reveal_in_file_manager(&self, path: &str) {
                self.inner.reveal_in_file_manager(path)
            }
        }

        let storage = Arc::new(keeva_platform::MemoryAppStorage::new());
        let core = Arc::new(keeva_core::Core::new());
        core.start(Arc::clone(&storage) as Arc<dyn AppStorage>);
        let host = Arc::new(MapKeychainHost {
            inner: MockHost::default(),
            items: Mutex::new(HashMap::new()),
        });
        let close = Arc::new(MockHost::default());
        let rt =
            HostRuntime::new_for_test(Arc::clone(&core), host.clone(), close, "en-US".to_owned());
        rt.set_storage_for_test(storage);

        let payload = br#"{"access_token":"synthetic-access","refresh_token":"synthetic-refresh","expires_at_ms":1700000000000}"#;
        rt.keychain_put(
            "remote-connection-v1:synthetic",
            payload,
            KeychainPolicy::DeviceUnlocked,
            None,
        )
        .unwrap();

        let decrypted = rt
            .keychain_get(
                "remote-connection-v1:synthetic",
                keeva_platform::KeychainInteraction::Silent,
                None,
            )
            .unwrap();
        assert_eq!(decrypted.as_slice(), payload.as_slice());

        let raw_dek = host
            .keychain_get(
                "remote-connection-v1:synthetic",
                keeva_platform::KeychainInteraction::Silent,
                None,
            )
            .unwrap();
        assert_eq!(raw_dek.len(), keeva_core::secure_envelope::DEK_LEN);
        assert_ne!(raw_dek.as_slice(), payload.as_slice());
    }
}
