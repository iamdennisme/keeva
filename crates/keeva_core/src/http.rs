//! Bounded shared HTTPS policy and wire transport seam.
//!
//! Protocol and session flows stay in `remote` and `session`; this module owns
//! URL/header/redirect/budget/timeout/post-send-uncertainty policy and delegates
//! single-hop network I/O to [`HttpTransport`].

use flate2::read::{DeflateDecoder, GzDecoder, ZlibDecoder};
use std::{
    fmt,
    io::Read,
    sync::atomic::{AtomicBool, Ordering},
    time::Duration,
};
use zeroize::Zeroizing;

pub const MAX_STREAM_DOWNLOAD_BYTES: u64 = 512 * 1024 * 1024;
pub const DEFAULT_UPDATE_MAX_BYTES: u64 = 256 * 1024 * 1024;
const STREAM_MAX_TIMEOUT_MS: u64 = 900_000;
const STREAM_READ_CHUNK_BYTES: usize = 64 * 1024;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum StreamError {
    Http(HttpError),
    Cancelled,
    HostNotAllowed,
    Io,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum StreamSinkError {
    Cancelled,
    Io,
}

pub type StreamChunkSink<'a> = dyn FnMut(&[u8], Option<u64>) -> Result<(), StreamSinkError> + 'a;

#[derive(Clone, PartialEq, Eq)]
pub struct StreamGetRequest {
    pub url: String,
    pub headers: Vec<HttpHeader>,
    pub allowed_hosts: Vec<String>,
    pub max_response_bytes: u64,
    pub connect_timeout_ms: u64,
    pub total_timeout_ms: u64,
}

impl fmt::Debug for StreamGetRequest {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("StreamGetRequest")
            .field("allowed_hosts_len", &self.allowed_hosts.len())
            .field("max_response_bytes", &self.max_response_bytes)
            .field("connect_timeout_ms", &self.connect_timeout_ms)
            .field("total_timeout_ms", &self.total_timeout_ms)
            .finish_non_exhaustive()
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct StreamGetOutcome {
    pub status: u16,
    pub content_length: Option<u64>,
    pub bytes_written: u64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum HttpMethod {
    Get,
    Post,
    Put,
    Propfind,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum TransportPolicy {
    #[default]
    HttpsOnly,
    HttpsOrLanHttp,
}

/// Header names and values remain opaque outside the HTTP transport.
#[derive(Clone, PartialEq, Eq)]
pub struct HttpHeader {
    pub name: String,
    pub value: Zeroizing<String>,
}

impl fmt::Debug for HttpHeader {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("HttpHeader").finish_non_exhaustive()
    }
}

/// One bounded request for the shared Rust HTTP transport, not an OS capability.
#[derive(Clone, PartialEq, Eq)]
pub struct HttpRequest {
    pub method: HttpMethod,
    pub url: Zeroizing<String>,
    pub headers: Vec<HttpHeader>,
    pub body: Zeroizing<Vec<u8>>,
    pub max_response_bytes: u64,
    pub connect_timeout_ms: u64,
    pub total_timeout_ms: u64,
    pub mutating: bool,
    pub transport_policy: TransportPolicy,
}

impl fmt::Debug for HttpRequest {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("HttpRequest")
            .field("method", &self.method)
            .field("mutating", &self.mutating)
            .field("max_response_bytes", &self.max_response_bytes)
            .field("connect_timeout_ms", &self.connect_timeout_ms)
            .field("total_timeout_ms", &self.total_timeout_ms)
            .finish()
    }
}

/// Response bytes and headers remain opaque outside the shared Rust transport.
#[derive(Clone, PartialEq, Eq)]
pub struct HttpResponse {
    pub status: u16,
    pub headers: Vec<HttpHeader>,
    pub body: Zeroizing<Vec<u8>>,
}

impl fmt::Debug for HttpResponse {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("HttpResponse")
            .field("status", &self.status)
            .field("body_len", &self.body.len())
            .finish()
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum HttpError {
    InvalidUrl,
    PlaintextDisallowed,
    Tls,
    Network,
    Timeout,
    TooManyRedirects,
    TooLarge,
    /// A mutating request may have taken effect. Inspect the remote state before retrying.
    OutcomeUncertain,
    Unsupported,
}

/// Single-hop request passed across the [`HttpTransport`] wire seam.
#[derive(Clone, PartialEq, Eq)]
pub struct HttpWireRequest<'a> {
    pub method: HttpMethod,
    pub url: &'a str,
    pub headers: &'a [(String, Zeroizing<String>)],
    pub body: &'a [u8],
    pub connect_timeout: Duration,
    pub io_timeout: Duration,
    pub max_response_bytes: u64,
    pub transport_policy: TransportPolicy,
}

impl fmt::Debug for HttpWireRequest<'_> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("HttpWireRequest")
            .field("method", &self.method)
            .field("body_len", &self.body.len())
            .field("connect_timeout", &self.connect_timeout)
            .field("io_timeout", &self.io_timeout)
            .field("max_response_bytes", &self.max_response_bytes)
            .finish_non_exhaustive()
    }
}

/// Streaming body reader returned by [`HttpTransport::send_once`].
pub trait HttpWireBody: Send {
    fn read(&mut self, buf: &mut [u8]) -> Result<usize, HttpWireFailure>;
}

/// In-memory [`HttpWireBody`] adapter for tests and fixtures.
#[derive(Clone, PartialEq, Eq)]
pub struct SliceWireBody {
    bytes: Zeroizing<Vec<u8>>,
    offset: usize,
    max_chunk: usize,
}

impl SliceWireBody {
    pub fn new(bytes: impl Into<Zeroizing<Vec<u8>>>) -> Self {
        Self {
            bytes: bytes.into(),
            offset: 0,
            max_chunk: usize::MAX,
        }
    }

    pub fn from_slice(bytes: &[u8]) -> Self {
        Self::new(bytes.to_vec())
    }

    #[cfg(test)]
    pub fn with_max_chunk(mut self, max_chunk: usize) -> Self {
        self.max_chunk = max_chunk.max(1);
        self
    }
}

impl fmt::Debug for SliceWireBody {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("SliceWireBody")
            .field("remaining", &self.bytes.len().saturating_sub(self.offset))
            .finish_non_exhaustive()
    }
}

impl HttpWireBody for SliceWireBody {
    fn read(&mut self, buf: &mut [u8]) -> Result<usize, HttpWireFailure> {
        if buf.is_empty() || self.offset >= self.bytes.len() {
            return Ok(0);
        }
        let remaining = self.bytes.len() - self.offset;
        let count = remaining.min(buf.len()).min(self.max_chunk);
        buf[..count].copy_from_slice(&self.bytes[self.offset..self.offset + count]);
        self.offset += count;
        Ok(count)
    }
}

/// Single-hop raw response returned from [`HttpTransport::send_once`].
///
/// Header values remain raw bytes so allowlist filtering precedes UTF-8 decoding.
pub struct HttpWireResponse {
    pub status: u16,
    pub headers: Vec<(String, Zeroizing<Vec<u8>>)>,
    pub body: Box<dyn HttpWireBody>,
}

impl fmt::Debug for HttpWireResponse {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("HttpWireResponse")
            .field("status", &self.status)
            .field("header_count", &self.headers.len())
            .finish_non_exhaustive()
    }
}

/// Typed wire failure preserving whether bytes could have been sent on the wire.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum HttpWireFailure {
    BeforeSend {
        kind: HttpError,
        detail: Option<crate::SystemErrorDetail>,
    },
    AfterSend {
        kind: HttpError,
        detail: Option<crate::SystemErrorDetail>,
    },
}

/// Low-level single-hop HTTPS transport adapter interface.
pub trait HttpTransport: Send + Sync {
    fn send_once(&self, req: &HttpWireRequest<'_>) -> Result<HttpWireResponse, HttpWireFailure>;
}

const MIN_TIMEOUT_MS: u64 = 100;
const MAX_TIMEOUT_MS: u64 = 120_000;
const MAX_REDIRECTS: usize = 5;
const MAX_HEADERS: usize = 32;
const MAX_HEADER_BYTES: usize = 8 * 1024;
const READ_CHUNK_BYTES: usize = 8192;

struct Failure(HttpError, Option<crate::SystemErrorDetail>);

impl From<HttpError> for Failure {
    fn from(error: HttpError) -> Self {
        Self(error, None)
    }
}

/// Executes a bounded HTTPS request with policy validation, redirects, budgets, and uncertainty tracking.
pub fn execute(
    request: HttpRequest,
    transport: &dyn HttpTransport,
    clock: &dyn crate::Clock,
) -> (
    Result<HttpResponse, HttpError>,
    Option<crate::SystemErrorDetail>,
) {
    match perform_request(request, transport, clock) {
        Ok(response) => (Ok(response), None),
        Err(Failure(error, detail)) => (Err(error), detail),
    }
}

/// Executes a bounded streaming HTTPS GET with a per-hop host allowlist and cancellation flag.
///
/// Leaves [`execute`] untouched for small in-memory requests while supporting large
/// installer downloads up to [`MAX_STREAM_DOWNLOAD_BYTES`].
pub fn execute_streaming_get(
    request: StreamGetRequest,
    transport: &dyn HttpTransport,
    clock: &dyn crate::Clock,
    cancel: &AtomicBool,
    on_chunk: &mut StreamChunkSink<'_>,
) -> (
    Result<StreamGetOutcome, StreamError>,
    Option<crate::SystemErrorDetail>,
) {
    match perform_streaming_get(request, transport, clock, cancel, on_chunk) {
        Ok(outcome) => (Ok(outcome), None),
        Err((error, detail)) => (Err(error), detail),
    }
}

fn is_host_allowed(url: &url::Url, allowed_hosts: &[String]) -> bool {
    if allowed_hosts.is_empty() {
        return false;
    }
    if url.port().is_some_and(|port| port != 443) {
        return false;
    }
    let Some(host) = url.host_str() else {
        return false;
    };
    allowed_hosts
        .iter()
        .any(|allowed| !allowed.is_empty() && host.eq_ignore_ascii_case(allowed))
}

fn perform_streaming_get(
    request: StreamGetRequest,
    transport: &dyn HttpTransport,
    clock: &dyn crate::Clock,
    cancel: &AtomicBool,
    on_chunk: &mut StreamChunkSink<'_>,
) -> Result<StreamGetOutcome, (StreamError, Option<crate::SystemErrorDetail>)> {
    if cancel.load(Ordering::Acquire) {
        return Err((StreamError::Cancelled, None));
    }
    let mut url = validate_url(&request.url, TransportPolicy::HttpsOnly)
        .map_err(|e| (StreamError::Http(e), None))?;
    if !is_host_allowed(&url, &request.allowed_hosts) {
        return Err((StreamError::HostNotAllowed, None));
    }
    let mut outbound_headers =
        prepare_outbound_headers(&request.headers).map_err(|e| (StreamError::Http(e), None))?;
    let total_budget_ms = request
        .total_timeout_ms
        .clamp(MIN_TIMEOUT_MS, STREAM_MAX_TIMEOUT_MS);
    let connect_budget_ms = request
        .connect_timeout_ms
        .clamp(MIN_TIMEOUT_MS, MAX_TIMEOUT_MS);
    let cap = request.max_response_bytes.min(MAX_STREAM_DOWNLOAD_BYTES);
    let started_ms = clock.monotonic_ms();

    for hops in 0..=MAX_REDIRECTS {
        if cancel.load(Ordering::Acquire) {
            return Err((StreamError::Cancelled, None));
        }
        let remaining_ms = if hops == 0 {
            total_budget_ms
        } else {
            total_budget_ms.saturating_sub(clock.monotonic_ms().saturating_sub(started_ms))
        };
        if remaining_ms == 0 {
            return Err((StreamError::Http(HttpError::Timeout), None));
        }
        let wire_req = HttpWireRequest {
            method: HttpMethod::Get,
            url: url.as_str(),
            headers: &outbound_headers,
            body: &[],
            connect_timeout: Duration::from_millis(connect_budget_ms.min(remaining_ms)),
            io_timeout: Duration::from_millis(remaining_ms),
            max_response_bytes: cap,
            transport_policy: TransportPolicy::HttpsOnly,
        };
        let mut response = transport.send_once(&wire_req).map_err(|failure| {
            let Failure(err, detail) = map_wire_failure(failure, false);
            (StreamError::Http(err), detail)
        })?;
        let headers = allowed_headers(&response.headers)
            .map_err(|Failure(err, detail)| (StreamError::Http(err), detail))?;
        if matches!(response.status, 301 | 302 | 303 | 307 | 308)
            && let Some(location) = headers
                .iter()
                .find(|header| header.name == "location")
                .map(|header| header.value.as_str())
        {
            if hops == MAX_REDIRECTS {
                return Err((StreamError::Http(HttpError::TooManyRedirects), None));
            }
            if location.chars().any(char::is_control) {
                return Err((StreamError::Http(HttpError::InvalidUrl), None));
            }
            let next = url
                .join(location)
                .map_err(|_| (StreamError::Http(HttpError::InvalidUrl), None))?;
            let next = validate_url(next.as_str(), TransportPolicy::HttpsOnly)
                .map_err(|e| (StreamError::Http(e), None))?;
            if !is_host_allowed(&next, &request.allowed_hosts) {
                return Err((StreamError::HostNotAllowed, None));
            }
            if next.origin() != url.origin() {
                outbound_headers.retain(|(name, _)| {
                    !name.eq_ignore_ascii_case("authorization")
                        && !name.eq_ignore_ascii_case("cookie")
                        && !name.eq_ignore_ascii_case("proxy-authorization")
                });
            }
            url = next;
            continue;
        }
        if parse_response_encoding(&headers)
            .map_err(|Failure(err, detail)| (StreamError::Http(err), detail))?
            != ResponseEncoding::Identity
        {
            return Err((StreamError::Http(HttpError::Unsupported), None));
        }
        let declared = parse_declared_content_length(&headers, cap)
            .map_err(|Failure(err, detail)| (StreamError::Http(err), detail))?;
        let body_declared = if response.status == 304 {
            None
        } else {
            declared
        };
        if !(200..300).contains(&response.status) {
            return Ok(StreamGetOutcome {
                status: response.status,
                content_length: body_declared,
                bytes_written: 0,
            });
        }
        let mut chunk = vec![0u8; STREAM_READ_CHUNK_BYTES];
        let mut bytes_written: u64 = 0;
        loop {
            if cancel.load(Ordering::Acquire) {
                return Err((StreamError::Cancelled, None));
            }
            let count = read_next_chunk(
                response.body.as_mut(),
                &mut chunk,
                started_ms,
                total_budget_ms,
                false,
                clock,
            )
            .map_err(|Failure(err, detail)| (StreamError::Http(err), detail))?;
            if count == 0 {
                break;
            }
            let next_total = bytes_written.saturating_add(count as u64);
            if next_total > cap {
                return Err((StreamError::Http(HttpError::TooLarge), None));
            }
            if let Some(expected) = body_declared
                && next_total > expected
            {
                return Err((StreamError::Http(HttpError::Network), None));
            }
            on_chunk(&chunk[..count], body_declared).map_err(|sink_err| match sink_err {
                StreamSinkError::Cancelled => (StreamError::Cancelled, None),
                StreamSinkError::Io => (StreamError::Io, None),
            })?;
            bytes_written = next_total;
        }
        if let Some(expected) = body_declared
            && bytes_written != expected
        {
            return Err((StreamError::Http(HttpError::Network), None));
        }
        if clock.monotonic_ms().saturating_sub(started_ms) >= total_budget_ms {
            return Err((StreamError::Http(HttpError::Timeout), None));
        }
        return Ok(StreamGetOutcome {
            status: response.status,
            content_length: body_declared,
            bytes_written,
        });
    }
    Err((StreamError::Http(HttpError::TooManyRedirects), None))
}

fn perform_request(
    request: HttpRequest,
    transport: &dyn HttpTransport,
    clock: &dyn crate::Clock,
) -> Result<HttpResponse, Failure> {
    let mut url = validate_url(&request.url, request.transport_policy)?;
    let mut outbound_headers = prepare_outbound_headers(&request.headers)?;
    let total_budget_ms = request
        .total_timeout_ms
        .clamp(MIN_TIMEOUT_MS, MAX_TIMEOUT_MS);
    let connect_budget_ms = request
        .connect_timeout_ms
        .clamp(MIN_TIMEOUT_MS, MAX_TIMEOUT_MS);
    let cap = request
        .max_response_bytes
        .min(crate::MAX_DATABASE_BYTES as u64);
    let may_redirect =
        request.method == HttpMethod::Get && request.body.is_empty() && !request.mutating;
    let started_ms = clock.monotonic_ms();

    for hops in 0..=MAX_REDIRECTS {
        let remaining_ms = if hops == 0 {
            total_budget_ms
        } else {
            total_budget_ms.saturating_sub(clock.monotonic_ms().saturating_sub(started_ms))
        };
        if remaining_ms == 0 {
            return Err(timeout_failure(request.mutating));
        }
        let wire_req = HttpWireRequest {
            method: request.method,
            url: url.as_str(),
            headers: &outbound_headers,
            body: request.body.as_slice(),
            connect_timeout: Duration::from_millis(connect_budget_ms.min(remaining_ms)),
            io_timeout: Duration::from_millis(remaining_ms),
            max_response_bytes: cap,
            transport_policy: request.transport_policy,
        };
        let mut response = transport
            .send_once(&wire_req)
            .map_err(|failure| map_wire_failure(failure, request.mutating))?;
        let headers = allowed_headers(&response.headers)
            .map_err(|failure| response_failure(failure, request.mutating))?;
        if may_redirect
            && matches!(response.status, 301 | 302 | 303 | 307 | 308)
            && let Some(location) = headers
                .iter()
                .find(|header| header.name == "location")
                .map(|header| header.value.as_str())
        {
            if hops == MAX_REDIRECTS {
                return Err(HttpError::TooManyRedirects.into());
            }
            if location.chars().any(char::is_control) {
                return Err(HttpError::InvalidUrl.into());
            }
            let next = url.join(location).map_err(|_| HttpError::InvalidUrl)?;
            let next = validate_url(next.as_str(), request.transport_policy)?;
            match url.scheme() {
                "https" => {
                    if next.scheme() != "https" {
                        return Err(HttpError::PlaintextDisallowed.into());
                    }
                }
                "http" => {
                    let same_origin = next.origin() == url.origin();
                    let same_host_https_upgrade =
                        next.scheme() == "https" && next.host() == url.host();
                    if !same_origin && !same_host_https_upgrade {
                        return Err(HttpError::PlaintextDisallowed.into());
                    }
                }
                _ => return Err(HttpError::PlaintextDisallowed.into()),
            }
            if next.origin() != url.origin() {
                outbound_headers.retain(|(name, _)| !name.eq_ignore_ascii_case("authorization"));
            }
            url = next;
            continue;
        }
        let encoding = parse_response_encoding(&headers)
            .map_err(|failure| response_failure(failure, request.mutating))?;
        let declared = parse_declared_content_length(&headers, cap)
            .map_err(|failure| response_failure(failure, request.mutating))?;
        // A 304 Content-Length describes the selected representation, not a message body.
        let body_declared = if response.status == 304 {
            None
        } else {
            declared
        };
        let mut headers = headers;
        let mut body = read_response_body(
            response.body.as_mut(),
            body_declared,
            cap,
            started_ms,
            total_budget_ms,
            request.mutating,
            clock,
        )?;
        if encoding != ResponseEncoding::Identity {
            if !(matches!(response.status, 204 | 304) && body.is_empty()) {
                body = decode_response_body(body, encoding, cap, request.mutating)?;
            }
            headers.retain(|header| {
                header.name != "content-encoding" && header.name != "content-length"
            });
        }
        if clock.monotonic_ms().saturating_sub(started_ms) >= total_budget_ms {
            return Err(timeout_failure(request.mutating));
        }
        return Ok(HttpResponse {
            status: response.status,
            headers,
            body,
        });
    }
    Err(HttpError::TooManyRedirects.into())
}

fn prepare_outbound_headers(
    headers: &[HttpHeader],
) -> Result<Vec<(String, Zeroizing<String>)>, HttpError> {
    if headers.len() > MAX_HEADERS {
        return Err(HttpError::TooLarge);
    }
    let mut outbound = Vec::with_capacity(headers.len() + 1);
    for header in headers {
        if header.name.len().saturating_add(header.value.len()) > MAX_HEADER_BYTES {
            return Err(HttpError::TooLarge);
        }
        if !is_valid_header_name(&header.name) || !is_valid_header_value(&header.value) {
            return Err(HttpError::InvalidUrl);
        }
        if !header.name.eq_ignore_ascii_case("accept-encoding") {
            outbound.push((header.name.clone(), header.value.clone()));
        }
    }
    outbound.push((
        "Accept-Encoding".to_owned(),
        Zeroizing::new("identity".to_owned()),
    ));
    Ok(outbound)
}

fn is_valid_header_name(name: &str) -> bool {
    !name.is_empty()
        && name.bytes().all(|b| {
            b.is_ascii_alphanumeric()
                || matches!(
                    b,
                    b'!' | b'#'
                        | b'$'
                        | b'%'
                        | b'&'
                        | b'\''
                        | b'*'
                        | b'+'
                        | b'-'
                        | b'.'
                        | b'^'
                        | b'_'
                        | b'`'
                        | b'|'
                        | b'~'
                )
        })
}

fn is_valid_header_value(value: &str) -> bool {
    value.bytes().all(|b| (b >= 32 && b != 127) || b == b'\t')
}

fn has_raw_userinfo(raw: &str) -> bool {
    let Some((_, remainder)) = raw.split_once(':') else {
        return false;
    };
    let authority = remainder
        .trim_start_matches(['/', '\\'])
        .split(['/', '\\', '?', '#'])
        .next()
        .unwrap_or_default();
    authority.contains('@')
}

fn is_allowed_lan_ipv4(ip: core::net::Ipv4Addr) -> bool {
    let octets = ip.octets();
    let is_cgnat = octets[0] == 100 && (octets[1] & 0xc0) == 64;
    ip.is_loopback() || ip.is_private() || is_cgnat
}

fn is_allowed_lan_host(host: url::Host<&str>) -> bool {
    match host {
        url::Host::Domain(domain) => domain.eq_ignore_ascii_case("localhost"),
        url::Host::Ipv4(ip) => is_allowed_lan_ipv4(ip),
        url::Host::Ipv6(ip) => {
            ip.is_loopback()
                || ip.is_unique_local()
                || ip.to_ipv4_mapped().is_some_and(is_allowed_lan_ipv4)
        }
    }
}

pub fn is_allowed_lan_http_url(raw: &str) -> bool {
    if raw.chars().any(char::is_control) || has_raw_userinfo(raw) {
        return false;
    }
    let Ok(url) = url::Url::parse(raw) else {
        return false;
    };
    url.scheme() == "http"
        && url.username().is_empty()
        && url.password().is_none()
        && url.fragment().is_none()
        && url.host().is_some_and(is_allowed_lan_host)
}

fn validate_url(value: &str, policy: TransportPolicy) -> Result<url::Url, HttpError> {
    if value.chars().any(char::is_control) || has_raw_userinfo(value) {
        return Err(HttpError::InvalidUrl);
    }
    let url = url::Url::parse(value).map_err(|_| HttpError::InvalidUrl)?;
    match url.scheme() {
        "https" => {}
        "http" => match policy {
            TransportPolicy::HttpsOnly => return Err(HttpError::PlaintextDisallowed),
            TransportPolicy::HttpsOrLanHttp => {
                if !url.host().is_some_and(is_allowed_lan_host) {
                    return Err(HttpError::PlaintextDisallowed);
                }
            }
        },
        _ => return Err(HttpError::PlaintextDisallowed),
    }
    if url.host_str().is_none() || !url.username().is_empty() || url.password().is_some() {
        return Err(HttpError::InvalidUrl);
    }
    Ok(url)
}

fn allowed_headers(
    raw_headers: &[(String, Zeroizing<Vec<u8>>)],
) -> Result<Vec<HttpHeader>, Failure> {
    let mut allowed = Vec::new();
    for (name, value) in raw_headers {
        let Some(canonical) = canonical_allowed_header_name(name) else {
            continue;
        };
        if allowed.len() == MAX_HEADERS
            || canonical.len().saturating_add(value.len()) > MAX_HEADER_BYTES
        {
            return Err(HttpError::TooLarge.into());
        }
        let text = std::str::from_utf8(value.as_slice()).map_err(|_| HttpError::Network)?;
        allowed.push(HttpHeader {
            name: canonical.to_owned(),
            value: Zeroizing::new(text.to_owned()),
        });
    }
    Ok(allowed)
}

const ALLOWED_RESPONSE_HEADERS: &[&str] = &[
    "etag",
    "content-type",
    "content-length",
    "content-encoding",
    "dropbox-api-result",
    "retry-after",
    "location",
    "www-authenticate",
];

fn canonical_allowed_header_name(name: &str) -> Option<&'static str> {
    ALLOWED_RESPONSE_HEADERS
        .iter()
        .copied()
        .find(|allowed| name.eq_ignore_ascii_case(allowed))
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum ResponseEncoding {
    Identity,
    Gzip,
    Deflate,
}

fn parse_response_encoding(headers: &[HttpHeader]) -> Result<ResponseEncoding, Failure> {
    let mut selected = ResponseEncoding::Identity;
    for header in headers {
        if header.name != "content-encoding" {
            continue;
        }
        for raw_token in header.value.split(',') {
            let token = raw_token.trim();
            if token.is_empty() || token.eq_ignore_ascii_case("identity") {
                continue;
            }
            if selected != ResponseEncoding::Identity {
                return Err(HttpError::Unsupported.into());
            }
            if token.eq_ignore_ascii_case("gzip") || token.eq_ignore_ascii_case("x-gzip") {
                selected = ResponseEncoding::Gzip;
            } else if token.eq_ignore_ascii_case("deflate") {
                selected = ResponseEncoding::Deflate;
            } else {
                return Err(HttpError::Unsupported.into());
            }
        }
    }
    Ok(selected)
}

fn read_decoded_bounded(
    reader: &mut dyn Read,
    cap: u64,
    mutating: bool,
) -> Result<Zeroizing<Vec<u8>>, Failure> {
    let mut chunk = Zeroizing::new([0u8; READ_CHUNK_BYTES]);
    let mut out = Zeroizing::new(Vec::new());
    loop {
        match reader.read(&mut *chunk) {
            Ok(0) => return Ok(out),
            Ok(count) => {
                let next_len = (out.len() as u64).saturating_add(count as u64);
                if next_len > cap {
                    return Err(response_failure(HttpError::TooLarge.into(), mutating));
                }
                out.extend_from_slice(&chunk[..count]);
            }
            Err(_) => return Err(response_failure(HttpError::Network.into(), mutating)),
        }
    }
}

fn decode_response_body(
    raw: Zeroizing<Vec<u8>>,
    encoding: ResponseEncoding,
    cap: u64,
    mutating: bool,
) -> Result<Zeroizing<Vec<u8>>, Failure> {
    if raw.is_empty() {
        return Err(response_failure(HttpError::Network.into(), mutating));
    }
    match encoding {
        ResponseEncoding::Identity => Ok(raw),
        ResponseEncoding::Gzip => {
            let mut decoder = GzDecoder::new(raw.as_slice());
            read_decoded_bounded(&mut decoder, cap, mutating)
        }
        ResponseEncoding::Deflate => {
            let mut zlib = ZlibDecoder::new(raw.as_slice());
            let mut chunk = Zeroizing::new([0u8; READ_CHUNK_BYTES]);
            let mut out = Zeroizing::new(Vec::new());
            match zlib.read(&mut *chunk) {
                Ok(0) => Ok(out),
                Ok(count) => {
                    if (count as u64) > cap {
                        return Err(response_failure(HttpError::TooLarge.into(), mutating));
                    }
                    out.extend_from_slice(&chunk[..count]);
                    loop {
                        match zlib.read(&mut *chunk) {
                            Ok(0) => return Ok(out),
                            Ok(n) => {
                                let next_len = (out.len() as u64).saturating_add(n as u64);
                                if next_len > cap {
                                    return Err(response_failure(
                                        HttpError::TooLarge.into(),
                                        mutating,
                                    ));
                                }
                                out.extend_from_slice(&chunk[..n]);
                            }
                            Err(_) => {
                                return Err(response_failure(HttpError::Network.into(), mutating));
                            }
                        }
                    }
                }
                Err(_) => {
                    let mut raw_deflate = DeflateDecoder::new(raw.as_slice());
                    read_decoded_bounded(&mut raw_deflate, cap, mutating)
                }
            }
        }
    }
}

fn parse_declared_content_length(headers: &[HttpHeader], cap: u64) -> Result<Option<u64>, Failure> {
    let mut declared: Option<u64> = None;
    for header in headers {
        if header.name == "content-length" {
            let value = header.value.as_str();
            let parsed = (!value.is_empty() && value.bytes().all(|b| b.is_ascii_digit()))
                .then(|| value.parse::<u64>().ok())
                .flatten()
                .ok_or(HttpError::Network)?;
            if let Some(prev) = declared
                && prev != parsed
            {
                return Err(HttpError::Network.into());
            }
            if parsed > cap {
                return Err(HttpError::TooLarge.into());
            }
            declared = Some(parsed);
        }
    }
    Ok(declared)
}

fn read_response_body(
    reader: &mut dyn HttpWireBody,
    declared: Option<u64>,
    cap: u64,
    started_ms: u64,
    total_budget_ms: u64,
    mutating: bool,
    clock: &dyn crate::Clock,
) -> Result<Zeroizing<Vec<u8>>, Failure> {
    let mut chunk = Zeroizing::new([0u8; READ_CHUNK_BYTES]);
    if let Some(length) = declared {
        // Validated Content-Length (<= cap <= MAX_DATABASE_BYTES) fits in usize and bounds allocation.
        let mut body = Zeroizing::new(Vec::with_capacity(length as usize));
        loop {
            let count = read_next_chunk(
                reader,
                &mut *chunk,
                started_ms,
                total_budget_ms,
                mutating,
                clock,
            )?;
            if count == 0 {
                break;
            }
            let next_len = (body.len() as u64).saturating_add(count as u64);
            if next_len > cap {
                return Err(response_failure(HttpError::TooLarge.into(), mutating));
            }
            if next_len > length {
                return Err(response_failure(HttpError::Network.into(), mutating));
            }
            body.extend_from_slice(&chunk[..count]);
        }
        if body.len() as u64 != length {
            return Err(response_failure(HttpError::Network.into(), mutating));
        }
        return Ok(body);
    }

    let mut chunks: Vec<Zeroizing<Vec<u8>>> = Vec::new();
    let mut total = 0usize;
    loop {
        let count = read_next_chunk(
            reader,
            &mut *chunk,
            started_ms,
            total_budget_ms,
            mutating,
            clock,
        )?;
        if count == 0 {
            break;
        }
        let Some(next_total) = total.checked_add(count) else {
            return Err(response_failure(HttpError::TooLarge.into(), mutating));
        };
        if next_total as u64 > cap {
            return Err(response_failure(HttpError::TooLarge.into(), mutating));
        }
        total = next_total;
        chunks.push(Zeroizing::new(chunk[..count].to_vec()));
    }
    let mut body = Zeroizing::new(Vec::with_capacity(total));
    for part in &chunks {
        body.extend_from_slice(part);
    }
    Ok(body)
}

fn read_next_chunk(
    reader: &mut dyn HttpWireBody,
    chunk: &mut [u8],
    started_ms: u64,
    total_budget_ms: u64,
    mutating: bool,
    clock: &dyn crate::Clock,
) -> Result<usize, Failure> {
    if clock.monotonic_ms().saturating_sub(started_ms) >= total_budget_ms {
        return Err(timeout_failure(mutating));
    }
    let count = reader
        .read(chunk)
        .map_err(|failure| response_failure(map_wire_failure(failure, false), mutating))?;
    if count > chunk.len() {
        return Err(response_failure(HttpError::Network.into(), mutating));
    }
    Ok(count)
}

fn map_wire_failure(failure: HttpWireFailure, mutating: bool) -> Failure {
    match failure {
        HttpWireFailure::BeforeSend { kind, detail } => Failure(kind, detail),
        HttpWireFailure::AfterSend { kind, detail } => Failure(
            if mutating {
                HttpError::OutcomeUncertain
            } else {
                kind
            },
            detail,
        ),
    }
}

fn response_failure(Failure(error, detail): Failure, mutating: bool) -> Failure {
    Failure(
        if mutating {
            HttpError::OutcomeUncertain
        } else {
            error
        },
        detail,
    )
}

fn timeout_failure(mutating: bool) -> Failure {
    if mutating {
        HttpError::OutcomeUncertain
    } else {
        HttpError::Timeout
    }
    .into()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{SystemErrorDetail, SystemErrorDomain};
    use std::collections::VecDeque;
    use std::sync::{
        Mutex,
        atomic::{AtomicU64, Ordering},
    };

    struct FakeClock {
        monotonic: AtomicU64,
    }

    impl FakeClock {
        fn new(initial_ms: u64) -> Self {
            Self {
                monotonic: AtomicU64::new(initial_ms),
            }
        }

        fn advance(&self, delta_ms: u64) {
            self.monotonic.fetch_add(delta_ms, Ordering::SeqCst);
        }
    }

    impl crate::Clock for FakeClock {
        fn wall_ms(&self) -> u64 {
            1_700_000_000_000
        }

        fn monotonic_ms(&self) -> u64 {
            self.monotonic.load(Ordering::SeqCst)
        }
    }

    #[derive(Clone)]
    struct RecordedWireRequest {
        method: HttpMethod,
        url: String,
        headers: Vec<(String, String)>,
        body: Vec<u8>,
        connect_timeout: Duration,
        io_timeout: Duration,
        max_response_bytes: u64,
    }

    type WireStep =
        Box<dyn FnOnce(&HttpWireRequest<'_>) -> Result<HttpWireResponse, HttpWireFailure> + Send>;

    struct FakeTransport {
        steps: Mutex<VecDeque<WireStep>>,
        recorded: Mutex<Vec<RecordedWireRequest>>,
    }

    impl FakeTransport {
        fn new() -> Self {
            Self {
                steps: Mutex::new(VecDeque::new()),
                recorded: Mutex::new(Vec::new()),
            }
        }

        fn push_fn<F>(&self, step: F)
        where
            F: FnOnce(&HttpWireRequest<'_>) -> Result<HttpWireResponse, HttpWireFailure>
                + Send
                + 'static,
        {
            self.steps.lock().unwrap().push_back(Box::new(step));
        }

        fn push(&self, result: Result<HttpWireResponse, HttpWireFailure>) {
            self.push_fn(move |_| result);
        }

        fn recorded(&self) -> Vec<RecordedWireRequest> {
            self.recorded.lock().unwrap().clone()
        }
    }

    impl HttpTransport for FakeTransport {
        fn send_once(
            &self,
            req: &HttpWireRequest<'_>,
        ) -> Result<HttpWireResponse, HttpWireFailure> {
            self.recorded.lock().unwrap().push(RecordedWireRequest {
                method: req.method,
                url: req.url.to_owned(),
                headers: req
                    .headers
                    .iter()
                    .map(|(k, v)| (k.clone(), v.as_str().to_owned()))
                    .collect(),
                body: req.body.to_vec(),
                connect_timeout: req.connect_timeout,
                io_timeout: req.io_timeout,
                max_response_bytes: req.max_response_bytes,
            });
            let step = self
                .steps
                .lock()
                .unwrap()
                .pop_front()
                .expect("unexpected send_once call");
            step(req)
        }
    }

    fn base_request(url: &str) -> HttpRequest {
        HttpRequest {
            method: HttpMethod::Get,
            url: Zeroizing::new(url.to_owned()),
            headers: Vec::new(),
            body: Zeroizing::new(Vec::new()),
            max_response_bytes: 1024,
            connect_timeout_ms: 1_000,
            total_timeout_ms: 2_000,
            mutating: false,
            transport_policy: TransportPolicy::HttpsOnly,
        }
    }

    fn wire_response(status: u16, headers: &[(&str, &[u8])], body: &[u8]) -> HttpWireResponse {
        HttpWireResponse {
            status,
            headers: headers
                .iter()
                .map(|(k, v)| ((*k).to_owned(), Zeroizing::new((*v).to_vec())))
                .collect(),
            body: Box::new(SliceWireBody::from_slice(body)),
        }
    }

    #[test]
    fn wire_types_redact_sensitive_payloads_in_debug() {
        let sentinel = "synthetic-wire-sensitive-sentinel";
        let byte_numbers = format!("{:?}", sentinel.as_bytes());
        let req_headers = vec![(sentinel.to_owned(), Zeroizing::new(sentinel.to_owned()))];
        let res_headers = vec![(
            sentinel.to_owned(),
            Zeroizing::new(sentinel.as_bytes().to_vec()),
        )];
        let wire_req = HttpWireRequest {
            method: HttpMethod::Put,
            url: sentinel,
            headers: &req_headers,
            body: sentinel.as_bytes(),
            connect_timeout: Duration::from_millis(500),
            io_timeout: Duration::from_millis(2000),
            max_response_bytes: 4096,
            transport_policy: TransportPolicy::HttpsOnly,
        };
        let wire_body = SliceWireBody::from_slice(sentinel.as_bytes());
        let wire_res = HttpWireResponse {
            status: 200,
            headers: res_headers,
            body: Box::new(wire_body.clone()),
        };
        for text in [
            format!("{wire_req:?}"),
            format!("{wire_req:#?}"),
            format!("{wire_body:?}"),
            format!("{wire_body:#?}"),
            format!("{wire_res:?}"),
            format!("{wire_res:#?}"),
        ] {
            assert!(!text.contains(sentinel));
            assert!(!text.contains(&byte_numbers));
        }
        let failure = HttpWireFailure::BeforeSend {
            kind: HttpError::Tls,
            detail: Some(SystemErrorDetail::new(SystemErrorDomain::Tls, 1)),
        };
        assert!(format!("{failure:?}").contains("BeforeSend"));
    }

    #[test]
    fn not_modified_304_with_representation_content_length_allows_empty_body() {
        let transport = FakeTransport::new();
        transport.push(Ok(wire_response(304, &[("Content-Length", b"4096")], b"")));
        let clock = FakeClock::new(1_000);
        let mut req = base_request("https://example.test/vault.kdbx");
        req.max_response_bytes = 4096;
        let (response, detail) = execute(req, &transport, &clock);
        let response = response.expect("304 has no representation body");
        assert_eq!(detail, None);
        assert_eq!(response.status, 304);
        assert!(response.body.is_empty());
    }

    #[test]
    fn basic_execute_forwards_wire_request_and_returns_response() {
        let transport = FakeTransport::new();
        transport.push(Ok(wire_response(200, &[], b"ok")));
        let clock = FakeClock::new(1_000);
        let mut req = base_request("https://example.test/vault.kdbx");
        req.method = HttpMethod::Post;
        req.body = Zeroizing::new(b"req-payload".to_vec());
        let (res, detail) = execute(req, &transport, &clock);
        assert_eq!(detail, None);
        let response = res.expect("basic request should succeed");
        assert_eq!(response.status, 200);
        assert_eq!(response.body.as_slice(), b"ok");
        let recorded = transport.recorded();
        assert_eq!(recorded.len(), 1);
        assert_eq!(recorded[0].method, HttpMethod::Post);
        assert_eq!(recorded[0].body, b"req-payload");
    }

    #[test]
    fn timeout_and_cap_budgets_are_clamped_and_monotonic_deadline_enforced() {
        let transport = FakeTransport::new();
        transport.push(Ok(wire_response(200, &[], b"ok")));
        let clock = FakeClock::new(u64::MAX - 50);
        let mut req = base_request("https://example.test/vault.kdbx");
        req.connect_timeout_ms = 10;
        req.total_timeout_ms = 500_000;
        req.max_response_bytes = u64::MAX;
        let (res, detail) = execute(req, &transport, &clock);
        assert!(res.is_ok());
        assert_eq!(detail, None);
        let recorded = transport.recorded();
        assert_eq!(recorded[0].connect_timeout, Duration::from_millis(100));
        assert_eq!(recorded[0].io_timeout, Duration::from_millis(120_000));
        assert_eq!(
            recorded[0].max_response_bytes,
            crate::MAX_DATABASE_BYTES as u64
        );

        let transport2 = FakeTransport::new();
        transport2.push(Ok(wire_response(200, &[], b"ok")));
        let mut req2 = base_request("https://example.test/vault.kdbx");
        req2.connect_timeout_ms = 500_000;
        req2.total_timeout_ms = 5_000;
        assert!(execute(req2, &transport2, &clock).0.is_ok());
        let recorded2 = transport2.recorded();
        assert_eq!(recorded2[0].connect_timeout, Duration::from_millis(5_000));
        assert_eq!(recorded2[0].io_timeout, Duration::from_millis(5_000));

        for mutating in [false, true] {
            let clock = std::sync::Arc::new(FakeClock::new(1_000));
            let clock_for_wire = clock.clone();
            let transport = FakeTransport::new();
            transport.push_fn(move |_| {
                clock_for_wire.advance(100);
                Ok(wire_response(200, &[], b"ok"))
            });
            let mut req = base_request("https://example.test/vault.kdbx");
            req.total_timeout_ms = 100;
            req.mutating = mutating;
            let expected = if mutating {
                HttpError::OutcomeUncertain
            } else {
                HttpError::Timeout
            };
            assert_eq!(execute(req, &transport, clock.as_ref()).0, Err(expected));
        }
    }

    #[test]
    fn outbound_url_header_limits_syntax_and_identity_encoding_are_enforced_before_send() {
        let clock = FakeClock::new(0);

        for (url, expected) in [
            ("http://127.0.0.1/vault", HttpError::PlaintextDisallowed),
            (
                "https://user:secret@example.test/vault",
                HttpError::InvalidUrl,
            ),
            ("https://example.test/\n", HttpError::InvalidUrl),
        ] {
            let transport = FakeTransport::new();
            let mut req = base_request(url);
            req.mutating = true;
            assert_eq!(execute(req, &transport, &clock).0, Err(expected));
            assert!(transport.recorded().is_empty());
        }

        let transport_33 = FakeTransport::new();
        let mut req_33 = base_request("https://example.test/vault");
        req_33.headers = (0..33)
            .map(|i| HttpHeader {
                name: format!("X-H-{i}"),
                value: Zeroizing::new("v".to_owned()),
            })
            .collect();
        assert_eq!(
            execute(req_33, &transport_33, &clock).0,
            Err(HttpError::TooLarge)
        );
        assert!(transport_33.recorded().is_empty());

        let transport_32 = FakeTransport::new();
        transport_32.push(Ok(wire_response(200, &[], b"ok")));
        let mut req_32 = base_request("https://example.test/vault");
        req_32.headers = (0..32)
            .map(|i| HttpHeader {
                name: format!("X-H-{i}"),
                value: Zeroizing::new("v".to_owned()),
            })
            .collect();
        assert!(execute(req_32, &transport_32, &clock).0.is_ok());

        let transport_big = FakeTransport::new();
        let mut req_big = base_request("https://example.test/vault");
        req_big.headers.push(HttpHeader {
            name: "X-Big".to_owned(),
            value: Zeroizing::new("a".repeat(8 * 1024 - 4)),
        });
        assert_eq!(
            execute(req_big, &transport_big, &clock).0,
            Err(HttpError::TooLarge)
        );
        assert!(transport_big.recorded().is_empty());

        let transport_exact = FakeTransport::new();
        transport_exact.push(Ok(wire_response(200, &[], b"ok")));
        let mut req_exact = base_request("https://example.test/vault");
        req_exact.headers.push(HttpHeader {
            name: "X-Big".to_owned(),
            value: Zeroizing::new("a".repeat(8 * 1024 - 5)),
        });
        assert!(execute(req_exact, &transport_exact, &clock).0.is_ok());

        for (name, value) in [("", "v"), ("X Bad", "v"), ("X-Ok", "line1\r\nInjected: 1")] {
            let transport = FakeTransport::new();
            let mut req = base_request("https://example.test/vault");
            req.headers.push(HttpHeader {
                name: name.to_owned(),
                value: Zeroizing::new(value.to_owned()),
            });
            assert_eq!(
                execute(req, &transport, &clock).0,
                Err(HttpError::InvalidUrl)
            );
            assert!(transport.recorded().is_empty());
        }

        let transport_enc = FakeTransport::new();
        transport_enc.push(Ok(wire_response(200, &[], b"ok")));
        let mut req_enc = base_request("https://example.test/vault");
        req_enc.headers.push(HttpHeader {
            name: "accept-encoding".to_owned(),
            value: Zeroizing::new("gzip, br".to_owned()),
        });
        req_enc.headers.push(HttpHeader {
            name: "Authorization".to_owned(),
            value: Zeroizing::new("Bearer synthetic".to_owned()),
        });
        assert!(execute(req_enc, &transport_enc, &clock).0.is_ok());
        let recorded = transport_enc.recorded();
        let ae: Vec<_> = recorded[0]
            .headers
            .iter()
            .filter(|(k, _)| k.eq_ignore_ascii_case("accept-encoding"))
            .collect();
        assert_eq!(ae.len(), 1);
        assert_eq!(ae[0].1, "identity");
    }

    struct ScriptedBody {
        steps: VecDeque<Result<Vec<u8>, HttpWireFailure>>,
    }

    impl ScriptedBody {
        fn new(steps: Vec<Result<Vec<u8>, HttpWireFailure>>) -> Self {
            Self {
                steps: steps.into(),
            }
        }
    }

    impl HttpWireBody for ScriptedBody {
        fn read(&mut self, buf: &mut [u8]) -> Result<usize, HttpWireFailure> {
            match self.steps.pop_front() {
                None => Ok(0),
                Some(Ok(chunk)) => {
                    let count = chunk.len().min(buf.len());
                    buf[..count].copy_from_slice(&chunk[..count]);
                    Ok(count)
                }
                Some(Err(failure)) => Err(failure),
            }
        }
    }

    #[test]
    fn allowlist_filters_before_utf8_and_normalizes_all_eight_headers() {
        let clock = FakeClock::new(0);
        let transport = FakeTransport::new();
        transport.push(Ok(wire_response(
            200,
            &[
                ("X-Invalid-Utf8", &[0xFF, 0xFE, 0x00]),
                ("X-Huge-Unlisted", &[b'x'; 16 * 1024]),
                ("ETag", b"\"rev-1\""),
                ("Content-Type", b"application/octet-stream"),
                ("Content-Length", b"2"),
                ("Content-Encoding", b"IDENTITY"),
                ("Dropbox-API-Result", br#"{"id":"id:1"}"#),
                ("Retry-After", b"5"),
                ("Location", b"https://example.test/next"),
                ("WWW-Authenticate", b"Bearer"),
            ],
            b"ok",
        )));
        let res = execute(
            base_request("https://example.test/file"),
            &transport,
            &clock,
        )
        .0
        .expect("non-UTF8 unlisted header must be ignored");
        let names: Vec<_> = res.headers.iter().map(|h| h.name.as_str()).collect();
        assert_eq!(
            names,
            [
                "etag",
                "content-type",
                "content-length",
                "content-encoding",
                "dropbox-api-result",
                "retry-after",
                "location",
                "www-authenticate",
            ]
        );
        assert_eq!(res.headers[4].value.as_str(), r#"{"id":"id:1"}"#);

        for mutating in [false, true] {
            let transport = FakeTransport::new();
            transport.push(Ok(wire_response(200, &[("ETag", &[0xFF, 0xFE])], b"")));
            let mut req = base_request("https://example.test/file");
            req.mutating = mutating;
            let expected = if mutating {
                HttpError::OutcomeUncertain
            } else {
                HttpError::Network
            };
            assert_eq!(execute(req, &transport, &clock).0, Err(expected));
        }
    }

    #[test]
    fn content_length_validation_and_post_response_body_errors_preserve_uncertainty_and_detail() {
        let clock = FakeClock::new(0);

        for headers in [
            vec![("Content-Length", b"abc".as_slice())],
            vec![("Content-Length", b"".as_slice())],
            vec![("Content-Length", b"+2".as_slice())],
            vec![
                ("Content-Length", b"2".as_slice()),
                ("Content-Length", b"3".as_slice()),
            ],
            vec![("Content-Length", b"5".as_slice())], // body is "hi" (len 2 != 5)
            vec![("Content-Length", b"1".as_slice())], // body is "hi" (len 2 != 1)
        ] {
            for mutating in [false, true] {
                let transport = FakeTransport::new();
                transport.push(Ok(wire_response(200, &headers, b"hi")));
                let mut req = base_request("https://example.test/file");
                req.mutating = mutating;
                let expected = if mutating {
                    HttpError::OutcomeUncertain
                } else {
                    HttpError::Network
                };
                assert_eq!(execute(req, &transport, &clock).0, Err(expected));
            }
        }

        let detail = SystemErrorDetail::new(SystemErrorDomain::Tls, 7);
        for mutating in [false, true] {
            let transport = FakeTransport::new();
            transport.push(Ok(HttpWireResponse {
                status: 200,
                headers: Vec::new(),
                body: Box::new(ScriptedBody::new(vec![
                    Ok(b"part1".to_vec()),
                    Err(HttpWireFailure::BeforeSend {
                        kind: HttpError::Tls,
                        detail: Some(detail),
                    }),
                ])),
            }));
            let mut req = base_request("https://example.test/file");
            req.mutating = mutating;
            let (res, out_detail) = execute(req, &transport, &clock);
            let expected = if mutating {
                HttpError::OutcomeUncertain
            } else {
                HttpError::Tls
            };
            assert_eq!(res, Err(expected));
            assert_eq!(out_detail, Some(detail));
        }
    }

    struct PanicIfReadBody;

    impl HttpWireBody for PanicIfReadBody {
        fn read(&mut self, _buf: &mut [u8]) -> Result<usize, HttpWireFailure> {
            panic!("eligible 3xx redirect must drop body unread")
        }
    }

    #[test]
    fn eligible_redirect_skips_body_unread_encoding_and_length_checks_and_updates_budget() {
        let clock = std::sync::Arc::new(FakeClock::new(1_000));
        let clock_for_wire = clock.clone();
        let transport = FakeTransport::new();
        transport.push_fn(move |_| {
            clock_for_wire.advance(70);
            Ok(HttpWireResponse {
                status: 302,
                headers: vec![
                    ("Location".to_owned(), Zeroizing::new(b"/next".to_vec())),
                    (
                        "Content-Encoding".to_owned(),
                        Zeroizing::new(b"gzip".to_vec()),
                    ),
                    (
                        "Content-Length".to_owned(),
                        Zeroizing::new(b"999999999".to_vec()),
                    ),
                ],
                body: Box::new(PanicIfReadBody),
            })
        });
        transport.push(Ok(wire_response(200, &[], b"done")));
        let mut req = base_request("https://a.test/start");
        req.connect_timeout_ms = 500;
        req.total_timeout_ms = 100;
        req.headers.push(HttpHeader {
            name: "Authorization".to_owned(),
            value: Zeroizing::new("Bearer same-origin".to_owned()),
        });
        let res = execute(req, &transport, clock.as_ref())
            .0
            .expect("redirect must skip body and encoding/length checks");
        assert_eq!(res.status, 200);
        assert_eq!(res.body.as_slice(), b"done");
        let recorded = transport.recorded();
        assert_eq!(recorded.len(), 2);
        assert_eq!(recorded[1].url, "https://a.test/next");
        assert_eq!(recorded[1].io_timeout, Duration::from_millis(30));
        assert_eq!(recorded[1].connect_timeout, Duration::from_millis(30));
        assert!(
            recorded[1]
                .headers
                .iter()
                .any(|(k, v)| k == "Authorization" && v == "Bearer same-origin")
        );

        let transport5 = FakeTransport::new();
        for hop in 0..5 {
            transport5.push(Ok(HttpWireResponse {
                status: 308,
                headers: vec![(
                    "Location".to_owned(),
                    Zeroizing::new(format!("/hop/{}", hop + 1).into_bytes()),
                )],
                body: Box::new(PanicIfReadBody),
            }));
        }
        transport5.push(Ok(wire_response(200, &[], b"fifth-ok")));
        assert_eq!(
            execute(
                base_request("https://a.test/hop/0"),
                &transport5,
                clock.as_ref()
            )
            .0
            .expect("5 redirects (6 hops) must succeed")
            .body
            .as_slice(),
            b"fifth-ok"
        );
        assert_eq!(transport5.recorded().len(), 6);

        let tls_detail = SystemErrorDetail::new(SystemErrorDomain::Tls, 42);
        for mutating in [false, true] {
            let t = FakeTransport::new();
            t.push(Err(HttpWireFailure::AfterSend {
                kind: HttpError::Tls,
                detail: Some(tls_detail),
            }));
            let mut req = base_request("https://a.test/write");
            req.method = HttpMethod::Put;
            req.mutating = mutating;
            let (res, detail) = execute(req, &t, clock.as_ref());
            assert_eq!(
                res,
                Err(if mutating {
                    HttpError::OutcomeUncertain
                } else {
                    HttpError::Tls
                })
            );
            assert_eq!(detail, Some(tls_detail));
        }
    }

    #[test]
    fn http_debug_omits_sensitive_payloads_in_both_formats() {
        let sentinel = "synthetic-http-sensitive-sentinel";
        let byte_numbers = format!("{:?}", sentinel.as_bytes());
        let request = HttpRequest {
            method: HttpMethod::Propfind,
            url: Zeroizing::new(format!("https://synthetic.invalid/{sentinel}")),
            headers: vec![HttpHeader {
                name: sentinel.into(),
                value: Zeroizing::new(sentinel.into()),
            }],
            body: Zeroizing::new(sentinel.as_bytes().to_vec()),
            max_response_bytes: 4096,
            connect_timeout_ms: 1500,
            total_timeout_ms: 4500,
            mutating: false,
            transport_policy: TransportPolicy::HttpsOnly,
        };
        let response = HttpResponse {
            status: 207,
            headers: request.headers.clone(),
            body: request.body.clone(),
        };
        for text in [
            format!("{:?}", request.headers[0]),
            format!("{:#?}", request.headers[0]),
            format!("{request:?}"),
            format!("{request:#?}"),
            format!("{response:?}"),
            format!("{response:#?}"),
        ] {
            assert!(!text.contains(sentinel));
            assert!(!text.contains(&byte_numbers));
        }
        assert_eq!(
            format!("{request:?}"),
            "HttpRequest { method: Propfind, mutating: false, max_response_bytes: 4096, connect_timeout_ms: 1500, total_timeout_ms: 4500 }"
        );
        assert_eq!(
            format!("{response:?}"),
            "HttpResponse { status: 207, body_len: 33 }"
        );
    }

    #[test]
    fn https_execute_returns_bytes_and_safe_headers() {
        let transport = FakeTransport::new();
        transport.push(Ok(wire_response(
            200,
            &[
                ("ETag", b"\"revision-1\""),
                ("X-Private", b"synthetic-secret"),
                ("Content-Length", b"14"),
            ],
            b"synthetic-body",
        )));
        let clock = FakeClock::new(0);
        let (result, detail) = execute(
            base_request("https://example.test/vault"),
            &transport,
            &clock,
        );
        let response = result.expect("HTTPS request must complete");
        assert_eq!(response.status, 200);
        assert_eq!(response.body.as_slice(), b"synthetic-body");
        assert!(
            response
                .headers
                .iter()
                .any(|header| header.name == "etag" && &*header.value == "\"revision-1\""),
            "ETag must cross the Rust transport seam"
        );
        assert!(
            !response
                .headers
                .iter()
                .any(|header| header.name == "x-private"),
            "unlisted response headers must be discarded"
        );
        assert_eq!(detail, None);
        let recorded = transport.recorded();
        assert_eq!(recorded.len(), 1);
        assert!(
            recorded[0]
                .headers
                .iter()
                .any(|(k, v)| k.eq_ignore_ascii_case("accept-encoding") && v == "identity")
        );
    }

    #[test]
    fn before_send_tls_failure_preserves_class_and_detail() {
        let clock = FakeClock::new(0);
        let tls_detail = SystemErrorDetail::new(SystemErrorDomain::Tls, 1);
        for mutating in [false, true] {
            let transport = FakeTransport::new();
            transport.push(Err(HttpWireFailure::BeforeSend {
                kind: HttpError::Tls,
                detail: Some(tls_detail),
            }));
            let mut req = base_request("https://wrong.example.test/vault");
            req.mutating = mutating;
            let (result, detail) = execute(req, &transport, &clock);
            assert_eq!(result, Err(HttpError::Tls));
            assert_eq!(detail, Some(tls_detail));
        }
    }

    #[test]
    fn response_budget_accepts_exact_limit_and_rejects_known_or_chunked_overflow() {
        let clock = FakeClock::new(0);

        let transport_known = FakeTransport::new();
        transport_known.push(Ok(HttpWireResponse {
            status: 200,
            headers: vec![("Content-Length".to_owned(), Zeroizing::new(b"9".to_vec()))],
            body: Box::new(PanicIfReadBody),
        }));
        let mut req_known = base_request("https://example.test/file");
        req_known.max_response_bytes = 8;
        assert_eq!(
            execute(req_known, &transport_known, &clock).0,
            Err(HttpError::TooLarge)
        );

        let transport_chunked = FakeTransport::new();
        transport_chunked.push(Ok(HttpWireResponse {
            status: 200,
            headers: Vec::new(),
            body: Box::new(SliceWireBody::from_slice(b"123456789").with_max_chunk(4)),
        }));
        let mut req_chunked = base_request("https://example.test/file");
        req_chunked.max_response_bytes = 8;
        assert_eq!(
            execute(req_chunked, &transport_chunked, &clock).0,
            Err(HttpError::TooLarge)
        );

        for with_length in [false, true] {
            let transport = FakeTransport::new();
            let headers = if with_length {
                vec![("Content-Length", b"8".as_slice())]
            } else {
                Vec::new()
            };
            transport.push(Ok(wire_response(200, &headers, b"12345678")));
            let mut req = base_request("https://example.test/file");
            req.max_response_bytes = 8;
            assert!(execute(req, &transport, &clock).0.is_ok());
        }
    }

    #[test]
    fn content_length_and_chunked_bodies_are_returned_exactly() {
        let clock = FakeClock::new(0);
        let transport = FakeTransport::new();
        transport.push(Ok(wire_response(
            200,
            &[("Content-Length", b"11")],
            b"hello world",
        )));
        let sized = execute(
            base_request("https://example.test/sized"),
            &transport,
            &clock,
        )
        .0
        .expect("sized body");
        assert_eq!(sized.body.as_slice(), b"hello world");
        assert_eq!(sized.body.capacity(), sized.body.len());

        transport.push(Ok(HttpWireResponse {
            status: 200,
            headers: Vec::new(),
            body: Box::new(SliceWireBody::from_slice(b"hello world").with_max_chunk(5)),
        }));
        let chunked = execute(
            base_request("https://example.test/chunked"),
            &transport,
            &clock,
        )
        .0
        .expect("chunked body");
        assert_eq!(chunked.body.as_slice(), b"hello world");
        assert_eq!(chunked.body.capacity(), chunked.body.len());
    }

    #[test]
    fn cross_origin_redirect_strips_authorization_and_never_restores_it() {
        let clock = FakeClock::new(0);
        let transport = FakeTransport::new();
        transport.push(Ok(wire_response(
            302,
            &[("Location", b"https://second.example.test/bounce")],
            b"",
        )));
        transport.push(Ok(wire_response(
            302,
            &[("Location", b"https://first.example.test/done")],
            b"",
        )));
        transport.push(Ok(wire_response(200, &[], b"ok")));
        let mut req = base_request("https://first.example.test/start");
        req.headers.push(HttpHeader {
            name: "Authorization".to_owned(),
            value: Zeroizing::new("Bearer synthetic-token".to_owned()),
        });
        req.headers.push(HttpHeader {
            name: "X-Custom".to_owned(),
            value: Zeroizing::new("keep".to_owned()),
        });
        let result = execute(req, &transport, &clock).0;
        assert!(result.is_ok_and(|response| response.status == 200));
        let recorded = transport.recorded();
        assert_eq!(recorded.len(), 3);
        let has_auth = |req: &RecordedWireRequest| {
            req.headers
                .iter()
                .any(|(k, _)| k.eq_ignore_ascii_case("authorization"))
        };
        assert!(has_auth(&recorded[0]));
        assert!(!has_auth(&recorded[1]));
        assert!(!has_auth(&recorded[2]));
        assert!(recorded[2].headers.iter().any(|(k, _)| k == "X-Custom"));
    }

    #[test]
    fn redirect_downgrade_and_sixth_hop_are_rejected() {
        let clock = FakeClock::new(0);
        let downgrade = FakeTransport::new();
        downgrade.push(Ok(wire_response(
            302,
            &[("Location", b"http://192.168.1.1/private")],
            b"",
        )));
        assert_eq!(
            execute(
                base_request("https://example.test/start"),
                &downgrade,
                &clock
            )
            .0,
            Err(HttpError::PlaintextDisallowed)
        );
        assert_eq!(downgrade.recorded().len(), 1);

        let cred_redirect = FakeTransport::new();
        cred_redirect.push(Ok(wire_response(
            302,
            &[("Location", b"https://user:secret@example.test/private")],
            b"",
        )));
        assert_eq!(
            execute(
                base_request("https://example.test/start"),
                &cred_redirect,
                &clock
            )
            .0,
            Err(HttpError::InvalidUrl)
        );

        let looping = FakeTransport::new();
        for _ in 0..6 {
            looping.push(Ok(HttpWireResponse {
                status: 302,
                headers: vec![("Location".to_owned(), Zeroizing::new(b"/again".to_vec()))],
                body: Box::new(PanicIfReadBody),
            }));
        }
        assert_eq!(
            execute(base_request("https://example.test/loop"), &looping, &clock).0,
            Err(HttpError::TooManyRedirects)
        );
        assert_eq!(looping.recorded().len(), 6);
    }

    #[test]
    fn post_form_and_other_body_or_write_requests_do_not_follow_redirects() {
        let clock = FakeClock::new(0);
        for status in [301, 302, 303, 307, 308] {
            for (method, body, mutating) in [
                (
                    HttpMethod::Post,
                    b"code=synthetic&refresh_token=synthetic".as_slice(),
                    false,
                ),
                (HttpMethod::Put, b"synthetic-ciphertext".as_slice(), true),
                (HttpMethod::Propfind, b"".as_slice(), false),
                (HttpMethod::Get, b"synthetic-body".as_slice(), false),
                (HttpMethod::Get, b"".as_slice(), true),
            ] {
                let transport = FakeTransport::new();
                transport.push(Ok(wire_response(
                    status,
                    &[("Location", b"https://other.example.test/target")],
                    b"",
                )));
                let mut req = base_request("https://source.example.test/endpoint");
                req.method = method;
                req.body = Zeroizing::new(body.to_vec());
                req.mutating = mutating;
                let result = execute(req, &transport, &clock).0;
                assert!(result.is_ok_and(|response| response.status == status));
                let recorded = transport.recorded();
                assert_eq!(recorded.len(), 1);
                assert_eq!(recorded[0].method, method);
                assert_eq!(recorded[0].body, body);
            }
        }
    }

    #[test]
    fn total_deadline_spans_redirects_and_mid_body_reads_and_mutating_disconnect_is_uncertain() {
        let clock = std::sync::Arc::new(FakeClock::new(0));
        let clock_for_wire = clock.clone();
        let slow_redirect = FakeTransport::new();
        slow_redirect.push_fn(move |_| {
            clock_for_wire.advance(70);
            Ok(wire_response(302, &[("Location", b"/again")], b""))
        });
        let clock_for_hop2 = clock.clone();
        slow_redirect.push_fn(move |_| {
            clock_for_hop2.advance(30);
            Ok(wire_response(302, &[("Location", b"/again2")], b""))
        });
        let mut req = base_request("https://example.test/slow");
        req.total_timeout_ms = 100;
        assert_eq!(
            execute(req, &slow_redirect, clock.as_ref()).0,
            Err(HttpError::Timeout)
        );
        assert_eq!(slow_redirect.recorded().len(), 2);

        struct ClockAdvancingBody {
            clock: std::sync::Arc<FakeClock>,
            step: usize,
        }
        impl HttpWireBody for ClockAdvancingBody {
            fn read(&mut self, buf: &mut [u8]) -> Result<usize, HttpWireFailure> {
                self.step += 1;
                match self.step {
                    1 => {
                        self.clock.advance(60);
                        buf[..3].copy_from_slice(b"abc");
                        Ok(3)
                    }
                    2 => {
                        self.clock.advance(50);
                        buf[..3].copy_from_slice(b"def");
                        Ok(3)
                    }
                    _ => panic!("loop must stop once monotonic deadline is reached"),
                }
            }
        }
        for mutating in [false, true] {
            let clock = std::sync::Arc::new(FakeClock::new(500));
            let t = FakeTransport::new();
            t.push(Ok(HttpWireResponse {
                status: 200,
                headers: Vec::new(),
                body: Box::new(ClockAdvancingBody {
                    clock: clock.clone(),
                    step: 0,
                }),
            }));
            let mut req = base_request("https://example.test/slow-body");
            req.total_timeout_ms = 100;
            req.mutating = mutating;
            let expected = if mutating {
                HttpError::OutcomeUncertain
            } else {
                HttpError::Timeout
            };
            assert_eq!(execute(req, &t, clock.as_ref()).0, Err(expected));
        }

        let disconnected = FakeTransport::new();
        disconnected.push(Err(HttpWireFailure::AfterSend {
            kind: HttpError::Network,
            detail: None,
        }));
        let mut req = base_request("https://example.test/put");
        req.method = HttpMethod::Put;
        req.body = Zeroizing::new(b"synthetic-ciphertext".to_vec());
        req.mutating = true;
        assert_eq!(
            execute(req, &disconnected, clock.as_ref()).0,
            Err(HttpError::OutcomeUncertain)
        );
    }

    #[test]
    fn response_header_encoding_and_http_status_contracts_are_bounded() {
        let clock = FakeClock::new(0);
        for oversized_field in [false, true] {
            let transport = FakeTransport::new();
            let headers = if oversized_field {
                vec![("ETag".to_owned(), Zeroizing::new(vec![b'x'; 8192]))]
            } else {
                (0..33)
                    .map(|_| ("ETag".to_owned(), Zeroizing::new(b"synthetic".to_vec())))
                    .collect()
            };
            transport.push(Ok(HttpWireResponse {
                status: 200,
                headers,
                body: Box::new(PanicIfReadBody),
            }));
            assert_eq!(
                execute(base_request("https://example.test/h"), &transport, &clock).0,
                Err(HttpError::TooLarge)
            );
        }

        let transport_32 = FakeTransport::new();
        let mut headers_32: Vec<_> = (0..32)
            .map(|_| ("ETag".to_owned(), Zeroizing::new(b"ok".to_vec())))
            .collect();
        headers_32.push(("X-Unlisted".to_owned(), Zeroizing::new(b"ignored".to_vec())));
        transport_32.push(Ok(HttpWireResponse {
            status: 200,
            headers: headers_32,
            body: Box::new(SliceWireBody::from_slice(b"")),
        }));
        assert_eq!(
            execute(
                base_request("https://example.test/h32"),
                &transport_32,
                &clock
            )
            .0
            .expect("32 allowed headers must succeed")
            .headers
            .len(),
            32
        );

        let encoded = FakeTransport::new();
        encoded.push(Ok(HttpWireResponse {
            status: 200,
            headers: vec![(
                "Content-Encoding".to_owned(),
                Zeroizing::new(b"br".to_vec()),
            )],
            body: Box::new(PanicIfReadBody),
        }));
        assert_eq!(
            execute(base_request("https://example.test/enc"), &encoded, &clock).0,
            Err(HttpError::Unsupported)
        );

        for status in [401, 412, 500] {
            let t = FakeTransport::new();
            t.push(Ok(wire_response(status, &[], b"synthetic-status-body")));
            let result = execute(base_request("https://example.test/status"), &t, &clock).0;
            assert!(
                result.is_ok_and(|response| response.status == status
                    && &*response.body == b"synthetic-status-body")
            );
        }

        let no_send = FakeTransport::new();
        assert_eq!(
            execute(
                base_request("https://user:synthetic@example.test/private"),
                &no_send,
                &clock
            )
            .0,
            Err(HttpError::InvalidUrl)
        );
        assert!(no_send.recorded().is_empty());
    }

    #[test]
    fn failed_mutating_response_never_claims_that_nothing_was_written() {
        let clock = FakeClock::new(0);
        for (headers, body) in [
            (
                vec![("Content-Length", b"9".as_slice())],
                b"123456789".as_slice(),
            ),
            (
                vec![
                    ("Content-Length", b"0".as_slice()),
                    ("Content-Encoding", b"br".as_slice()),
                ],
                b"".as_slice(),
            ),
            (
                vec![
                    ("Content-Length", b"0".as_slice()),
                    ("Content-Encoding", b"gzip".as_slice()),
                ],
                b"".as_slice(),
            ),
            (
                vec![("Content-Encoding", b"gzip".as_slice())],
                b"not-valid-gzip".as_slice(),
            ),
            (vec![], b"123456789".as_slice()),
            (
                vec![("Content-Length", b"10".as_slice())],
                b"short".as_slice(),
            ),
        ] {
            let t = FakeTransport::new();
            t.push(Ok(wire_response(200, &headers, body)));
            let mut req = base_request("https://example.test/put");
            req.method = HttpMethod::Put;
            req.body = Zeroizing::new(b"synthetic-ciphertext".to_vec());
            req.mutating = true;
            req.max_response_bytes = 8;
            assert_eq!(execute(req, &t, &clock).0, Err(HttpError::OutcomeUncertain));
            assert_eq!(t.recorded().len(), 1);
        }

        for (kind, detail) in [
            (
                HttpError::Tls,
                Some(SystemErrorDetail::new(SystemErrorDomain::Tls, 1)),
            ),
            (HttpError::Network, None),
            (HttpError::Timeout, None),
        ] {
            let t = FakeTransport::new();
            t.push(Err(HttpWireFailure::BeforeSend { kind, detail }));
            let mut req = base_request("https://example.test/put");
            req.method = HttpMethod::Put;
            req.mutating = true;
            let (res, out_detail) = execute(req, &t, &clock);
            assert_eq!(res, Err(kind));
            assert_eq!(out_detail, detail);
        }
    }

    #[test]
    fn plaintext_is_rejected_before_transport_even_on_lan() {
        let clock = FakeClock::new(0);
        for url in ["http://127.0.0.1/private", "http://192.168.1.1/private"] {
            let t = FakeTransport::new();
            assert_eq!(
                execute(base_request(url), &t, &clock).0,
                Err(HttpError::PlaintextDisallowed)
            );
            assert!(t.recorded().is_empty());
        }
    }

    fn base_stream_request(url: &str, allowed_hosts: &[&str]) -> StreamGetRequest {
        StreamGetRequest {
            url: url.to_owned(),
            headers: Vec::new(),
            allowed_hosts: allowed_hosts.iter().map(|s| (*s).to_owned()).collect(),
            max_response_bytes: DEFAULT_UPDATE_MAX_BYTES,
            connect_timeout_ms: 1_000,
            total_timeout_ms: 600_000,
        }
    }

    #[test]
    fn streaming_get_enforces_host_allowlist_on_initial_url_and_redirect_hops() {
        let clock = FakeClock::new(0);
        let cancel = AtomicBool::new(false);

        let t = FakeTransport::new();
        let (res, _) = execute_streaming_get(
            base_stream_request("https://github.com/a.dmg", &[]),
            &t,
            &clock,
            &cancel,
            &mut |_, _| Ok(()),
        );
        assert_eq!(res, Err(StreamError::HostNotAllowed));
        assert!(t.recorded().is_empty());

        let t = FakeTransport::new();
        let (res, _) = execute_streaming_get(
            base_stream_request("https://evil.example/a.dmg", &["github.com"]),
            &t,
            &clock,
            &cancel,
            &mut |_, _| Ok(()),
        );
        assert_eq!(res, Err(StreamError::HostNotAllowed));
        assert!(t.recorded().is_empty());

        let t = FakeTransport::new();
        t.push(Ok(wire_response(
            302,
            &[("Location", b"https://evil.example/payload.dmg")],
            b"",
        )));
        let (res, _) = execute_streaming_get(
            base_stream_request("https://github.com/a.dmg", &["github.com"]),
            &t,
            &clock,
            &cancel,
            &mut |_, _| Ok(()),
        );
        assert_eq!(res, Err(StreamError::HostNotAllowed));
        assert_eq!(t.recorded().len(), 1);

        let t = FakeTransport::new();
        t.push(Ok(wire_response(
            302,
            &[("Location", b"https://objects.githubusercontent.com/file")],
            b"",
        )));
        t.push(Ok(wire_response(
            200,
            &[("Content-Length", b"5")],
            b"hello",
        )));
        let mut req = base_stream_request(
            "https://github.com/a.dmg",
            &["github.com", "objects.githubusercontent.com"],
        );
        req.headers.push(HttpHeader {
            name: "Authorization".to_owned(),
            value: Zeroizing::new("Bearer synthetic".to_owned()),
        });
        let mut out = Vec::new();
        let (res, _) = execute_streaming_get(req, &t, &clock, &cancel, &mut |chunk, _| {
            out.extend_from_slice(chunk);
            Ok(())
        });
        assert_eq!(
            res,
            Ok(StreamGetOutcome {
                status: 200,
                content_length: Some(5),
                bytes_written: 5,
            })
        );
        assert_eq!(out, b"hello");
        let recorded = t.recorded();
        assert_eq!(recorded.len(), 2);
        assert!(
            !recorded[1]
                .headers
                .iter()
                .any(|(k, _)| k.eq_ignore_ascii_case("authorization"))
        );
    }

    #[test]
    fn streaming_get_accepts_large_cap_supports_cancellation_and_rejects_overflow() {
        let clock = FakeClock::new(0);
        let t = FakeTransport::new();
        t.push_fn(|req| {
            assert_eq!(req.max_response_bytes, DEFAULT_UPDATE_MAX_BYTES);
            assert!(req.max_response_bytes > crate::MAX_DATABASE_BYTES as u64);
            assert!(req.io_timeout.as_millis() as u64 > MAX_TIMEOUT_MS);
            Ok(wire_response(200, &[("Content-Length", b"4")], b"data"))
        });
        let cancel = AtomicBool::new(false);
        let (res, _) = execute_streaming_get(
            base_stream_request("https://github.com/a.dmg", &["github.com"]),
            &t,
            &clock,
            &cancel,
            &mut |_, _| Ok(()),
        );
        assert!(res.is_ok());

        let t = FakeTransport::new();
        t.push(Ok(HttpWireResponse {
            status: 200,
            headers: vec![("Content-Length".to_owned(), Zeroizing::new(b"10".to_vec()))],
            body: Box::new(SliceWireBody::from_slice(b"0123456789").with_max_chunk(3)),
        }));
        let cancel = AtomicBool::new(false);
        let mut seen = 0usize;
        let (res, _) = execute_streaming_get(
            base_stream_request("https://github.com/a.dmg", &["github.com"]),
            &t,
            &clock,
            &cancel,
            &mut |chunk, _| {
                seen += chunk.len();
                cancel.store(true, Ordering::Release);
                Ok(())
            },
        );
        assert_eq!(res, Err(StreamError::Cancelled));
        assert_eq!(seen, 3);

        let t = FakeTransport::new();
        t.push(Ok(wire_response(
            200,
            &[("Content-Length", b"100")],
            b"abc",
        )));
        let mut req = base_stream_request("https://github.com/a.dmg", &["github.com"]);
        req.max_response_bytes = 10;
        let (res, _) =
            execute_streaming_get(req, &t, &clock, &AtomicBool::new(false), &mut |_, _| Ok(()));
        assert_eq!(res, Err(StreamError::Http(HttpError::TooLarge)));

        let t = FakeTransport::new();
        t.push(Ok(wire_response(200, &[], b"12345678901")));
        let mut req = base_stream_request("https://github.com/a.dmg", &["github.com"]);
        req.max_response_bytes = 10;
        let (res, _) =
            execute_streaming_get(req, &t, &clock, &AtomicBool::new(false), &mut |_, _| Ok(()));
        assert_eq!(res, Err(StreamError::Http(HttpError::TooLarge)));
    }

    #[test]
    fn streaming_get_rejects_non_443_port_and_strips_cookie_and_proxy_auth_on_redirect() {
        let clock = FakeClock::new(0);
        let t = FakeTransport::new();
        let (res, _) = execute_streaming_get(
            base_stream_request("https://github.com:9443/a.dmg", &["github.com"]),
            &t,
            &clock,
            &AtomicBool::new(false),
            &mut |_, _| Ok(()),
        );
        assert_eq!(res, Err(StreamError::HostNotAllowed));
        assert!(t.recorded().is_empty());

        let t = FakeTransport::new();
        t.push(Ok(wire_response(
            302,
            &[("Location", b"https://objects.githubusercontent.com/pkg.dmg")],
            b"",
        )));
        t.push(Ok(wire_response(200, &[("Content-Length", b"2")], b"ok")));
        let mut req = base_stream_request(
            "https://github.com/pkg.dmg",
            &["github.com", "objects.githubusercontent.com"],
        );
        req.headers.push(HttpHeader {
            name: "Cookie".to_owned(),
            value: Zeroizing::new("session=synthetic".to_owned()),
        });
        req.headers.push(HttpHeader {
            name: "Proxy-Authorization".to_owned(),
            value: Zeroizing::new("Basic c3ludGhldGlj".to_owned()),
        });
        let (res, _) =
            execute_streaming_get(req, &t, &clock, &AtomicBool::new(false), &mut |_, _| Ok(()));
        assert!(res.is_ok());
        let recorded = t.recorded();
        assert_eq!(recorded.len(), 2);
        assert!(recorded[1].headers.iter().all(|(k, _)| {
            !k.eq_ignore_ascii_case("cookie") && !k.eq_ignore_ascii_case("proxy-authorization")
        }));
    }

    #[test]
    fn lan_http_policy_allows_only_private_literals_and_localhost_and_guards_redirects() {
        let clock = FakeClock::new(0);

        for allowed in [
            "http://127.0.0.1:8080/dav/vault.kdbx",
            "http://localhost:8080/dav/vault.kdbx",
            "http://LOCALHOST/dav/vault.kdbx",
            "http://10.0.0.12/dav/vault.kdbx",
            "http://172.16.0.1/dav/vault.kdbx",
            "http://172.31.255.254/dav/vault.kdbx",
            "http://192.168.1.100:5005/dav/vault.kdbx",
            "http://100.64.0.1:8080/dav/vault.kdbx",
            "http://100.127.255.254/dav/vault.kdbx",
            "http://[::1]:8080/dav/vault.kdbx",
            "http://[fc00::1]/dav/vault.kdbx",
            "http://[fd00::1234]:5005/dav/vault.kdbx",
            "http://[::ffff:192.168.1.10]/dav/vault.kdbx",
        ] {
            assert!(
                is_allowed_lan_http_url(allowed),
                "expected allowed LAN HTTP URL: {allowed}"
            );
            // Default HttpsOnly still rejects every plaintext URL (non-WebDAV paths).
            let t_strict = FakeTransport::new();
            assert_eq!(
                execute(base_request(allowed), &t_strict, &clock).0,
                Err(HttpError::PlaintextDisallowed),
                "HttpsOnly must reject LAN HTTP URL: {allowed}"
            );
            assert!(t_strict.recorded().is_empty());

            // HttpsOrLanHttp permits it.
            let t_lan = FakeTransport::new();
            t_lan.push(Ok(wire_response(200, &[], b"lan-ok")));
            let mut req = base_request(allowed);
            req.transport_policy = TransportPolicy::HttpsOrLanHttp;
            let res = execute(req, &t_lan, &clock)
                .0
                .expect("LAN HTTP must succeed");
            assert_eq!(res.status, 200);
            assert_eq!(res.body.as_slice(), b"lan-ok");
        }

        for rejected in [
            "http://example.com/dav/vault.kdbx",
            "http://nas.local/dav/vault.kdbx",
            "http://sub.localhost/dav/vault.kdbx",
            "http://8.8.8.8/dav/vault.kdbx",
            "http://1.1.1.1/dav/vault.kdbx",
            "http://169.254.169.254/latest/meta-data",
            "http://0.0.0.0/dav/vault.kdbx",
            "http://224.0.0.1/dav/vault.kdbx",
            "http://255.255.255.255/dav/vault.kdbx",
            "http://172.15.255.255/dav/vault.kdbx",
            "http://172.32.0.1/dav/vault.kdbx",
            "http://100.63.255.255/dav/vault.kdbx",
            "http://100.128.0.1/dav/vault.kdbx",
            "http://[::]/dav/vault.kdbx",
            "http://[fe80::1]/dav/vault.kdbx",
            "http://[2001:4860:4860::8888]/dav/vault.kdbx",
            "http://[::ffff:169.254.169.254]/dav/vault.kdbx",
            "http://[::ffff:8.8.8.8]/dav/vault.kdbx",
        ] {
            assert!(
                !is_allowed_lan_http_url(rejected),
                "must reject non-LAN HTTP URL: {rejected}"
            );
            let t = FakeTransport::new();
            let mut req = base_request(rejected);
            req.transport_policy = TransportPolicy::HttpsOrLanHttp;
            assert_eq!(
                execute(req, &t, &clock).0,
                Err(HttpError::PlaintextDisallowed),
                "HttpsOrLanHttp must reject non-LAN HTTP URL: {rejected}"
            );
            assert!(t.recorded().is_empty());
        }

        // HTTPS URLs are not classified as plaintext LAN HTTP URLs, and must never downgrade to http://!
        assert!(!is_allowed_lan_http_url("https://192.168.1.10/dav"));
        let t_downgrade = FakeTransport::new();
        t_downgrade.push(Ok(wire_response(
            302,
            &[("Location", b"http://192.168.1.10/dav/vault.kdbx")],
            b"",
        )));
        let mut https_req = base_request("https://192.168.1.10/start");
        https_req.transport_policy = TransportPolicy::HttpsOrLanHttp;
        assert_eq!(
            execute(https_req, &t_downgrade, &clock).0,
            Err(HttpError::PlaintextDisallowed),
            "HTTPS hop must never redirect to http:// even on a LAN IP"
        );
        assert_eq!(t_downgrade.recorded().len(), 1);

        // Cross-host or cross-port redirects from http:// are rejected.
        for bad_redirect in [
            "http://192.168.1.11:5005/dav/vault.kdbx",
            "http://192.168.1.10:9999/dav/vault.kdbx",
            "https://192.168.1.11:5005/dav/vault.kdbx",
            "https://example.com/dav/vault.kdbx",
        ] {
            let t_cross = FakeTransport::new();
            t_cross.push(Ok(wire_response(
                302,
                &[("Location", bad_redirect.as_bytes())],
                b"",
            )));
            let mut lan_req = base_request("http://192.168.1.10:5005/dav");
            lan_req.transport_policy = TransportPolicy::HttpsOrLanHttp;
            assert_eq!(
                execute(lan_req, &t_cross, &clock).0,
                Err(HttpError::PlaintextDisallowed),
                "cross-host/port redirect from LAN HTTP must fail closed: {bad_redirect}"
            );
            assert_eq!(t_cross.recorded().len(), 1);
        }

        // Same-origin http:// redirect and same-host https:// upgrade succeed (and subsequent downgrade fails).
        let t_same = FakeTransport::new();
        t_same.push(Ok(wire_response(
            301,
            &[("Location", b"http://192.168.1.10:5005/dav/")],
            b"",
        )));
        t_same.push(Ok(wire_response(
            302,
            &[("Location", b"https://192.168.1.10:5443/dav/")],
            b"",
        )));
        t_same.push(Ok(wire_response(200, &[], b"upgraded")));
        let mut lan_ok = base_request("http://192.168.1.10:5005/dav");
        lan_ok.transport_policy = TransportPolicy::HttpsOrLanHttp;
        let upgraded = execute(lan_ok, &t_same, &clock)
            .0
            .expect("same-origin HTTP redirect followed by same-host HTTPS upgrade must succeed");
        assert_eq!(upgraded.body.as_slice(), b"upgraded");
        assert_eq!(t_same.recorded().len(), 3);
    }

    #[test]
    fn content_encoding_decompresses_gzip_and_deflate_with_bounds_and_strips_wire_headers() {
        use flate2::{
            Compression,
            write::{DeflateEncoder, GzEncoder, ZlibEncoder},
        };
        use std::io::Write;

        let clock = FakeClock::new(0);
        let payload = b"synthetic-webdav-response-payload-for-encoding-test";

        let mut gz_buf = Vec::new();
        {
            let mut enc = GzEncoder::new(&mut gz_buf, Compression::default());
            enc.write_all(payload).unwrap();
            enc.finish().unwrap();
        }
        let mut zlib_buf = Vec::new();
        {
            let mut enc = ZlibEncoder::new(&mut zlib_buf, Compression::default());
            enc.write_all(payload).unwrap();
            enc.finish().unwrap();
        }
        let mut raw_deflate_buf = Vec::new();
        {
            let mut enc = DeflateEncoder::new(&mut raw_deflate_buf, Compression::default());
            enc.write_all(payload).unwrap();
            enc.finish().unwrap();
        }

        for (encoding, encoded) in [
            ("gzip", gz_buf.as_slice()),
            ("x-gzip", gz_buf.as_slice()),
            ("identity, GZIP", gz_buf.as_slice()),
            ("deflate", zlib_buf.as_slice()),
            ("deflate", raw_deflate_buf.as_slice()),
        ] {
            let t = FakeTransport::new();
            let cl = encoded.len().to_string();
            t.push(Ok(wire_response(
                200,
                &[
                    ("ETag", b"\"etag-enc-1\""),
                    ("Content-Encoding", encoding.as_bytes()),
                    ("Content-Length", cl.as_bytes()),
                ],
                encoded,
            )));
            let mut req = base_request("https://example.test/enc");
            req.max_response_bytes = 1024;
            let res = execute(req, &t, &clock)
                .0
                .expect("supported gzip/deflate encoding must decompress");
            assert_eq!(res.body.as_slice(), payload);
            assert!(
                res.headers
                    .iter()
                    .any(|h| h.name == "etag" && h.value.as_str() == "\"etag-enc-1\"")
            );
            assert!(
                !res.headers
                    .iter()
                    .any(|h| h.name == "content-encoding" || h.name == "content-length")
            );
        }

        for passthrough in ["", "   ", " identity ", "identity, "] {
            let t = FakeTransport::new();
            t.push(Ok(wire_response(
                200,
                &[("Content-Encoding", passthrough.as_bytes())],
                b"plain",
            )));
            let res = execute(base_request("https://example.test/plain"), &t, &clock)
                .0
                .expect("empty/whitespace/identity encoding must pass through");
            assert_eq!(res.body.as_slice(), b"plain");
        }

        for unsupported in ["br", "zstd", "gzip, deflate"] {
            let t = FakeTransport::new();
            t.push(Ok(HttpWireResponse {
                status: 200,
                headers: vec![(
                    "Content-Encoding".to_owned(),
                    Zeroizing::new(unsupported.as_bytes().to_vec()),
                )],
                body: Box::new(PanicIfReadBody),
            }));
            assert_eq!(
                execute(base_request("https://example.test/bad-enc"), &t, &clock).0,
                Err(HttpError::Unsupported),
                "unsupported encoding must fail closed before reading body: {unsupported}"
            );
        }

        let mut bomb = Vec::new();
        {
            let mut enc = GzEncoder::new(&mut bomb, Compression::best());
            enc.write_all(&vec![b'A'; 4096]).unwrap();
            enc.finish().unwrap();
        }
        assert!(bomb.len() < 128);
        let t_bomb = FakeTransport::new();
        t_bomb.push(Ok(wire_response(
            200,
            &[("Content-Encoding", b"gzip")],
            &bomb,
        )));
        let mut bomb_req = base_request("https://example.test/bomb");
        bomb_req.max_response_bytes = 256;
        assert_eq!(
            execute(bomb_req, &t_bomb, &clock).0,
            Err(HttpError::TooLarge)
        );

        let t_corrupt = FakeTransport::new();
        t_corrupt.push(Ok(wire_response(
            200,
            &[("Content-Encoding", b"gzip")],
            b"not-gzip",
        )));
        assert_eq!(
            execute(
                base_request("https://example.test/corrupt"),
                &t_corrupt,
                &clock
            )
            .0,
            Err(HttpError::Network)
        );

        let t_corrupt_mut = FakeTransport::new();
        t_corrupt_mut.push(Ok(wire_response(
            200,
            &[("Content-Encoding", b"gzip")],
            b"not-gzip",
        )));
        let mut mut_req = base_request("https://example.test/corrupt-mut");
        mut_req.method = HttpMethod::Put;
        mut_req.mutating = true;
        assert_eq!(
            execute(mut_req, &t_corrupt_mut, &clock).0,
            Err(HttpError::OutcomeUncertain)
        );

        for status in [204, 304] {
            let t_empty = FakeTransport::new();
            t_empty.push(Ok(wire_response(
                status,
                &[("Content-Encoding", b"gzip"), ("ETag", b"\"etag-304\"")],
                b"",
            )));
            let res = execute(base_request("https://example.test/empty"), &t_empty, &clock)
                .0
                .expect("204/304 with empty body and gzip header must succeed");
            assert_eq!(res.status, status);
            assert!(res.body.is_empty());
            assert!(!res.headers.iter().any(|h| h.name == "content-encoding"));
        }
    }
}
