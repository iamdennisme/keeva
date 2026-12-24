//! macOS AF_UNIX local IPC server with Security.framework audit-token peer verification.
//!
//! Mirrors `app/macos/Shared/LocalIPCTransport.swift` and
//! `app/macos/Runner/LocalIPCConnections.swift`.

use std::collections::HashMap;
use std::ffi::{CString, c_int, c_void};
use std::mem::{self, MaybeUninit};
use std::path::PathBuf;
use std::ptr;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Condvar, Mutex, mpsc};
use std::thread::{self, JoinHandle};

use keeva_native_host::macos::{
    PeerKind, configure_socket, default_socket_path, last_errno, make_sockaddr_un, map_errno,
    verify_peer,
};
#[cfg(test)]
use keeva_native_host::macos::socket_path_in;
use keeva_platform::{FileError, LocalIpcEvent};
use zeroize::Zeroizing;

#[cfg(test)]
use super::framing::write_frame;
use super::framing::{read_frame, write_frame_fd_deadline};
use super::{
    EventSink, MAX_CONNECTIONS, MAX_FRAME_SIZE, MAX_PENDING_EVENTS, PEER_HELPER_MACOS,
    SEND_TIMEOUT_MS, validate_endpoint,
};

const O_EXLOCK_FLAG: c_int = 0x0020;

struct FdRead(c_int);

impl std::io::Read for FdRead {
    fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
        let n = unsafe { libc::read(self.0, buf.as_mut_ptr().cast::<c_void>(), buf.len()) };
        if n < 0 {
            Err(std::io::Error::last_os_error())
        } else {
            Ok(n as usize)
        }
    }
}

#[cfg(test)]
struct FdWrite(c_int);

#[cfg(test)]
impl std::io::Write for FdWrite {
    fn write(&mut self, buf: &[u8]) -> std::io::Result<usize> {
        let n = unsafe { libc::write(self.0, buf.as_ptr().cast::<c_void>(), buf.len()) };
        if n < 0 {
            Err(std::io::Error::last_os_error())
        } else {
            Ok(n as usize)
        }
    }

    fn flush(&mut self) -> std::io::Result<()> {
        Ok(())
    }
}

struct SendRequest {
    bytes: Zeroizing<Vec<u8>>,
    done: mpsc::SyncSender<Result<(), FileError>>,
}

struct Connection {
    id: String,
    endpoint: String,
    fd: c_int,
    generation: u64,
    closed: AtomicBool,
    close_lock: Mutex<bool>,
    events_lock: Mutex<usize>,
    events_cv: Condvar,
    write_tx: Mutex<Option<mpsc::Sender<SendRequest>>>,
}

impl Connection {
    fn new(id: String, endpoint: String, fd: c_int, generation: u64) -> Arc<Self> {
        let (tx, rx) = mpsc::channel::<SendRequest>();
        let conn = Arc::new(Self {
            id,
            endpoint,
            fd,
            generation,
            closed: AtomicBool::new(false),
            close_lock: Mutex::new(false),
            events_lock: Mutex::new(0),
            events_cv: Condvar::new(),
            write_tx: Mutex::new(Some(tx)),
        });
        let writer_conn = Arc::clone(&conn);
        let _ = thread::Builder::new()
            .name(format!("keeva-ipc-wr-{}", writer_conn.id))
            .spawn(move || {
                while let Ok(req) = rx.recv() {
                    if writer_conn.closed.load(Ordering::Acquire) {
                        let _ = req.done.send(Err(FileError::NotFound));
                        continue;
                    }
                    let res = write_frame_fd_deadline(
                        writer_conn.fd,
                        &req.bytes,
                        SEND_TIMEOUT_MS,
                        || writer_conn.closed.load(Ordering::Acquire),
                    );
                    let failed = res.is_err();
                    let _ = req.done.send(res);
                    if failed {
                        writer_conn.stop_io();
                    }
                }
            });
        conn
    }

    fn stop_io(&self) {
        let mut is_closed = self.close_lock.lock().unwrap_or_else(|e| e.into_inner());
        if !*is_closed {
            *is_closed = true;
            self.closed.store(true, Ordering::Release);
            unsafe { libc::shutdown(self.fd, libc::SHUT_RDWR) };
            *self.write_tx.lock().unwrap_or_else(|e| e.into_inner()) = None;
        }
        drop(is_closed);
        self.events_cv.notify_all();
    }

    fn send(&self, bytes: Zeroizing<Vec<u8>>) -> Result<(), FileError> {
        if bytes.len() > MAX_FRAME_SIZE {
            return Err(FileError::TooLarge);
        }
        if self.closed.load(Ordering::Acquire) {
            return Err(FileError::NotFound);
        }
        let tx = self
            .write_tx
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .clone()
            .ok_or(FileError::NotFound)?;
        let (done_tx, done_rx) = mpsc::sync_channel(1);
        tx.send(SendRequest {
            bytes,
            done: done_tx,
        })
        .map_err(|_| FileError::NotFound)?;
        done_rx.recv().map_err(|_| FileError::NotFound)?
    }

    fn acquire_event_slot(&self) -> bool {
        let mut pending = self.events_lock.lock().unwrap_or_else(|e| e.into_inner());
        while *pending >= MAX_PENDING_EVENTS && !self.closed.load(Ordering::Acquire) {
            pending = self
                .events_cv
                .wait(pending)
                .unwrap_or_else(|e| e.into_inner());
        }
        if self.closed.load(Ordering::Acquire) {
            return false;
        }
        *pending += 1;
        true
    }

    fn release_event_slot(&self) {
        let mut pending = self.events_lock.lock().unwrap_or_else(|e| e.into_inner());
        *pending = pending.saturating_sub(1);
        self.events_cv.notify_all();
    }
}

impl Drop for Connection {
    fn drop(&mut self) {
        unsafe { libc::close(self.fd) };
    }
}

struct Listener {
    path: PathBuf,
    lock_fd: c_int,
    stop: Arc<AtomicBool>,
    listen_fd: c_int,
    wake_read_fd: c_int,
    wake_write_fd: c_int,
    thread: Mutex<Option<JoinHandle<()>>>,
}

fn create_wake_pipe() -> Result<(c_int, c_int), FileError> {
    let mut fds = [-1 as c_int; 2];
    if unsafe { libc::pipe(fds.as_mut_ptr()) } != 0 {
        return Err(map_errno(last_errno()));
    }
    for &fd in &fds {
        let flags = unsafe { libc::fcntl(fd, libc::F_GETFL) };
        if flags < 0
            || unsafe { libc::fcntl(fd, libc::F_SETFL, flags | libc::O_NONBLOCK) } != 0
            || unsafe { libc::fcntl(fd, libc::F_SETFD, libc::FD_CLOEXEC) } != 0
        {
            unsafe {
                libc::close(fds[0]);
                libc::close(fds[1]);
            }
            return Err(map_errno(last_errno()));
        }
    }
    Ok((fds[0], fds[1]))
}

impl Listener {
    fn bind(path: PathBuf) -> Result<(Self, c_int), FileError> {
        let dir = path.parent().ok_or(FileError::InvalidReference)?;
        let name = path
            .file_name()
            .and_then(|n| n.to_str())
            .ok_or(FileError::InvalidReference)?;
        let lock_path = dir.join(format!(".{name}.lock"));
        let lock_c = CString::new(lock_path.to_string_lossy().as_bytes())
            .map_err(|_| FileError::InvalidReference)?;
        let lock_fd = unsafe {
            libc::open(
                lock_c.as_ptr(),
                libc::O_RDWR
                    | libc::O_CREAT
                    | libc::O_NOFOLLOW
                    | libc::O_CLOEXEC
                    | O_EXLOCK_FLAG
                    | libc::O_NONBLOCK,
                0o600 as libc::c_uint,
            )
        };
        if lock_fd < 0 {
            let err = last_errno();
            return Err(if err == libc::EWOULDBLOCK {
                FileError::AlreadyExists
            } else {
                map_errno(err)
            });
        }
        let mut lock_info = MaybeUninit::<libc::stat>::uninit();
        if unsafe { libc::fstat(lock_fd, lock_info.as_mut_ptr()) } != 0 {
            unsafe { libc::close(lock_fd) };
            return Err(FileError::PermissionDenied);
        }
        let lock_info = unsafe { lock_info.assume_init() };
        if (lock_info.st_mode & libc::S_IFMT) != libc::S_IFREG
            || lock_info.st_uid != unsafe { libc::geteuid() }
        {
            unsafe { libc::close(lock_fd) };
            return Err(FileError::PermissionDenied);
        }

        let path_c = CString::new(path.to_string_lossy().as_bytes()).map_err(|_| {
            unsafe { libc::close(lock_fd) };
            FileError::InvalidReference
        })?;
        let mut st = MaybeUninit::<libc::stat>::uninit();
        if unsafe { libc::lstat(path_c.as_ptr(), st.as_mut_ptr()) } == 0 {
            let st = unsafe { st.assume_init() };
            if st.st_uid != unsafe { libc::geteuid() } {
                unsafe { libc::close(lock_fd) };
                return Err(FileError::PermissionDenied);
            }
            if (st.st_mode & libc::S_IFMT) != libc::S_IFSOCK {
                unsafe { libc::close(lock_fd) };
                return Err(FileError::AlreadyExists);
            }
            if unsafe { libc::unlink(path_c.as_ptr()) } != 0 {
                let err = last_errno();
                unsafe { libc::close(lock_fd) };
                return Err(map_errno(err));
            }
        } else if last_errno() != libc::ENOENT {
            let err = last_errno();
            unsafe { libc::close(lock_fd) };
            return Err(map_errno(err));
        }

        let fd = unsafe { libc::socket(libc::AF_UNIX, libc::SOCK_STREAM, 0) };
        if fd < 0 {
            let err = last_errno();
            unsafe { libc::close(lock_fd) };
            return Err(map_errno(err));
        }
        let init_res = (|| {
            configure_socket(fd)?;
            let (addr, addr_len) = make_sockaddr_un(&path)?;
            if unsafe {
                libc::bind(
                    fd,
                    (&addr as *const libc::sockaddr_un).cast::<libc::sockaddr>(),
                    addr_len,
                )
            } != 0
            {
                return Err(map_errno(last_errno()));
            }
            if unsafe { libc::chmod(path_c.as_ptr(), 0o600) } != 0
                || unsafe { libc::listen(fd, MAX_CONNECTIONS as c_int) } != 0
            {
                return Err(map_errno(last_errno()));
            }
            Ok(())
        })();
        if let Err(err) = init_res {
            unsafe {
                libc::unlink(path_c.as_ptr());
                libc::close(fd);
                libc::close(lock_fd);
            }
            return Err(err);
        }

        let (wake_read_fd, wake_write_fd) = match create_wake_pipe() {
            Ok(fds) => fds,
            Err(err) => {
                unsafe {
                    libc::unlink(path_c.as_ptr());
                    libc::close(fd);
                    libc::close(lock_fd);
                }
                return Err(err);
            }
        };

        Ok((
            Self {
                path,
                lock_fd,
                stop: Arc::new(AtomicBool::new(false)),
                listen_fd: fd,
                wake_read_fd,
                wake_write_fd,
                thread: Mutex::new(None),
            },
            fd,
        ))
    }

    fn stop(&self) {
        if self.stop.swap(true, Ordering::AcqRel) {
            return;
        }
        if let Ok(path_c) = CString::new(self.path.to_string_lossy().as_bytes()) {
            unsafe { libc::unlink(path_c.as_ptr()) };
        }
        let byte: u8 = 1;
        unsafe {
            libc::write(self.wake_write_fd, (&byte as *const u8).cast::<c_void>(), 1);
            libc::shutdown(self.listen_fd, libc::SHUT_RDWR);
        }
        if let Some(handle) = self.thread.lock().unwrap_or_else(|e| e.into_inner()).take() {
            let _ = handle.join();
        }
        unsafe {
            libc::close(self.listen_fd);
            libc::close(self.wake_read_fd);
            libc::close(self.wake_write_fd);
            libc::close(self.lock_fd);
        }
    }
}

impl Drop for Listener {
    fn drop(&mut self) {
        self.stop();
    }
}

type PathResolver = Arc<dyn Fn(&str) -> Result<PathBuf, FileError> + Send + Sync>;
type PeerVerifier = Arc<dyn Fn(c_int) -> Result<(), FileError> + Send + Sync>;

struct Inner {
    generation: u64,
    listeners: HashMap<String, Arc<Listener>>,
    connections: HashMap<String, Arc<Connection>>,
}

pub(crate) struct LocalIpcServer {
    inner: Arc<Mutex<Inner>>,
    next_id: Arc<AtomicU64>,
    on_event: EventSink,
    resolve_path: PathResolver,
    verify_peer: PeerVerifier,
}

impl LocalIpcServer {
    pub(crate) fn new(on_event: EventSink) -> Self {
        Self::with_hooks(
            on_event,
            Arc::new(default_socket_path),
            Arc::new(|fd| verify_peer(fd, PeerKind::Helper)),
        )
    }

    pub(crate) fn with_hooks(
        on_event: EventSink,
        resolve_path: PathResolver,
        verify_peer: PeerVerifier,
    ) -> Self {
        Self {
            inner: Arc::new(Mutex::new(Inner {
                generation: 1,
                listeners: HashMap::new(),
                connections: HashMap::new(),
            })),
            next_id: Arc::new(AtomicU64::new(1)),
            on_event,
            resolve_path,
            verify_peer,
        }
    }

    pub(crate) fn listen(&self, endpoint: &str) -> Result<(), FileError> {
        validate_endpoint(endpoint)?;
        let path = (self.resolve_path)(endpoint)?;
        let mut guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        if guard.listeners.contains_key(endpoint) {
            return Err(FileError::AlreadyExists);
        }
        let (listener, listen_fd) = Listener::bind(path)?;
        let wake_read_fd = listener.wake_read_fd;
        let listener = Arc::new(listener);
        let stop = Arc::clone(&listener.stop);
        let endpoint_owned = endpoint.to_owned();
        let inner_ref = Arc::clone(&self.inner);
        let next_id_ref = Arc::clone(&self.next_id);
        let on_event = Arc::clone(&self.on_event);
        let verify_peer = Arc::clone(&self.verify_peer);
        let generation = guard.generation;

        let handle = thread::Builder::new()
            .name(format!("keeva-ipc-acc-{endpoint_owned}"))
            .spawn(move || {
                accept_loop(
                    listen_fd,
                    wake_read_fd,
                    stop,
                    endpoint_owned,
                    generation,
                    inner_ref,
                    next_id_ref,
                    on_event,
                    verify_peer,
                );
            })
            .map_err(|_| FileError::Io)?;
        *listener.thread.lock().unwrap_or_else(|e| e.into_inner()) = Some(handle);
        guard.listeners.insert(endpoint.to_owned(), listener);
        Ok(())
    }

    pub(crate) fn stop(&self, endpoint: &str) -> Result<(), FileError> {
        validate_endpoint(endpoint)?;
        let listener = {
            let mut guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
            let listener = guard
                .listeners
                .remove(endpoint)
                .ok_or(FileError::NotFound)?;
            for conn in guard.connections.values() {
                if conn.endpoint == endpoint {
                    conn.stop_io();
                }
            }
            listener
        };
        listener.stop();
        Ok(())
    }

    pub(crate) fn send(
        &self,
        connection_id: &str,
        bytes: Zeroizing<Vec<u8>>,
    ) -> Result<(), FileError> {
        if bytes.len() > MAX_FRAME_SIZE {
            return Err(FileError::TooLarge);
        }
        let conn = self
            .inner
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .connections
            .get(connection_id)
            .cloned()
            .ok_or(FileError::NotFound)?;
        conn.send(bytes)
    }

    pub(crate) fn close(&self, connection_id: &str) -> Result<(), FileError> {
        let conn = self
            .inner
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .connections
            .remove(connection_id)
            .ok_or(FileError::NotFound)?;
        conn.stop_io();
        Ok(())
    }

    pub(crate) fn shutdown(&self) {
        let listeners: Vec<Arc<Listener>> = {
            let mut guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
            guard.generation += 1;
            for conn in guard.connections.values() {
                conn.stop_io();
            }
            guard.connections.clear();
            guard.listeners.drain().map(|(_, l)| l).collect()
        };
        for listener in listeners {
            listener.stop();
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn accept_loop(
    listen_fd: c_int,
    wake_read_fd: c_int,
    stop: Arc<AtomicBool>,
    endpoint: String,
    generation: u64,
    inner: Arc<Mutex<Inner>>,
    next_id: Arc<AtomicU64>,
    on_event: EventSink,
    verify_peer: PeerVerifier,
) {
    while !stop.load(Ordering::Acquire) {
        let mut pfds = [
            libc::pollfd {
                fd: listen_fd,
                events: libc::POLLIN,
                revents: 0,
            },
            libc::pollfd {
                fd: wake_read_fd,
                events: libc::POLLIN,
                revents: 0,
            },
        ];
        // Event-driven wait: wakes immediately on incoming connection or stop self-pipe (no 100 ms poll).
        let rc = unsafe { libc::poll(pfds.as_mut_ptr(), 2, -1) };
        if rc < 0 {
            if last_errno() == libc::EINTR {
                continue;
            }
            break;
        }
        if stop.load(Ordering::Acquire) || (pfds[1].revents & libc::POLLIN) != 0 {
            break;
        }
        if (pfds[0].revents & libc::POLLIN) == 0 {
            continue;
        }
        let client_fd = unsafe { libc::accept(listen_fd, ptr::null_mut(), ptr::null_mut()) };
        if client_fd < 0 {
            continue;
        }
        let conn = {
            let mut guard = inner.lock().unwrap_or_else(|e| e.into_inner());
            if guard.generation != generation
                || !guard.listeners.contains_key(&endpoint)
                || guard.connections.len() >= MAX_CONNECTIONS
            {
                unsafe { libc::close(client_fd) };
                continue;
            }
            let id = format!("ipc-{}", next_id.fetch_add(1, Ordering::Relaxed));
            let conn = Connection::new(id.clone(), endpoint.clone(), client_fd, generation);
            guard.connections.insert(id, Arc::clone(&conn));
            conn
        };
        let inner_ref = Arc::clone(&inner);
        let on_event_ref = Arc::clone(&on_event);
        let verify_peer_ref = Arc::clone(&verify_peer);
        let _ = thread::Builder::new()
            .name(format!("keeva-ipc-rd-{}", conn.id))
            .spawn(move || serve_connection(conn, inner_ref, on_event_ref, verify_peer_ref));
    }
}

fn serve_connection(
    conn: Arc<Connection>,
    inner: Arc<Mutex<Inner>>,
    on_event: EventSink,
    verify_peer: PeerVerifier,
) {
    let mut announced = false;
    let run = (|| -> Result<(), FileError> {
        configure_socket(conn.fd)?;
        let timeout = libc::timeval {
            tv_sec: 2,
            tv_usec: 0,
        };
        if unsafe { libc::fcntl(conn.fd, libc::F_SETFL, 0) } != 0
            || unsafe {
                libc::setsockopt(
                    conn.fd,
                    libc::SOL_SOCKET,
                    libc::SO_SNDTIMEO,
                    (&timeout as *const libc::timeval).cast::<c_void>(),
                    mem::size_of::<libc::timeval>() as libc::socklen_t,
                )
            } != 0
        {
            return Err(map_errno(last_errno()));
        }
        verify_peer(conn.fd)?;
        if !conn.acquire_event_slot() {
            return Ok(());
        }
        let still_active = {
            let guard = inner.lock().unwrap_or_else(|e| e.into_inner());
            !conn.closed.load(Ordering::Acquire) && guard.generation == conn.generation
        };
        if still_active {
            on_event(LocalIpcEvent::Connected {
                connection_id: conn.id.clone(),
                peer: PEER_HELPER_MACOS.to_owned(),
            });
            announced = true;
        }
        conn.release_event_slot();
        if !announced {
            return Ok(());
        }
        let mut reader = FdRead(conn.fd);
        while let Some(bytes) = read_frame(&mut reader)? {
            if !conn.acquire_event_slot() {
                break;
            }
            let still_active = {
                let guard = inner.lock().unwrap_or_else(|e| e.into_inner());
                !conn.closed.load(Ordering::Acquire) && guard.generation == conn.generation
            };
            if still_active {
                on_event(LocalIpcEvent::Message {
                    connection_id: conn.id.clone(),
                    bytes,
                });
            }
            conn.release_event_slot();
            if !still_active {
                break;
            }
        }
        Ok(())
    })();
    let _ = run;
    conn.stop_io();
    let same_gen = {
        let mut guard = inner.lock().unwrap_or_else(|e| e.into_inner());
        guard.connections.remove(&conn.id);
        guard.generation == conn.generation
    };
    if announced && same_gen {
        on_event(LocalIpcEvent::Disconnected {
            connection_id: conn.id.clone(),
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::fs::PermissionsExt;
    use std::time::Duration;

    fn socketpair() -> (c_int, c_int) {
        let mut fds = [-1 as c_int; 2];
        assert_eq!(
            unsafe { libc::socketpair(libc::AF_UNIX, libc::SOCK_STREAM, 0, fds.as_mut_ptr()) },
            0
        );
        (fds[0], fds[1])
    }

    fn connect_client(path: &std::path::Path) -> c_int {
        let fd = unsafe { libc::socket(libc::AF_UNIX, libc::SOCK_STREAM, 0) };
        assert!(fd >= 0);
        let (addr, addr_len) = make_sockaddr_un(path).unwrap();
        assert_eq!(
            unsafe {
                libc::connect(
                    fd,
                    (&addr as *const libc::sockaddr_un).cast::<libc::sockaddr>(),
                    addr_len,
                )
            },
            0
        );
        fd
    }

    #[test]
    fn unsigned_test_binary_cannot_pass_peer_verification() {
        let (a, b) = socketpair();
        assert_eq!(
            verify_peer(a, PeerKind::Helper),
            Err(FileError::PermissionDenied)
        );
        assert_eq!(
            verify_peer(b, PeerKind::App),
            Err(FileError::PermissionDenied)
        );
        unsafe {
            libc::close(a);
            libc::close(b);
        }
    }

    #[test]
    fn endpoints_and_directories_enforce_private_permissions() {
        for bad in [
            "../outside",
            "/outside",
            ".",
            "..",
            "",
            "a/b",
            "a\\b",
            "a\0b",
        ] {
            assert_eq!(validate_endpoint(bad), Err(FileError::InvalidReference));
        }

        let base = tempfile::tempdir().unwrap();
        let ipc_dir = base.path().join("ipc");
        let path_a = socket_path_in(&ipc_dir, "fixture").unwrap();
        assert_eq!(path_a, ipc_dir.join("fixture"));
        assert_eq!(
            std::fs::metadata(&ipc_dir).unwrap().permissions().mode() & 0o777,
            0o700
        );

        let symlink_dir = base.path().join("symlink-ipc");
        std::os::unix::fs::symlink(&ipc_dir, &symlink_dir).unwrap();
        assert_eq!(
            socket_path_in(&symlink_dir, "fixture"),
            Err(FileError::PermissionDenied)
        );

        let bad_mode = base.path().join("badmode");
        std::fs::create_dir(&bad_mode).unwrap();
        std::fs::set_permissions(&bad_mode, std::fs::Permissions::from_mode(0o755)).unwrap();
        assert_eq!(
            socket_path_in(&bad_mode, "fixture"),
            Err(FileError::PermissionDenied)
        );

        std::fs::write(&path_a, [1u8]).unwrap();
        let dir_for_hook = ipc_dir.clone();
        let server = LocalIpcServer::with_hooks(
            Arc::new(|_| {}),
            Arc::new(move |ep| socket_path_in(&dir_for_hook, ep)),
            Arc::new(|_| Ok(())),
        );
        assert_eq!(server.listen("fixture"), Err(FileError::AlreadyExists));
        server.shutdown();
    }

    #[test]
    fn listen_accept_send_avoids_head_of_line_blocking_and_cleans_up() {
        let base = tempfile::tempdir().unwrap();
        let ipc_dir = base.path().join("s");
        let (tx, rx) = mpsc::channel::<LocalIpcEvent>();
        let dir_for_hook = ipc_dir.clone();
        let server = LocalIpcServer::with_hooks(
            Arc::new(move |event| {
                let _ = tx.send(event);
            }),
            Arc::new(move |ep| socket_path_in(&dir_for_hook, ep)),
            Arc::new(|_| Ok(())),
        );
        server.listen("fixture").unwrap();
        let path = socket_path_in(&ipc_dir, "fixture").unwrap();
        let client_a = connect_client(&path);
        let client_b = connect_client(&path);

        let mut ids = Vec::new();
        for _ in 0..2 {
            match rx.recv_timeout(Duration::from_secs(3)).unwrap() {
                LocalIpcEvent::Connected { connection_id, .. } => ids.push(connection_id),
                other => panic!("expected Connected, got {other:?}"),
            }
        }

        let mut writer_b = FdWrite(client_b);
        write_frame(&mut writer_b, &[9, 8, 7]).unwrap();
        let id_b = match rx.recv_timeout(Duration::from_secs(3)).unwrap() {
            LocalIpcEvent::Message {
                connection_id,
                bytes,
            } => {
                assert_eq!(bytes.as_slice(), &[9, 8, 7]);
                connection_id
            }
            other => panic!("expected Message, got {other:?}"),
        };
        let id_a = ids.iter().find(|id| *id != &id_b).expect("id_a").clone();

        let small: c_int = 1024;
        unsafe {
            libc::setsockopt(
                client_a,
                libc::SOL_SOCKET,
                libc::SO_RCVBUF,
                (&small as *const c_int).cast::<c_void>(),
                mem::size_of::<c_int>() as libc::socklen_t,
            );
            libc::setsockopt(
                client_a,
                libc::SOL_SOCKET,
                libc::SO_SNDBUF,
                (&small as *const c_int).cast::<c_void>(),
                mem::size_of::<c_int>() as libc::socklen_t,
            );
        }
        let server_arc = Arc::new(server);
        let s1 = Arc::clone(&server_arc);
        let t1 = thread::spawn(move || {
            let _ = s1.send(&id_a, Zeroizing::new(vec![0xAAu8; 64 * 1024]));
            let _ = s1.send(&id_a, Zeroizing::new(vec![0xAAu8; 64 * 1024]));
        });
        server_arc
            .send(&id_b, Zeroizing::new(vec![1, 2, 3]))
            .unwrap();
        let mut reader_b = FdRead(client_b);
        assert_eq!(
            read_frame(&mut reader_b).unwrap().unwrap().as_slice(),
            &[1, 2, 3]
        );

        server_arc.stop("fixture").unwrap();
        let _ = t1.join();
        unsafe {
            libc::close(client_a);
            libc::close(client_b);
        }
        assert_eq!(
            server_arc.send("missing", Zeroizing::new(vec![1])),
            Err(FileError::NotFound)
        );
        assert_eq!(server_arc.close("missing"), Err(FileError::NotFound));
        assert_eq!(server_arc.stop("ipc.sock"), Err(FileError::NotFound));
        server_arc.shutdown();
    }

    #[test]
    fn event_driven_accept_loop_stops_promptly_without_polling() {
        let base = tempfile::tempdir().unwrap();
        let ipc_dir = base.path().join("wake");
        let dir_for_hook = ipc_dir.clone();
        let server = LocalIpcServer::with_hooks(
            Arc::new(|_| {}),
            Arc::new(move |ep| socket_path_in(&dir_for_hook, ep)),
            Arc::new(|_| Ok(())),
        );
        server.listen("wake-test").unwrap();
        let start = std::time::Instant::now();
        server.stop("wake-test").unwrap();
        assert!(
            start.elapsed() < Duration::from_millis(200),
            "stop took {:?}",
            start.elapsed()
        );
    }
}
