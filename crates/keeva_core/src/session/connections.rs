//! Remote connection registry and WebDAV credential operations on `Core`.
use super::*;

#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) enum PendingConnectionMode {
    Create,
    Update,
}

pub(super) struct PendingConnection {
    pub(super) token: Token,
    pub(super) epoch: u64,
    pub(super) record: ConnectionRecord,
    pub(super) claimed: bool,
    pub(super) mode: PendingConnectionMode,
}

pub(super) struct RetiredConnectionWrite {
    pub(super) account: String,
    pub(super) mode: PendingConnectionMode,
}

impl Core {
    pub fn list_connections(&self) -> Vec<ConnectionSummary> {
        let expired_ids: std::collections::HashSet<String> = self
            .recent()
            .map(RecentVaults::all_entries)
            .unwrap_or_default()
            .into_iter()
            .filter(|vault| {
                vault.unavailable_reason == Some(crate::recent::UnavailableReason::AuthExpired)
            })
            .filter_map(|vault| vault.source.connection_id().map(str::to_owned))
            .collect();
        self.with(|state| {
            self.connections()
                .map(|store| {
                    store
                        .list()
                        .into_iter()
                        .filter(|record| state.is_connection_kind_enabled(record.kind))
                        .map(|record| {
                            let subtitle = record.subtitle();
                            let lan_http = record.is_lan_http();
                            let auth_expired = expired_ids.contains(&record.connection_id);
                            ConnectionSummary {
                                id: record.connection_id,
                                kind: record.kind,
                                display_name: record.display_name,
                                subtitle,
                                auth_expired,
                                lan_http,
                            }
                        })
                        .collect()
                })
                .unwrap_or_default()
        })
    }

    pub fn add_webdav_connection(
        &self,
        display_name: String,
        base_url: String,
        username: Zeroizing<String>,
        password: Zeroizing<String>,
    ) -> Result<Reply, RemoteError> {
        self.with(|state| {
            if !state.access.started || state.access.stopped {
                return Err(RemoteError::NotStarted);
            }
            if state.connections.pending.is_some() || state.connections.oauth_auth.active() {
                return Err(RemoteError::Busy);
            }
            let store = self.connections().ok_or(RemoteError::NotStarted)?;
            if !store.is_complete() {
                return Err(RemoteError::Storage);
            }
            let display_name = display_name.trim().to_owned();
            if display_name.is_empty() {
                return Err(RemoteError::InvalidConnection);
            }
            let base_url = crate::remote::normalize_webdav_base_url(&base_url)?;
            let mut secret = WebDavSecret {
                username: username.to_string(),
                password,
            };
            let connection_id = uuid::Uuid::new_v4().to_string();
            let account = format!("remote-connection-v1:{connection_id}");
            let record =
                ConnectionRecord::webdav(connection_id, display_name, base_url, account.clone());
            // Reuse protocol validation without queuing a request or contacting the server.
            let validation = crate::remote::webdav::build_propfind_request(&record, &secret, "/");
            if validation.is_err() {
                secret.username.zeroize();
                return Err(RemoteError::InvalidConnection);
            }
            drop(validation);
            let encoded = serde_json::to_vec(&secret);
            secret.username.zeroize();
            let bytes = Zeroizing::new(encoded.map_err(|_| RemoteError::Storage)?);
            let token = state.tokens.issue(TokenOwner::ConnectionStore);
            state.connections.pending = Some(PendingConnection {
                token,
                epoch: state.epoch,
                claimed: false,
                mode: PendingConnectionMode::Create,
                record,
            });
            Ok(Reply {
                http_tasks: Vec::new(),
                effects: vec![Effect::KeychainPut {
                    token,
                    account,
                    bytes,
                    policy: KeychainPolicy::DeviceUnlocked,
                }],
                events: Vec::new(),
            })
        })
    }

    /// Replace only the credential of an existing WebDAV connection.
    pub fn update_webdav_credentials(
        &self,
        connection_id: &str,
        username: Zeroizing<String>,
        password: Zeroizing<String>,
    ) -> Result<Reply, RemoteError> {
        self.with(|state| {
            if !state.access.started || state.access.stopped {
                return Err(RemoteError::NotStarted);
            }
            if state.connections.pending.is_some() || state.connections.oauth_auth.active() {
                return Err(RemoteError::Busy);
            }
            let store = self.connections().ok_or(RemoteError::NotStarted)?;
            if !store.is_complete() {
                return Err(RemoteError::Storage);
            }
            let record = store.get(connection_id).ok_or(RemoteError::NotFound)?;
            if record.kind != ConnectionKind::WebDav {
                return Err(RemoteError::InvalidConnection);
            }
            state.revoke_background_restore(Some(connection_id));
            if state.connections.remote.connection_is_active(connection_id) {
                return Err(RemoteError::Busy);
            }
            let mut secret = WebDavSecret {
                username: username.to_string(),
                password,
            };
            // Reuse protocol validation without queuing a request or contacting the server.
            let validation = crate::remote::webdav::build_propfind_request(&record, &secret, "/");
            if validation.is_err() {
                secret.username.zeroize();
                return Err(RemoteError::InvalidConnection);
            }
            drop(validation);
            state.clear_inspected_remote_for_connection(connection_id);
            let encoded = serde_json::to_vec(&secret);
            secret.username.zeroize();
            let bytes = Zeroizing::new(encoded.map_err(|_| RemoteError::Storage)?);
            let account = record.keychain_account.clone();
            let token = state.tokens.issue(TokenOwner::ConnectionStore);
            state.connections.pending = Some(PendingConnection {
                token,
                epoch: state.epoch,
                claimed: false,
                mode: PendingConnectionMode::Update,
                record,
            });
            Ok(Reply {
                http_tasks: Vec::new(),
                effects: vec![Effect::KeychainPut {
                    token,
                    account,
                    bytes,
                    policy: KeychainPolicy::DeviceUnlocked,
                }],
                events: vec![],
            })
        })
    }

    pub fn delete_connection(&self, connection_id: &str) -> Result<Reply, RemoteError> {
        let _persist_guard = self.disk_persist_guard();
        let mut backup_cancel_reply = Reply::default();
        let (connections, recent) = self.with(|state| {
            if !state.access.started || state.access.stopped {
                return Err(RemoteError::NotStarted);
            }
            if self.sensitive_settings_locked_in(state) {
                return Err(RemoteError::Unsupported);
            }
            if state.connections.pending.is_some() {
                return Err(RemoteError::Busy);
            }
            state.revoke_background_restore(Some(connection_id));
            if state
                .connections
                .remote
                .connection_is_active_non_backup(connection_id)
            {
                return Err(RemoteError::Busy);
            }
            let connections = self.connections().ok_or(RemoteError::NotStarted)?;
            let recent = self.recent().ok_or(RemoteError::NotStarted)?;
            Ok((connections, recent))
        })?;
        if !connections.is_complete() || !recent.registrations_complete() {
            return Err(RemoteError::Storage);
        }
        if connections.get(connection_id).is_none() {
            return Err(RemoteError::NotFound);
        }
        let removed = connections
            .remove(connection_id)
            .map_err(|_| RemoteError::Storage)?
            .ok_or(RemoteError::NotFound)?;
        let raced = self.with(|state| {
            if !state.access.started || state.access.stopped {
                return Err(RemoteError::NotStarted);
            }
            if self.sensitive_settings_locked_in(state) {
                return Err(RemoteError::Unsupported);
            }
            if state.connections.pending.is_some() {
                return Err(RemoteError::Busy);
            }
            state.revoke_background_restore(Some(connection_id));
            if state
                .connections
                .remote
                .connection_is_active_non_backup(connection_id)
            {
                return Err(RemoteError::Busy);
            }
            self.cancel_backups_for_deleted_connection(
                state,
                connection_id,
                &mut backup_cancel_reply,
            );
            state.connections.remote.forget_connection(connection_id);
            state.clear_inspected_remote_for_connection(connection_id);
            let token = state.tokens.issue(TokenOwner::ConnectionDelete);
            state.connections.deletes.insert(token);
            Ok(token)
        });
        let delete_token = match raced {
            Ok(token) => token,
            Err(error) => {
                let _ = connections.upsert(removed);
                return Err(error);
            }
        };
        let recent_removed = recent.remove_by_connection(connection_id);
        let mut removed_backup_refs = Vec::new();
        let mut backup_changed = false;
        if let Some(backups) = self.backups() {
            if let Ok(by_conn) = backups.remove_by_connection(connection_id)
                && !by_conn.is_empty()
            {
                backup_changed = true;
                for rec in by_conn {
                    if let Some(reference) = rec.target.local_reference() {
                        removed_backup_refs.push(reference.to_owned());
                    }
                }
            }
            if let Ok(ref removed_recent) = recent_removed
                && let Ok(by_vaults) = backups.remove_by_vault_ids(&removed_recent.vault_ids)
                && !by_vaults.is_empty()
            {
                backup_changed = true;
                for rec in by_vaults {
                    if let Some(reference) = rec.target.local_reference() {
                        removed_backup_refs.push(reference.to_owned());
                    }
                }
            }
        }
        let cache_failed = self
            .local_data
            .get()
            .is_some_and(|local| local.cache.remove_by_connection(connection_id).is_err());
        let mut reply = self.with(|state| {
            let mut reply = Reply {
                http_tasks: Vec::new(),
                effects: vec![Effect::KeychainDelete {
                    token: delete_token,
                    account: removed.keychain_account,
                }],
                events: vec![Event::ConnectionsChanged],
            };
            reply.append(backup_cancel_reply);
            if let Ok(ref removed_recent) = recent_removed {
                for vault_id in &removed_recent.vault_ids {
                    self.cancel_backup_for_vault(state, vault_id, &mut reply);
                }
            }
            if backup_changed {
                reply.events.push(Event::BackupChanged);
            }
            self.release_access_refs(state, removed_backup_refs, &mut reply);
            let target_affected = state
                .access
                .target
                .as_ref()
                .is_some_and(|target| target.source.connection_id() == Some(connection_id));
            if target_affected || recent_removed.is_ok() {
                self.clear_deleted_connection_access(state, connection_id);
            }
            self.apply_deleted_connection_recent(state, recent_removed, &mut reply);
            if target_affected {
                let next_target = self.visible_recent(state).into_iter().next();
                self.switch_selection(state, next_target, &mut reply);
                if !reply.events.contains(&Event::AccessChanged) {
                    reply.events.push(Event::AccessChanged);
                }
            }
            if cache_failed {
                reply
                    .events
                    .push(Event::ConnectionFailed(RemoteError::Storage));
            }
            reply
        });
        self.autofill_session_changed(&mut reply);
        Ok(reply)
    }

    fn apply_deleted_connection_recent(
        &self,
        state: &mut State,
        recent_removed: std::io::Result<crate::recent::RemovedConnectionVaults>,
        reply: &mut Reply,
    ) {
        match recent_removed {
            Ok(removed) => {
                for id in &removed.vault_ids {
                    state.access.suspended.remove(id);
                    state.access.invalidated.remove(id);
                    state.access.last_failure_op_id.remove(id);
                }
                self.release_access_refs(state, removed.retired_refs, reply);
                for account in removed.quick_unlock_accounts {
                    let token = state.tokens.issue(TokenOwner::ConnectionDelete);
                    state.connections.deletes.insert(token);
                    reply
                        .effects
                        .push(Effect::KeychainDelete { token, account });
                }
                if !removed.vault_ids.is_empty() {
                    reply.events.push(Event::AccessChanged);
                }
            }
            Err(_) => reply.events.push(Event::RecentSaveFailed),
        }
    }

    pub(super) fn finish_connection_store(
        &self,
        token: Token,
        result: Result<(), KeychainError>,
        system_error: Option<SystemErrorDetail>,
    ) -> Reply {
        let mut reply = Reply::default();
        let next = self.with(|state| {
            if let Some(retired) = state.connections.retired_writes.remove(&token) {
                state.tokens.remove(token);
                if result.is_ok() && retired.mode == PendingConnectionMode::Create {
                    reply.effects.push(Effect::KeychainDelete {
                        token: state.token(),
                        account: retired.account,
                    });
                }
                return None;
            }
            if !state
                .connections
                .pending
                .as_ref()
                .is_some_and(|pending| pending.token == token && pending.claimed)
            {
                return None;
            }
            state.tokens.remove(token);
            let pending = state
                .connections
                .pending
                .take()
                .expect("checked pending connection");
            if let Err(err) = result {
                let outcome = if err == KeychainError::Cancelled {
                    DiagnosticOutcome::Cancelled
                } else {
                    DiagnosticOutcome::Failed
                };
                self.diagnostics.record(
                    DiagnosticEvent::new(
                        DiagnosticLevel::ERROR,
                        DiagnosticOp::ConnectionStore,
                        DiagnosticStage::OsOutcome,
                        outcome,
                        self.diagnostics.next_op_id(),
                    )
                    .reason(Some(reason_from_keychain_error(err)))
                    .system_error(system_error),
                );
                reply
                    .events
                    .push(Event::ConnectionFailed(RemoteError::Keychain));
                return None;
            }
            if pending.epoch != state.epoch || state.access.stopped {
                if pending.mode == PendingConnectionMode::Create {
                    reply.effects.push(Effect::KeychainDelete {
                        token: state.token(),
                        account: pending.record.keychain_account,
                    });
                }
                return None;
            }
            Some((pending.epoch, pending.mode, pending.record))
        });
        let Some((observed_epoch, mode, record)) = next else {
            return reply;
        };
        let _persist_guard = self.disk_persist_guard();
        let still_current =
            self.with(|state| !state.access.stopped && state.epoch == observed_epoch);
        if !still_current {
            if mode == PendingConnectionMode::Create {
                self.with(|state| {
                    reply.effects.push(Effect::KeychainDelete {
                        token: state.token(),
                        account: record.keychain_account,
                    });
                });
            }
            return reply;
        }
        let storage_ok = match mode {
            PendingConnectionMode::Update => self.connections().is_some_and(|store| {
                store.is_complete() && store.get(&record.connection_id).as_ref() == Some(&record)
            }),
            PendingConnectionMode::Create => self
                .connections()
                .is_some_and(|store| store.upsert(record.clone()).is_ok()),
        };
        let rollback_create = self.with(|state| match mode {
            PendingConnectionMode::Update => {
                if state.access.stopped || state.epoch != observed_epoch {
                    return false;
                }
                if !storage_ok {
                    reply
                        .events
                        .push(Event::ConnectionFailed(RemoteError::Storage));
                    return false;
                }
                self.finish_connection_update(state, record.clone(), &mut reply);
                false
            }
            PendingConnectionMode::Create => {
                if !storage_ok {
                    reply.effects.push(Effect::KeychainDelete {
                        token: state.token(),
                        account: record.keychain_account.clone(),
                    });
                    reply
                        .events
                        .push(Event::ConnectionFailed(RemoteError::Storage));
                    return false;
                }
                if state.access.stopped || state.epoch != observed_epoch {
                    return true;
                }
                self.finish_connection_create(state, record.clone(), &mut reply);
                false
            }
        });
        if rollback_create {
            if let Some(store) = self.connections() {
                let _ = store.remove(&record.connection_id);
            }
            self.with(|state| {
                reply.effects.push(Effect::KeychainDelete {
                    token: state.token(),
                    account: record.keychain_account,
                });
            });
        }
        reply
    }

    fn finish_connection_update(
        &self,
        state: &mut State,
        record: ConnectionRecord,
        reply: &mut Reply,
    ) {
        let connection_id = record.connection_id;
        state.connections.remote.forget_connection(&connection_id);
        state.clear_inspected_remote_for_connection(&connection_id);
        reply.events.push(Event::ConnectionsChanged);
        reply.events.push(Event::ConnectionUpdated {
            id: connection_id.clone(),
        });
        if state.phase() == AccessPhase::Locked
            && let Some(v) = state.access.target.clone()
            && v.source.connection_id() == Some(connection_id.as_str())
            && v.unavailable_reason == Some(crate::recent::UnavailableReason::AuthExpired)
        {
            self.begin_retry_target(state, &v, reply);
            reply.events.push(Event::AccessChanged);
        } else {
            reply
                .events
                .push(Event::RemoteReauthorized { id: connection_id });
        }
    }

    fn finish_connection_create(
        &self,
        state: &mut State,
        record: ConnectionRecord,
        reply: &mut Reply,
    ) {
        let connection_id = record.connection_id.clone();
        reply.events.push(Event::ConnectionsChanged);
        reply
            .events
            .push(Event::ConnectionAdded { id: connection_id });
        match self.queue_remote_root_browse_locked(state, record) {
            Ok(remote_reply) => reply.append(remote_reply),
            Err(error) => reply.events.push(Event::RemoteBrowseFailed(error)),
        }
    }
}
