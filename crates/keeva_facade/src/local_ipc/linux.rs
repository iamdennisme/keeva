//! Linux AF_UNIX local IPC server with SO_PEERCRED / SO_PEERPIDFD peer verification.
//!
//! Mirrors `app/linux/runner/local_ipc.cc` and `local_ipc_transport.cc`.

use std::collections::HashMap;
use std::ffi::{CString, c_int, c_void};
use std::mem::{self, MaybeUninit};
use std::path::PathBuf;
use std::ptr;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Condvar, Mutex, mpsc};
use std::thread::{self, JoinHandle};

use keeva_native_host::linux::{
    default_socket_path, is_socket_active, last_errno, make_sockaddr_un, map_errno, verify_peer,
};
use keeva_platform::{FileError, LocalIpcEvent};
use zeroize::Zeroizing;

use super::framing::encode_frame;
use super::{
    EventSink, MAX_CONNECTIONS, MAX_FRAME_SIZE, MAX_PENDING_EVENTS, PEER_HELPER_DESKTOP,
    SEND_TIMEOUT_MS, validate_endpoint,
};

fn signal_stop(stop_fd: c_int) {
    if stop_fd < 0 {
        return;
    }
    let val: u64 = 1;
    let _ = unsafe {
        libc::write(
            stop_fd,
            (&val as *const u64).cast::<c_void>(),
            mem::size_of::<u64>(),
        )
    };
}

fn wait_readable_or_stop(fd: c_int, stop_fd: c_int) -> bool {
    loop {
        let mut fds = [
            libc::pollfd {
                fd,
                events: libc::POLLIN,
                revents: 0,
            },
            libc::pollfd {
                fd: stop_fd,
                events: libc::POLLIN,
                revents: 0,
            },
        ];
        let rc = unsafe { libc::poll(fds.as_mut_ptr(), 2, -1) };
        if rc < 0 {
            if last_errno() == libc::EINTR {
                continue;
            }
            return false;
        }
        if (fds[1].revents & (libc::POLLIN | libc::POLLHUP | libc::POLLERR)) != 0 {
            return false;
        }
        if (fds[0].revents & (libc::POLLIN | libc::POLLHUP | libc::POLLERR)) != 0 {
            return true;
        }
    }
}

fn read_exact_stoppable(fd: c_int, dst: &mut [u8], stop_fd: c_int) -> Result<bool, FileError> {
    let mut offset = 0usize;
    while offset < dst.len() {
        if !wait_readable_or_stop(fd, stop_fd) {
            return Ok(false);
        }
        let n = unsafe {
            libc::read(
                fd,
                dst[offset..].as_mut_ptr().cast::<c_void>(),
                dst.len() - offset,
            )
        };
        if n == 0 {
            if offset == 0 {
                return Ok(false);
            }
            return Err(FileError::Io);
        }
        if n < 0 {
            let err = last_errno();
            if err == libc::EINTR || err == libc::EAGAIN || err == libc::EWOULDBLOCK {
                continue;
            }
            return Err(FileError::Io);
        }
        offset += n as usize;
    }
    Ok(true)
}

fn read_frame_stoppable(
    fd: c_int,
    stop_fd: c_int,
) -> Result<Option<Zeroizing<Vec<u8>>>, FileError> {
    let mut header = [0u8; 4];
    if !read_exact_stoppable(fd, &mut header, stop_fd)? {
        return Ok(None);
    }
    let count = u32::from_le_bytes(header) as usize;
    if count > MAX_FRAME_SIZE {
        return Err(FileError::TooLarge);
    }
    let mut payload = Zeroizing::new(vec![0u8; count]);
    if count > 0 && !read_exact_stoppable(fd, &mut payload, stop_fd)? {
        return Err(FileError::Io);
    }
    Ok(Some(payload))
}

fn write_frame_stoppable(fd: c_int, payload: &[u8], stop_fd: c_int) -> Result<(), FileError> {
    let frame = encode_frame(payload)?;
    let deadline = std::time::Instant::now() + std::time::Duration::from_millis(SEND_TIMEOUT_MS);
    let mut offset = 0usize;
    while offset < frame.len() {
        let now = std::time::Instant::now();
        if now >= deadline {
            return Err(FileError::Io);
        }
        let wait_ms = (deadline - now).as_millis().clamp(1, i32::MAX as u128) as c_int;
        let mut fds = [
            libc::pollfd {
                fd,
                events: libc::POLLOUT,
                revents: 0,
            },
            libc::pollfd {
                fd: stop_fd,
                events: libc::POLLIN,
                revents: 0,
            },
        ];
        let rc = unsafe { libc::poll(fds.as_mut_ptr(), 2, wait_ms) };
        if rc < 0 {
            if last_errno() == libc::EINTR {
                continue;
            }
            return Err(FileError::Io);
        }
        if rc == 0 || (fds[1].revents & (libc::POLLIN | libc::POLLHUP | libc::POLLERR)) != 0 {
            return Err(FileError::Io);
        }
        let n = unsafe {
            libc::send(
                fd,
                frame[offset..].as_ptr().cast::<c_void>(),
                frame.len() - offset,
                libc::MSG_NOSIGNAL,
            )
        };
        if n < 0 {
            let err = last_errno();
            if err == libc::EINTR || err == libc::EAGAIN || err == libc::EWOULDBLOCK {
                continue;
            }
            return Err(FileError::Io);
        }
        if n == 0 {
            return Err(FileError::Io);
        }
        offset += n as usize;
    }
    Ok(())
}

struct SendRequest {
    bytes: Zeroizing<Vec<u8>>,
    done: mpsc::SyncSender<Result<(), FileError>>,
}

struct Connection {
    id: String,
    endpoint: String,
    fd: c_int,
    stop_fd: c_int,
    generation: u64,
    closed: AtomicBool,
    events_lock: Mutex<usize>,
    events_cv: Condvar,
    write_tx: Mutex<Option<mpsc::Sender<SendRequest>>>,
}

impl Connection {
    fn new(id: String, endpoint: String, fd: c_int, stop_fd: c_int, generation: u64) -> Arc<Self> {
        let (tx, rx) = mpsc::channel::<SendRequest>();
        let conn = Arc::new(Self {
            id,
            endpoint,
            fd,
            stop_fd,
            generation,
            closed: AtomicBool::new(false),
            events_lock: Mutex::new(0),
            events_cv: Condvar::new(),
            write_tx: Mutex::new(Some(tx)),
        });
        let w = Arc::clone(&conn);
        let _ = thread::Builder::new()
            .name(format!("keeva-ipc-wr-{}", w.id))
            .spawn(move || {
                while let Ok(req) = rx.recv() {
                    if w.closed.load(Ordering::Acquire) {
                        let _ = req.done.send(Err(FileError::NotFound));
                        continue;
                    }
                    let res = write_frame_stoppable(w.fd, &req.bytes, w.stop_fd);
                    let failed = res.is_err();
                    let _ = req.done.send(res);
                    if failed {
                        w.stop_io();
                    }
                }
            });
        conn
    }

    fn stop_io(&self) {
        if !self.closed.swap(true, Ordering::AcqRel) {
            signal_stop(self.stop_fd);
            unsafe { libc::shutdown(self.fd, libc::SHUT_RDWR) };
            *self.write_tx.lock().unwrap_or_else(|e| e.into_inner()) = None;
        }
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
        unsafe {
            libc::close(self.fd);
            libc::close(self.stop_fd);
        }
    }
}

struct Listener {
    path: PathBuf,
    listen_fd: c_int,
    stop_fd: c_int,
    stopped: AtomicBool,
    thread: Mutex<Option<JoinHandle<()>>>,
}

impl Listener {
    fn bind(path: PathBuf) -> Result<(Self, c_int, c_int), FileError> {
        let path_c = CString::new(path.to_string_lossy().as_bytes())
            .map_err(|_| FileError::InvalidReference)?;
        let mut st = MaybeUninit::<libc::stat>::uninit();
        if unsafe { libc::lstat(path_c.as_ptr(), st.as_mut_ptr()) } == 0 {
            let st = unsafe { st.assume_init() };
            if (st.st_mode & libc::S_IFMT) != libc::S_IFSOCK {
                return Err(FileError::PermissionDenied);
            }
            if is_socket_active(&path) {
                return Err(FileError::AlreadyExists);
            }
            unsafe { libc::unlink(path_c.as_ptr()) };
        }
        let listen_fd = unsafe {
            libc::socket(
                libc::AF_UNIX,
                libc::SOCK_STREAM | libc::SOCK_NONBLOCK | libc::SOCK_CLOEXEC,
                0,
            )
        };
        if listen_fd < 0 {
            return Err(map_errno(last_errno()));
        }
        let stop_fd = unsafe { libc::eventfd(0, libc::EFD_NONBLOCK | libc::EFD_CLOEXEC) };
        if stop_fd < 0 {
            let err = last_errno();
            unsafe { libc::close(listen_fd) };
            return Err(map_errno(err));
        }
        let (addr, addr_len) = make_sockaddr_un(&path)?;
        if unsafe {
            libc::bind(
                listen_fd,
                (&addr as *const libc::sockaddr_un).cast::<libc::sockaddr>(),
                addr_len,
            )
        } != 0
            || unsafe { libc::chmod(path_c.as_ptr(), 0o600) } != 0
            || unsafe { libc::listen(listen_fd, MAX_CONNECTIONS as c_int) } != 0
        {
            let err = last_errno();
            unsafe {
                libc::unlink(path_c.as_ptr());
                libc::close(listen_fd);
                libc::close(stop_fd);
            }
            return Err(map_errno(err));
        }
        Ok((
            Self {
                path,
                listen_fd,
                stop_fd,
                stopped: AtomicBool::new(false),
                thread: Mutex::new(None),
            },
            listen_fd,
            stop_fd,
        ))
    }

    fn stop(&self) {
        if self.stopped.swap(true, Ordering::AcqRel) {
            return;
        }
        signal_stop(self.stop_fd);
        if let Some(handle) = self.thread.lock().unwrap_or_else(|e| e.into_inner()).take() {
            let _ = handle.join();
        }
        if let Ok(path_c) = CString::new(self.path.to_string_lossy().as_bytes()) {
            unsafe { libc::unlink(path_c.as_ptr()) };
        }
        unsafe {
            libc::close(self.listen_fd);
            libc::close(self.stop_fd);
        }
    }
}

impl Drop for Listener {
    fn drop(&mut self) {
        self.stop();
    }
}

struct Inner {
    generation: u64,
    listeners: HashMap<String, Arc<Listener>>,
    connections: HashMap<String, Arc<Connection>>,
}

pub(crate) struct LocalIpcServer {
    inner: Arc<Mutex<Inner>>,
    next_id: Arc<AtomicU64>,
    on_event: EventSink,
}

impl LocalIpcServer {
    pub(crate) fn new(on_event: EventSink) -> Self {
        Self {
            inner: Arc::new(Mutex::new(Inner {
                generation: 1,
                listeners: HashMap::new(),
                connections: HashMap::new(),
            })),
            next_id: Arc::new(AtomicU64::new(1)),
            on_event,
        }
    }

    pub(crate) fn listen(&self, endpoint: &str) -> Result<(), FileError> {
        let path = default_socket_path(endpoint)?;
        let mut guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        if guard.listeners.contains_key(endpoint) {
            return Err(FileError::AlreadyExists);
        }
        let (listener, listen_fd, stop_fd) = Listener::bind(path)?;
        let listener = Arc::new(listener);
        let endpoint_owned = endpoint.to_owned();
        let inner_ref = Arc::clone(&self.inner);
        let next_id_ref = Arc::clone(&self.next_id);
        let on_event = Arc::clone(&self.on_event);
        let generation = guard.generation;
        let handle = thread::Builder::new()
            .name(format!("keeva-ipc-acc-{endpoint_owned}"))
            .spawn(move || {
                while wait_readable_or_stop(listen_fd, stop_fd) {
                    let client_fd = unsafe {
                        libc::accept4(
                            listen_fd,
                            ptr::null_mut(),
                            ptr::null_mut(),
                            libc::SOCK_CLOEXEC,
                        )
                    };
                    if client_fd < 0 {
                        continue;
                    }
                    let conn_stop =
                        unsafe { libc::eventfd(0, libc::EFD_NONBLOCK | libc::EFD_CLOEXEC) };
                    if conn_stop < 0 {
                        unsafe { libc::close(client_fd) };
                        continue;
                    }
                    let conn = {
                        let mut g = inner_ref.lock().unwrap_or_else(|e| e.into_inner());
                        if g.generation != generation
                            || !g.listeners.contains_key(&endpoint_owned)
                            || g.connections.len() >= MAX_CONNECTIONS
                        {
                            unsafe {
                                libc::close(client_fd);
                                libc::close(conn_stop);
                            }
                            continue;
                        }
                        let id = format!("ipc-{}", next_id_ref.fetch_add(1, Ordering::Relaxed));
                        let conn = Connection::new(
                            id.clone(),
                            endpoint_owned.clone(),
                            client_fd,
                            conn_stop,
                            generation,
                        );
                        g.connections.insert(id, Arc::clone(&conn));
                        conn
                    };
                    let inner_c = Arc::clone(&inner_ref);
                    let on_event_c = Arc::clone(&on_event);
                    let _ = thread::Builder::new()
                        .name(format!("keeva-ipc-rd-{}", conn.id))
                        .spawn(move || serve_connection(conn, inner_c, on_event_c));
                }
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

fn serve_connection(conn: Arc<Connection>, inner: Arc<Mutex<Inner>>, on_event: EventSink) {
    let mut announced = false;
    if verify_peer(conn.fd).is_ok() && conn.acquire_event_slot() {
        let active = {
            let g = inner.lock().unwrap_or_else(|e| e.into_inner());
            !conn.closed.load(Ordering::Acquire) && g.generation == conn.generation
        };
        if active {
            on_event(LocalIpcEvent::Connected {
                connection_id: conn.id.clone(),
                peer: PEER_HELPER_DESKTOP.to_owned(),
            });
            announced = true;
        }
        conn.release_event_slot();
    }
    if announced {
        while let Ok(Some(bytes)) = read_frame_stoppable(conn.fd, conn.stop_fd) {
            if !conn.acquire_event_slot() {
                break;
            }
            let active = {
                let g = inner.lock().unwrap_or_else(|e| e.into_inner());
                !conn.closed.load(Ordering::Acquire) && g.generation == conn.generation
            };
            if active {
                on_event(LocalIpcEvent::Message {
                    connection_id: conn.id.clone(),
                    bytes,
                });
            }
            conn.release_event_slot();
            if !active {
                break;
            }
        }
    }
    conn.stop_io();
    let same_gen = {
        let mut g = inner.lock().unwrap_or_else(|e| e.into_inner());
        g.connections.remove(&conn.id);
        g.generation == conn.generation
    };
    if announced && same_gen {
        on_event(LocalIpcEvent::Disconnected {
            connection_id: conn.id.clone(),
        });
    }
}
