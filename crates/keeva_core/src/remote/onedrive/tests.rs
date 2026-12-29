use super::*;
use crate::http::HttpMethod;
use crate::remote::{ONEDRIVE_LOOPBACK_REDIRECT_URI, ONEDRIVE_REDIRECT_URI};
use base64::{Engine as _, engine::general_purpose::URL_SAFE_NO_PAD};
use sha2::{Digest as _, Sha256};

fn connection() -> ConnectionRecord {
    ConnectionRecord::onedrive(
        "synthetic-onedrive".into(),
        "Synthetic OneDrive".into(),
        "synthetic-account-id".into(),
        "b!synthetic-drive-id".into(),
        Some("synthetic@example.invalid".into()),
        "remote-connection-v1:synthetic-onedrive".into(),
    )
}

fn secret() -> OAuthSecret {
    OAuthSecret {
        access_token: Zeroizing::new("synthetic-access".into()),
        refresh_token: Zeroizing::new("synthetic-refresh".into()),
        expires_at_ms: 60_000,
    }
}

fn response(status: u16, body: &[u8]) -> HttpResponse {
    HttpResponse {
        status,
        headers: Vec::new(),
        body: Zeroizing::new(body.to_vec()),
    }
}

fn header<'a>(request: &'a HttpRequest, name: &str) -> Option<&'a str> {
    request
        .headers
        .iter()
        .find(|header| header.name.eq_ignore_ascii_case(name))
        .map(|header| header.value.as_str())
}

fn source() -> VaultSource {
    VaultSource::OneDrive {
        connection_id: "synthetic-onedrive".into(),
        drive_id: "b!synthetic-drive-id".into(),
        item_id: "D123456!789".into(),
        path_display: "/Team/Synthetic.kdbx".into(),
    }
}

const ITEM_METADATA: &[u8] = br#"{"id":"D123456!789","eTag":"\"{SYNTHETIC-ETAG},1\"","size":4096,"file":{"mimeType":"application/octet-stream"}}"#;

#[test]
fn pkce_authorization_enforces_s256_scopes_state_and_callback_bounds() {
    for redirect_uri in [ONEDRIVE_REDIRECT_URI, ONEDRIVE_LOOPBACK_REDIRECT_URI] {
        let (auth, auth_url) =
            Authorization::new("synthetic-onedrive-client", redirect_uri).unwrap();
        assert_eq!(format!("{auth:?}"), "Authorization { .. }");
        let parsed = url::Url::parse(&auth_url).unwrap();
        assert_eq!(parsed.scheme(), "https");
        assert_eq!(parsed.host_str(), Some("login.microsoftonline.com"));
        assert_eq!(parsed.path(), "/common/oauth2/v2.0/authorize");
        let params: std::collections::HashMap<_, _> = parsed.query_pairs().into_owned().collect();
        assert_eq!(
            params.get("client_id").map(String::as_str),
            Some("synthetic-onedrive-client")
        );
        assert_eq!(
            params.get("response_type").map(String::as_str),
            Some("code")
        );
        assert_eq!(
            params.get("redirect_uri").map(String::as_str),
            Some(redirect_uri)
        );
        assert_eq!(
            params.get("response_mode").map(String::as_str),
            Some("query")
        );
        assert_eq!(
            params.get("scope").map(String::as_str),
            Some("offline_access User.Read Files.ReadWrite")
        );
        assert_eq!(
            params.get("code_challenge_method").map(String::as_str),
            Some("S256")
        );
        let challenge = params.get("code_challenge").unwrap();
        let state = params.get("state").unwrap();

        assert_eq!(
            auth.exchange(
                "synthetic-onedrive-client",
                &format!("{redirect_uri}?code=synthetic-code&state=wrong-state")
            )
            .unwrap_err(),
            RemoteError::InvalidResponse
        );
        assert_eq!(
            auth.exchange(
                "synthetic-onedrive-client",
                &format!("{redirect_uri}?error=access_denied&state={state}")
            )
            .unwrap_err(),
            RemoteError::AuthExpired
        );
        assert_eq!(
            auth.exchange(
                "synthetic-onedrive-client",
                &format!("{redirect_uri}?code=synthetic-code&state={state}#frag")
            )
            .unwrap_err(),
            RemoteError::InvalidResponse
        );
        assert_eq!(
            auth.exchange(
                "synthetic-onedrive-client",
                &format!("{redirect_uri}?code=one&code=two&state={state}")
            )
            .unwrap_err(),
            RemoteError::InvalidResponse
        );

        let upper_scheme_redirect = if let Some(rest) = redirect_uri.strip_prefix("keeva://") {
            format!("KEEVA://{rest}")
        } else {
            format!("HTTP://{}", redirect_uri.strip_prefix("http://").unwrap())
        };
        let wrong_path_case = redirect_uri.replacen("/auth/", "/AUTH/", 1);
        assert_eq!(
            auth.exchange(
                "synthetic-onedrive-client",
                &format!("{wrong_path_case}?code=synthetic-code&state={state}")
            )
            .unwrap_err(),
            RemoteError::InvalidResponse
        );

        let token_req = auth
            .exchange(
                "synthetic-onedrive-client",
                &format!(
                    "{upper_scheme_redirect}?code=synthetic-code&state={state}&session_state=synthetic-session#"
                ),
            )
            .unwrap();
        assert_eq!(token_req.method, HttpMethod::Post);
        assert_eq!(
            token_req.url.as_str(),
            "https://login.microsoftonline.com/common/oauth2/v2.0/token"
        );
        assert!(!token_req.mutating);
        assert_eq!(
            header(&token_req, "Content-Type"),
            Some("application/x-www-form-urlencoded")
        );
        assert!(header(&token_req, "Authorization").is_none());
        let form: std::collections::HashMap<_, _> = url::form_urlencoded::parse(&token_req.body)
            .into_owned()
            .collect();
        assert_eq!(
            form.get("grant_type").map(String::as_str),
            Some("authorization_code")
        );
        assert_eq!(form.get("code").map(String::as_str), Some("synthetic-code"));
        assert_eq!(
            form.get("redirect_uri").map(String::as_str),
            Some(redirect_uri)
        );
        assert!(!form.contains_key("scope"));
        let verifier = form.get("code_verifier").unwrap();
        let expected_challenge = URL_SAFE_NO_PAD.encode(Sha256::digest(verifier.as_bytes()));
        assert_eq!(&expected_challenge, challenge);
    }
}

#[test]
fn token_parsing_supports_refresh_token_rotation_and_maps_invalid_grant_to_auth_expired() {
    let initial_body = br#"{"token_type":"Bearer","expires_in":3600,"access_token":"synthetic-access-1","refresh_token":"synthetic-refresh-1"}"#;
    let (initial, account_id) = parse_tokens(response(200, initial_body), 1_000, None).unwrap();
    assert!(account_id.is_none());
    assert_eq!(initial.access_token.as_str(), "synthetic-access-1");
    assert_eq!(initial.refresh_token.as_str(), "synthetic-refresh-1");
    assert_eq!(initial.expires_at_ms, 3_601_000);

    // Rotated refresh token replaces the old token.
    let rotated_body = br#"{"token_type":"Bearer","expires_in":1800,"access_token":"synthetic-access-2","refresh_token":"synthetic-refresh-2"}"#;
    let (rotated, _) = parse_tokens(response(200, rotated_body), 5_000, Some(&initial)).unwrap();
    assert_eq!(rotated.access_token.as_str(), "synthetic-access-2");
    assert_eq!(rotated.refresh_token.as_str(), "synthetic-refresh-2");
    assert_eq!(rotated.expires_at_ms, 1_805_000);

    // Missing refresh token on refresh preserves the previous refresh token.
    let unrotated_body =
        br#"{"token_type":"Bearer","expires_in":1800,"access_token":"synthetic-access-3"}"#;
    let (preserved, _) =
        parse_tokens(response(200, unrotated_body), 10_000, Some(&rotated)).unwrap();
    assert_eq!(preserved.access_token.as_str(), "synthetic-access-3");
    assert_eq!(preserved.refresh_token.as_str(), "synthetic-refresh-2");

    // Missing refresh token on initial authorization fails closed.
    assert_eq!(
        parse_tokens(response(200, unrotated_body), 10_000, None).unwrap_err(),
        RemoteError::InvalidResponse
    );

    // Numeric string expires_in is accepted.
    let string_expires_body = br#"{"token_type":"Bearer","expires_in":"1800","access_token":"synthetic-access-str","refresh_token":"synthetic-refresh-str"}"#;
    let (string_exp, _) = parse_tokens(response(200, string_expires_body), 2_000, None).unwrap();
    assert_eq!(string_exp.expires_at_ms, 1_802_000);

    // Entra 400 / 401 OAuth JSON error bodies map cleanly to AuthExpired.
    for (status, err_body) in [
        (
            400,
            br#"{"error":"invalid_grant","error_description":"Token expired"}"#.as_slice(),
        ),
        (
            400,
            br#"{"error":"unauthorized_client","error_description":"MSA not enabled"}"#.as_slice(),
        ),
        (
            401,
            br#"{"error":"invalid_client","error_description":"Client auth failed"}"#.as_slice(),
        ),
    ] {
        assert_eq!(
            parse_tokens(response(status, err_body), 10_000, Some(&rotated)).unwrap_err(),
            RemoteError::AuthExpired
        );
    }

    let refresh_req = refresh_request("synthetic-onedrive-client", &rotated).unwrap();
    let form: std::collections::HashMap<_, _> = url::form_urlencoded::parse(&refresh_req.body)
        .into_owned()
        .collect();
    assert_eq!(
        form.get("grant_type").map(String::as_str),
        Some("refresh_token")
    );
    assert_eq!(
        form.get("refresh_token").map(String::as_str),
        Some("synthetic-refresh-2")
    );
    assert_eq!(
        form.get("scope").map(String::as_str),
        Some("offline_access User.Read Files.ReadWrite")
    );
}

#[test]
fn drive_binding_extracts_ids_fallbacks_and_rejects_unprovisioned_404() {
    let me_req = profile_request(&secret()).unwrap();
    assert_eq!(me_req.method, HttpMethod::Get);
    assert_eq!(me_req.url.as_str(), "https://graph.microsoft.com/v1.0/me");
    assert_eq!(
        header(&me_req, "Authorization"),
        Some("Bearer synthetic-access")
    );

    let req = drive_request(&secret()).unwrap();
    assert_eq!(req.method, HttpMethod::Get);
    assert_eq!(
        req.url.as_str(),
        "https://graph.microsoft.com/v1.0/me/drive"
    );
    assert_eq!(
        header(&req, "Authorization"),
        Some("Bearer synthetic-access")
    );

    // Personal MSA account: /me provides id/displayName/userPrincipalName while /me/drive omits owner.user.id.
    let msa_me = parse_profile(response(
        200,
        br#"{"id":"msa-cid","displayName":"Synthetic User","userPrincipalName":"synthetic@example.invalid"}"#,
    ))
    .unwrap();
    assert_eq!(format!("{msa_me:?}"), "OneDriveProfile { .. }");
    let msa_drive =
        br#"{"id":"ABC123DEF456","driveType":"personal","owner":{"user":{"displayName":null}}}"#;
    let parsed_msa = parse_current_drive(response(200, msa_drive), &msa_me).unwrap();
    assert_eq!(parsed_msa.drive_id, "ABC123DEF456");
    assert_eq!(parsed_msa.account_id, "msa-cid");
    assert_eq!(parsed_msa.display_name, "Synthetic User");
    assert_eq!(
        parsed_msa.email.as_deref(),
        Some("synthetic@example.invalid")
    );

    // Minimal /me + ownerless /me/drive falls back account_id to drive.id and display_name to "OneDrive".
    let empty_profile = parse_profile(response(200, br#"{}"#)).unwrap();
    let ownerless_drive =
        parse_current_drive(response(200, br#"{"id":"ABC123DEF456"}"#), &empty_profile).unwrap();
    assert_eq!(ownerless_drive.account_id, "ABC123DEF456");
    assert_eq!(ownerless_drive.drive_id, "ABC123DEF456");
    assert_eq!(ownerless_drive.display_name, "OneDrive");
    assert_eq!(ownerless_drive.email, None);

    let personal = br#"{"id":"8675309ABC","driveType":"personal","owner":{"user":{"id":"synthetic-msa-user","displayName":"Synthetic User","email":"synthetic@outlook.invalid"}}}"#;
    let parsed = parse_current_drive(response(200, personal), &OneDriveProfile::default()).unwrap();
    assert_eq!(format!("{parsed:?}"), "CurrentDrive { .. }");
    assert_eq!(parsed.drive_id, "8675309ABC");
    assert_eq!(parsed.account_id, "synthetic-msa-user");
    assert_eq!(parsed.display_name, "Synthetic User");
    assert_eq!(parsed.email.as_deref(), Some("synthetic@outlook.invalid"));

    let m365_fallback = br#"{"id":"b!synthetic-biz-drive","driveType":"business","owner":{"user":{"id":"synthetic-aad-user","displayName":"   ","userPrincipalName":"synthetic@corp.invalid"}}}"#;
    let biz =
        parse_current_drive(response(200, m365_fallback), &OneDriveProfile::default()).unwrap();
    assert_eq!(biz.drive_id, "b!synthetic-biz-drive");
    assert_eq!(biz.account_id, "synthetic-aad-user");
    assert_eq!(biz.display_name, "OneDrive");
    assert_eq!(biz.email.as_deref(), Some("synthetic@corp.invalid"));

    assert_eq!(
        parse_current_drive(
            response(404, br#"{"error":{"code":"itemNotFound"}}"#),
            &OneDriveProfile::default(),
        )
        .unwrap_err(),
        RemoteError::NotFound
    );
}

#[test]
fn browse_encodes_colon_paths_skips_packages_and_guards_next_link_origin_and_drive() {
    let root_req = list_request(&connection(), &secret(), "/", None).unwrap();
    assert_eq!(
        root_req.url.as_str(),
        "https://graph.microsoft.com/v1.0/drives/b!synthetic-drive-id/root/children?$top=200"
    );

    let sub_req = list_request(&connection(), &secret(), "/Team Vaults/2026", None).unwrap();
    assert_eq!(
        sub_req.url.as_str(),
        "https://graph.microsoft.com/v1.0/drives/b!synthetic-drive-id/root:/Team%20Vaults/2026:/children?$top=200"
    );

    // Valid nextLink on exact or case-folded drive (drives/<id> and OData drives('<id>')) is accepted.
    for valid_next in [
        "https://graph.microsoft.com/v1.0/drives/b!synthetic-drive-id/root/children?$skiptoken=abc",
        "https://graph.microsoft.com/v1.0/drives/b%21synthetic-drive-id/root/children?$skiptoken=abc",
        "https://graph.microsoft.com/v1.0/drives/B!SYNTHETIC-DRIVE-ID/root/children?$skiptoken=abc",
        "https://graph.microsoft.com/v1.0/drives('b!synthetic-drive-id')/root/children?$skiptoken=abc",
        "https://graph.microsoft.com/v1.0/drives('B%21SYNTHETIC-DRIVE-ID')/items('root')/children?$skiptoken=abc",
    ] {
        assert!(
            list_request(&connection(), &secret(), "/", Some(valid_next)).is_ok(),
            "must accept valid nextLink: {valid_next}"
        );
    }

    for malicious_next in [
        "https://evil.example.test/v1.0/drives/b!synthetic-drive-id/root/children",
        "http://graph.microsoft.com/v1.0/drives/b!synthetic-drive-id/root/children",
        "https://graph.microsoft.com:8443/v1.0/drives/b!synthetic-drive-id/root/children",
        "https://user@graph.microsoft.com/v1.0/drives/b!synthetic-drive-id/root/children",
        "https://graph.microsoft.com/v1.0/drives/b!other-drive/root/children",
        "https://graph.microsoft.com/v1.0/drives('b!other-drive')/root/children",
        "https://graph.microsoft.com/v1.0/drives/b!synthetic-drive-id/../b!other-drive/root/children",
        "https://graph.microsoft.com/v1.0/drives/b!synthetic-drive-id/../b!synthetic-drive-id/root/children",
        "https://graph.microsoft.com/v1.0/drives/b!synthetic-drive-id/root/children#fragment",
    ] {
        assert_eq!(
            list_request(&connection(), &secret(), "/", Some(malicious_next)).unwrap_err(),
            RemoteError::InvalidResponse,
            "must reject nextLink: {malicious_next}"
        );
    }

    let list_json = br#"{
        "value": [
            {"id":"folder-1","name":"Projects","folder":{"childCount":2}},
            {"id":"vault-1","name":"Main.KDBX","eTag":"\"etag-1\"","file":{}},
            {"id":"note-1","name":"Personal (Web)","package":{"type":"oneNote"}},
            {"id":"note-2","name":"Notebook Folder Facet","folder":{"childCount":3},"package":{"type":"oneNote"}},
            {"id":"shortcut-1","name":"Shared Folder","remoteItem":{"id":"remote-1"}},
            {"id":"","name":"bad/unrelated.txt","file":{}},
            {"id":"doc-1","name":"readme.txt","file":{}},
            {"id":"del-1","name":"Old.kdbx","eTag":"\"etag-old\"","file":{},"deleted":{}}
        ],
        "@odata.nextLink": "https://graph.microsoft.com/v1.0/drives/b!synthetic-drive-id/root:/Team:/children?$skiptoken=page2"
    }"#;
    let page = parse_list(&connection(), "/Team", response(200, list_json)).unwrap();
    assert_eq!(page.entry_count, 8);
    assert_eq!(page.entries.len(), 2);
    assert_eq!(page.entries[0].kind, RemoteEntryKind::Folder);
    assert_eq!(page.entries[0].path, "/Team/Projects");
    assert_eq!(page.entries[0].file_id.as_deref(), Some("folder-1"));
    assert_eq!(page.entries[1].kind, RemoteEntryKind::Vault);
    assert_eq!(page.entries[1].path, "/Team/Main.KDBX");
    assert_eq!(page.entries[1].file_id.as_deref(), Some("vault-1"));
    assert_eq!(
        page.entries[1].remote_version,
        Some(RemoteVersion("\"etag-1\"".into()))
    );
    assert!(page.cursor.is_some());
}

#[test]
fn metadata_cache_short_circuit_and_download_bind_authoritative_etag() {
    let meta_req = metadata_request(&connection(), &secret(), &source()).unwrap();
    assert_eq!(meta_req.method, HttpMethod::Get);
    assert_eq!(
        meta_req.url.as_str(),
        "https://graph.microsoft.com/v1.0/drives/b!synthetic-drive-id/items/D123456!789"
    );

    let etag =
        parse_metadata_version(&connection(), &source(), response(200, ITEM_METADATA)).unwrap();
    assert_eq!(etag, RemoteVersion("\"{SYNTHETIC-ETAG},1\"".into()));

    // Oversized DriveItem fails before downloading content.
    let oversized = serde_json::to_vec(&serde_json::json!({
        "id": "D123456!789",
        "eTag": "\"etag\"",
        "size": crate::kdbx::MAX_DATABASE_BYTES + 1,
        "file": {}
    }))
    .unwrap();
    assert_eq!(
        parse_metadata_version(&connection(), &source(), response(200, &oversized)).unwrap_err(),
        RemoteError::TooLarge
    );

    // Deleted DriveItem maps to NotFound.
    let deleted = br#"{"id":"D123456!789","eTag":"\"etag\"","size":10,"file":{},"deleted":{}}"#;
    assert_eq!(
        parse_metadata_version(&connection(), &source(), response(200, deleted)).unwrap_err(),
        RemoteError::NotFound
    );

    let cached = source_read_from_cached(
        &connection(),
        &source(),
        Zeroizing::new(vec![9, 8, 7]),
        etag.clone(),
    )
    .unwrap();
    assert_eq!(
        cached.file.identity,
        Some(FileIdentity {
            scope: "onedrive:synthetic-onedrive:b!synthetic-drive-id".into(),
            value: "D123456!789".into(),
        })
    );
    assert_eq!(cached.remote_version, Some(etag.clone()));

    let dl_req = download_request(&connection(), &secret(), &source()).unwrap();
    assert_eq!(dl_req.method, HttpMethod::Get);
    assert_eq!(
        dl_req.url.as_str(),
        "https://graph.microsoft.com/v1.0/drives/b!synthetic-drive-id/items/D123456!789/content"
    );
    // Download without pre-verified metadata eTag fails closed.
    assert_eq!(
        parse_download(&connection(), &source(), None, response(200, b"bytes")).unwrap_err(),
        RemoteError::InvalidResponse
    );
    let dl = parse_download(
        &connection(),
        &source(),
        Some(etag.clone()),
        response(200, b"synthetic-ciphertext"),
    )
    .unwrap();
    assert_eq!(dl.file.bytes.as_slice(), b"synthetic-ciphertext");
    assert_eq!(dl.remote_version, Some(etag));
}

#[test]
fn create_and_save_dispatch_simple_put_upload_session_conflicts_and_uncertain_outcomes() {
    let payload = Zeroizing::new(vec![0x42; 128]);
    let create_req =
        create_session_request(&connection(), &secret(), "/Team/New Vault.kdbx", &payload).unwrap();
    assert_eq!(create_req.method, HttpMethod::Post);
    assert!(create_req.mutating);
    assert_eq!(
        create_req.url.as_str(),
        "https://graph.microsoft.com/v1.0/drives/b!synthetic-drive-id/root:/Team/New%20Vault.kdbx:/createUploadSession"
    );
    let create_body: serde_json::Value = serde_json::from_slice(&create_req.body).unwrap();
    assert_eq!(
        create_body["item"]["@microsoft.graph.conflictBehavior"],
        "fail"
    );

    // 409 on createUploadSession maps to Conflict -> AlreadyExists.
    assert_eq!(
        parse_upload_session(response(409, br#"{"error":{"code":"nameAlreadyExists"}}"#))
            .unwrap_err(),
        RemoteWriteError::Conflict
    );
    // Non-HTTPS or credential-bearing uploadUrl fails closed.
    for bad_url in [
        r#"{"uploadUrl":"http://sn3302.up.1drv.com/up/abc"}"#,
        r#"{"uploadUrl":"https://user:pass@sn3302.up.1drv.com/up/abc"}"#,
        r#"{"uploadUrl":"https://sn3302.up.1drv.com/up/abc#frag"}"#,
    ] {
        assert_eq!(
            parse_upload_session(response(200, bad_url.as_bytes())).unwrap_err(),
            RemoteWriteError::Failed(RemoteError::InvalidResponse)
        );
    }

    let upload_url = parse_upload_session(response(
        200,
        br#"{"uploadUrl":"https://sn3302.up.1drv.com/up/synthetic-session"}"#,
    ))
    .unwrap();
    let put_req = upload_session_put_request(&upload_url, payload.clone()).unwrap();
    assert_eq!(put_req.method, HttpMethod::Put);
    assert!(put_req.mutating);
    assert!(
        header(&put_req, "Authorization").is_none(),
        "uploadUrl PUT must never attach Bearer token"
    );
    assert_eq!(header(&put_req, "Content-Length"), Some("128"));
    assert_eq!(header(&put_req, "Content-Range"), Some("bytes 0-127/128"));

    let created = parse_upload_create(
        &connection(),
        "/Team/New Vault.kdbx",
        response(
            201,
            br#"{"id":"NEW!101","name":"New Vault.kdbx","eTag":"\"etag-created\""}"#,
        ),
    )
    .unwrap();
    assert_eq!(format!("{created:?}"), "OneDriveCreatedFile { .. }");
    assert_eq!(created.drive_id, "b!synthetic-drive-id");
    assert_eq!(created.item_id, "NEW!101");
    assert_eq!(created.path_display, "/Team/New Vault.kdbx");
    assert_eq!(created.etag, RemoteVersion("\"etag-created\"".into()));

    // <= 4 MiB save uses 1-step PUT /content with If-Match.
    let expected = RemoteVersion("\"etag-v1\"".into());
    let small_bytes = Zeroizing::new(vec![0x11; SIMPLE_UPLOAD_MAX_BYTES]);
    let ProviderWritePlan::Single(small_put) =
        upload_request(&connection(), &secret(), &source(), &expected, small_bytes).unwrap()
    else {
        panic!("<= 4 MiB save must use single PUT");
    };
    assert_eq!(small_put.method, HttpMethod::Put);
    assert_eq!(
        small_put.url.as_str(),
        "https://graph.microsoft.com/v1.0/drives/b!synthetic-drive-id/items/D123456!789/content"
    );
    assert_eq!(header(&small_put, "If-Match"), Some("\"etag-v1\""));
    assert_eq!(
        header(&small_put, "Authorization"),
        Some("Bearer synthetic-access")
    );

    // > 4 MiB save uses 2-step createUploadSession with If-Match and conflictBehavior=replace.
    let large_bytes = Zeroizing::new(vec![0x22; SIMPLE_UPLOAD_MAX_BYTES + 1]);
    let ProviderWritePlan::SessionStart(large_start) =
        upload_request(&connection(), &secret(), &source(), &expected, large_bytes).unwrap()
    else {
        panic!("> 4 MiB save must use createUploadSession");
    };
    assert_eq!(large_start.method, HttpMethod::Post);
    assert_eq!(
        large_start.url.as_str(),
        "https://graph.microsoft.com/v1.0/drives/b!synthetic-drive-id/items/D123456!789/createUploadSession"
    );
    assert_eq!(header(&large_start, "If-Match"), Some("\"etag-v1\""));
    let large_body: serde_json::Value = serde_json::from_slice(&large_start.body).unwrap();
    assert_eq!(
        large_body["item"]["@microsoft.graph.conflictBehavior"],
        "replace"
    );

    assert_eq!(
        classify_upload(&response(412, b"")),
        Err(RemoteWriteError::Conflict)
    );
    assert_eq!(
        classify_upload(&response(503, b"")),
        Err(RemoteWriteError::OutcomeUncertain)
    );
    assert_eq!(
        classify_upload(&response(202, br#"{"nextExpectedRanges":["128-"]}"#)),
        Err(RemoteWriteError::OutcomeUncertain)
    );
}

#[test]
fn upload_overwrite_uses_simple_put_or_replace_session_without_if_match() {
    let ProviderWritePlan::Single(simple) = upload_overwrite_request(
        &connection(),
        &secret(),
        "/Backups/Synthetic.backup.kdbx",
        Zeroizing::new(vec![1, 2, 3]),
    )
    .unwrap() else {
        panic!("<= 4 MiB overwrite must use simple PUT");
    };
    assert_eq!(simple.method, HttpMethod::Put);
    assert!(simple.mutating);
    assert_eq!(
        simple.url.as_str(),
        "https://graph.microsoft.com/v1.0/drives/b!synthetic-drive-id/root:/Backups/Synthetic.backup.kdbx:/content"
    );
    assert_eq!(header(&simple, "If-Match"), None);
    assert_eq!(
        header(&simple, "Content-Type"),
        Some("application/octet-stream")
    );

    let ProviderWritePlan::SessionStart(large) = upload_overwrite_request(
        &connection(),
        &secret(),
        "/Backups/Synthetic.backup.kdbx",
        Zeroizing::new(vec![0u8; SIMPLE_UPLOAD_MAX_BYTES + 1]),
    )
    .unwrap() else {
        panic!("> 4 MiB overwrite must use createUploadSession");
    };
    assert_eq!(large.method, HttpMethod::Post);
    assert!(large.mutating);
    assert_eq!(
        large.url.as_str(),
        "https://graph.microsoft.com/v1.0/drives/b!synthetic-drive-id/root:/Backups/Synthetic.backup.kdbx:/createUploadSession"
    );
    assert_eq!(header(&large, "If-Match"), None);
    let body: serde_json::Value = serde_json::from_slice(&large.body).unwrap();
    assert_eq!(body["item"]["@microsoft.graph.conflictBehavior"], "replace");

    assert!(matches!(
        upload_overwrite_request(
            &connection(),
            &secret(),
            "/Backups/Bad:Name.kdbx",
            Zeroizing::new(vec![1])
        ),
        Err(RemoteError::InvalidPath)
    ));
}
