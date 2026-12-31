use super::*;
use crate::session::auto_quick_unlock::AutoQuickArm;

impl Core {
    pub fn access_view(&self) -> AccessView {
        let candidate = self.with(|s| {
            self.visible_target(s)
                .filter(|v| v.unavailable_reason.is_some() && v.source.connection_id().is_some())
                .map(|v| (v.id.clone(), v.source.clone()))
        });
        let refreshed = candidate.map(|(id, source)| {
            let available = self
                .local_data
                .get()
                .is_some_and(|local| local.cache.has_valid_entry(&id, &source));
            (id, source, available)
        });
        self.with(|s| {
            if let Some((ref id, ref source, available)) = refreshed {
                if self
                    .visible_target(s)
                    .is_some_and(|v| &v.id == id && &v.source == source)
                {
                    s.access.cached_offline_available =
                        Some((id.clone(), source.clone(), available));
                }
            } else {
                s.access.cached_offline_available = None;
            }
            self.project_access(s)
        })
    }

    fn vault_summary(&self, vault: &RecentVault) -> VaultSummary {
        let mut summary = VaultSummary::from(vault);
        if let Some(id) = vault.source.connection_id()
            && let Some(connection) = self
                .local_data
                .get()
                .and_then(|local| local.connections.get(id))
        {
            summary.source_label = Some(connection.display_name.clone());
            if vault.source.kind() == crate::remote::VaultSourceKind::WebDav {
                summary.directory =
                    crate::remote::webdav::display_folder_path(&connection, &summary.directory);
                summary.file_name = summary
                    .file_name
                    .map(|name| crate::remote::webdav::display_file_name(&name));
            }
        }
        summary
    }

    pub(in crate::session) fn visible_recent(&self, s: &State) -> Vec<RecentVault> {
        let mut recent = self.recent_vaults();
        recent.retain(|vault| s.is_source_kind_enabled(vault.source.kind()));
        recent
    }

    pub(in crate::session) fn visible_target<'a>(&self, s: &'a State) -> Option<&'a RecentVault> {
        s.access
            .target
            .as_ref()
            .filter(|vault| s.is_source_kind_enabled(vault.source.kind()))
    }

    pub(in crate::session) fn quick_unlock_enabled_for_target(
        &self,
        s: &State,
        v: &RecentVault,
        sign_in_available: bool,
    ) -> bool {
        if s.access.invalidated.contains(&v.id) {
            return false;
        }
        let Some(q) = self.recent().and_then(|r| r.registration(&v.id)) else {
            return false;
        };
        sign_in_available
            && s.quick.pending.is_none()
            && !s.quick.startup_unverified.contains_key(&v.id)
            && s.access.source_mode != Some(SourceMode::OfflineCache)
            && v.unavailable_reason.is_none()
            && v.identity.is_some()
            && s.access.biometric.is_some()
            && !s.access.suspended.contains(&v.id)
            && !q.requires_password
            && v.quick_unlock.as_ref().is_none_or(|q| !q.requires_password)
            && s.access.key == v.key_file
    }

    pub(in crate::session) fn auto_quick_unlock_ready_in(&self, s: &State) -> bool {
        if s.access.stopped
            || s.phase() != AccessPhase::Locked
            || s.close_coordination_active()
            || s.access.capability_query.is_some()
            || s.quick.auto_unlock.arm != AutoQuickArm::Armed
            || !s.quick.auto_unlock.is_foreground_active()
            || s.quick.auto_unlock.is_suppressed(self.clock.monotonic_ms())
        {
            return false;
        }
        self.visible_target(s)
            .is_some_and(|v| self.quick_unlock_enabled_for_target(s, v, true))
    }

    pub(in crate::session) fn project_access(&self, s: &State) -> AccessView {
        let visible_target = self.visible_target(s);
        let mut target = visible_target.map(|v| self.vault_summary(v));
        if let Some(t) = &mut target {
            t.key_file_name = s.access.key.as_ref().and_then(|k| k.display_name.clone());
            if s.access.source_mode == Some(SourceMode::OfflineCache) {
                t.can_reveal_in_file_manager = false;
            }
        }
        let recent = self.visible_recent(s);
        let phase = s.phase();
        let available =
            !s.access.stopped && matches!(phase, AccessPhase::Locked | AccessPhase::Welcome);
        let mut actions = Vec::new();
        actions.push(AccessAction {
            kind: AccessActionKind::OpenFile,
            id: None,
            enabled: s.open_file_action_enabled(),
        });
        Self::project_recent_actions(s, phase, &recent, &mut actions);
        if let Some(v) = visible_target {
            self.project_target_actions(s, v, available, &mut actions);
        }
        let recovery = visible_target.and_then(|v| self.project_recovery(s, v, available));
        let target_unverified =
            visible_target.is_some_and(|v| s.quick.startup_unverified.contains_key(&v.id));
        let biometric = (!target_unverified).then_some(s.access.biometric).flatten();
        let auto_quick_unlock_ready = available
            && phase == AccessPhase::Locked
            && !s.close_coordination_active()
            && s.access.capability_query.is_none()
            && s.quick.auto_unlock.arm == AutoQuickArm::Armed
            && s.quick.auto_unlock.is_foreground_active()
            && !s.quick.auto_unlock.is_suppressed(self.clock.monotonic_ms())
            && visible_target.is_some_and(|v| {
                actions.iter().any(|a| {
                    a.kind == AccessActionKind::QuickUnlock
                        && a.id.as_deref() == Some(v.id.as_str())
                        && a.enabled
                })
            });
        AccessView {
            biometric,
            phase,
            target,
            recent: recent.iter().map(|v| self.vault_summary(v)).collect(),
            actions,
            recovery,
            issue: s.access.issue.clone(),
            pending_migration: s.access.pending_migration.as_ref().map(|m| m.to_offer()),
            auto_quick_unlock_ready,
        }
    }

    fn project_recent_actions(
        s: &State,
        phase: AccessPhase,
        recent: &[RecentVault],
        actions: &mut Vec<AccessAction>,
    ) {
        let mut add = |kind, id: &str, enabled| {
            actions.push(AccessAction {
                kind,
                id: Some(id.to_owned()),
                enabled,
            });
        };
        for record in recent {
            add(
                AccessActionKind::SelectRecent,
                &record.id,
                !s.access.stopped
                    && (phase != AccessPhase::Unlocked
                        || s.access.target.as_ref().is_none_or(|t| t.id != record.id)),
            );
            add(
                AccessActionKind::ForgetRecent,
                &record.id,
                !s.access.stopped,
            );
            add(
                AccessActionKind::RevealRecent,
                &record.id,
                !s.access.stopped
                    && record
                        .source
                        .local_reference()
                        .is_some_and(|reference| !reference.is_empty())
                    && record.unavailable_reason.is_none(),
            );
        }
    }

    fn project_target_actions(
        &self,
        s: &State,
        v: &RecentVault,
        sign_in_available: bool,
        actions: &mut Vec<AccessAction>,
    ) {
        let mut add = |kind, enabled| {
            actions.push(AccessAction {
                kind,
                id: Some(v.id.clone()),
                enabled,
            });
        };
        if let Some(reason) = v.unavailable_reason {
            for r in reason.actions() {
                match r {
                    crate::recent::RecoveryAction::Retry => {
                        add(AccessActionKind::Retry, sign_in_available)
                    }
                    crate::recent::RecoveryAction::Relocate => {
                        add(AccessActionKind::Relocate, sign_in_available)
                    }
                    crate::recent::RecoveryAction::Reauthorize => {
                        add(AccessActionKind::Reauthorize, sign_in_available)
                    }
                    crate::recent::RecoveryAction::OpenOfflineCache => {
                        if sign_in_available
                            && v.source.connection_id().is_some()
                            && s.access.cached_offline_available.as_ref().is_some_and(
                                |(id, source, available)| {
                                    *available && id == &v.id && source == &v.source
                                },
                            )
                        {
                            add(AccessActionKind::OpenOfflineCache, true);
                        }
                    }
                    crate::recent::RecoveryAction::ChooseOther => {}
                }
            }
            if reason == crate::UnavailableReason::NotFound {
                add(AccessActionKind::Retry, sign_in_available);
            }
        }
        let usable = sign_in_available && v.unavailable_reason.is_none();
        add(AccessActionKind::UnlockWithPassword, usable);
        add(AccessActionKind::ChooseKeyFile, usable);
        if s.access.key.is_some() {
            add(AccessActionKind::ClearKeyFile, usable);
        }
        if !s.access.invalidated.contains(&v.id)
            && self.recent().and_then(|r| r.registration(&v.id)).is_some()
        {
            add(
                AccessActionKind::QuickUnlock,
                self.quick_unlock_enabled_for_target(s, v, sign_in_available),
            );
        }
    }

    fn project_recovery(
        &self,
        s: &State,
        vault: &RecentVault,
        sign_in_available: bool,
    ) -> Option<AccessRecovery> {
        let reason = vault.unavailable_reason?;
        let reauthorize_kind = match &vault.source {
            VaultSource::Local { .. } => RecoveryActionKind::PickOriginalFile,
            VaultSource::Dropbox { .. } => RecoveryActionKind::ReauthorizeDropbox,
            VaultSource::OneDrive { .. } => RecoveryActionKind::ReauthorizeOneDrive,
            VaultSource::WebDav { connection_id, .. } => RecoveryActionKind::ReauthorizeWebDav {
                connection_id: connection_id.clone(),
            },
        };
        if reason == crate::UnavailableReason::PermissionDenied
            && vault.source.kind() == crate::remote::VaultSourceKind::Local
        {
            return Some(AccessRecovery {
                reason,
                actions: vec![RecoveryAction {
                    kind: RecoveryActionKind::PickOriginalFile,
                    id: Some(vault.id.clone()),
                    enabled: sign_in_available,
                    is_primary: true,
                }],
            });
        }
        let has_cache = sign_in_available
            && vault.source.connection_id().is_some()
            && s.access
                .cached_offline_available
                .as_ref()
                .is_some_and(|(id, source, available)| {
                    *available && id == &vault.id && source == &vault.source
                });
        let mut actions = Vec::new();
        for step in reason.actions() {
            let is_primary = actions.is_empty();
            match step {
                crate::recent::RecoveryAction::Retry => actions.push(RecoveryAction {
                    kind: RecoveryActionKind::Retry,
                    id: Some(vault.id.clone()),
                    enabled: sign_in_available,
                    is_primary,
                }),
                crate::recent::RecoveryAction::Relocate => actions.push(RecoveryAction {
                    kind: RecoveryActionKind::Relocate,
                    id: Some(vault.id.clone()),
                    enabled: sign_in_available,
                    is_primary,
                }),
                crate::recent::RecoveryAction::Reauthorize => actions.push(RecoveryAction {
                    kind: reauthorize_kind.clone(),
                    id: Some(vault.id.clone()),
                    enabled: sign_in_available,
                    is_primary,
                }),
                crate::recent::RecoveryAction::OpenOfflineCache if has_cache => {
                    actions.push(RecoveryAction {
                        kind: RecoveryActionKind::OpenOfflineCache,
                        id: Some(vault.id.clone()),
                        enabled: true,
                        is_primary,
                    });
                }
                crate::recent::RecoveryAction::OpenOfflineCache => {}
                crate::recent::RecoveryAction::ChooseOther => actions.push(RecoveryAction {
                    kind: RecoveryActionKind::ChooseAnother,
                    id: None,
                    enabled: sign_in_available,
                    is_primary,
                }),
            }
        }
        Some(AccessRecovery { reason, actions })
    }

    /// Attribute a change to the operation that made it while holding the session lock.
    pub(super) fn edit_access<T>(
        &self,
        reply: &mut Reply,
        edit: impl FnOnce(&mut State, &mut Reply) -> T,
    ) -> T {
        let (result, needs_refresh, before) = self.with(|s| {
            let before = self.project_access(s);
            let result = edit(s, reply);
            let after = self.project_access(s);
            let needs_refresh = if !emits_access_domain(&reply.events) && before == after {
                self.visible_target(s)
                    .filter(|v| {
                        v.unavailable_reason.is_some() && v.source.connection_id().is_some()
                    })
                    .map(|v| (v.id.clone(), v.source.clone()))
            } else {
                None
            };
            if !emits_access_domain(&reply.events) && before != after {
                reply.events.push(Event::AccessChanged);
            }
            (result, needs_refresh, before)
        });
        if let Some((id, source)) = needs_refresh {
            let available = self
                .local_data
                .get()
                .is_some_and(|local| local.cache.has_valid_entry(&id, &source));
            self.with(|s| {
                if self
                    .visible_target(s)
                    .is_some_and(|v| v.id == id && v.source == source)
                {
                    s.access.cached_offline_available = Some((id, source, available));
                    if !emits_access_domain(&reply.events) && before != self.project_access(s) {
                        reply.events.push(Event::AccessChanged);
                    }
                }
            });
        }
        result
    }

    pub(in crate::session) fn track_access(&self, f: impl FnOnce() -> Reply) -> Reply {
        let before = self.access_view();
        let mut reply = f();
        self.autofill_session_changed(&mut reply);
        if before != self.access_view() && !emits_access_domain(&reply.events) {
            reply.events.push(Event::AccessChanged);
        }
        reply
    }
}

fn emits_access_domain(events: &[Event]) -> bool {
    events.iter().any(|event| {
        matches!(
            event,
            Event::AccessChanged
                | Event::Unlocked
                | Event::Locked(_)
                | Event::RecentSaveFailed
                | Event::Created
                | Event::CreateFailed { .. }
                | Event::QuickUnlockEnabled
                | Event::QuickUnlockEnableFailed(_)
                | Event::QuickUnlockDisabled
                | Event::QuickUnlockFailed(_)
                | Event::ConnectionsChanged
                | Event::ConnectionAdded { .. }
                | Event::ConnectionUpdated { .. }
                | Event::RemoteReauthorized { .. }
                | Event::RemoteVaultOpened { .. }
                | Event::RemoteBrowseChanged
                | Event::RemoteBrowseFailed(_)
                | Event::OAuthAuthCancelled
                | Event::ConnectionFailed(_)
        )
    })
}
