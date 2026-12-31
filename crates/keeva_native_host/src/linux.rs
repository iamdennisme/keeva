//! Linux AF_UNIX local IPC path, SO_PEERCRED/SO_PEERPIDFD verification, and Native Messaging helper.

use std::ffi::{CStr, CString, c_char, c_int, c_void};
use std::fs::File;
use std::mem::{self, MaybeUninit};
use std::os::unix::io::FromRawFd;
use std::path::{Path, PathBuf};
use std::time::Duration;

use keeva_platform::FileError;

use crate::framing::{read_frame, write_frame, write_frame_fd_deadline};
use crate::protocol::{
    BridgeOutcome, DEFAULT_ENDPOINT, HELPER_BINARY_NAME_UNIX, HostStatusReason,
    LAUNCH_POLL_INTERVAL_MS, LAUNCH_WAIT_COLD_MS, LAUNCH_WAIT_RUNNING_MS, SEND_TIMEOUT_MS,
    encode_host_status_frame, run_bridge, validate_endpoint,
};

pub const APP_BINARY_NAME: &str = "keeva";
pub const SO_PEERPIDFD: c_int = 77;

pub fn last_errno() -> c_int {
    std::io::Error::last_os_error()
        .raw_os_error()
        .unwrap_or(libc::EIO)
}

pub fn map_errno(err: c_int) -> FileError {
    match err {
        libc::EACCES | libc::EPERM | libc::ELOOP | libc::ENOTDIR => FileError::PermissionDenied,
        libc::EADDRINUSE | libc::EEXIST => FileError::AlreadyExists,
        libc::ENOENT => FileError::NotFound,
        libc::EINVAL | libc::ENAMETOOLONG => FileError::InvalidReference,
        libc::EMSGSIZE => FileError::TooLarge,
        _ => FileError::Io,
    }
}

pub fn ensure_private_dir(dir: &Path) -> Result<(), FileError> {
    let dir_c =
        CString::new(dir.to_string_lossy().as_bytes()).map_err(|_| FileError::InvalidReference)?;
    let mut info = MaybeUninit::<libc::stat>::uninit();
    if unsafe { libc::lstat(dir_c.as_ptr(), info.as_mut_ptr()) } != 0 {
        let err = last_errno();
        if err != libc::ENOENT {
            return Err(map_errno(err));
        }
        if let Some(parent) = dir.parent()
            && !parent.as_os_str().is_empty()
            && parent != Path::new("/")
            && let Ok(parent_c) = CString::new(parent.to_string_lossy().as_bytes())
        {
            unsafe { libc::mkdir(parent_c.as_ptr(), 0o700) };
        }
        if unsafe { libc::mkdir(dir_c.as_ptr(), 0o700) } != 0 {
            let mk_err = last_errno();
            if mk_err != libc::EEXIST {
                return Err(map_errno(mk_err));
            }
        }
    }
    let dir_fd = unsafe {
        libc::open(
            dir_c.as_ptr(),
            libc::O_RDONLY | libc::O_DIRECTORY | libc::O_NOFOLLOW | libc::O_CLOEXEC,
        )
    };
    if dir_fd < 0 {
        return Err(map_errno(last_errno()));
    }
    let mut stat_buf = MaybeUninit::<libc::stat>::uninit();
    let ok = unsafe { libc::fstat(dir_fd, stat_buf.as_mut_ptr()) } == 0;
    let err = last_errno();
    unsafe { libc::close(dir_fd) };
    if !ok {
        return Err(map_errno(err));
    }
    let st = unsafe { stat_buf.assume_init() };
    if (st.st_mode & libc::S_IFMT) != libc::S_IFDIR
        || st.st_uid != unsafe { libc::geteuid() }
        || (st.st_mode & 0o777) != 0o700
    {
        return Err(FileError::PermissionDenied);
    }
    Ok(())
}

pub fn default_socket_dir() -> Result<PathBuf, FileError> {
    if let Ok(runtime_dir) = std::env::var("XDG_RUNTIME_DIR")
        && runtime_dir.starts_with('/')
    {
        let base = runtime_dir.trim_end_matches('/');
        let dir = PathBuf::from(format!("{base}/keeva"));
        ensure_private_dir(&dir)?;
        return Ok(dir);
    }
    if let Ok(cache_home) = std::env::var("XDG_CACHE_HOME")
        && cache_home.starts_with('/')
    {
        let base = cache_home.trim_end_matches('/');
        let dir = PathBuf::from(format!("{base}/tech.taicheng.keeva.ipc"));
        ensure_private_dir(&dir)?;
        return Ok(dir);
    }
    let pw = unsafe { libc::getpwuid(libc::getuid()) };
    if pw.is_null() || unsafe { (*pw).pw_dir }.is_null() {
        return Err(FileError::PermissionDenied);
    }
    let home = unsafe { CStr::from_ptr((*pw).pw_dir) }
        .to_str()
        .map_err(|_| FileError::PermissionDenied)?;
    let dir = PathBuf::from(format!("{home}/.cache/tech.taicheng.keeva.ipc"));
    ensure_private_dir(&dir)?;
    Ok(dir)
}

pub fn make_sockaddr_un(path: &Path) -> Result<(libc::sockaddr_un, libc::socklen_t), FileError> {
    let bytes = path.to_string_lossy();
    let mut addr: libc::sockaddr_un = unsafe { mem::zeroed() };
    if bytes.len() + 1 > addr.sun_path.len() {
        return Err(FileError::InvalidReference);
    }
    for (i, b) in bytes.bytes().enumerate() {
        addr.sun_path[i] = b as c_char;
    }
    addr.sun_family = libc::AF_UNIX as libc::sa_family_t;
    Ok((addr, mem::size_of::<libc::sockaddr_un>() as libc::socklen_t))
}

pub fn default_socket_path(endpoint: &str) -> Result<PathBuf, FileError> {
    validate_endpoint(endpoint)?;
    let dir = default_socket_dir()?;
    let path = dir.join(endpoint);
    let _ = make_sockaddr_un(&path)?;
    Ok(path)
}

fn has_deleted_suffix(path: &str) -> bool {
    path.ends_with(" (deleted)")
}

fn read_proc_exe(pid: libc::pid_t) -> Option<PathBuf> {
    if pid <= 0 {
        return None;
    }
    std::fs::read_link(format!("/proc/{pid}/exe")).ok()
}

pub fn verify_peer_binary(fd: c_int, expected_sibling_name: &str) -> Result<(), FileError> {
    let mut cred = MaybeUninit::<libc::ucred>::uninit();
    let mut len = mem::size_of::<libc::ucred>() as libc::socklen_t;
    if unsafe {
        libc::getsockopt(
            fd,
            libc::SOL_SOCKET,
            libc::SO_PEERCRED,
            cred.as_mut_ptr().cast::<c_void>(),
            &mut len,
        )
    } != 0
        || len as usize != mem::size_of::<libc::ucred>()
    {
        return Err(FileError::PermissionDenied);
    }
    let cred = unsafe { cred.assume_init() };
    if cred.pid <= 0 || cred.uid != unsafe { libc::geteuid() } {
        return Err(FileError::PermissionDenied);
    }

    let mut pidfd: c_int = -1;
    let mut pidfd_len = mem::size_of::<c_int>() as libc::socklen_t;
    if unsafe {
        libc::getsockopt(
            fd,
            libc::SOL_SOCKET,
            SO_PEERPIDFD,
            (&mut pidfd as *mut c_int).cast::<c_void>(),
            &mut pidfd_len,
        )
    } != 0
    {
        pidfd = -1;
    }

    let ok = (|| {
        let self_exe = std::env::current_exe().ok()?;
        let self_str = self_exe.to_str()?;
        if has_deleted_suffix(self_str) {
            return None;
        }
        let expected = self_exe.parent()?.join(expected_sibling_name);
        let peer_exe = read_proc_exe(cred.pid)?;
        let peer_str = peer_exe.to_str()?;
        if has_deleted_suffix(peer_str) || peer_exe != expected {
            return None;
        }
        Some(())
    })()
    .is_some();

    let mut alive = ok;
    if pidfd >= 0 {
        if alive {
            let mut pfd = libc::pollfd {
                fd: pidfd,
                events: libc::POLLIN,
                revents: 0,
            };
            let rc = unsafe { libc::poll(&mut pfd, 1, 0) };
            if rc > 0 && (pfd.revents & libc::POLLIN) != 0 {
                alive = false;
            }
        }
        unsafe { libc::close(pidfd) };
    } else if alive {
        let mut recheck = MaybeUninit::<libc::ucred>::uninit();
        let mut rlen = mem::size_of::<libc::ucred>() as libc::socklen_t;
        if unsafe {
            libc::getsockopt(
                fd,
                libc::SOL_SOCKET,
                libc::SO_PEERCRED,
                recheck.as_mut_ptr().cast::<c_void>(),
                &mut rlen,
            )
        } != 0
        {
            alive = false;
        } else {
            let recheck = unsafe { recheck.assume_init() };
            if recheck.pid != cred.pid || recheck.uid != cred.uid {
                alive = false;
            }
        }
    }
    if alive {
        Ok(())
    } else {
        Err(FileError::PermissionDenied)
    }
}

pub fn verify_peer(fd: c_int) -> Result<(), FileError> {
    verify_peer_binary(fd, HELPER_BINARY_NAME_UNIX)
}

/// Probes whether `path` is backed by a live listening socket (not a stale crashed socket file).
pub fn is_socket_active(path: &Path) -> bool {
    let Ok((addr, addr_len)) = make_sockaddr_un(path) else {
        return false;
    };
    let fd = unsafe { libc::socket(libc::AF_UNIX, libc::SOCK_STREAM | libc::SOCK_CLOEXEC, 0) };
    if fd < 0 {
        return false;
    }
    let connected = unsafe {
        libc::connect(
            fd,
            (&addr as *const libc::sockaddr_un).cast::<libc::sockaddr>(),
            addr_len,
        )
    } == 0;
    unsafe { libc::close(fd) };
    connected
}

fn connect_verified_app(path: &Path) -> Option<c_int> {
    let (addr, addr_len) = make_sockaddr_un(path).ok()?;
    let fd = unsafe { libc::socket(libc::AF_UNIX, libc::SOCK_STREAM | libc::SOCK_CLOEXEC, 0) };
    if fd < 0 {
        return None;
    }
    let ok = unsafe {
        libc::connect(
            fd,
            (&addr as *const libc::sockaddr_un).cast::<libc::sockaddr>(),
            addr_len,
        )
    } == 0
        && verify_peer_binary(fd, APP_BINARY_NAME).is_ok();
    if ok {
        Some(fd)
    } else {
        unsafe { libc::close(fd) };
        None
    }
}

fn launch_sibling_app() -> bool {
    let Ok(self_exe) = std::env::current_exe() else {
        return false;
    };
    let Some(app_path) = self_exe.parent().map(|p| p.join(APP_BINARY_NAME)) else {
        return false;
    };
    let Ok(app_c) = CString::new(app_path.to_string_lossy().as_bytes()) else {
        return false;
    };
    let mut st = MaybeUninit::<libc::stat>::uninit();
    if unsafe { libc::lstat(app_c.as_ptr(), st.as_mut_ptr()) } != 0 {
        return false;
    }
    let st = unsafe { st.assume_init() };
    let euid = unsafe { libc::geteuid() };
    if (st.st_mode & libc::S_IFMT) != libc::S_IFREG
        || (st.st_mode & 0o111) == 0
        || (st.st_uid != 0 && st.st_uid != euid)
    {
        return false;
    }
    let pid = unsafe { libc::fork() };
    if pid < 0 {
        return false;
    }
    if pid == 0 {
        unsafe {
            libc::setsid();
            let devnull = libc::open(c"/dev/null".as_ptr(), libc::O_RDWR | libc::O_CLOEXEC);
            if devnull >= 0 {
                libc::dup2(devnull, libc::STDIN_FILENO);
                libc::dup2(devnull, libc::STDOUT_FILENO);
                libc::dup2(devnull, libc::STDERR_FILENO);
                if devnull > libc::STDERR_FILENO {
                    libc::close(devnull);
                }
            }
            let argv: [*const c_char; 2] = [app_c.as_ptr(), std::ptr::null()];
            libc::execv(app_c.as_ptr(), argv.as_ptr());
            libc::_exit(127);
        }
    }
    true
}

fn relay_fd(conn_fd: c_int) -> Result<(), FileError> {
    let mut stdin_rd = unsafe { File::from_raw_fd(libc::STDIN_FILENO) };
    let mut sock_rd = unsafe { File::from_raw_fd(conn_fd) };
    let mut stdout = std::io::stdout().lock();
    let res = loop {
        let mut fds = [
            libc::pollfd {
                fd: libc::STDIN_FILENO,
                events: libc::POLLIN,
                revents: 0,
            },
            libc::pollfd {
                fd: conn_fd,
                events: libc::POLLIN,
                revents: 0,
            },
        ];
        let rc = unsafe { libc::poll(fds.as_mut_ptr(), 2, -1) };
        if rc < 0 {
            if last_errno() == libc::EINTR {
                continue;
            }
            break Err(FileError::Io);
        }
        if (fds[1].revents & (libc::POLLIN | libc::POLLHUP | libc::POLLERR)) != 0 {
            match read_frame(&mut sock_rd) {
                Ok(Some(frame)) => {
                    if write_frame(&mut stdout, &frame).is_err() {
                        break Err(FileError::Io);
                    }
                }
                Ok(None) => break Ok(()),
                Err(e) => break Err(e),
            }
        }
        if (fds[0].revents & (libc::POLLIN | libc::POLLHUP | libc::POLLERR)) != 0 {
            match read_frame(&mut stdin_rd) {
                Ok(Some(frame)) => {
                    if write_frame_fd_deadline(conn_fd, &frame, SEND_TIMEOUT_MS, || false).is_err()
                    {
                        break Err(FileError::Io);
                    }
                }
                Ok(None) => break Ok(()),
                Err(e) => break Err(e),
            }
        }
    };
    // Prevent File::drop from closing STDIN_FILENO; sock_rd closes conn_fd on drop.
    let _ = std::mem::ManuallyDrop::new(stdin_rd);
    res
}

pub(crate) fn run_helper() -> c_int {
    unsafe { libc::signal(libc::SIGPIPE, libc::SIG_IGN) };
    let Ok(sock_path) = default_socket_path(DEFAULT_ENDPOINT) else {
        return 1;
    };
    let mut stdin_rd =
        std::mem::ManuallyDrop::new(unsafe { File::from_raw_fd(libc::STDIN_FILENO) });
    let first = match read_frame(&mut *stdin_rd) {
        Ok(Some(frame)) => frame,
        Ok(None) => return 0,
        Err(_) => return 1,
    };

    if crate::protocol::is_host_allow_foreground_command(&first) {
        let mut stdout = std::io::stdout().lock();
        return if write_frame(
            &mut stdout,
            &encode_host_status_frame(HostStatusReason::Ready),
        )
        .is_ok()
        {
            0
        } else {
            1
        };
    }

    let outcome = run_bridge(
        first,
        Duration::from_millis(LAUNCH_POLL_INTERVAL_MS),
        Duration::from_millis(LAUNCH_WAIT_RUNNING_MS),
        Duration::from_millis(LAUNCH_WAIT_COLD_MS),
        || connect_verified_app(&sock_path),
        || is_socket_active(&sock_path),
        launch_sibling_app,
        |reason: HostStatusReason| {
            let mut stdout = std::io::stdout().lock();
            write_frame(&mut stdout, &encode_host_status_frame(reason))
        },
        |fd, bytes| write_frame_fd_deadline(*fd, bytes, SEND_TIMEOUT_MS, || false),
        relay_fd,
    );
    match outcome {
        BridgeOutcome::Finished => 0,
        BridgeOutcome::Failed => 1,
    }
}
