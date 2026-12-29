//! Microsoft Identity Platform v2.0 OAuth PKCE, token rotation, and `/me/drive` binding.

use std::fmt;

use crate::http::{HttpHeader, HttpMethod, HttpRequest, HttpResponse, TransportPolicy};
use base64::{Engine as _, engine::general_purpose::URL_SAFE_NO_PAD};
use serde::Deserialize;
use sha2::{Digest as _, Sha256};
use zeroize::Zeroizing;

use super::super::{OAuthSecret, RemoteError};
use super::valid_graph_id;

pub(crate) const MAX_METADATA_BYTES: usize = 4 * 1024 * 1024;
const AUTHORIZE_URL: &str = "https://login.microsoftonline.com/common/oauth2/v2.0/authorize";
const TOKEN_URL: &str = "https://login.microsoftonline.com/common/oauth2/v2.0/token";
const PROFILE_URL: &str = "https://graph.microsoft.com/v1.0/me";
const DRIVE_URL: &str = "https://graph.microsoft.com/v1.0/me/drive";
pub(crate) const OAUTH_SCOPE: &str = "offline_access User.Read Files.ReadWrite";

pub(crate) struct Authorization {
    verifier: Zeroizing<String>,
    state: Zeroizing<String>,
    redirect_uri: &'static str,
}

impl fmt::Debug for Authorization {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Authorization").finish_non_exhaustive()
    }
}

impl Authorization {
    pub(crate) fn new(
        client_id: &str,
        redirect_uri: &'static str,
    ) -> Result<(Self, Zeroizing<String>), RemoteError> {
        let mut verifier_bytes = Zeroizing::new([0u8; 32]);
        let mut state_bytes = Zeroizing::new([0u8; 32]);
        getrandom::fill(verifier_bytes.as_mut()).map_err(|_| RemoteError::Unsupported)?;
        getrandom::fill(state_bytes.as_mut()).map_err(|_| RemoteError::Unsupported)?;
        let verifier = Zeroizing::new(URL_SAFE_NO_PAD.encode(verifier_bytes.as_ref()));
        let state = Zeroizing::new(URL_SAFE_NO_PAD.encode(state_bytes.as_ref()));
        let challenge = URL_SAFE_NO_PAD.encode(Sha256::digest(verifier.as_bytes()));
        let query = url::form_urlencoded::Serializer::new(String::new())
            .append_pair("client_id", client_id)
            .append_pair("response_type", "code")
            .append_pair("redirect_uri", redirect_uri)
            .append_pair("response_mode", "query")
            .append_pair("scope", OAUTH_SCOPE)
            .append_pair("state", &state)
            .append_pair("code_challenge", &challenge)
            .append_pair("code_challenge_method", "S256")
            .finish();
        let auth_url = Zeroizing::new(format!("{AUTHORIZE_URL}?{query}"));
        Ok((
            Self {
                verifier,
                state,
                redirect_uri,
            },
            auth_url,
        ))
    }

    pub(crate) fn exchange(
        &self,
        client_id: &str,
        callback: &str,
    ) -> Result<HttpRequest, RemoteError> {
        if callback.len() > MAX_METADATA_BYTES || callback.chars().any(char::is_control) {
            return Err(RemoteError::InvalidResponse);
        }
        let callback = callback.strip_suffix('#').unwrap_or(callback);
        if callback.contains('#') {
            return Err(RemoteError::InvalidResponse);
        }
        let (expected_scheme, expected_rest) = self
            .redirect_uri
            .split_once("://")
            .ok_or(RemoteError::InvalidResponse)?;
        let (actual_scheme, actual_after_scheme) = callback
            .split_once("://")
            .ok_or(RemoteError::InvalidResponse)?;
        if !actual_scheme.eq_ignore_ascii_case(expected_scheme) {
            return Err(RemoteError::InvalidResponse);
        }
        let expected_prefix = format!("{expected_rest}?");
        let query = actual_after_scheme
            .strip_prefix(&expected_prefix)
            .ok_or(RemoteError::InvalidResponse)?;
        let mut state = None;
        let mut code = None;
        let mut fields = std::collections::HashSet::new();
        for (name, value) in url::form_urlencoded::parse(query.as_bytes()) {
            if !fields.insert(name.to_string()) {
                return Err(RemoteError::InvalidResponse);
            }
            match name.as_ref() {
                "state" => state = Some(Zeroizing::new(value.into_owned())),
                "code" => code = Some(Zeroizing::new(value.into_owned())),
                "error" => return Err(RemoteError::AuthExpired),
                _ => {}
            }
        }
        let code = code
            .filter(|value| valid_token(value))
            .ok_or(RemoteError::InvalidResponse)?;
        if state.as_deref().map(String::as_str) != Some(self.state.as_str()) {
            return Err(RemoteError::InvalidResponse);
        }
        let form = url::form_urlencoded::Serializer::new(String::new())
            .append_pair("client_id", client_id)
            .append_pair("grant_type", "authorization_code")
            .append_pair("code", &code)
            .append_pair("redirect_uri", self.redirect_uri)
            .append_pair("code_verifier", &self.verifier)
            .finish();
        Ok(form_post_request(
            TOKEN_URL,
            Zeroizing::new(form.into_bytes()),
        ))
    }
}

pub(crate) fn valid_token(value: &str) -> bool {
    !value.is_empty() && value.len() <= 16 * 1024 && !value.chars().any(char::is_control)
}

fn form_post_request(url: &str, body: Zeroizing<Vec<u8>>) -> HttpRequest {
    HttpRequest {
        method: HttpMethod::Post,
        url: Zeroizing::new(url.into()),
        headers: vec![
            HttpHeader {
                name: "Accept-Encoding".into(),
                value: Zeroizing::new("identity".into()),
            },
            HttpHeader {
                name: "Content-Type".into(),
                value: Zeroizing::new("application/x-www-form-urlencoded".into()),
            },
        ],
        body,
        max_response_bytes: MAX_METADATA_BYTES as u64,
        connect_timeout_ms: 10_000,
        total_timeout_ms: 30_000,
        mutating: false,
        transport_policy: TransportPolicy::HttpsOnly,
    }
}

pub(crate) fn get_request(url: &str, access: &str, max_response_bytes: usize) -> HttpRequest {
    HttpRequest {
        method: HttpMethod::Get,
        url: Zeroizing::new(url.into()),
        headers: vec![
            HttpHeader {
                name: "Accept-Encoding".into(),
                value: Zeroizing::new("identity".into()),
            },
            HttpHeader {
                name: "Authorization".into(),
                value: Zeroizing::new(format!("Bearer {access}")),
            },
        ],
        body: Zeroizing::new(Vec::new()),
        max_response_bytes: max_response_bytes as u64,
        connect_timeout_ms: 10_000,
        total_timeout_ms: if max_response_bytes > MAX_METADATA_BYTES {
            120_000
        } else {
            30_000
        },
        mutating: false,
        transport_policy: TransportPolicy::HttpsOnly,
    }
}

pub(crate) fn json_post_request(
    url: &str,
    body: Zeroizing<Vec<u8>>,
    access: &str,
    max_response_bytes: usize,
    mutating: bool,
) -> HttpRequest {
    HttpRequest {
        method: HttpMethod::Post,
        url: Zeroizing::new(url.into()),
        headers: vec![
            HttpHeader {
                name: "Accept-Encoding".into(),
                value: Zeroizing::new("identity".into()),
            },
            HttpHeader {
                name: "Authorization".into(),
                value: Zeroizing::new(format!("Bearer {access}")),
            },
            HttpHeader {
                name: "Content-Type".into(),
                value: Zeroizing::new("application/json".into()),
            },
        ],
        body,
        max_response_bytes: max_response_bytes as u64,
        connect_timeout_ms: 10_000,
        total_timeout_ms: if mutating { 120_000 } else { 30_000 },
        mutating,
        transport_policy: TransportPolicy::HttpsOnly,
    }
}

pub(crate) fn metadata_status(response: &HttpResponse) -> Result<(), RemoteError> {
    if response.body.len() > MAX_METADATA_BYTES {
        return Err(RemoteError::TooLarge);
    }
    match response.status {
        200..=299 => Ok(()),
        401 | 403 => Err(RemoteError::AuthExpired),
        429 | 500..=599 => Err(RemoteError::NetworkUnavailable),
        _ => Err(RemoteError::InvalidResponse),
    }
}

#[derive(Deserialize)]
struct OAuthErrorBody {
    #[serde(default)]
    error: Option<String>,
}

fn deserialize_expires_in<'de, D>(deserializer: D) -> Result<u64, D::Error>
where
    D: serde::Deserializer<'de>,
{
    #[derive(Deserialize)]
    #[serde(untagged)]
    enum NumberOrString {
        Number(u64),
        String(String),
    }
    match NumberOrString::deserialize(deserializer)? {
        NumberOrString::Number(value) => Ok(value),
        NumberOrString::String(raw) => raw.trim().parse::<u64>().map_err(serde::de::Error::custom),
    }
}

#[derive(Deserialize)]
struct TokenResponse {
    access_token: Zeroizing<String>,
    #[serde(default)]
    refresh_token: Option<Zeroizing<String>>,
    #[serde(deserialize_with = "deserialize_expires_in")]
    expires_in: u64,
    token_type: String,
}

pub(crate) fn parse_tokens(
    response: HttpResponse,
    now_ms: u64,
    previous: Option<&OAuthSecret>,
) -> Result<(OAuthSecret, Option<String>), RemoteError> {
    if response.body.len() > MAX_METADATA_BYTES {
        return Err(RemoteError::TooLarge);
    }
    if matches!(response.status, 400 | 401)
        && let Ok(err) = serde_json::from_slice::<OAuthErrorBody>(&response.body)
        && err
            .error
            .as_deref()
            .is_some_and(|code| !code.trim().is_empty())
    {
        return Err(RemoteError::AuthExpired);
    }
    metadata_status(&response)?;
    let token: TokenResponse =
        serde_json::from_slice(&response.body).map_err(|_| RemoteError::InvalidResponse)?;
    if !valid_token(&token.access_token)
        || !token.token_type.eq_ignore_ascii_case("bearer")
        || token.expires_in == 0
    {
        return Err(RemoteError::InvalidResponse);
    }
    let refresh_token = match token.refresh_token {
        Some(rotated) => {
            if !valid_token(&rotated) {
                return Err(RemoteError::InvalidResponse);
            }
            rotated
        }
        None => previous
            .map(|secret| secret.refresh_token.clone())
            .filter(|value| valid_token(value))
            .ok_or(RemoteError::InvalidResponse)?,
    };
    let expires_at_ms = token
        .expires_in
        .checked_mul(1000)
        .and_then(|duration| now_ms.checked_add(duration))
        .ok_or(RemoteError::InvalidResponse)?;
    Ok((
        OAuthSecret {
            access_token: token.access_token,
            refresh_token,
            expires_at_ms,
        },
        None,
    ))
}

#[derive(Default)]
pub(crate) struct OneDriveProfile {
    pub id: Option<String>,
    pub display_name: Option<String>,
    pub email: Option<String>,
}

impl fmt::Debug for OneDriveProfile {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("OneDriveProfile").finish_non_exhaustive()
    }
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct MeResponse {
    #[serde(default)]
    id: Option<String>,
    #[serde(default)]
    display_name: Option<String>,
    #[serde(default)]
    mail: Option<String>,
    #[serde(default)]
    user_principal_name: Option<String>,
}

fn clean_account_id(raw: Option<String>) -> Option<String> {
    raw.filter(|id| valid_token(id) && id.trim() == id)
}

fn clean_display_name(raw: Option<String>) -> Option<String> {
    raw.map(|name| name.trim().to_owned()).filter(|name| {
        !name.is_empty() && name.len() <= 16 * 1024 && !name.chars().any(char::is_control)
    })
}

fn clean_email(raw: Option<String>) -> Option<String> {
    raw.map(|value| value.trim().to_owned()).filter(|value| {
        !value.is_empty() && value.len() <= 320 && !value.chars().any(char::is_control)
    })
}

pub(crate) fn profile_request(secret: &OAuthSecret) -> Result<HttpRequest, RemoteError> {
    if !valid_token(&secret.access_token) {
        return Err(RemoteError::AuthExpired);
    }
    Ok(get_request(
        PROFILE_URL,
        &secret.access_token,
        MAX_METADATA_BYTES,
    ))
}

pub(crate) fn parse_profile(response: HttpResponse) -> Result<OneDriveProfile, RemoteError> {
    metadata_status(&response)?;
    let me: MeResponse =
        serde_json::from_slice(&response.body).map_err(|_| RemoteError::InvalidResponse)?;
    Ok(OneDriveProfile {
        id: clean_account_id(me.id),
        display_name: clean_display_name(me.display_name),
        email: clean_email(me.mail).or_else(|| clean_email(me.user_principal_name)),
    })
}

pub(crate) fn drive_request(secret: &OAuthSecret) -> Result<HttpRequest, RemoteError> {
    if !valid_token(&secret.access_token) {
        return Err(RemoteError::AuthExpired);
    }
    Ok(get_request(
        DRIVE_URL,
        &secret.access_token,
        MAX_METADATA_BYTES,
    ))
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct DriveResponse {
    id: String,
    #[serde(default)]
    #[allow(dead_code)]
    drive_type: Option<String>,
    #[serde(default)]
    owner: Option<DriveOwner>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct DriveOwner {
    #[serde(default)]
    user: Option<DriveUser>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct DriveUser {
    #[serde(default)]
    id: Option<String>,
    #[serde(default)]
    display_name: Option<String>,
    #[serde(default)]
    email: Option<String>,
    #[serde(default)]
    user_principal_name: Option<String>,
}

pub(crate) struct CurrentDrive {
    pub account_id: String,
    pub drive_id: String,
    pub display_name: String,
    pub email: Option<String>,
}

impl fmt::Debug for CurrentDrive {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("CurrentDrive").finish_non_exhaustive()
    }
}

pub(crate) fn parse_current_drive(
    response: HttpResponse,
    profile: &OneDriveProfile,
) -> Result<CurrentDrive, RemoteError> {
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
    let drive: DriveResponse =
        serde_json::from_slice(&response.body).map_err(|_| RemoteError::InvalidResponse)?;
    if !valid_graph_id(&drive.id) {
        return Err(RemoteError::InvalidResponse);
    }
    let user = drive.owner.and_then(|owner| owner.user);
    let account_id = clean_account_id(profile.id.clone())
        .or_else(|| user.as_ref().and_then(|u| clean_account_id(u.id.clone())))
        .unwrap_or_else(|| drive.id.clone());
    let display_name = clean_display_name(profile.display_name.clone())
        .or_else(|| {
            user.as_ref()
                .and_then(|u| clean_display_name(u.display_name.clone()))
        })
        .unwrap_or_else(|| "OneDrive".into());
    let email = clean_email(profile.email.clone()).or_else(|| {
        user.and_then(|u| clean_email(u.email).or_else(|| clean_email(u.user_principal_name)))
    });
    Ok(CurrentDrive {
        account_id,
        drive_id: drive.id,
        display_name,
        email,
    })
}

pub(crate) fn refresh_request(
    client_id: &str,
    secret: &OAuthSecret,
) -> Result<HttpRequest, RemoteError> {
    if !valid_token(&secret.refresh_token) {
        return Err(RemoteError::AuthExpired);
    }
    let body = url::form_urlencoded::Serializer::new(String::new())
        .append_pair("client_id", client_id)
        .append_pair("grant_type", "refresh_token")
        .append_pair("refresh_token", &secret.refresh_token)
        .append_pair("scope", OAUTH_SCOPE)
        .finish();
    Ok(form_post_request(
        TOKEN_URL,
        Zeroizing::new(body.into_bytes()),
    ))
}
