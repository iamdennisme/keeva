//! Settings projection, persistence, and runtime policy updates on `Core`.
use super::*;
use crate::connections::OAuthProviderKind;

struct OAuthProviderProjection {
    enabled: bool,
    has_builtin: bool,
    custom: Option<String>,
    can_change: bool,
    block_reason: Option<OAuthClientIdBlockReason>,
    can_reset: bool,
}

impl Core {
    fn stored_settings(&self) -> Option<&crate::AppSettings> {
        self.local_data.get().map(|local| &local.settings)
    }

    pub fn settings(&self) -> crate::SettingsSnapshot {
        self.stored_settings()
            .map(crate::AppSettings::snapshot)
            .unwrap_or_default()
    }

    pub(in crate::session) fn sensitive_settings_locked_in(&self, state: &State) -> bool {
        if state.unlocked.is_some() {
            return false;
        }
        if matches!(
            state.phase(),
            AccessPhase::Locked
                | AccessPhase::Unlocking
                | AccessPhase::Checking
                | AccessPhase::Restoring
        ) {
            return true;
        }
        state.access.target.is_some()
            || self
                .recent()
                .is_some_and(|recent| !recent.all_entries().is_empty())
    }

    pub(in crate::session) fn sensitive_settings_locked(&self) -> bool {
        self.with(|state| self.sensitive_settings_locked_in(state))
    }

    fn project_oauth_provider(
        &self,
        snapshot: &crate::SettingsSnapshot,
        state: &State,
        initialized: bool,
        provider: OAuthProviderKind,
    ) -> OAuthProviderProjection {
        let has_builtin = self.has_builtin_oauth_client_id(provider);
        let custom = snapshot.custom_oauth_client_id(provider).map(str::to_owned);
        let enabled = state.oauth_client_id(provider).is_some();
        let block_reason = if !initialized || state.access.stopped {
            Some(OAuthClientIdBlockReason::Unavailable)
        } else if state.has_unlocked_oauth_vault(provider) {
            Some(OAuthClientIdBlockReason::ActiveVault)
        } else {
            None
        };
        let can_change = block_reason.is_none();
        let can_reset = can_change && custom.is_some();
        OAuthProviderProjection {
            enabled,
            has_builtin,
            custom,
            can_change,
            block_reason,
            can_reset,
        }
    }

    /// Aggregate Core-owned settings values and enablement flags.
    pub fn settings_projection(&self) -> SettingsProjection {
        let snapshot = self.settings();
        let initialized = self.local_data.get().is_some();
        self.with(|state| {
            let dropbox = self.project_oauth_provider(
                &snapshot,
                state,
                initialized,
                OAuthProviderKind::Dropbox,
            );
            let onedrive = self.project_oauth_provider(
                &snapshot,
                state,
                initialized,
                OAuthProviderKind::OneDrive,
            );
            let target = state.access.target.as_ref();
            let quick_unlock_configured = target.is_some_and(|v| {
                !state.access.invalidated.contains(&v.id)
                    && self.recent().and_then(|r| r.registration(&v.id)).is_some()
            });
            let can_toggle_quick_unlock = !state.access.stopped
                && state.unlocked.is_some()
                && (quick_unlock_configured
                    || (state.quick.pending.is_none()
                        && state.access.biometric.is_some()
                        && target.is_some_and(|v| v.identity.is_some())));
            SettingsProjection {
                color_style: snapshot.color_style,
                appearance_mode: snapshot.appearance_mode,
                app_language: snapshot.app_language,
                surface_material: snapshot.surface_material,
                icon_pack: snapshot.icon_pack,
                unlock_landing: snapshot.unlock_landing,
                idle_timeout: snapshot.idle_timeout,
                lock_on_screen_sleep: snapshot.lock_on_screen_sleep,
                clipboard_timeout: snapshot.clipboard_timeout,
                diagnostic_logging_enabled: snapshot.diagnostic_logging_enabled,
                auto_check_updates: snapshot.auto_check_updates,
                dropbox_enabled: dropbox.enabled,
                has_builtin_dropbox_app_key: dropbox.has_builtin,
                custom_dropbox_app_key: dropbox.custom,
                can_change_dropbox_app_key: dropbox.can_change,
                dropbox_app_key_block_reason: dropbox.block_reason,
                can_reset_dropbox_app_key: dropbox.can_reset,
                onedrive_enabled: onedrive.enabled,
                has_builtin_onedrive_client_id: onedrive.has_builtin,
                custom_onedrive_client_id: onedrive.custom,
                can_change_onedrive_client_id: onedrive.can_change,
                onedrive_client_id_block_reason: onedrive.block_reason,
                can_reset_onedrive_client_id: onedrive.can_reset,
                quick_unlock_configured,
                can_toggle_quick_unlock,
            }
        })
    }

    #[cfg(test)]
    pub fn active_oauth_client_id(&self, provider: OAuthProviderKind) -> Option<String> {
        self.with(|state| state.oauth_client_id(provider).map(str::to_owned))
    }

    #[cfg(test)]
    pub fn active_dropbox_app_key(&self) -> Option<String> {
        self.active_oauth_client_id(OAuthProviderKind::Dropbox)
    }

    pub fn has_builtin_oauth_client_id(&self, provider: OAuthProviderKind) -> bool {
        self.builtin_oauth_client_ids.contains_key(&provider)
    }

    pub fn has_builtin_dropbox_app_key(&self) -> bool {
        self.has_builtin_oauth_client_id(OAuthProviderKind::Dropbox)
    }

    pub fn custom_oauth_client_id(&self, provider: OAuthProviderKind) -> Option<String> {
        self.settings()
            .custom_oauth_client_id(provider)
            .map(str::to_owned)
    }

    pub fn custom_dropbox_app_key(&self) -> Option<String> {
        self.custom_oauth_client_id(OAuthProviderKind::Dropbox)
    }

    pub fn is_oauth_provider_enabled(&self, provider: OAuthProviderKind) -> bool {
        self.with(|state| state.oauth_client_id(provider).is_some())
    }

    pub fn is_dropbox_enabled(&self) -> bool {
        self.is_oauth_provider_enabled(OAuthProviderKind::Dropbox)
    }

    pub fn has_unlocked_oauth_vault(&self, provider: OAuthProviderKind) -> bool {
        self.with(|state| state.has_unlocked_oauth_vault(provider))
    }

    pub fn has_unlocked_dropbox_vault(&self) -> bool {
        self.with(State::has_unlocked_dropbox_vault)
    }

    fn setting_reason_for_oauth(provider: OAuthProviderKind) -> DiagnosticReason {
        match provider {
            OAuthProviderKind::Dropbox => DiagnosticReason::SettingDropbox,
            OAuthProviderKind::OneDrive => DiagnosticReason::SettingOneDrive,
        }
    }

    /// Persist custom OAuth client ID override first, then revoke in-flight provider work if effective key changed.
    pub fn set_custom_oauth_client_id(
        &self,
        provider: OAuthProviderKind,
        client_id: Option<&str>,
    ) -> Result<Reply, crate::settings::OAuthSupportError> {
        use crate::settings::OAuthSupportError;
        let reason = Self::setting_reason_for_oauth(provider);
        let op_id = self.diagnostics.next_op_id();
        self.diagnostics.record(
            DiagnosticEvent::new(
                DiagnosticLevel::INFO,
                DiagnosticOp::SettingsSave,
                DiagnosticStage::Request,
                DiagnosticOutcome::Started,
                op_id,
            )
            .reason(Some(reason)),
        );
        let builtin = self
            .builtin_oauth_client_ids
            .get(&provider)
            .map(String::as_str);
        let _persist_guard = self.disk_persist_guard();
        let result = (|| -> Result<Reply, OAuthSupportError> {
            let settings = self.stored_settings().ok_or(OAuthSupportError::Storage)?;
            let previous_effective = self.with(|state| {
                if state.access.stopped {
                    return Err(OAuthSupportError::Storage);
                }
                if client_id
                    .is_some_and(|raw| raw.chars().any(char::is_control) || raw.trim().len() > 256)
                {
                    return Err(OAuthSupportError::InvalidClientId);
                }
                let custom = client_id.map(str::trim).filter(|k| !k.is_empty());
                let next_effective = custom.or(builtin);
                if next_effective != state.oauth_client_id(provider)
                    && state.has_unlocked_oauth_vault(provider)
                {
                    return Err(OAuthSupportError::ActiveVault);
                }
                Ok(state.oauth_client_id(provider).map(str::to_owned))
            })?;
            let (previous_snapshot, next_snapshot) = settings
                .persist_candidate::<OAuthSupportError>(|next| {
                    next.set_custom_oauth_client_id(provider, client_id);
                    Ok(())
                })?;
            let next_effective = next_snapshot
                .effective_oauth_client_id(provider, builtin)
                .map(str::to_owned);
            let effective_changed = next_effective != previous_effective;
            let outcome = self.with(|state| {
                if state.access.stopped {
                    return Err(OAuthSupportError::Storage);
                }
                if effective_changed && state.has_unlocked_oauth_vault(provider) {
                    return Err(OAuthSupportError::ActiveVault);
                }
                Ok(self.apply_custom_oauth_client_id(provider, builtin, &next_snapshot, state))
            });
            match outcome {
                Ok(reply) => Ok(reply),
                Err(error) => {
                    let _ = settings.restore_snapshot(previous_snapshot);
                    Err(error)
                }
            }
        })();
        self.record_oauth_client_id_result(op_id, reason, result.is_ok());
        result
    }

    pub fn set_custom_dropbox_app_key(
        &self,
        app_key: Option<&str>,
    ) -> Result<Reply, crate::settings::DropboxSupportError> {
        self.set_custom_oauth_client_id(OAuthProviderKind::Dropbox, app_key)
            .map_err(Into::into)
    }

    fn apply_custom_oauth_client_id(
        &self,
        provider: OAuthProviderKind,
        builtin: Option<&str>,
        next: &crate::SettingsSnapshot,
        state: &mut State,
    ) -> Reply {
        let next_effective = next
            .effective_oauth_client_id(provider, builtin)
            .map(str::to_owned);
        let effective_changed = next_effective.as_deref() != state.oauth_client_id(provider);
        match next_effective {
            Some(key) => {
                state.connections.oauth_client_ids.insert(provider, key);
            }
            None => {
                state.connections.oauth_client_ids.remove(&provider);
            }
        }
        let mut reply = Reply::default();
        if effective_changed {
            self.revoke_disabled_oauth_work(provider, state, &mut reply);
            reply.events.push(Event::RemoteBrowseChanged);
        }
        reply
            .events
            .extend([Event::AccessChanged, Event::ConnectionsChanged]);
        reply
    }

    fn revoke_disabled_oauth_work(
        &self,
        provider: OAuthProviderKind,
        state: &mut State,
        reply: &mut Reply,
    ) {
        let connection_ids: Vec<_> = self
            .connections()
            .map(ConnectionsStore::list)
            .unwrap_or_default()
            .into_iter()
            .filter(|record| record.kind.oauth_provider() == Some(provider))
            .map(|record| record.connection_id)
            .collect();
        let mut refs = state.revoke_disabled_oauth_creation(provider, &connection_ids, reply);
        refs.extend(self.clear_disabled_oauth_access(provider, state));
        for token in state
            .connections
            .remote
            .disable_oauth_provider(&connection_ids, &mut state.tokens)
        {
            state.connections.active_http_tasks.remove(&token);
        }
        if let Some(token) = state
            .connections
            .oauth_auth
            .revoke_disabled(provider, &mut state.tokens)
        {
            state.connections.active_http_tasks.remove(&token);
        }
        if state
            .connections
            .pending
            .as_ref()
            .is_some_and(|pending| pending.record.kind.oauth_provider() == Some(provider))
        {
            state.revoke_connection();
        }
        self.release_access_refs(state, refs, reply);
    }

    fn record_oauth_client_id_result(&self, op_id: u64, reason: DiagnosticReason, ok: bool) {
        let (level, outcome) = if ok {
            (DiagnosticLevel::INFO, DiagnosticOutcome::Succeeded)
        } else {
            (DiagnosticLevel::ERROR, DiagnosticOutcome::Failed)
        };
        for stage in [DiagnosticStage::OsOutcome, DiagnosticStage::RustDecision] {
            self.diagnostics.record(
                DiagnosticEvent::new(level, DiagnosticOp::SettingsSave, stage, outcome, op_id)
                    .reason(Some(reason)),
            );
        }
    }

    /// 修改配色风格并保存；未初始化或保存失败时返回 false。
    pub fn set_color_style(&self, style: crate::ColorStyle) -> bool {
        self.update_settings_logged(DiagnosticReason::SettingColorStyle, |s| {
            s.color_style = style
        })
    }

    pub fn set_appearance_mode(&self, mode: crate::AppearanceMode) -> bool {
        self.update_settings_logged(DiagnosticReason::SettingAppearanceMode, |s| {
            s.appearance_mode = mode
        })
    }

    pub fn set_app_language(&self, language: crate::AppLanguage) -> bool {
        self.update_settings_logged(DiagnosticReason::SettingAppLanguage, |s| {
            s.app_language = language
        })
    }

    pub fn set_surface_material(&self, material: crate::SurfaceMaterial) -> bool {
        self.update_settings_logged(DiagnosticReason::SettingSurfaceMaterial, |s| {
            s.surface_material = material
        })
    }

    pub fn set_icon_pack(&self, pack: crate::IconPack) -> bool {
        self.update_settings_logged(DiagnosticReason::SettingIconPack, |s| s.icon_pack = pack)
    }

    pub fn set_unlock_landing(&self, landing: crate::UnlockLanding) -> bool {
        if self.sensitive_settings_locked() {
            return false;
        }
        self.update_settings_logged(DiagnosticReason::SettingUnlockLanding, |s| {
            s.unlock_landing = landing
        })
    }

    pub fn set_idle_timeout(&self, timeout: crate::IdleTimeout) -> bool {
        if self.sensitive_settings_locked() {
            return false;
        }
        self.update_settings_then_logged(
            DiagnosticReason::SettingIdleTimeout,
            |s| s.idle_timeout = timeout,
            || self.with(|state| state.change_idle_timeout(timeout)),
        )
    }

    pub fn set_lock_on_screen_sleep(&self, enabled: bool) -> bool {
        if self.sensitive_settings_locked() {
            return false;
        }
        self.update_settings_then_logged(
            DiagnosticReason::SettingLockOnScreenSleep,
            |s| s.lock_on_screen_sleep = enabled,
            || self.set_lock_on_system(enabled),
        )
    }

    pub fn set_clipboard_timeout(&self, timeout: crate::ClipboardTimeout) -> bool {
        if self.sensitive_settings_locked() {
            return false;
        }
        self.update_settings_then_logged(
            DiagnosticReason::SettingClipboardTimeout,
            |s| s.clipboard_timeout = timeout,
            || self.with(|state| state.change_clipboard_timeout(timeout)),
        )
    }

    pub fn set_auto_check_updates(&self, enabled: bool) -> bool {
        self.update_settings_logged(DiagnosticReason::SettingAutoCheckUpdates, |s| {
            s.auto_check_updates = enabled
        })
    }

    pub fn set_last_update_check_ms(&self, checked_at_ms: Option<u64>) -> bool {
        self.update_settings_then(|s| s.last_update_check_ms = checked_at_ms, || {})
    }

    pub fn set_skipped_update_version(&self, version: Option<String>) -> bool {
        self.update_settings_then(|s| s.skipped_update_version = version, || {})
    }

    pub fn set_remind_update_after_ms(&self, remind_after_ms: Option<u64>) -> bool {
        self.update_settings_then(|s| s.remind_update_after_ms = remind_after_ms, || {})
    }

    fn update_settings_logged(
        &self,
        setting: DiagnosticReason,
        change: impl FnOnce(&mut crate::SettingsSnapshot),
    ) -> bool {
        self.update_settings_then_logged(setting, change, || {})
    }

    // 保存时不获取会话锁。提交后按设置锁 → 会话锁的顺序发布运行设置。
    pub(super) fn update_settings_then(
        &self,
        change: impl FnOnce(&mut crate::SettingsSnapshot),
        after_commit: impl FnOnce(),
    ) -> bool {
        self.stored_settings()
            .is_some_and(|s| s.update_then(change, after_commit).is_ok())
    }

    fn update_settings_then_logged(
        &self,
        setting: DiagnosticReason,
        change: impl FnOnce(&mut crate::SettingsSnapshot),
        after_commit: impl FnOnce(),
    ) -> bool {
        let op_id = self.diagnostics.next_op_id();
        self.diagnostics.record(
            DiagnosticEvent::new(
                DiagnosticLevel::INFO,
                DiagnosticOp::SettingsSave,
                DiagnosticStage::Request,
                DiagnosticOutcome::Started,
                op_id,
            )
            .reason(Some(setting)),
        );
        let ok = self.update_settings_then(change, after_commit);
        if ok {
            self.diagnostics.record(
                DiagnosticEvent::new(
                    DiagnosticLevel::INFO,
                    DiagnosticOp::SettingsSave,
                    DiagnosticStage::OsOutcome,
                    DiagnosticOutcome::Succeeded,
                    op_id,
                )
                .reason(Some(setting)),
            );
            self.diagnostics.record(
                DiagnosticEvent::new(
                    DiagnosticLevel::INFO,
                    DiagnosticOp::SettingsSave,
                    DiagnosticStage::RustDecision,
                    DiagnosticOutcome::Succeeded,
                    op_id,
                )
                .reason(Some(setting)),
            );
        } else {
            self.diagnostics.record(
                DiagnosticEvent::new(
                    DiagnosticLevel::ERROR,
                    DiagnosticOp::SettingsSave,
                    DiagnosticStage::OsOutcome,
                    DiagnosticOutcome::Failed,
                    op_id,
                )
                .reason(Some(setting)),
            );
            self.diagnostics.record(
                DiagnosticEvent::new(
                    DiagnosticLevel::ERROR,
                    DiagnosticOp::SettingsSave,
                    DiagnosticStage::RustDecision,
                    DiagnosticOutcome::Failed,
                    op_id,
                )
                .reason(Some(DiagnosticReason::Io)),
            );
        }
        ok
    }

    /// 运行设置变更后，向会话宿主发布重算后的最早唤醒时间。
    /// 延长时长只影响下一次活动或复制，已有期限不能向后推迟。
    pub fn reschedule_settings_timers(&self) -> Reply {
        self.with(|s| Reply {
            http_tasks: Vec::new(),
            effects: s.wake().into_iter().collect(),
            events: vec![],
        })
    }
}
