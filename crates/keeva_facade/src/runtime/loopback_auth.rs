//! Loopback HTTP callback listener for desktop OAuth 2.0 redirects (Windows/Linux).
//! Owns no authorization state; Core validates `redirect_uri`, `state`, and `code`.

use std::io::{ErrorKind, Read, Write};
use std::net::{Ipv4Addr, Ipv6Addr, Shutdown, TcpListener, TcpStream};
use std::thread;
use std::time::Duration;

use keeva_platform::WebAuthError;
use zeroize::Zeroizing;

const MAX_REQUEST_BYTES: usize = 16 * 1024;
const POLL_INTERVAL: Duration = Duration::from_millis(50);
const STREAM_IO_TIMEOUT: Duration = Duration::from_millis(300);

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum LoopbackHost {
    Ipv4Loopback,
    Localhost,
}

impl LoopbackHost {
    pub(crate) const fn as_str(self) -> &'static str {
        match self {
            Self::Ipv4Loopback => "127.0.0.1",
            Self::Localhost => "localhost",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct LoopbackTarget {
    pub(crate) host: LoopbackHost,
    pub(crate) port: u16,
    pub(crate) path: String,
}

/// Returns a loopback listener target only when `auth_url`'s `redirect_uri`
/// exactly matches `expected_redirect_uri` and uses `http://127.0.0.1:<port><path>`
/// or `http://localhost:<port><path>`.
pub(crate) fn match_loopback_target(
    auth_url: &str,
    expected_redirect_uri: &str,
) -> Option<LoopbackTarget> {
    let target = parse_loopback_redirect_uri(expected_redirect_uri)?;
    let (_, query_and_frag) = auth_url.split_once('?')?;
    let query = query_and_frag
        .split_once('#')
        .map_or(query_and_frag, |(q, _)| q);
    let mut matched_value = None;
    for pair in query.split('&') {
        if pair.is_empty() {
            continue;
        }
        let (raw_key, raw_val) = pair.split_once('=').unwrap_or((pair, ""));
        if percent_decode(raw_key)?.as_str() == "redirect_uri" {
            if matched_value.is_some() {
                return None;
            }
            matched_value = Some(percent_decode(raw_val)?);
        }
    }
    (matched_value.as_deref() == Some(expected_redirect_uri)).then_some(target)
}

fn query_has_key(query: &str, target_key: &str) -> bool {
    query.split('&').any(|pair| {
        if pair.is_empty() {
            return false;
        }
        let (raw_key, _) = pair.split_once('=').unwrap_or((pair, ""));
        percent_decode(raw_key).as_deref() == Some(target_key)
    })
}

fn percent_decode(input: &str) -> Option<String> {
    let bytes = input.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        match bytes[i] {
            b'+' => {
                out.push(b' ');
                i += 1;
            }
            b'%' => {
                if i + 2 >= bytes.len() {
                    return None;
                }
                let hi = hex_val(bytes[i + 1])?;
                let lo = hex_val(bytes[i + 2])?;
                out.push((hi << 4) | lo);
                i += 3;
            }
            b => {
                out.push(b);
                i += 1;
            }
        }
    }
    String::from_utf8(out).ok()
}

fn hex_val(b: u8) -> Option<u8> {
    match b {
        b'0'..=b'9' => Some(b - b'0'),
        b'a'..=b'f' => Some(b - b'a' + 10),
        b'A'..=b'F' => Some(b - b'A' + 10),
        _ => None,
    }
}

fn parse_loopback_redirect_uri(uri: &str) -> Option<LoopbackTarget> {
    if uri.chars().any(char::is_control) || uri.contains('#') || uri.contains('?') {
        return None;
    }
    let (host, rest) = if let Some(rest) = uri.strip_prefix("http://127.0.0.1:") {
        (LoopbackHost::Ipv4Loopback, rest)
    } else {
        let rest = uri.strip_prefix("http://localhost:")?;
        (LoopbackHost::Localhost, rest)
    };
    let slash = rest.find('/')?;
    let port_str = &rest[..slash];
    let path = &rest[slash..];
    if port_str.is_empty() || !port_str.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    let port: u16 = port_str.parse().ok()?;
    if port == 0 || path.is_empty() {
        return None;
    }
    Some(LoopbackTarget {
        host,
        port,
        path: path.to_owned(),
    })
}

pub(crate) fn run(
    target: &LoopbackTarget,
    locale: &str,
    deadline_ms: u64,
    open_browser: impl FnOnce() -> bool,
    on_callback_received: impl FnOnce(),
    is_cancelled: impl Fn() -> bool,
    now_ms: impl Fn() -> u64,
) -> Result<Zeroizing<String>, WebAuthError> {
    let v4 =
        TcpListener::bind((Ipv4Addr::LOCALHOST, target.port)).map_err(|_| WebAuthError::Failed)?;
    let actual_port = v4.local_addr().map_err(|_| WebAuthError::Failed)?.port();
    let v6 = match target.host {
        LoopbackHost::Ipv4Loopback => None,
        LoopbackHost::Localhost => TcpListener::bind((Ipv6Addr::LOCALHOST, actual_port)).ok(),
    };
    run_with_listeners(
        v4,
        v6,
        target.host,
        actual_port,
        &target.path,
        locale,
        deadline_ms,
        open_browser,
        on_callback_received,
        is_cancelled,
        now_ms,
    )
}

#[allow(clippy::too_many_arguments)]
fn run_with_listeners(
    v4_listener: TcpListener,
    mut v6_listener: Option<TcpListener>,
    host: LoopbackHost,
    port: u16,
    expected_path: &str,
    locale: &str,
    deadline_ms: u64,
    open_browser: impl FnOnce() -> bool,
    on_callback_received: impl FnOnce(),
    is_cancelled: impl Fn() -> bool,
    now_ms: impl Fn() -> u64,
) -> Result<Zeroizing<String>, WebAuthError> {
    if !open_browser() {
        return Err(WebAuthError::Failed);
    }
    v4_listener
        .set_nonblocking(true)
        .map_err(|_| WebAuthError::Failed)?;
    if let Some(v6) = &v6_listener
        && v6.set_nonblocking(true).is_err()
    {
        v6_listener = None;
    }
    loop {
        if is_cancelled() {
            return Err(WebAuthError::Cancelled);
        }
        if now_ms() >= deadline_ms {
            return Err(WebAuthError::Failed);
        }
        let mut accepted_any = false;
        match v4_listener.accept() {
            Ok((mut stream, _)) => {
                accepted_any = true;
                if let Some(callback) =
                    handle_connection(&mut stream, host, port, expected_path, locale)
                {
                    let _ = stream.shutdown(Shutdown::Write);
                    on_callback_received();
                    return Ok(callback);
                }
                let _ = stream.shutdown(Shutdown::Write);
            }
            Err(err) if err.kind() == ErrorKind::WouldBlock => {}
            Err(_) => return Err(WebAuthError::Failed),
        }
        if let Some(v6) = &v6_listener {
            match v6.accept() {
                Ok((mut stream, _)) => {
                    accepted_any = true;
                    if let Some(callback) =
                        handle_connection(&mut stream, host, port, expected_path, locale)
                    {
                        let _ = stream.shutdown(Shutdown::Write);
                        on_callback_received();
                        return Ok(callback);
                    }
                    let _ = stream.shutdown(Shutdown::Write);
                }
                Err(err) if err.kind() == ErrorKind::WouldBlock => {}
                Err(_) => v6_listener = None,
            }
        }
        if !accepted_any {
            thread::sleep(POLL_INTERVAL);
        }
    }
}

enum ReadRequestResult {
    Complete(Zeroizing<Vec<u8>>),
    Empty,
    TooLarge,
    Error,
}

fn read_http_headers(stream: &mut TcpStream) -> ReadRequestResult {
    let mut buf = Zeroizing::new(Vec::with_capacity(1024));
    let mut chunk = Zeroizing::new([0u8; 1024]);
    loop {
        match stream.read(chunk.as_mut()) {
            Ok(0) => {
                return if buf.is_empty() {
                    ReadRequestResult::Empty
                } else {
                    ReadRequestResult::Error
                };
            }
            Ok(n) => {
                if buf.len().saturating_add(n) > MAX_REQUEST_BYTES {
                    return ReadRequestResult::TooLarge;
                }
                buf.extend_from_slice(&chunk[..n]);
                if header_end(&buf).is_some() {
                    return ReadRequestResult::Complete(buf);
                }
            }
            Err(err) if err.kind() == ErrorKind::Interrupted => continue,
            Err(_) => return ReadRequestResult::Error,
        }
    }
}

fn header_end(bytes: &[u8]) -> Option<usize> {
    if let Some(pos) = bytes.windows(4).position(|w| w == b"\r\n\r\n") {
        return Some(pos + 4);
    }
    bytes
        .windows(2)
        .position(|w| w == b"\n\n")
        .map(|pos| pos + 2)
}

fn handle_connection(
    stream: &mut TcpStream,
    host: LoopbackHost,
    port: u16,
    expected_path: &str,
    locale: &str,
) -> Option<Zeroizing<String>> {
    let _ = stream.set_read_timeout(Some(STREAM_IO_TIMEOUT));
    let _ = stream.set_write_timeout(Some(STREAM_IO_TIMEOUT));
    let _ = stream.set_nonblocking(false);

    let raw = match read_http_headers(stream) {
        ReadRequestResult::Complete(bytes) => bytes,
        ReadRequestResult::Empty | ReadRequestResult::Error => return None,
        ReadRequestResult::TooLarge => {
            write_plain_status(
                stream,
                "431 Request Header Fields Too Large",
                "Request too large.",
            );
            return None;
        }
    };
    let text = std::str::from_utf8(&raw).ok()?;
    let line = text.lines().next()?.trim_end_matches('\r');
    let mut parts = line.split(' ');
    let method = parts.next()?;
    let target = parts.next()?;
    let version = parts.next()?;
    if parts.next().is_some() || !matches!(version, "HTTP/1.0" | "HTTP/1.1") {
        write_plain_status(stream, "400 Bad Request", "Bad request.");
        return None;
    }
    if method != "GET" {
        write_plain_status(stream, "405 Method Not Allowed", "Method not allowed.");
        return None;
    }
    if !target.starts_with('/') || target.contains('#') || target.chars().any(char::is_control) {
        write_plain_status(stream, "400 Bad Request", "Bad request.");
        return None;
    }
    let (path, query) = match target.split_once('?') {
        Some((p, q)) => (p, Some(q)),
        None => (target, None),
    };
    if path == "/favicon.ico" {
        write_empty_status(stream, "204 No Content");
        return None;
    }
    if path != expected_path {
        write_plain_status(stream, "404 Not Found", "Not found.");
        return None;
    }
    let Some(query) = query.filter(|q| !q.is_empty()) else {
        write_plain_status(stream, "400 Bad Request", "Missing query parameters.");
        return None;
    };
    let has_code = query_has_key(query, "code");
    let has_error = query_has_key(query, "error");
    let has_state = query_has_key(query, "state");
    if !has_code && !has_error && !has_state {
        write_plain_status(stream, "400 Bad Request", "Missing OAuth parameters.");
        return None;
    }
    let html = result_html(has_code && !has_error, locale);
    write_html_ok(stream, &html);
    Some(Zeroizing::new(format!(
        "http://{}:{port}{target}",
        host.as_str()
    )))
}

fn write_empty_status(stream: &mut TcpStream, status: &str) {
    let response = format!(
        "HTTP/1.1 {status}\r\n\
         Cache-Control: no-store\r\n\
         Connection: close\r\n\
         Content-Length: 0\r\n\r\n"
    );
    let _ = stream.write_all(response.as_bytes());
    let _ = stream.flush();
}

fn write_plain_status(stream: &mut TcpStream, status: &str, body: &str) {
    let response = format!(
        "HTTP/1.1 {status}\r\n\
         Content-Type: text/plain; charset=utf-8\r\n\
         X-Content-Type-Options: nosniff\r\n\
         Cache-Control: no-store\r\n\
         Connection: close\r\n\
         Content-Length: {}\r\n\r\n{body}",
        body.len()
    );
    let _ = stream.write_all(response.as_bytes());
    let _ = stream.flush();
}

fn write_html_ok(stream: &mut TcpStream, body: &str) {
    let response = format!(
        "HTTP/1.1 200 OK\r\n\
         Content-Type: text/html; charset=utf-8\r\n\
         Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'\r\n\
         X-Content-Type-Options: nosniff\r\n\
         Cache-Control: no-store\r\n\
         Connection: close\r\n\
         Content-Length: {}\r\n\r\n{body}",
        body.len()
    );
    let _ = stream.write_all(response.as_bytes());
    let _ = stream.flush();
}

fn result_html(succeeded: bool, locale: &str) -> String {
    let zh = super::labels::ResolvedLocale::from_tag(locale).is_zh();
    let (lang, title, heading, detail) = match (succeeded, zh) {
        (true, true) => (
            "zh-CN",
            "Keeva 授权已完成",
            "授权已完成",
            "请返回 Keeva，你可以关闭此标签页。",
        ),
        (true, false) => (
            "en",
            "Keeva Authorization Complete",
            "Authorization complete",
            "Return to Keeva. You can close this tab.",
        ),
        (false, true) => (
            "zh-CN",
            "Keeva 授权未完成",
            "授权未完成",
            "请返回 Keeva 重试，你可以关闭此标签页。",
        ),
        (false, false) => (
            "en",
            "Keeva Authorization Incomplete",
            "Authorization did not complete",
            "Return to Keeva to try again. You can close this tab.",
        ),
    };
    let close_script = if succeeded {
        "<script>try{window.close();}catch(_){}</script>"
    } else {
        ""
    };
    format!(
        "<!doctype html>\
<html lang=\"{lang}\">\
<head>\
<meta charset=\"utf-8\">\
<meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">\
<title>{title}</title>\
<style>\
body{{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;\
font-family:system-ui,-apple-system,Segoe UI,Roboto,sans-serif;\
background:#f6f7f9;color:#111827}}\
main{{max-width:420px;margin:24px;padding:32px;border-radius:16px;\
background:#ffffff;box-shadow:0 8px 24px rgba(15,23,42,.08);text-align:center}}\
h1{{margin:0 0 12px;font-size:20px;font-weight:600}}\
p{{margin:0;font-size:14px;line-height:1.6;color:#4b5563}}\
@media (prefers-color-scheme:dark){{\
body{{background:#111318;color:#f3f4f6}}\
main{{background:#1b1f27;box-shadow:none;border:1px solid #2a303c}}\
p{{color:#9ca3af}}\
}}\
</style>\
</head>\
<body><main><h1>{heading}</h1><p>{detail}</p></main>{close_script}</body>\
</html>"
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::Arc;
    use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};

    fn send_raw(port: u16, request: &str) -> String {
        let mut stream = TcpStream::connect((Ipv4Addr::LOCALHOST, port)).unwrap();
        stream
            .set_read_timeout(Some(Duration::from_secs(2)))
            .unwrap();
        stream.write_all(request.as_bytes()).unwrap();
        let mut response = String::new();
        let _ = stream.read_to_string(&mut response);
        response
    }

    #[test]
    fn match_loopback_target_requires_exact_redirect_match() {
        let expected = "http://127.0.0.1:28741/auth/dropbox";
        let auth_url = "https://www.dropbox.com/oauth2/authorize?client_id=test&redirect_uri=http%3A%2F%2F127.0.0.1%3A28741%2Fauth%2Fdropbox&state=abc";
        assert_eq!(
            match_loopback_target(auth_url, expected),
            Some(LoopbackTarget {
                host: LoopbackHost::Ipv4Loopback,
                port: 28741,
                path: "/auth/dropbox".into(),
            })
        );
        let expected_onedrive = "http://localhost:28741/auth/onedrive";
        let onedrive_auth_url = "https://login.microsoftonline.com/common/oauth2/v2.0/authorize?client_id=synthetic&redirect_uri=http%3A%2F%2Flocalhost%3A28741%2Fauth%2Fonedrive&state=xyz";
        assert_eq!(
            match_loopback_target(onedrive_auth_url, expected_onedrive),
            Some(LoopbackTarget {
                host: LoopbackHost::Localhost,
                port: 28741,
                path: "/auth/onedrive".into(),
            })
        );
        assert!(
            match_loopback_target(onedrive_auth_url, "http://127.0.0.1:28741/auth/onedrive")
                .is_none()
        );
        assert!(match_loopback_target(auth_url, "keeva://auth/dropbox").is_none());
        assert!(match_loopback_target(auth_url, "http://127.0.0.1:28742/auth/dropbox").is_none());
        assert!(match_loopback_target(auth_url, "http://127.0.0.1:28741/other").is_none());
        assert!(match_loopback_target(auth_url, "http://localhost:28741/auth/dropbox").is_none());
        assert!(match_loopback_target(auth_url, "https://127.0.0.1:28741/auth/dropbox").is_none());
        let dup =
            format!("{auth_url}&redirect_uri=http%3A%2F%2F127.0.0.1%3A28741%2Fauth%2Fdropbox");
        assert!(match_loopback_target(&dup, expected).is_none());
    }

    #[test]
    fn loopback_listener_ignores_noise_and_returns_callback_with_html() {
        let listener = TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).unwrap();
        let port = listener.local_addr().unwrap().port();
        let opened = Arc::new(AtomicBool::new(false));
        let activated = Arc::new(AtomicBool::new(false));
        let opened_ref = opened.clone();
        let activated_ref = activated.clone();
        let worker = thread::spawn(move || {
            run_with_listeners(
                listener,
                None,
                LoopbackHost::Ipv4Loopback,
                port,
                "/auth/dropbox",
                "zh-CN",
                10_000,
                || {
                    opened_ref.store(true, Ordering::Release);
                    true
                },
                || activated_ref.store(true, Ordering::Release),
                || false,
                || 100,
            )
        });

        // Empty preconnect.
        drop(TcpStream::connect((Ipv4Addr::LOCALHOST, port)).unwrap());
        assert!(
            send_raw(port, "GET /favicon.ico HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n")
                .starts_with("HTTP/1.1 204")
        );
        assert!(
            send_raw(
                port,
                "GET /other?code=x HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n"
            )
            .starts_with("HTTP/1.1 404")
        );
        assert!(
            send_raw(
                port,
                "POST /auth/dropbox?code=x HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n"
            )
            .starts_with("HTTP/1.1 405")
        );
        let oversize = format!(
            "GET /auth/dropbox?code=x HTTP/1.1\r\nX-Pad: {}\r\n\r\n",
            "a".repeat(MAX_REQUEST_BYTES)
        );
        assert!(send_raw(port, &oversize).starts_with("HTTP/1.1 431"));
        assert!(
            send_raw(
                port,
                "GET /auth/dropbox HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n"
            )
            .starts_with("HTTP/1.1 400")
        );
        assert!(
            send_raw(
                port,
                "GET /auth/dropbox?probe=1 HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n"
            )
            .starts_with("HTTP/1.1 400")
        );

        let response = send_raw(
            port,
            "GET /auth/dropbox?code=synthetic&state=xyz HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n",
        );
        assert!(response.starts_with("HTTP/1.1 200 OK"));
        assert!(response.contains("授权已完成"));
        assert!(response.contains("window.close()"));

        let callback = worker.join().unwrap().unwrap();
        assert_eq!(
            callback.as_str(),
            format!("http://127.0.0.1:{port}/auth/dropbox?code=synthetic&state=xyz")
        );
        assert!(opened.load(Ordering::Acquire));
        assert!(activated.load(Ordering::Acquire));
    }

    #[test]
    fn loopback_listener_renders_error_page_for_oauth_error_query() {
        let listener = TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).unwrap();
        let port = listener.local_addr().unwrap().port();
        let worker = thread::spawn(move || {
            run_with_listeners(
                listener,
                None,
                LoopbackHost::Ipv4Loopback,
                port,
                "/auth/dropbox",
                "en-US",
                10_000,
                || true,
                || {},
                || false,
                || 100,
            )
        });
        let response = send_raw(
            port,
            "GET /auth/dropbox?error=access_denied&state=xyz HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n",
        );
        assert!(response.starts_with("HTTP/1.1 200 OK"));
        assert!(response.contains("Authorization did not complete"));
        assert!(!response.contains("window.close()"));
        let callback = worker.join().unwrap().unwrap();
        assert!(callback.ends_with("/auth/dropbox?error=access_denied&state=xyz"));
    }

    #[test]
    fn localhost_dual_stack_accepts_ipv4_and_ipv6_callbacks() {
        let v4 = TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).unwrap();
        let port = v4.local_addr().unwrap().port();
        let v6 = TcpListener::bind((Ipv6Addr::LOCALHOST, port)).ok();
        let worker = thread::spawn(move || {
            run_with_listeners(
                v4,
                v6,
                LoopbackHost::Localhost,
                port,
                "/auth/onedrive",
                "en-US",
                10_000,
                || true,
                || {},
                || false,
                || 100,
            )
        });
        let response = send_raw(
            port,
            "GET /auth/onedrive?code=synthetic-v4&state=s4 HTTP/1.1\r\nHost: localhost\r\n\r\n",
        );
        assert!(response.starts_with("HTTP/1.1 200 OK"));
        let callback = worker.join().unwrap().unwrap();
        assert_eq!(
            callback.as_str(),
            format!("http://localhost:{port}/auth/onedrive?code=synthetic-v4&state=s4")
        );

        let v4 = TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).unwrap();
        let port = v4.local_addr().unwrap().port();
        if let Ok(v6) = TcpListener::bind((Ipv6Addr::LOCALHOST, port)) {
            let worker = thread::spawn(move || {
                run_with_listeners(
                    v4,
                    Some(v6),
                    LoopbackHost::Localhost,
                    port,
                    "/auth/onedrive",
                    "en-US",
                    10_000,
                    || true,
                    || {},
                    || false,
                    || 100,
                )
            });
            let mut stream = TcpStream::connect((Ipv6Addr::LOCALHOST, port)).unwrap();
            stream
                .set_read_timeout(Some(Duration::from_secs(2)))
                .unwrap();
            stream
                .write_all(
                    b"GET /auth/onedrive?code=synthetic-v6&state=s6 HTTP/1.1\r\nHost: localhost\r\n\r\n",
                )
                .unwrap();
            let mut resp = String::new();
            let _ = stream.read_to_string(&mut resp);
            assert!(resp.starts_with("HTTP/1.1 200 OK"));
            let callback = worker.join().unwrap().unwrap();
            assert_eq!(
                callback.as_str(),
                format!("http://localhost:{port}/auth/onedrive?code=synthetic-v6&state=s6")
            );
        }
    }

    #[test]
    fn loopback_listener_respects_cancel_timeout_and_open_failure() {
        let listener = TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).unwrap();
        let port = listener.local_addr().unwrap().port();
        let cancelled = Arc::new(AtomicBool::new(false));
        let c = cancelled.clone();
        let worker = thread::spawn(move || {
            run_with_listeners(
                listener,
                None,
                LoopbackHost::Ipv4Loopback,
                port,
                "/auth/dropbox",
                "en",
                10_000,
                || true,
                || {},
                || c.load(Ordering::Acquire),
                || 100,
            )
        });
        cancelled.store(true, Ordering::Release);
        assert_eq!(worker.join().unwrap(), Err(WebAuthError::Cancelled));

        let listener = TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).unwrap();
        let port = listener.local_addr().unwrap().port();
        let now = AtomicU64::new(1_000);
        let res = run_with_listeners(
            listener,
            None,
            LoopbackHost::Ipv4Loopback,
            port,
            "/auth/dropbox",
            "en",
            1_000,
            || true,
            || {},
            || false,
            || now.load(Ordering::Acquire),
        );
        assert_eq!(res, Err(WebAuthError::Failed));

        let listener = TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).unwrap();
        let port = listener.local_addr().unwrap().port();
        let res = run_with_listeners(
            listener,
            None,
            LoopbackHost::Ipv4Loopback,
            port,
            "/auth/dropbox",
            "en",
            10_000,
            || false,
            || {},
            || false,
            || 100,
        );
        assert_eq!(res, Err(WebAuthError::Failed));
    }
}
