//! Microsoft OneDrive (Graph v1.0) protocol facts. Authorization and persistence remain owned by Core.

mod auth;

use std::fmt;

use crate::connections::{ConnectionKind, ConnectionRecord};
use crate::http::{HttpHeader, HttpMethod, HttpRequest, HttpResponse, TransportPolicy};
use keeva_platform::{FileIdentity, FileRead};
use serde::Deserialize;
use zeroize::Zeroizing;

pub(crate) use auth::{
    Authorization, MAX_METADATA_BYTES, OneDriveProfile, drive_request, get_request,
    json_post_request, parse_current_drive, parse_profile, parse_tokens, profile_request,
    refresh_request, valid_token,
};

use super::{
    OAuthSecret, RemoteEntry, RemoteEntryKind, RemoteError, RemoteVersion, RemoteWriteError,
    SourceMode, SourceRead, VaultSource, dropbox::ListPage, join_vault_path_with,
    provider::ProviderWritePlan,
};

/// Graph simple upload limit; larger vaults use a single-range `createUploadSession`.
pub const SIMPLE_UPLOAD_MAX_BYTES: usize = 4 * 1024 * 1024;

const GRAPH_V1_PREFIX: &str = "https://graph.microsoft.com/v1.0/";
const GRAPH_DRIVES_PREFIX: &str = "https://graph.microsoft.com/v1.0/drives/";
const FORBIDDEN_NAME_CHARS: [char; 9] = ['"', '*', ':', '<', '>', '?', '/', '\\', '|'];

pub(crate) fn valid_graph_id(value: &str) -> bool {
    !value.is_empty()
        && value.len() <= 1024
        && value.trim() == value
        && !value
            .chars()
            .any(|ch| ch.is_control() || matches!(ch, '/' | '\\' | '?' | '#'))
}

pub(crate) fn normalize_folder(path: &str) -> Result<String, RemoteError> {
    if path == "/" || path.is_empty() {
        return Ok(String::new());
    }
    if path.len() > 16 * 1024
        || !path.starts_with('/')
        || path.starts_with("//")
        || path.chars().any(char::is_control)
        || path.contains('\\')
        || path.split('/').any(|segment| matches!(segment, "." | ".."))
    {
        return Err(RemoteError::InvalidPath);
    }
    let normalized = path.trim_end_matches('/');
    if normalized
        .trim_start_matches('/')
        .split('/')
        .any(str::is_empty)
    {
        return Err(RemoteError::InvalidPath);
    }
    Ok(normalized.to_owned())
}

pub(crate) fn join_vault_path(
    folder_path: &str,
    name: &str,
) -> Result<(String, String), RemoteError> {
    join_vault_path_with(
        folder_path,
        name,
        RemoteError::InvalidPath,
        normalize_folder,
        |_, file_name| {
            if file_name.contains(FORBIDDEN_NAME_CHARS) {
                Err(RemoteError::InvalidPath)
            } else {
                Ok(())
            }
        },
    )
}

fn percent_encode_unreserved(input: &str, allow_bang: bool) -> String {
    let mut out = String::with_capacity(input.len());
    for &byte in input.as_bytes() {
        let unreserved = byte.is_ascii_alphanumeric()
            || matches!(byte, b'-' | b'.' | b'_' | b'~')
            || (allow_bang && byte == b'!');
        if unreserved {
            out.push(byte as char);
        } else {
            use std::fmt::Write as _;
            let _ = write!(out, "%{byte:02X}");
        }
    }
    out
}

fn encode_graph_id(id: &str) -> Result<String, RemoteError> {
    if !valid_graph_id(id) {
        return Err(RemoteError::InvalidConnection);
    }
    Ok(percent_encode_unreserved(id, true))
}

fn encode_graph_colon_path(path: &str) -> Result<String, RemoteError> {
    let normalized = normalize_folder(path)?;
    if normalized.is_empty() {
        return Err(RemoteError::InvalidPath);
    }
    let mut out = String::with_capacity(normalized.len() + 8);
    for segment in normalized.trim_start_matches('/').split('/') {
        if segment.is_empty() {
            return Err(RemoteError::InvalidPath);
        }
        out.push('/');
        out.push_str(&percent_encode_unreserved(segment, false));
    }
    Ok(out)
}

fn percent_decode_segment(segment: &str) -> Option<String> {
    let bytes = segment.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut idx = 0;
    while idx < bytes.len() {
        if bytes[idx] == b'%' {
            if idx + 2 >= bytes.len() {
                return None;
            }
            let hi = (bytes[idx + 1] as char).to_digit(16)?;
            let lo = (bytes[idx + 2] as char).to_digit(16)?;
            out.push(((hi << 4) | lo) as u8);
            idx += 3;
        } else {
            out.push(bytes[idx]);
            idx += 1;
        }
    }
    String::from_utf8(out).ok()
}

pub(crate) fn validate_next_link(drive_id: &str, next_link: &str) -> Result<(), RemoteError> {
    if !valid_graph_id(drive_id) {
        return Err(RemoteError::InvalidConnection);
    }
    if next_link.is_empty()
        || next_link.len() > 16 * 1024
        || next_link.chars().any(char::is_control)
        || next_link.contains('#')
        || !next_link.starts_with(GRAPH_V1_PREFIX)
    {
        return Err(RemoteError::InvalidResponse);
    }
    let raw_path = next_link.split('?').next().unwrap_or_default();
    if raw_path
        .split('/')
        .any(|seg| matches!(seg, "." | "..") || seg.contains('\\'))
    {
        return Err(RemoteError::InvalidResponse);
    }
    let parsed = url::Url::parse(next_link).map_err(|_| RemoteError::InvalidResponse)?;
    if parsed.scheme() != "https"
        || parsed.host_str() != Some("graph.microsoft.com")
        || parsed.port().is_some()
        || !parsed.username().is_empty()
        || parsed.password().is_some()
        || parsed.fragment().is_some()
    {
        return Err(RemoteError::InvalidResponse);
    }
    let Some(segments) = parsed.path_segments().map(Iterator::collect::<Vec<_>>) else {
        return Err(RemoteError::InvalidResponse);
    };
    if segments.first() != Some(&"v1.0")
        || segments.iter().any(|seg| {
            matches!(*seg, "." | "..")
                || seg.contains('\\')
                || percent_decode_segment(seg)
                    .is_none_or(|d| matches!(d.as_str(), "." | "..") || d.contains(['/', '\\']))
        })
    {
        return Err(RemoteError::InvalidResponse);
    }
    let decoded_drive = if segments.get(1) == Some(&"drives") {
        if segments.len() < 4 || segments[3].is_empty() {
            return Err(RemoteError::InvalidResponse);
        }
        percent_decode_segment(segments[2]).ok_or(RemoteError::InvalidResponse)?
    } else if let Some(seg1) = segments.get(1).and_then(|s| percent_decode_segment(s))
        && let Some(inner) = seg1
            .strip_prefix("drives('")
            .and_then(|rest| rest.strip_suffix("')"))
    {
        if segments.len() < 3 || segments[2].is_empty() || inner.is_empty() || inner.contains('\'')
        {
            return Err(RemoteError::InvalidResponse);
        }
        inner.to_owned()
    } else {
        return Err(RemoteError::InvalidResponse);
    };
    if !decoded_drive.eq_ignore_ascii_case(drive_id) {
        return Err(RemoteError::InvalidResponse);
    }
    Ok(())
}

pub(crate) fn validate_upload_url(upload_url: &str) -> Result<(), RemoteError> {
    if upload_url.is_empty()
        || upload_url.len() > 16 * 1024
        || upload_url.chars().any(char::is_control)
        || upload_url.contains('#')
        || !upload_url.starts_with("https://")
    {
        return Err(RemoteError::InvalidResponse);
    }
    let authority = upload_url
        .strip_prefix("https://")
        .unwrap_or_default()
        .split(['/', '\\', '?', '#'])
        .next()
        .unwrap_or_default();
    if authority.is_empty() || authority.contains('@') {
        return Err(RemoteError::InvalidResponse);
    }
    let parsed = url::Url::parse(upload_url).map_err(|_| RemoteError::InvalidResponse)?;
    if parsed.scheme() != "https"
        || parsed.host_str().is_none()
        || !parsed.username().is_empty()
        || parsed.password().is_some()
        || parsed.fragment().is_some()
    {
        return Err(RemoteError::InvalidResponse);
    }
    Ok(())
}

fn validate_connection(connection: &ConnectionRecord) -> Result<&str, RemoteError> {
    if connection.kind != ConnectionKind::OneDrive
        || connection.connection_id.is_empty()
        || !connection.onedrive_account_id().is_some_and(valid_token)
    {
        return Err(RemoteError::InvalidConnection);
    }
    let drive_id = connection
        .onedrive_drive_id()
        .filter(|id| valid_graph_id(id))
        .ok_or(RemoteError::InvalidConnection)?;
    Ok(drive_id)
}

pub(crate) fn validate_source<'a>(
    connection: &'a ConnectionRecord,
    source: &'a VaultSource,
) -> Result<(&'a str, &'a str), RemoteError> {
    let conn_drive_id = validate_connection(connection)?;
    match source {
        VaultSource::OneDrive {
            connection_id,
            drive_id,
            item_id,
            path_display,
        } if connection_id == &connection.connection_id
            && drive_id == conn_drive_id
            && valid_graph_id(item_id) =>
        {
            let normalized = normalize_folder(path_display)?;
            if normalized.is_empty() || path_display.ends_with('/') {
                return Err(RemoteError::InvalidPath);
            }
            Ok((drive_id.as_str(), item_id.as_str()))
        }
        _ => Err(RemoteError::InvalidPath),
    }
}

pub(crate) fn list_request(
    connection: &ConnectionRecord,
    secret: &OAuthSecret,
    folder: &str,
    cursor: Option<&str>,
) -> Result<HttpRequest, RemoteError> {
    let drive_id = validate_connection(connection)?;
    if !valid_token(&secret.access_token) {
        return Err(RemoteError::AuthExpired);
    }
    let url = if let Some(next_link) = cursor {
        validate_next_link(drive_id, next_link)?;
        next_link.to_owned()
    } else {
        let encoded_drive = encode_graph_id(drive_id)?;
        let normalized = normalize_folder(folder)?;
        if normalized.is_empty() {
            format!("{GRAPH_DRIVES_PREFIX}{encoded_drive}/root/children?$top=200")
        } else {
            let encoded_path = encode_graph_colon_path(&normalized)?;
            format!("{GRAPH_DRIVES_PREFIX}{encoded_drive}/root:{encoded_path}:/children?$top=200")
        }
    };
    Ok(get_request(&url, &secret.access_token, MAX_METADATA_BYTES))
}

#[derive(Deserialize)]
struct ChildrenResponse {
    value: Vec<ChildItem>,
    #[serde(default, rename = "@odata.nextLink")]
    next_link: Option<Zeroizing<String>>,
}

#[derive(Deserialize)]
struct ChildItem {
    #[serde(default)]
    id: String,
    #[serde(default)]
    name: String,
    #[serde(default, rename = "eTag")]
    e_tag: Option<String>,
    #[serde(default)]
    file: Option<serde_json::Value>,
    #[serde(default)]
    folder: Option<serde_json::Value>,
    #[serde(default)]
    package: Option<serde_json::Value>,
    #[serde(default)]
    deleted: Option<serde_json::Value>,
}

pub(crate) fn parse_list(
    connection: &ConnectionRecord,
    folder_path: &str,
    response: HttpResponse,
) -> Result<ListPage, RemoteError> {
    let drive_id = validate_connection(connection)?;
    let normalized_folder = normalize_folder(folder_path)?;
    if response.body.len() > MAX_METADATA_BYTES {
        return Err(RemoteError::TooLarge);
    }
    match response.status {
        200..=299 => {}
        401 | 403 => return Err(RemoteError::AuthExpired),
        404 => return Err(RemoteError::NotFound),
        429 | 500..=599 => return Err(RemoteError::NetworkUnavailable),
        _ => return Err(RemoteError::InvalidResponse),
    }
    let list: ChildrenResponse =
        serde_json::from_slice(&response.body).map_err(|_| RemoteError::InvalidResponse)?;
    if list.value.len() > 5000 {
        return Err(RemoteError::TooLarge);
    }
    if let Some(next_link) = &list.next_link {
        validate_next_link(drive_id, next_link)?;
    }
    let entry_count = list.value.len();
    let mut entries = Vec::new();
    for item in list.value {
        if item.deleted.is_some() || item.package.is_some() {
            continue;
        }
        let is_kdbx = item.name.to_ascii_lowercase().ends_with(".kdbx");
        let kind = match (item.folder.is_some(), item.file.is_some()) {
            (true, false) => RemoteEntryKind::Folder,
            (false, true) if is_kdbx => RemoteEntryKind::Vault,
            (true, true) if is_kdbx => return Err(RemoteError::InvalidResponse),
            _ => continue,
        };
        if !valid_graph_id(&item.id)
            || item.name.is_empty()
            || item.name.len() > 255
            || matches!(item.name.as_str(), "." | "..")
            || item.name.chars().any(char::is_control)
            || item.name.contains(['/', '\\'])
        {
            if kind == RemoteEntryKind::Vault {
                return Err(RemoteError::InvalidResponse);
            }
            continue;
        }
        let path = if normalized_folder.is_empty() {
            format!("/{}", item.name)
        } else {
            format!("{normalized_folder}/{}", item.name)
        };
        if normalize_folder(&path).is_err() {
            if kind == RemoteEntryKind::Vault {
                return Err(RemoteError::InvalidResponse);
            }
            continue;
        }
        let remote_version = if kind == RemoteEntryKind::Vault {
            Some(RemoteVersion(
                item.e_tag
                    .filter(|etag| valid_token(etag))
                    .ok_or(RemoteError::InvalidResponse)?,
            ))
        } else {
            None
        };
        entries.push(RemoteEntry {
            path,
            display_name: item.name,
            kind,
            remote_version,
            file_id: Some(item.id),
        });
    }
    Ok(ListPage {
        entries,
        entry_count,
        cursor: list.next_link,
    })
}

pub(crate) fn metadata_request(
    connection: &ConnectionRecord,
    secret: &OAuthSecret,
    source: &VaultSource,
) -> Result<HttpRequest, RemoteError> {
    let (drive_id, item_id) = validate_source(connection, source)?;
    if !valid_token(&secret.access_token) {
        return Err(RemoteError::AuthExpired);
    }
    let encoded_drive = encode_graph_id(drive_id)?;
    let encoded_item = percent_encode_unreserved(item_id, true);
    let url = format!("{GRAPH_DRIVES_PREFIX}{encoded_drive}/items/{encoded_item}");
    Ok(get_request(&url, &secret.access_token, MAX_METADATA_BYTES))
}

#[derive(Deserialize)]
struct ItemMetadataResponse {
    id: String,
    #[serde(default, rename = "eTag")]
    e_tag: Option<String>,
    #[serde(default)]
    size: Option<u64>,
    #[serde(default)]
    deleted: Option<serde_json::Value>,
    #[serde(default)]
    file: Option<serde_json::Value>,
}

pub(crate) fn parse_metadata_version(
    connection: &ConnectionRecord,
    source: &VaultSource,
    response: HttpResponse,
) -> Result<RemoteVersion, RemoteError> {
    let (_, expected_item_id) = validate_source(connection, source)?;
    if response.body.len() > MAX_METADATA_BYTES {
        return Err(RemoteError::TooLarge);
    }
    match response.status {
        200..=299 => {}
        401 | 403 => return Err(RemoteError::AuthExpired),
        404 => return Err(RemoteError::NotFound),
        429 | 500..=599 => return Err(RemoteError::NetworkUnavailable),
        _ => return Err(RemoteError::InvalidResponse),
    }
    let item: ItemMetadataResponse =
        serde_json::from_slice(&response.body).map_err(|_| RemoteError::InvalidResponse)?;
    if item.deleted.is_some() {
        return Err(RemoteError::NotFound);
    }
    if item.file.is_none() || item.id != expected_item_id {
        return Err(RemoteError::InvalidResponse);
    }
    let size = item.size.ok_or(RemoteError::InvalidResponse)?;
    if size > crate::kdbx::MAX_DATABASE_BYTES as u64 {
        return Err(RemoteError::TooLarge);
    }
    let etag = item
        .e_tag
        .filter(|etag| valid_token(etag))
        .ok_or(RemoteError::InvalidResponse)?;
    Ok(RemoteVersion(etag))
}

pub(crate) fn source_read_from_cached(
    connection: &ConnectionRecord,
    source: &VaultSource,
    bytes: Zeroizing<Vec<u8>>,
    version: RemoteVersion,
) -> Result<SourceRead, RemoteError> {
    let (drive_id, item_id) = validate_source(connection, source)?;
    if bytes.len() > crate::kdbx::MAX_DATABASE_BYTES {
        return Err(RemoteError::TooLarge);
    }
    if !valid_token(&version.0) {
        return Err(RemoteError::InvalidResponse);
    }
    Ok(SourceRead {
        file: FileRead {
            bytes,
            identity: Some(FileIdentity {
                scope: format!("onedrive:{}:{drive_id}", connection.connection_id),
                value: item_id.to_owned(),
            }),
            writable: Some(true),
        },
        remote_version: Some(version),
        mode: SourceMode::Online,
    })
}

pub(crate) fn download_request(
    connection: &ConnectionRecord,
    secret: &OAuthSecret,
    source: &VaultSource,
) -> Result<HttpRequest, RemoteError> {
    let (drive_id, item_id) = validate_source(connection, source)?;
    if !valid_token(&secret.access_token) {
        return Err(RemoteError::AuthExpired);
    }
    let encoded_drive = encode_graph_id(drive_id)?;
    let encoded_item = percent_encode_unreserved(item_id, true);
    let url = format!("{GRAPH_DRIVES_PREFIX}{encoded_drive}/items/{encoded_item}/content");
    Ok(get_request(
        &url,
        &secret.access_token,
        crate::kdbx::MAX_DATABASE_BYTES,
    ))
}

pub(crate) fn parse_download(
    connection: &ConnectionRecord,
    source: &VaultSource,
    verified_version: Option<RemoteVersion>,
    response: HttpResponse,
) -> Result<SourceRead, RemoteError> {
    let (drive_id, item_id) = validate_source(connection, source)?;
    let version = verified_version
        .filter(|ver| valid_token(&ver.0))
        .ok_or(RemoteError::InvalidResponse)?;
    if response.body.len() > crate::kdbx::MAX_DATABASE_BYTES {
        return Err(RemoteError::TooLarge);
    }
    match response.status {
        200..=299 => {}
        401 | 403 => return Err(RemoteError::AuthExpired),
        404 => return Err(RemoteError::NotFound),
        429 | 500..=599 => return Err(RemoteError::NetworkUnavailable),
        _ => return Err(RemoteError::InvalidResponse),
    }
    if response.headers.iter().any(|header| {
        header.name.eq_ignore_ascii_case("content-encoding")
            && !header.value.eq_ignore_ascii_case("identity")
    }) {
        return Err(RemoteError::InvalidResponse);
    }
    Ok(SourceRead {
        file: FileRead {
            bytes: response.body,
            identity: Some(FileIdentity {
                scope: format!("onedrive:{}:{drive_id}", connection.connection_id),
                value: item_id.to_owned(),
            }),
            writable: Some(true),
        },
        remote_version: Some(version),
        mode: SourceMode::Online,
    })
}

pub(crate) fn upload_request(
    connection: &ConnectionRecord,
    secret: &OAuthSecret,
    source: &VaultSource,
    expected: &RemoteVersion,
    bytes: Zeroizing<Vec<u8>>,
) -> Result<ProviderWritePlan, RemoteError> {
    let (drive_id, item_id) = validate_source(connection, source)?;
    if !valid_token(&secret.access_token) {
        return Err(RemoteError::AuthExpired);
    }
    if !valid_token(&expected.0) {
        return Err(RemoteError::Unsupported);
    }
    if bytes.is_empty() {
        return Err(RemoteError::InvalidResponse);
    }
    if bytes.len() > crate::kdbx::MAX_DATABASE_BYTES {
        return Err(RemoteError::TooLarge);
    }
    let encoded_drive = encode_graph_id(drive_id)?;
    let encoded_item = percent_encode_unreserved(item_id, true);
    if bytes.len() <= SIMPLE_UPLOAD_MAX_BYTES {
        let url = format!("{GRAPH_DRIVES_PREFIX}{encoded_drive}/items/{encoded_item}/content");
        let headers = vec![
            HttpHeader {
                name: "Accept-Encoding".into(),
                value: Zeroizing::new("identity".into()),
            },
            HttpHeader {
                name: "Authorization".into(),
                value: Zeroizing::new(format!("Bearer {}", secret.access_token.as_str())),
            },
            HttpHeader {
                name: "Content-Type".into(),
                value: Zeroizing::new("application/octet-stream".into()),
            },
            HttpHeader {
                name: "If-Match".into(),
                value: Zeroizing::new(expected.0.clone()),
            },
        ];
        Ok(ProviderWritePlan::Single(HttpRequest {
            method: HttpMethod::Put,
            url: Zeroizing::new(url),
            headers,
            body: bytes,
            max_response_bytes: MAX_METADATA_BYTES as u64,
            connect_timeout_ms: 10_000,
            total_timeout_ms: 120_000,
            mutating: true,
            transport_policy: TransportPolicy::HttpsOnly,
        }))
    } else {
        let url = format!(
            "{GRAPH_DRIVES_PREFIX}{encoded_drive}/items/{encoded_item}/createUploadSession"
        );
        let body = serde_json::to_vec(&serde_json::json!({
            "item": {
                "@microsoft.graph.conflictBehavior": "replace"
            }
        }))
        .map_err(|_| RemoteError::InvalidResponse)?;
        let mut req = json_post_request(
            &url,
            Zeroizing::new(body),
            &secret.access_token,
            MAX_METADATA_BYTES,
            true,
        );
        req.headers.push(HttpHeader {
            name: "If-Match".into(),
            value: Zeroizing::new(expected.0.clone()),
        });
        Ok(ProviderWritePlan::SessionStart(req))
    }
}

pub(crate) fn create_session_request(
    connection: &ConnectionRecord,
    secret: &OAuthSecret,
    remote_path: &str,
    bytes: &Zeroizing<Vec<u8>>,
) -> Result<HttpRequest, RemoteError> {
    let drive_id = validate_connection(connection)?;
    if !valid_token(&secret.access_token) {
        return Err(RemoteError::AuthExpired);
    }
    if bytes.is_empty() {
        return Err(RemoteError::InvalidResponse);
    }
    if bytes.len() > crate::kdbx::MAX_DATABASE_BYTES {
        return Err(RemoteError::TooLarge);
    }
    let normalized = normalize_folder(remote_path)?;
    if normalized.is_empty() || remote_path.ends_with('/') {
        return Err(RemoteError::InvalidPath);
    }
    let file_name = normalized.rsplit('/').next().unwrap_or_default();
    if file_name.is_empty() || file_name.contains(FORBIDDEN_NAME_CHARS) {
        return Err(RemoteError::InvalidPath);
    }
    let encoded_drive = encode_graph_id(drive_id)?;
    let encoded_path = encode_graph_colon_path(&normalized)?;
    let url =
        format!("{GRAPH_DRIVES_PREFIX}{encoded_drive}/root:{encoded_path}:/createUploadSession");
    let body = serde_json::to_vec(&serde_json::json!({
        "item": {
            "@microsoft.graph.conflictBehavior": "fail"
        }
    }))
    .map_err(|_| RemoteError::InvalidResponse)?;
    Ok(json_post_request(
        &url,
        Zeroizing::new(body),
        &secret.access_token,
        MAX_METADATA_BYTES,
        true,
    ))
}

/// Unconditionally overwrite a backup target at the given path (simple PUT <= 4 MiB, session > 4 MiB).
pub(crate) fn upload_overwrite_request(
    connection: &ConnectionRecord,
    secret: &OAuthSecret,
    remote_path: &str,
    bytes: Zeroizing<Vec<u8>>,
) -> Result<ProviderWritePlan, RemoteError> {
    let drive_id = validate_connection(connection)?;
    if !valid_token(&secret.access_token) {
        return Err(RemoteError::AuthExpired);
    }
    if bytes.is_empty() {
        return Err(RemoteError::InvalidResponse);
    }
    if bytes.len() > crate::kdbx::MAX_DATABASE_BYTES {
        return Err(RemoteError::TooLarge);
    }
    let normalized = normalize_folder(remote_path)?;
    if normalized.is_empty() || remote_path.ends_with('/') {
        return Err(RemoteError::InvalidPath);
    }
    let file_name = normalized.rsplit('/').next().unwrap_or_default();
    if file_name.is_empty() || file_name.contains(FORBIDDEN_NAME_CHARS) {
        return Err(RemoteError::InvalidPath);
    }
    let encoded_drive = encode_graph_id(drive_id)?;
    let encoded_path = encode_graph_colon_path(&normalized)?;
    if bytes.len() <= SIMPLE_UPLOAD_MAX_BYTES {
        let url = format!("{GRAPH_DRIVES_PREFIX}{encoded_drive}/root:{encoded_path}:/content");
        let headers = vec![
            HttpHeader {
                name: "Accept-Encoding".into(),
                value: Zeroizing::new("identity".into()),
            },
            HttpHeader {
                name: "Authorization".into(),
                value: Zeroizing::new(format!("Bearer {}", secret.access_token.as_str())),
            },
            HttpHeader {
                name: "Content-Type".into(),
                value: Zeroizing::new("application/octet-stream".into()),
            },
        ];
        Ok(ProviderWritePlan::Single(HttpRequest {
            method: HttpMethod::Put,
            url: Zeroizing::new(url),
            headers,
            body: bytes,
            max_response_bytes: MAX_METADATA_BYTES as u64,
            connect_timeout_ms: 10_000,
            total_timeout_ms: 120_000,
            mutating: true,
            transport_policy: TransportPolicy::HttpsOnly,
        }))
    } else {
        let url = format!(
            "{GRAPH_DRIVES_PREFIX}{encoded_drive}/root:{encoded_path}:/createUploadSession"
        );
        let body = serde_json::to_vec(&serde_json::json!({
            "item": {
                "@microsoft.graph.conflictBehavior": "replace"
            }
        }))
        .map_err(|_| RemoteError::InvalidResponse)?;
        Ok(ProviderWritePlan::SessionStart(json_post_request(
            &url,
            Zeroizing::new(body),
            &secret.access_token,
            MAX_METADATA_BYTES,
            true,
        )))
    }
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct UploadSessionResponse {
    upload_url: Zeroizing<String>,
}

pub(crate) fn parse_upload_session(
    response: HttpResponse,
) -> Result<Zeroizing<String>, RemoteWriteError> {
    if response.body.len() > MAX_METADATA_BYTES {
        return Err(RemoteWriteError::Failed(RemoteError::TooLarge));
    }
    match response.status {
        200..=299 => {
            let session: UploadSessionResponse = serde_json::from_slice(&response.body)
                .map_err(|_| RemoteWriteError::Failed(RemoteError::InvalidResponse))?;
            validate_upload_url(&session.upload_url).map_err(RemoteWriteError::Failed)?;
            Ok(session.upload_url)
        }
        401 | 403 => Err(RemoteWriteError::Failed(RemoteError::AuthExpired)),
        404 => Err(RemoteWriteError::Failed(RemoteError::NotFound)),
        409 | 412 => Err(RemoteWriteError::Conflict),
        429 | 500..=599 => Err(RemoteWriteError::Failed(RemoteError::NetworkUnavailable)),
        _ => Err(RemoteWriteError::Failed(RemoteError::Unsupported)),
    }
}

pub(crate) fn upload_session_put_request(
    upload_url: &str,
    bytes: Zeroizing<Vec<u8>>,
) -> Result<HttpRequest, RemoteError> {
    validate_upload_url(upload_url)?;
    if bytes.is_empty() {
        return Err(RemoteError::InvalidResponse);
    }
    if bytes.len() > crate::kdbx::MAX_DATABASE_BYTES {
        return Err(RemoteError::TooLarge);
    }
    let len = bytes.len();
    let end = len - 1;
    let headers = vec![
        HttpHeader {
            name: "Accept-Encoding".into(),
            value: Zeroizing::new("identity".into()),
        },
        HttpHeader {
            name: "Content-Type".into(),
            value: Zeroizing::new("application/octet-stream".into()),
        },
        HttpHeader {
            name: "Content-Length".into(),
            value: Zeroizing::new(len.to_string()),
        },
        HttpHeader {
            name: "Content-Range".into(),
            value: Zeroizing::new(format!("bytes 0-{end}/{len}")),
        },
    ];
    Ok(HttpRequest {
        method: HttpMethod::Put,
        url: Zeroizing::new(upload_url.to_owned()),
        headers,
        body: bytes,
        max_response_bytes: MAX_METADATA_BYTES as u64,
        connect_timeout_ms: 10_000,
        total_timeout_ms: 120_000,
        mutating: true,
        transport_policy: TransportPolicy::HttpsOnly,
    })
}

pub(crate) struct OneDriveCreatedFile {
    pub drive_id: String,
    pub item_id: String,
    pub path_display: String,
    pub etag: RemoteVersion,
}

impl fmt::Debug for OneDriveCreatedFile {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("OneDriveCreatedFile")
            .finish_non_exhaustive()
    }
}

#[derive(Deserialize)]
struct CreatedDriveItem {
    id: String,
    name: String,
    #[serde(default, rename = "eTag")]
    e_tag: Option<String>,
}

pub(crate) fn parse_upload_create(
    connection: &ConnectionRecord,
    expected_path: &str,
    response: HttpResponse,
) -> Result<OneDriveCreatedFile, RemoteWriteError> {
    let drive_id = validate_connection(connection)
        .map_err(RemoteWriteError::Failed)?
        .to_owned();
    let normalized_expected = normalize_folder(expected_path).map_err(RemoteWriteError::Failed)?;
    if normalized_expected.is_empty() || expected_path.ends_with('/') {
        return Err(RemoteWriteError::Failed(RemoteError::InvalidPath));
    }
    classify_upload(&response)?;
    let item: CreatedDriveItem = serde_json::from_slice(&response.body)
        .map_err(|_| RemoteWriteError::Failed(RemoteError::InvalidResponse))?;
    if !valid_graph_id(&item.id)
        || item.name.is_empty()
        || item.name.chars().any(char::is_control)
        || item.name.contains(['/', '\\'])
    {
        return Err(RemoteWriteError::Failed(RemoteError::InvalidResponse));
    }
    let etag = item
        .e_tag
        .filter(|etag| valid_token(etag))
        .ok_or(RemoteWriteError::Failed(RemoteError::InvalidResponse))?;
    let (parent, expected_name) = normalized_expected
        .rsplit_once('/')
        .ok_or(RemoteWriteError::Failed(RemoteError::InvalidPath))?;
    if !item.name.eq_ignore_ascii_case(expected_name) {
        return Err(RemoteWriteError::OutcomeUncertain);
    }
    let path_display = if parent.is_empty() {
        format!("/{}", item.name)
    } else {
        format!("{parent}/{}", item.name)
    };
    let path_display = normalize_folder(&path_display)
        .map_err(|_| RemoteWriteError::Failed(RemoteError::InvalidResponse))?;
    Ok(OneDriveCreatedFile {
        drive_id,
        item_id: item.id,
        path_display,
        etag: RemoteVersion(etag),
    })
}

pub(crate) fn classify_upload(response: &HttpResponse) -> Result<(), RemoteWriteError> {
    if (500..=599).contains(&response.status) || response.status == 202 {
        return Err(RemoteWriteError::OutcomeUncertain);
    }
    if response.body.len() > MAX_METADATA_BYTES {
        return Err(RemoteWriteError::Failed(RemoteError::TooLarge));
    }
    match response.status {
        200 | 201 => Ok(()),
        401 | 403 => Err(RemoteWriteError::Failed(RemoteError::AuthExpired)),
        404 => Err(RemoteWriteError::Failed(RemoteError::NotFound)),
        409 | 412 => Err(RemoteWriteError::Conflict),
        429 => Err(RemoteWriteError::Failed(RemoteError::NetworkUnavailable)),
        _ => Err(RemoteWriteError::Failed(RemoteError::Unsupported)),
    }
}

#[cfg(test)]
mod tests;
