//! Provider abstraction over WebDAV and Dropbox remote storage protocols.

use crate::connections::{ConnectionKind, ConnectionRecord};
use crate::http::{HttpRequest, HttpResponse};
use crate::remote::{
    DropboxSecret, RemoteError, RemoteVersion, SourceRead, VaultSource, WebDavSecret, dropbox,
    webdav,
};
use zeroize::Zeroizing;

#[allow(dead_code)]
pub(crate) enum ProviderSecret<'a> {
    WebDav(&'a WebDavSecret),
    Dropbox(&'a DropboxSecret),
}

#[allow(dead_code)]
pub(crate) enum ProviderBrowsePage {
    WebDav(crate::remote::RemoteBrowse),
    Dropbox(dropbox::ListPage),
}

#[allow(dead_code)]
pub(crate) trait RemoteProvider {
    fn kind(&self) -> ConnectionKind;

    fn build_browse(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        folder_path: &str,
        cursor: Option<&str>,
    ) -> Result<HttpRequest, RemoteError>;

    fn parse_browse(
        &self,
        connection: &ConnectionRecord,
        folder_path: &str,
        response: HttpResponse,
    ) -> Result<ProviderBrowsePage, RemoteError>;

    fn build_download(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        source: &VaultSource,
        if_none_match: Option<&RemoteVersion>,
    ) -> Result<HttpRequest, RemoteError>;

    fn build_upload_if_match(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        source: &VaultSource,
        expected: &RemoteVersion,
        bytes: Zeroizing<Vec<u8>>,
    ) -> Result<HttpRequest, RemoteError>;

    fn build_create_file(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        path: &str,
        bytes: Zeroizing<Vec<u8>>,
    ) -> Result<HttpRequest, RemoteError>;

    fn build_refresh(
        &self,
        client_id: &str,
        secret: ProviderSecret<'_>,
    ) -> Option<Result<HttpRequest, RemoteError>> {
        let _ = (client_id, secret);
        None
    }
}

#[allow(dead_code)]
pub(crate) struct WebDavProvider;
#[allow(dead_code)]
pub(crate) struct DropboxProvider;

#[allow(dead_code)]
pub(crate) fn provider_for(kind: ConnectionKind) -> &'static dyn RemoteProvider {
    match kind {
        ConnectionKind::WebDav => &WebDavProvider,
        ConnectionKind::Dropbox => &DropboxProvider,
    }
}

#[allow(dead_code)]
fn map_webdav(err: webdav::WebDavError) -> RemoteError {
    match err {
        webdav::WebDavError::InvalidPath => RemoteError::InvalidPath,
        webdav::WebDavError::InvalidConnection => RemoteError::InvalidConnection,
        webdav::WebDavError::InvalidResponse | webdav::WebDavError::Conflict => {
            RemoteError::InvalidResponse
        }
        webdav::WebDavError::TooLarge => RemoteError::TooLarge,
        webdav::WebDavError::AuthExpired => RemoteError::AuthExpired,
        webdav::WebDavError::NotFound => RemoteError::NotFound,
        webdav::WebDavError::OutcomeUncertain | webdav::WebDavError::NetworkUnavailable => {
            RemoteError::NetworkUnavailable
        }
        webdav::WebDavError::Unsupported => RemoteError::Unsupported,
    }
}

impl RemoteProvider for WebDavProvider {
    fn kind(&self) -> ConnectionKind {
        ConnectionKind::WebDav
    }

    fn build_browse(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        folder_path: &str,
        _cursor: Option<&str>,
    ) -> Result<HttpRequest, RemoteError> {
        let ProviderSecret::WebDav(secret) = secret else {
            return Err(RemoteError::InvalidConnection);
        };
        webdav::build_propfind_request(connection, secret, folder_path).map_err(map_webdav)
    }

    fn parse_browse(
        &self,
        connection: &ConnectionRecord,
        folder_path: &str,
        response: HttpResponse,
    ) -> Result<ProviderBrowsePage, RemoteError> {
        let base_path = webdav::normalize_path(connection, folder_path).map_err(map_webdav)?;
        let entries = webdav::parse_propfind_response(connection, &base_path, response)
            .map_err(map_webdav)?;
        Ok(ProviderBrowsePage::WebDav(entries))
    }

    fn build_download(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        source: &VaultSource,
        if_none_match: Option<&RemoteVersion>,
    ) -> Result<HttpRequest, RemoteError> {
        let ProviderSecret::WebDav(secret) = secret else {
            return Err(RemoteError::InvalidConnection);
        };
        let VaultSource::WebDav { remote_path, .. } = source else {
            return Err(RemoteError::InvalidPath);
        };
        webdav::build_conditional_get_request(connection, secret, remote_path, if_none_match)
            .map_err(map_webdav)
    }

    fn build_upload_if_match(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        source: &VaultSource,
        expected: &RemoteVersion,
        bytes: Zeroizing<Vec<u8>>,
    ) -> Result<HttpRequest, RemoteError> {
        let ProviderSecret::WebDav(secret) = secret else {
            return Err(RemoteError::InvalidConnection);
        };
        let VaultSource::WebDav { remote_path, .. } = source else {
            return Err(RemoteError::InvalidPath);
        };
        webdav::build_put_request(
            connection,
            secret,
            remote_path,
            webdav::PutCondition::Update(expected),
            bytes,
        )
        .map_err(map_webdav)
    }

    fn build_create_file(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        path: &str,
        bytes: Zeroizing<Vec<u8>>,
    ) -> Result<HttpRequest, RemoteError> {
        let ProviderSecret::WebDav(secret) = secret else {
            return Err(RemoteError::InvalidConnection);
        };
        webdav::build_put_request(
            connection,
            secret,
            path,
            webdav::PutCondition::Create,
            bytes,
        )
        .map_err(map_webdav)
    }
}

impl RemoteProvider for DropboxProvider {
    fn kind(&self) -> ConnectionKind {
        ConnectionKind::Dropbox
    }

    fn build_browse(
        &self,
        _connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        folder_path: &str,
        cursor: Option<&str>,
    ) -> Result<HttpRequest, RemoteError> {
        let ProviderSecret::Dropbox(secret) = secret else {
            return Err(RemoteError::InvalidConnection);
        };
        dropbox::list_request(secret, folder_path, cursor)
    }

    fn parse_browse(
        &self,
        _connection: &ConnectionRecord,
        _folder_path: &str,
        response: HttpResponse,
    ) -> Result<ProviderBrowsePage, RemoteError> {
        dropbox::parse_list(response).map(ProviderBrowsePage::Dropbox)
    }

    fn build_download(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        source: &VaultSource,
        _if_none_match: Option<&RemoteVersion>,
    ) -> Result<HttpRequest, RemoteError> {
        let ProviderSecret::Dropbox(secret) = secret else {
            return Err(RemoteError::InvalidConnection);
        };
        dropbox::download_request(connection, secret, source)
    }

    fn build_upload_if_match(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        source: &VaultSource,
        expected: &RemoteVersion,
        bytes: Zeroizing<Vec<u8>>,
    ) -> Result<HttpRequest, RemoteError> {
        let ProviderSecret::Dropbox(secret) = secret else {
            return Err(RemoteError::InvalidConnection);
        };
        dropbox::upload_request(connection, secret, source, expected, bytes)
    }

    fn build_create_file(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        path: &str,
        bytes: Zeroizing<Vec<u8>>,
    ) -> Result<HttpRequest, RemoteError> {
        let ProviderSecret::Dropbox(secret) = secret else {
            return Err(RemoteError::InvalidConnection);
        };
        dropbox::upload_create_request(connection, secret, path, bytes)
    }

    fn build_refresh(
        &self,
        client_id: &str,
        secret: ProviderSecret<'_>,
    ) -> Option<Result<HttpRequest, RemoteError>> {
        let ProviderSecret::Dropbox(secret) = secret else {
            return Some(Err(RemoteError::InvalidConnection));
        };
        Some(dropbox::refresh_request(client_id, secret))
    }
}

#[allow(dead_code)]
fn _assert_source_read(_: SourceRead) {}
