//! Provider abstraction over remote storage protocols.

use crate::connections::{ConnectionKind, ConnectionRecord};
use crate::http::{HttpRequest, HttpResponse};
use crate::remote::{
    OAuthSecret, RemoteBrowse, RemoteError, RemoteVersion, RemoteWriteError, SourceRead,
    VaultSource, WebDavSecret, dropbox, onedrive, webdav,
};
use keeva_platform::FileIdentity;
use zeroize::Zeroizing;

pub(crate) enum ProviderSecret<'a> {
    WebDav(&'a WebDavSecret),
    OAuth(&'a OAuthSecret),
}

pub(crate) enum ProviderBrowsePage {
    Complete(RemoteBrowse),
    Paginated(dropbox::ListPage),
}

pub(crate) enum ProviderWritePlan {
    Single(HttpRequest),
    SessionStart(HttpRequest),
}

pub(crate) struct CreatedRemoteFile {
    pub source: VaultSource,
    pub version: Option<RemoteVersion>,
    pub identity: Option<FileIdentity>,
}

pub(crate) trait RemoteProvider {
    fn normalize_folder(
        &self,
        connection: &ConnectionRecord,
        folder_path: &str,
    ) -> Result<String, RemoteError>;

    fn join_vault_path(
        &self,
        connection: &ConnectionRecord,
        folder_path: &str,
        name: &str,
    ) -> Result<(String, String), RemoteError>;

    fn validate_source(
        &self,
        connection: &ConnectionRecord,
        source: &mut VaultSource,
    ) -> Result<(), RemoteError>;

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

    fn build_metadata(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        source: &VaultSource,
    ) -> Result<HttpRequest, RemoteError>;

    fn parse_metadata_version(
        &self,
        connection: &ConnectionRecord,
        source: &VaultSource,
        response: HttpResponse,
    ) -> Result<RemoteVersion, RemoteError>;

    fn source_read_from_cached(
        &self,
        connection: &ConnectionRecord,
        source: &VaultSource,
        bytes: Zeroizing<Vec<u8>>,
        version: RemoteVersion,
    ) -> Result<SourceRead, RemoteError>;

    fn build_download(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        source: &VaultSource,
        if_none_match: Option<&RemoteVersion>,
    ) -> Result<HttpRequest, RemoteError>;

    fn parse_download(
        &self,
        connection: &ConnectionRecord,
        source: &VaultSource,
        verified_version: Option<RemoteVersion>,
        response: HttpResponse,
    ) -> Result<SourceRead, RemoteError>;

    fn build_upload_if_match(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        source: &VaultSource,
        expected: &RemoteVersion,
        bytes: Zeroizing<Vec<u8>>,
    ) -> Result<ProviderWritePlan, RemoteError>;

    fn classify_upload(&self, response: &HttpResponse) -> Result<(), RemoteWriteError>;

    fn build_create_file(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        path: &str,
        bytes: Zeroizing<Vec<u8>>,
    ) -> Result<ProviderWritePlan, RemoteError>;

    fn build_overwrite_file(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        path: &str,
        bytes: Zeroizing<Vec<u8>>,
    ) -> Result<ProviderWritePlan, RemoteError>;

    fn parse_upload_session(
        &self,
        response: HttpResponse,
    ) -> Result<Zeroizing<String>, RemoteWriteError> {
        let _ = response;
        Err(RemoteWriteError::Failed(RemoteError::Unsupported))
    }

    fn build_upload_session_put(
        &self,
        upload_url: &str,
        bytes: Zeroizing<Vec<u8>>,
    ) -> Result<HttpRequest, RemoteError> {
        let _ = (upload_url, bytes);
        Err(RemoteError::Unsupported)
    }

    fn parse_create_file(
        &self,
        connection: &ConnectionRecord,
        path: &str,
        response: HttpResponse,
    ) -> Result<CreatedRemoteFile, RemoteWriteError>;

    fn build_refresh(
        &self,
        client_id: &str,
        secret: &OAuthSecret,
    ) -> Result<HttpRequest, RemoteError> {
        let _ = (client_id, secret);
        Err(RemoteError::Unsupported)
    }

    fn parse_refresh(
        &self,
        response: HttpResponse,
        now_ms: u64,
        previous: &OAuthSecret,
    ) -> Result<(OAuthSecret, Option<String>), RemoteError> {
        let _ = (response, now_ms, previous);
        Err(RemoteError::Unsupported)
    }
}

pub(crate) struct WebDavProvider;
pub(crate) struct DropboxProvider;
pub(crate) struct OneDriveProvider;

pub(crate) fn provider_for(kind: ConnectionKind) -> &'static dyn RemoteProvider {
    match kind {
        ConnectionKind::WebDav => &WebDavProvider,
        ConnectionKind::Dropbox => &DropboxProvider,
        ConnectionKind::OneDrive => &OneDriveProvider,
    }
}

fn map_webdav(error: webdav::WebDavError) -> RemoteError {
    match error {
        webdav::WebDavError::InvalidPath => RemoteError::InvalidPath,
        webdav::WebDavError::InvalidConnection => RemoteError::InvalidConnection,
        webdav::WebDavError::InvalidResponse => RemoteError::InvalidResponse,
        webdav::WebDavError::TooLarge => RemoteError::TooLarge,
        webdav::WebDavError::AuthExpired => RemoteError::AuthExpired,
        webdav::WebDavError::NotFound => RemoteError::NotFound,
        webdav::WebDavError::NetworkUnavailable | webdav::WebDavError::OutcomeUncertain => {
            RemoteError::NetworkUnavailable
        }
        webdav::WebDavError::Conflict | webdav::WebDavError::Unsupported => {
            RemoteError::Unsupported
        }
    }
}

fn map_webdav_write(error: webdav::WebDavError) -> RemoteWriteError {
    match error {
        webdav::WebDavError::Conflict => RemoteWriteError::Conflict,
        webdav::WebDavError::OutcomeUncertain => RemoteWriteError::OutcomeUncertain,
        other => RemoteWriteError::Failed(map_webdav(other)),
    }
}

impl RemoteProvider for WebDavProvider {
    fn normalize_folder(
        &self,
        connection: &ConnectionRecord,
        folder_path: &str,
    ) -> Result<String, RemoteError> {
        webdav::normalize_path(connection, folder_path).map_err(map_webdav)
    }

    fn join_vault_path(
        &self,
        connection: &ConnectionRecord,
        folder_path: &str,
        name: &str,
    ) -> Result<(String, String), RemoteError> {
        webdav::join_vault_path(connection, folder_path, name).map_err(map_webdav)
    }

    fn validate_source(
        &self,
        connection: &ConnectionRecord,
        source: &mut VaultSource,
    ) -> Result<(), RemoteError> {
        if connection.kind != ConnectionKind::WebDav {
            return Err(RemoteError::InvalidConnection);
        }
        match source {
            VaultSource::WebDav {
                connection_id,
                remote_path,
            } if connection_id == &connection.connection_id => {
                *remote_path =
                    webdav::normalize_path(connection, remote_path).map_err(map_webdav)?;
                Ok(())
            }
            _ => Err(RemoteError::Unsupported),
        }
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
        let entries = webdav::parse_propfind_response(connection, folder_path, response)
            .map_err(map_webdav)?;
        Ok(ProviderBrowsePage::Complete(entries))
    }

    fn build_metadata(
        &self,
        _connection: &ConnectionRecord,
        _secret: ProviderSecret<'_>,
        _source: &VaultSource,
    ) -> Result<HttpRequest, RemoteError> {
        Err(RemoteError::Unsupported)
    }

    fn parse_metadata_version(
        &self,
        _connection: &ConnectionRecord,
        _source: &VaultSource,
        _response: HttpResponse,
    ) -> Result<RemoteVersion, RemoteError> {
        Err(RemoteError::Unsupported)
    }

    fn source_read_from_cached(
        &self,
        connection: &ConnectionRecord,
        source: &VaultSource,
        bytes: Zeroizing<Vec<u8>>,
        version: RemoteVersion,
    ) -> Result<SourceRead, RemoteError> {
        let VaultSource::WebDav { remote_path, .. } = source else {
            return Err(RemoteError::InvalidPath);
        };
        webdav::source_read_from_cached(connection, remote_path, bytes, version).map_err(map_webdav)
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

    fn parse_download(
        &self,
        connection: &ConnectionRecord,
        source: &VaultSource,
        _verified_version: Option<RemoteVersion>,
        response: HttpResponse,
    ) -> Result<SourceRead, RemoteError> {
        let VaultSource::WebDav { remote_path, .. } = source else {
            return Err(RemoteError::InvalidPath);
        };
        webdav::parse_get_response(connection, remote_path, response).map_err(map_webdav)
    }

    fn build_upload_if_match(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        source: &VaultSource,
        expected: &RemoteVersion,
        bytes: Zeroizing<Vec<u8>>,
    ) -> Result<ProviderWritePlan, RemoteError> {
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
        .map(ProviderWritePlan::Single)
        .map_err(map_webdav)
    }

    fn classify_upload(&self, response: &HttpResponse) -> Result<(), RemoteWriteError> {
        webdav::classify_put_response(response).map_err(map_webdav_write)
    }

    fn build_create_file(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        path: &str,
        bytes: Zeroizing<Vec<u8>>,
    ) -> Result<ProviderWritePlan, RemoteError> {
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
        .map(ProviderWritePlan::Single)
        .map_err(map_webdav)
    }

    fn build_overwrite_file(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        path: &str,
        bytes: Zeroizing<Vec<u8>>,
    ) -> Result<ProviderWritePlan, RemoteError> {
        let ProviderSecret::WebDav(secret) = secret else {
            return Err(RemoteError::InvalidConnection);
        };
        webdav::build_put_request(
            connection,
            secret,
            path,
            webdav::PutCondition::Overwrite,
            bytes,
        )
        .map(ProviderWritePlan::Single)
        .map_err(map_webdav)
    }

    fn parse_create_file(
        &self,
        connection: &ConnectionRecord,
        path: &str,
        response: HttpResponse,
    ) -> Result<CreatedRemoteFile, RemoteWriteError> {
        webdav::classify_put_response(&response).map_err(map_webdav_write)?;
        Ok(CreatedRemoteFile {
            source: VaultSource::WebDav {
                connection_id: connection.connection_id.clone(),
                remote_path: path.to_owned(),
            },
            version: None,
            identity: None,
        })
    }
}

impl RemoteProvider for DropboxProvider {
    fn normalize_folder(
        &self,
        _connection: &ConnectionRecord,
        folder_path: &str,
    ) -> Result<String, RemoteError> {
        dropbox::normalize_folder(folder_path)
    }

    fn join_vault_path(
        &self,
        _connection: &ConnectionRecord,
        folder_path: &str,
        name: &str,
    ) -> Result<(String, String), RemoteError> {
        dropbox::join_vault_path(folder_path, name)
    }

    fn validate_source(
        &self,
        connection: &ConnectionRecord,
        source: &mut VaultSource,
    ) -> Result<(), RemoteError> {
        dropbox::validate_source(connection, source)
    }

    fn build_browse(
        &self,
        _connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        folder_path: &str,
        cursor: Option<&str>,
    ) -> Result<HttpRequest, RemoteError> {
        let ProviderSecret::OAuth(secret) = secret else {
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
        dropbox::parse_list(response).map(ProviderBrowsePage::Paginated)
    }

    fn build_metadata(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        source: &VaultSource,
    ) -> Result<HttpRequest, RemoteError> {
        let ProviderSecret::OAuth(secret) = secret else {
            return Err(RemoteError::InvalidConnection);
        };
        dropbox::metadata_request(connection, secret, source)
    }

    fn parse_metadata_version(
        &self,
        connection: &ConnectionRecord,
        source: &VaultSource,
        response: HttpResponse,
    ) -> Result<RemoteVersion, RemoteError> {
        dropbox::parse_metadata_version(connection, source, response)
    }

    fn source_read_from_cached(
        &self,
        connection: &ConnectionRecord,
        source: &VaultSource,
        bytes: Zeroizing<Vec<u8>>,
        version: RemoteVersion,
    ) -> Result<SourceRead, RemoteError> {
        dropbox::source_read_from_cached(connection, source, bytes, version)
    }

    fn build_download(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        source: &VaultSource,
        _if_none_match: Option<&RemoteVersion>,
    ) -> Result<HttpRequest, RemoteError> {
        let ProviderSecret::OAuth(secret) = secret else {
            return Err(RemoteError::InvalidConnection);
        };
        dropbox::download_request(connection, secret, source)
    }

    fn parse_download(
        &self,
        connection: &ConnectionRecord,
        source: &VaultSource,
        _verified_version: Option<RemoteVersion>,
        response: HttpResponse,
    ) -> Result<SourceRead, RemoteError> {
        dropbox::parse_download(connection, source, response)
    }

    fn build_upload_if_match(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        source: &VaultSource,
        expected: &RemoteVersion,
        bytes: Zeroizing<Vec<u8>>,
    ) -> Result<ProviderWritePlan, RemoteError> {
        let ProviderSecret::OAuth(secret) = secret else {
            return Err(RemoteError::InvalidConnection);
        };
        dropbox::upload_request(connection, secret, source, expected, bytes)
            .map(ProviderWritePlan::Single)
    }

    fn classify_upload(&self, response: &HttpResponse) -> Result<(), RemoteWriteError> {
        dropbox::classify_upload(response)
    }

    fn build_create_file(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        path: &str,
        bytes: Zeroizing<Vec<u8>>,
    ) -> Result<ProviderWritePlan, RemoteError> {
        let ProviderSecret::OAuth(secret) = secret else {
            return Err(RemoteError::InvalidConnection);
        };
        dropbox::upload_create_request(connection, secret, path, bytes)
            .map(ProviderWritePlan::Single)
    }

    fn build_overwrite_file(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        path: &str,
        bytes: Zeroizing<Vec<u8>>,
    ) -> Result<ProviderWritePlan, RemoteError> {
        let ProviderSecret::OAuth(secret) = secret else {
            return Err(RemoteError::InvalidConnection);
        };
        dropbox::upload_overwrite_request(connection, secret, path, bytes)
            .map(ProviderWritePlan::Single)
    }

    fn parse_create_file(
        &self,
        connection: &ConnectionRecord,
        path: &str,
        response: HttpResponse,
    ) -> Result<CreatedRemoteFile, RemoteWriteError> {
        let created = dropbox::parse_upload_create(response)?;
        if !created.path_display.eq_ignore_ascii_case(path) {
            return Err(RemoteWriteError::OutcomeUncertain);
        }
        let identity = FileIdentity {
            scope: format!("dropbox:{}", connection.connection_id),
            value: created.file_id.clone(),
        };
        Ok(CreatedRemoteFile {
            source: VaultSource::Dropbox {
                connection_id: connection.connection_id.clone(),
                file_id: created.file_id,
                path_display: created.path_display,
            },
            version: Some(created.rev),
            identity: Some(identity),
        })
    }

    fn build_refresh(
        &self,
        client_id: &str,
        secret: &OAuthSecret,
    ) -> Result<HttpRequest, RemoteError> {
        dropbox::refresh_request(client_id, secret)
    }

    fn parse_refresh(
        &self,
        response: HttpResponse,
        now_ms: u64,
        previous: &OAuthSecret,
    ) -> Result<(OAuthSecret, Option<String>), RemoteError> {
        dropbox::parse_tokens(response, now_ms, Some(previous))
    }
}

impl RemoteProvider for OneDriveProvider {
    fn normalize_folder(
        &self,
        _connection: &ConnectionRecord,
        folder_path: &str,
    ) -> Result<String, RemoteError> {
        onedrive::normalize_folder(folder_path)
    }

    fn join_vault_path(
        &self,
        _connection: &ConnectionRecord,
        folder_path: &str,
        name: &str,
    ) -> Result<(String, String), RemoteError> {
        onedrive::join_vault_path(folder_path, name)
    }

    fn validate_source(
        &self,
        connection: &ConnectionRecord,
        source: &mut VaultSource,
    ) -> Result<(), RemoteError> {
        onedrive::validate_source(connection, source).map(|_| ())
    }

    fn build_browse(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        folder_path: &str,
        cursor: Option<&str>,
    ) -> Result<HttpRequest, RemoteError> {
        let ProviderSecret::OAuth(secret) = secret else {
            return Err(RemoteError::InvalidConnection);
        };
        onedrive::list_request(connection, secret, folder_path, cursor)
    }

    fn parse_browse(
        &self,
        connection: &ConnectionRecord,
        folder_path: &str,
        response: HttpResponse,
    ) -> Result<ProviderBrowsePage, RemoteError> {
        onedrive::parse_list(connection, folder_path, response).map(ProviderBrowsePage::Paginated)
    }

    fn build_metadata(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        source: &VaultSource,
    ) -> Result<HttpRequest, RemoteError> {
        let ProviderSecret::OAuth(secret) = secret else {
            return Err(RemoteError::InvalidConnection);
        };
        onedrive::metadata_request(connection, secret, source)
    }

    fn parse_metadata_version(
        &self,
        connection: &ConnectionRecord,
        source: &VaultSource,
        response: HttpResponse,
    ) -> Result<RemoteVersion, RemoteError> {
        onedrive::parse_metadata_version(connection, source, response)
    }

    fn source_read_from_cached(
        &self,
        connection: &ConnectionRecord,
        source: &VaultSource,
        bytes: Zeroizing<Vec<u8>>,
        version: RemoteVersion,
    ) -> Result<SourceRead, RemoteError> {
        onedrive::source_read_from_cached(connection, source, bytes, version)
    }

    fn build_download(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        source: &VaultSource,
        _if_none_match: Option<&RemoteVersion>,
    ) -> Result<HttpRequest, RemoteError> {
        let ProviderSecret::OAuth(secret) = secret else {
            return Err(RemoteError::InvalidConnection);
        };
        onedrive::download_request(connection, secret, source)
    }

    fn parse_download(
        &self,
        connection: &ConnectionRecord,
        source: &VaultSource,
        verified_version: Option<RemoteVersion>,
        response: HttpResponse,
    ) -> Result<SourceRead, RemoteError> {
        onedrive::parse_download(connection, source, verified_version, response)
    }

    fn build_upload_if_match(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        source: &VaultSource,
        expected: &RemoteVersion,
        bytes: Zeroizing<Vec<u8>>,
    ) -> Result<ProviderWritePlan, RemoteError> {
        let ProviderSecret::OAuth(secret) = secret else {
            return Err(RemoteError::InvalidConnection);
        };
        onedrive::upload_request(connection, secret, source, expected, bytes)
    }

    fn classify_upload(&self, response: &HttpResponse) -> Result<(), RemoteWriteError> {
        onedrive::classify_upload(response)
    }

    fn build_create_file(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        path: &str,
        bytes: Zeroizing<Vec<u8>>,
    ) -> Result<ProviderWritePlan, RemoteError> {
        let ProviderSecret::OAuth(secret) = secret else {
            return Err(RemoteError::InvalidConnection);
        };
        onedrive::create_session_request(connection, secret, path, &bytes)
            .map(ProviderWritePlan::SessionStart)
    }

    fn build_overwrite_file(
        &self,
        connection: &ConnectionRecord,
        secret: ProviderSecret<'_>,
        path: &str,
        bytes: Zeroizing<Vec<u8>>,
    ) -> Result<ProviderWritePlan, RemoteError> {
        let ProviderSecret::OAuth(secret) = secret else {
            return Err(RemoteError::InvalidConnection);
        };
        onedrive::upload_overwrite_request(connection, secret, path, bytes)
    }

    fn parse_upload_session(
        &self,
        response: HttpResponse,
    ) -> Result<Zeroizing<String>, RemoteWriteError> {
        onedrive::parse_upload_session(response)
    }

    fn build_upload_session_put(
        &self,
        upload_url: &str,
        bytes: Zeroizing<Vec<u8>>,
    ) -> Result<HttpRequest, RemoteError> {
        onedrive::upload_session_put_request(upload_url, bytes)
    }

    fn parse_create_file(
        &self,
        connection: &ConnectionRecord,
        path: &str,
        response: HttpResponse,
    ) -> Result<CreatedRemoteFile, RemoteWriteError> {
        let created = onedrive::parse_upload_create(connection, path, response)?;
        if !created.path_display.eq_ignore_ascii_case(path) {
            return Err(RemoteWriteError::OutcomeUncertain);
        }
        let identity = FileIdentity {
            scope: format!("onedrive:{}:{}", connection.connection_id, created.drive_id),
            value: created.item_id.clone(),
        };
        Ok(CreatedRemoteFile {
            source: VaultSource::OneDrive {
                connection_id: connection.connection_id.clone(),
                drive_id: created.drive_id,
                item_id: created.item_id,
                path_display: created.path_display,
            },
            version: Some(created.etag),
            identity: Some(identity),
        })
    }

    fn build_refresh(
        &self,
        client_id: &str,
        secret: &OAuthSecret,
    ) -> Result<HttpRequest, RemoteError> {
        onedrive::refresh_request(client_id, secret)
    }

    fn parse_refresh(
        &self,
        response: HttpResponse,
        now_ms: u64,
        previous: &OAuthSecret,
    ) -> Result<(OAuthSecret, Option<String>), RemoteError> {
        onedrive::parse_tokens(response, now_ms, Some(previous))
    }
}
