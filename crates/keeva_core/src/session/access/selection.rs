use super::*;

impl Core {
    /// Remove only disabled OAuth provider access. Persistent records still own remembered references.
    pub(in crate::session) fn clear_disabled_oauth_access(
        &self,
        provider: crate::connections::OAuthProviderKind,
        state: &mut State,
    ) -> Vec<String> {
        let mut vault_ids: std::collections::HashSet<_> = self
            .recent()
            .map(RecentVaults::all_entries)
            .unwrap_or_default()
            .into_iter()
            .filter(|vault| vault.source.kind().oauth_provider() == Some(provider))
            .map(|vault| vault.id)
            .collect();
        let matching_target = state
            .access
            .target
            .as_ref()
            .is_some_and(|target| target.source.kind().oauth_provider() == Some(provider));
        if matching_target && let Some(target) = &state.access.target {
            vault_ids.insert(target.id.clone());
        }
        state.access.inflight.retain(|token, job| {
            let matching_job = job
                .file
                .as_ref()
                .is_some_and(|file| file.source.kind().oauth_provider() == Some(provider))
                || job
                    .vault_id
                    .as_ref()
                    .is_some_and(|id| vault_ids.contains(id));
            if !matching_job {
                return true;
            }
            // Keep local receipt ownership so a late picked/read key is returned to the host.
            if job
                .file
                .as_ref()
                .is_none_or(|file| file.source.local_reference().is_some())
            {
                job.task = Task::Revoked;
                true
            } else {
                state.tokens.remove(*token);
                false
            }
        });
        state.access.reading.retain(|_, read| {
            read.source.kind().oauth_provider() != Some(provider)
                && read
                    .vault_id
                    .as_ref()
                    .is_none_or(|id| !vault_ids.contains(id))
        });
        if matches!(state.quick.pending.as_ref(), Some(PendingQuick::Unlock { id, .. }) if vault_ids.contains(id))
            && let Some(PendingQuick::Unlock { token, .. }) = state.quick.pending.take()
        {
            state.tokens.remove(token);
        }
        if state
            .access
            .inspected_remote
            .as_ref()
            .is_some_and(|cached| cached.source.kind().oauth_provider() == Some(provider))
        {
            state.clear_inspected_remote();
        }
        if matching_target {
            state.access.issue = None;
            self.take_selection(state)
        } else {
            Vec::new()
        }
    }

    pub(super) fn take_selection(&self, s: &mut State) -> Vec<String> {
        let mut refs = Vec::new();
        if let Some(v) = s.access.target.take() {
            refs.extend(v.source.local_reference().map(str::to_owned));
            if let Some(key) = v.key_file {
                refs.push(key.reference);
            }
        }
        s.access.source_mode = None;
        s.clear_inspected_remote();
        if let Some(k) = s.access.key.take() {
            refs.push(k.reference);
        }
        refs
    }

    pub(in crate::session) fn select(&self, s: &mut State, record: RecentVault, reply: &mut Reply) {
        self.switch_selection(s, Some(record), reply);
    }

    pub(in crate::session) fn switch_selection(
        &self,
        s: &mut State,
        record: Option<RecentVault>,
        reply: &mut Reply,
    ) {
        let refs = self.take_selection(s);
        s.access.key = record.as_ref().and_then(|v| v.key_file.clone());
        s.access.target = record;
        self.lock_state(s, reply, LockReason::Switched);
        s.access.issue = None;
        if s.access.target.is_some() {
            s.refresh_capability(reply);
        }
        self.release_access_refs(s, refs, reply);
    }

    pub(in crate::session) fn clear_deleted_connection_access(
        &self,
        state: &mut State,
        connection_id: &str,
    ) {
        state.access.inflight.retain(|token, job| {
            let matches = job
                .file
                .as_ref()
                .is_some_and(|file| file.source.connection_id() == Some(connection_id));
            if matches {
                state.tokens.remove(*token);
            }
            !matches
        });
        state
            .access
            .reading
            .retain(|_, read| read.source.connection_id() != Some(connection_id));
        if state.access.target.as_ref().is_some_and(|target| {
            target.source.connection_id() == Some(connection_id)
                && matches!(
                    state.quick.pending.as_ref(),
                    Some(PendingQuick::Unlock { id, .. }) if id == &target.id
                )
        }) && let Some(PendingQuick::Unlock { token, .. }) = state.quick.pending.take()
        {
            state.tokens.remove(token);
        }
        state.clear_inspected_remote_for_connection(connection_id);
    }

    pub(in crate::session) fn release_access_refs(
        &self,
        s: &State,
        refs: Vec<String>,
        reply: &mut Reply,
    ) {
        let all = self
            .recent()
            .map(RecentVaults::all_entries)
            .unwrap_or_default();
        let mut seen = std::collections::HashSet::new();
        for reference in refs {
            if reference.is_empty()
                || !seen.insert(reference.clone())
                || s.creation_retains(&reference)
                || s.unlocked
                    .as_ref()
                    .and_then(|vault| vault.draft_picker.as_ref())
                    .is_some_and(|picker| picker.retains(&reference))
                || s.unlocked
                    .as_ref()
                    .and_then(|vault| vault.totp_setup.as_ref())
                    .is_some_and(|setup| setup.retains(&reference))
                || s.unlocked
                    .as_ref()
                    .and_then(|u| u.pending_import.as_ref())
                    .is_some_and(|import| import.retains(&reference))
                || s.unlocked
                    .as_ref()
                    .is_some_and(|u| u.credential_picker.retains(&reference))
                || s.save
                    .pending
                    .as_ref()
                    .is_some_and(|save| save.uses_reference(&reference))
                || s.access_retains_reference(&reference)
                || all.iter().any(|v| {
                    v.source.local_reference() == Some(reference.as_str())
                        || v.key_file
                            .as_ref()
                            .is_some_and(|f| f.reference == reference)
                })
                || s.access.inflight.values().any(|j| {
                    j.file
                        .as_ref()
                        .is_some_and(|f| f.source.local_reference() == Some(reference.as_str()))
                })
                || s.access
                    .reading
                    .values()
                    .any(|r| r.source.local_reference() == Some(reference.as_str()))
            {
                continue;
            }
            if !reply.effects.contains(&Effect::ReleaseReference {
                reference: reference.clone(),
            }) {
                reply.effects.push(Effect::ReleaseReference { reference });
            }
        }
    }
}
