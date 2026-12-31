//! Shared Native Messaging protocol constants, validation, and helper launch state machine.

use std::time::{Duration, Instant};

use keeva_platform::FileError;
use serde_json::Value;
use zeroize::Zeroizing;

pub const DEFAULT_ENDPOINT: &str = "ipc.sock";
pub const MAX_FRAME_SIZE: usize = 96 * 1024;
pub const MAX_CONNECTIONS: usize = 8;
pub const MAX_PENDING_EVENTS: usize = 32;
pub const SEND_TIMEOUT_MS: u64 = 2_000;
pub const PEER_APP_MACOS: &str = "tech.taicheng.keeva";
pub const PEER_HELPER_MACOS: &str = "tech.taicheng.keeva.bridge";
pub const PEER_HELPER_DESKTOP: &str = "keeva-native-messaging-host";
pub const HELPER_BINARY_NAME_UNIX: &str = "KeevaNativeMessagingHost";
pub const HELPER_BINARY_NAME_WIN: &str = "KeevaNativeMessagingHost.exe";
pub const LAUNCH_WAIT_RUNNING_MS: u64 = 450;
pub const LAUNCH_WAIT_COLD_MS: u64 = 8_000;
pub const LAUNCH_POLL_INTERVAL_MS: u64 = 150;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum HostStatusReason {
    Ready,
    AppNotRunning,
    ServiceDisabled,
    LaunchFailed,
}

impl HostStatusReason {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Ready => "ready",
            Self::AppNotRunning => "appNotRunning",
            Self::ServiceDisabled => "serviceDisabled",
            Self::LaunchFailed => "launchFailed",
        }
    }
}

pub fn validate_endpoint(endpoint: &str) -> Result<(), FileError> {
    if endpoint.is_empty()
        || matches!(endpoint, "." | "..")
        || endpoint.contains(['/', '\\', '\0'])
        || endpoint.chars().any(char::is_control)
    {
        return Err(FileError::InvalidReference);
    }
    Ok(())
}

fn is_v1_host_command(frame: &[u8], expected_kind: &str) -> bool {
    let Ok(Value::Object(map)) = serde_json::from_slice::<Value>(frame) else {
        return false;
    };
    if map.len() != 2 {
        return false;
    }
    let version_ok = match map.get("v") {
        Some(Value::Number(n)) => n.as_i64() == Some(1) || n.as_f64() == Some(1.0),
        _ => false,
    };
    version_ok && matches!(map.get("kind"), Some(Value::String(kind)) if kind == expected_kind)
}

/// Strictly accepts `{"v":1,"kind":"launch"}` with no extra fields or boolean `v`.
pub fn is_host_launch_command(frame: &[u8]) -> bool {
    is_v1_host_command(frame, "launch")
}

/// Strictly accepts `{"v":1,"kind":"allowForeground"}` with no extra fields or boolean `v`.
pub fn is_host_allow_foreground_command(frame: &[u8]) -> bool {
    is_v1_host_command(frame, "allowForeground")
}

pub fn encode_host_status_frame(reason: HostStatusReason) -> Zeroizing<Vec<u8>> {
    Zeroizing::new(
        format!(
            r#"{{"v":1,"kind":"hostStatus","reason":"{}"}}"#,
            reason.as_str()
        )
        .into_bytes(),
    )
}

pub enum BridgeOutcome {
    Finished,
    Failed,
}

/// Platform-independent Native Messaging helper state machine.
#[allow(clippy::too_many_arguments)]
pub fn run_bridge<Conn>(
    first_frame: Zeroizing<Vec<u8>>,
    poll_interval: Duration,
    wait_running: Duration,
    wait_cold: Duration,
    mut connect: impl FnMut() -> Option<Conn>,
    mut is_running: impl FnMut() -> bool,
    mut launch_app: impl FnMut() -> bool,
    mut write_status: impl FnMut(HostStatusReason) -> Result<(), FileError>,
    mut send_initial: impl FnMut(&mut Conn, &[u8]) -> Result<(), FileError>,
    mut relay: impl FnMut(Conn) -> Result<(), FileError>,
) -> BridgeOutcome {
    let launch = is_host_launch_command(&first_frame);
    let mut conn = connect();
    if conn.is_none() && launch {
        let was_running = is_running();
        if !launch_app() && !was_running {
            return match write_status(HostStatusReason::LaunchFailed) {
                Ok(()) => BridgeOutcome::Finished,
                Err(_) => BridgeOutcome::Failed,
            };
        }
        let wait_budget = if was_running { wait_running } else { wait_cold };
        let deadline = Instant::now() + wait_budget;
        while conn.is_none() && Instant::now() < deadline {
            if !poll_interval.is_zero() {
                std::thread::sleep(poll_interval);
            }
            conn = connect();
        }
    }

    let Some(mut conn) = conn else {
        let reason = if is_running() {
            HostStatusReason::ServiceDisabled
        } else if launch {
            HostStatusReason::LaunchFailed
        } else {
            HostStatusReason::AppNotRunning
        };
        return match write_status(reason) {
            Ok(()) => BridgeOutcome::Finished,
            Err(_) => BridgeOutcome::Failed,
        };
    };

    let started = if launch {
        write_status(HostStatusReason::Ready)
    } else {
        send_initial(&mut conn, &first_frame)
    };
    drop(first_frame);
    if started.is_err() {
        return BridgeOutcome::Failed;
    }
    match relay(conn) {
        Ok(()) => BridgeOutcome::Finished,
        Err(_) => BridgeOutcome::Failed,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn launch_command_and_status_frames_are_strict() {
        assert!(is_host_launch_command(br#"{"v":1,"kind":"launch"}"#));
        assert!(is_host_launch_command(br#"{"v":1.0,"kind":"launch"}"#));
        assert!(is_host_allow_foreground_command(
            br#"{"v":1,"kind":"allowForeground"}"#
        ));
        assert!(!is_host_allow_foreground_command(
            br#"{"v":1,"kind":"allowForeground","extra":true}"#
        ));
        assert!(!is_host_allow_foreground_command(
            br#"{"v":1,"kind":"launch"}"#
        ));
        assert!(!is_host_launch_command(br#"{"v":true,"kind":"launch"}"#));
        assert!(!is_host_launch_command(br#"{"v":2,"kind":"launch"}"#));
        assert!(!is_host_launch_command(
            br#"{"v":1,"kind":"launch","extra":1}"#
        ));
        assert!(!is_host_launch_command(br#"{"v":1,"kind":"ping"}"#));
        assert!(!is_host_launch_command(b"not-json"));

        assert_eq!(
            encode_host_status_frame(HostStatusReason::Ready).as_slice(),
            br#"{"v":1,"kind":"hostStatus","reason":"ready"}"#
        );
        assert_eq!(
            encode_host_status_frame(HostStatusReason::ServiceDisabled).as_slice(),
            br#"{"v":1,"kind":"hostStatus","reason":"serviceDisabled"}"#
        );
        assert_eq!(
            encode_host_status_frame(HostStatusReason::AppNotRunning).as_slice(),
            br#"{"v":1,"kind":"hostStatus","reason":"appNotRunning"}"#
        );
        assert_eq!(
            encode_host_status_frame(HostStatusReason::LaunchFailed).as_slice(),
            br#"{"v":1,"kind":"hostStatus","reason":"launchFailed"}"#
        );
    }

    #[test]
    fn bridge_handles_all_launch_and_status_transitions() {
        let mut statuses = Vec::new();
        let outcome = run_bridge(
            Zeroizing::new(br#"{"v":1,"kind":"ping"}"#.to_vec()),
            Duration::ZERO,
            Duration::from_millis(5),
            Duration::from_millis(5),
            || None::<u8>,
            || false,
            || panic!("non-launch must not launch app"),
            |s| {
                statuses.push(s);
                Ok(())
            },
            |_, _| Ok(()),
            |_| Ok(()),
        );
        assert!(matches!(outcome, BridgeOutcome::Finished));
        assert_eq!(statuses, [HostStatusReason::AppNotRunning]);

        // Already running but IPC socket absent -> serviceDisabled.
        statuses.clear();
        let outcome = run_bridge(
            Zeroizing::new(br#"{"v":1,"kind":"launch"}"#.to_vec()),
            Duration::ZERO,
            Duration::from_millis(10),
            Duration::from_millis(10),
            || None::<u8>,
            || true,
            || false,
            |s| {
                statuses.push(s);
                Ok(())
            },
            |_, _| Ok(()),
            |_| Ok(()),
        );
        assert!(matches!(outcome, BridgeOutcome::Finished));
        assert_eq!(statuses, [HostStatusReason::ServiceDisabled]);

        // Launch succeeds on second connect attempt -> ready + relay.
        statuses.clear();
        let mut attempts = 0usize;
        let mut relayed = false;
        let outcome = run_bridge(
            Zeroizing::new(br#"{"v":1,"kind":"launch"}"#.to_vec()),
            Duration::ZERO,
            Duration::from_millis(10),
            Duration::from_millis(50),
            || {
                attempts += 1;
                (attempts >= 2).then_some(7u8)
            },
            || false,
            || true,
            |s| {
                statuses.push(s);
                Ok(())
            },
            |_, _| panic!("launch frame must not be forwarded"),
            |c| {
                assert_eq!(c, 7);
                relayed = true;
                Ok(())
            },
        );
        assert!(matches!(outcome, BridgeOutcome::Finished));
        assert!(relayed);
        assert_eq!(statuses, [HostStatusReason::Ready]);

        // Launch fails when app not running -> launchFailed.
        statuses.clear();
        let outcome = run_bridge(
            Zeroizing::new(br#"{"v":1,"kind":"launch"}"#.to_vec()),
            Duration::ZERO,
            Duration::from_millis(5),
            Duration::from_millis(5),
            || None::<u8>,
            || false,
            || false,
            |s| {
                statuses.push(s);
                Ok(())
            },
            |_, _| Ok(()),
            |_| Ok(()),
        );
        assert!(matches!(outcome, BridgeOutcome::Finished));
        assert_eq!(statuses, [HostStatusReason::LaunchFailed]);

        // Normal frame connects and forwards initial payload before relay.
        let mut forwarded = Vec::new();
        let outcome = run_bridge(
            Zeroizing::new(b"hello-ext".to_vec()),
            Duration::ZERO,
            Duration::from_millis(5),
            Duration::from_millis(5),
            || Some(1u8),
            || true,
            || false,
            |_| panic!("normal connect must not emit hostStatus"),
            |_, bytes| {
                forwarded = bytes.to_vec();
                Ok(())
            },
            |_| Ok(()),
        );
        assert!(matches!(outcome, BridgeOutcome::Finished));
        assert_eq!(forwarded, b"hello-ext");
    }
}
