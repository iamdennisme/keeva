//! Pure-Rust local IPC server shared across desktop platforms.
//!
//! Framing, constants, endpoint validation, and peer authentication are shared
//! with `keeva_native_host` so the desktop app and Native Messaging Helper
//! execute one protocol implementation.

use std::sync::Arc;

use keeva_platform::LocalIpcEvent;

#[allow(unused_imports)]
pub(crate) use keeva_native_host::framing;
#[allow(unused_imports)]
pub(crate) use keeva_native_host::protocol::{
    MAX_CONNECTIONS, MAX_FRAME_SIZE, MAX_PENDING_EVENTS, PEER_HELPER_DESKTOP, PEER_HELPER_MACOS,
    SEND_TIMEOUT_MS, validate_endpoint,
};

pub(crate) type EventSink = Arc<dyn Fn(LocalIpcEvent) + Send + Sync>;

#[cfg(target_os = "macos")]
mod macos;
#[cfg(target_os = "macos")]
pub(crate) use macos::LocalIpcServer;

#[cfg(target_os = "linux")]
mod linux;
#[cfg(target_os = "linux")]
pub(crate) use linux::LocalIpcServer;

#[cfg(target_os = "windows")]
mod windows;
#[cfg(target_os = "windows")]
pub(crate) use windows::LocalIpcServer;

#[cfg(not(any(target_os = "macos", target_os = "linux", target_os = "windows")))]
mod stub;
#[cfg(not(any(target_os = "macos", target_os = "linux", target_os = "windows")))]
pub(crate) use stub::LocalIpcServer;
