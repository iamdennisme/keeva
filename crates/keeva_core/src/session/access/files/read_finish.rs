use super::*;

impl Core {
    pub(super) fn accept_access_read_bytes(
        &self,
        s: &mut State,
        token: Token,
        job: &mut Job,
        mut read: SourceRead,
        reply: &mut Reply,
    ) -> Option<(Job, SourceRead)> {
        let selection = job.file.as_mut()?;
        selection.writable = read.file.writable;
        read.file.identity = read
            .file
            .identity
            .filter(|id| !id.scope.is_empty() && !id.value.is_empty());
        let observed_fp = read.file.identity.as_ref().and_then(identity_fingerprint);
        self.diagnostics.record(
            DiagnosticEvent::new(
                DiagnosticLevel::INFO,
                job.op,
                DiagnosticStage::FileRead,
                DiagnosticOutcome::Succeeded,
                job.op_id,
            )
            .vault(job.vault_id.clone())
            .related_op(job.related_op_id)
            .fingerprint(observed_fp.clone())
            .meta(DiagnosticMeta {
                writable: read.file.writable,
                ..DiagnosticMeta::default()
            }),
        );
        if !self.verify_read_identity(s, job, &read, observed_fp, reply) {
            return None;
        }
        let selection = job.file.as_ref()?;
        s.access.reading.insert(
            token,
            ActiveRead {
                epoch: s.epoch,
                vault_id: job.vault_id.clone(),
                source: selection.source.clone(),
                phase: job.task.phase(),
                quick: job.task.is_quick(),
                background_restore: job.is_background_restore(),
            },
        );
        let placeholder = Job::new(0, 0, None, None, Task::Revoked);
        Some((std::mem::replace(job, placeholder), read))
    }

    fn verify_read_identity(
        &self,
        s: &mut State,
        job: &Job,
        read: &SourceRead,
        observed_fp: Option<String>,
        reply: &mut Reply,
    ) -> bool {
        let expected = s.access.target.as_ref().and_then(|v| v.identity.as_ref());
        let expected_missing = expected.is_none();
        let reauthorize = matches!(job.task, Task::Inspect(Inspect::Reauthorize));
        let relocate = matches!(job.task, Task::Inspect(Inspect::Relocate));
        let compare = !relocate
            && (reauthorize
                || matches!(
                    job.task,
                    Task::Inspect(Inspect::Retry | Inspect::Restore) | Task::Unlock { .. }
                ) && !expected_missing);
        if compare && (expected_missing || expected != read.file.identity.as_ref()) {
            self.record_identity_mismatch(
                s,
                job,
                read,
                expected_missing,
                observed_fp,
                reauthorize,
                reply,
            );
            return false;
        }
        self.record_identity_verified(job, compare, observed_fp);
        true
    }

    #[allow(clippy::too_many_arguments)]
    fn record_identity_mismatch(
        &self,
        s: &mut State,
        job: &Job,
        read: &SourceRead,
        expected_missing: bool,
        observed_fp: Option<String>,
        reauthorize: bool,
        reply: &mut Reply,
    ) {
        let reason = if read.file.identity.is_none() || expected_missing {
            DiagnosticReason::IdentityMissing
        } else {
            DiagnosticReason::IdentityMismatch
        };
        if let Some(id) = job.vault_id.as_ref() {
            s.access.last_failure_op_id.insert(id.clone(), job.op_id);
        }
        self.diagnostics.record(
            DiagnosticEvent::new(
                DiagnosticLevel::WARN,
                job.op,
                DiagnosticStage::IdentityCheck,
                DiagnosticOutcome::Failed,
                job.op_id,
            )
            .vault(job.vault_id.clone())
            .related_op(job.related_op_id)
            .fingerprint(observed_fp)
            .reason(Some(reason)),
        );
        s.clear_inspected_remote();
        if !reauthorize && let Some(v) = &mut s.access.target {
            v.unavailable_reason = Some(crate::UnavailableReason::Unreadable);
            self.mark_recent(&v.id, v.unavailable_reason, reply);
        }
        s.issue(AccessIssueKind::DifferentFile);
        if let Some(selection) = job.file.as_ref() {
            self.release_access_refs(
                s,
                selection
                    .source
                    .local_reference()
                    .map(str::to_owned)
                    .into_iter()
                    .collect(),
                reply,
            );
        }
    }

    fn record_identity_verified(&self, job: &Job, compare: bool, observed_fp: Option<String>) {
        if compare {
            self.diagnostics.record(
                DiagnosticEvent::new(
                    DiagnosticLevel::INFO,
                    job.op,
                    DiagnosticStage::IdentityCheck,
                    DiagnosticOutcome::Succeeded,
                    job.op_id,
                )
                .vault(job.vault_id.clone())
                .related_op(job.related_op_id)
                .fingerprint(observed_fp),
            );
        } else if !matches!(job.task, Task::KeyForUnlock { .. }) {
            let (outcome, reason) = if observed_fp.is_some() {
                (DiagnosticOutcome::Succeeded, None)
            } else {
                (
                    DiagnosticOutcome::Skipped,
                    Some(DiagnosticReason::IdentityMissing),
                )
            };
            self.diagnostics.record(
                DiagnosticEvent::new(
                    DiagnosticLevel::INFO,
                    job.op,
                    DiagnosticStage::IdentityCheck,
                    outcome,
                    job.op_id,
                )
                .vault(job.vault_id.clone())
                .related_op(job.related_op_id)
                .fingerprint(observed_fp)
                .reason(reason),
            );
        }
    }

    pub(in crate::session) fn finish_access_read(
        &self,
        token: Token,
        job: Job,
        read: SourceRead,
        now_ms: u64,
        mut reply: Reply,
    ) -> Reply {
        let retain_remote = job
            .file
            .as_ref()
            .is_some_and(|file| file.source.connection_id().is_some());
        let result = job.task.read_diagnosed(
            &self.diagnostics,
            job.op,
            job.op_id,
            job.vault_id.as_deref(),
            job.related_op_id,
            retain_remote,
            read,
        );
        if let Ok(Decoded::Unlocked(unlocked)) = result {
            let selected = job.file.clone().expect("read jobs have a file reference");
            self.finish_unlock_read(token, job, selected, unlocked, now_ms, &mut reply);
            return reply;
        }
        if let Ok(Decoded::Header {
            mode,
            header,
            remote_version,
            remote_bytes,
        }) = result
        {
            self.finish_header_read(
                token,
                job,
                mode,
                header,
                remote_version,
                remote_bytes,
                now_ms,
                &mut reply,
            );
            return reply;
        }
        self.edit_access(&mut reply, |s, reply| {
            self.apply_finished_read_state(s, token, job, result, now_ms, reply);
        });
        reply
    }

    #[allow(clippy::too_many_arguments)]
    fn finish_header_read(
        &self,
        token: Token,
        job: Job,
        mode: Inspect,
        header: CheckedHeader,
        remote_version: Option<RemoteVersion>,
        remote_bytes: Option<(Option<bool>, Zeroizing<Vec<u8>>)>,
        now_ms: u64,
        reply: &mut Reply,
    ) {
        let _persist_guard = self.disk_persist_guard();
        let selected = job.file.clone().expect("read jobs have a file reference");
        let diag = (job.op, job.op_id, job.related_op_id);
        let planned = self.edit_access(reply, |s, reply| {
            let active = s.access.reading.contains_key(&token);
            let source_enabled = s.is_source_kind_enabled(selected.source.kind());
            let background_ok = !job.is_background_restore()
                || (s.unlocked.is_none()
                    && s.access.source_mode != Some(SourceMode::OfflineCache)
                    && !s.has_foreground_access_work()
                    && s.access.target.as_ref().is_some_and(|t| {
                        Some(t.id.as_str()) == job.vault_id.as_deref()
                            && t.source == selected.source
                    }));
            if !(active
                && source_enabled
                && s.epoch == job.epoch
                && !s.access.stopped
                && background_ok)
            {
                s.access.reading.remove(&token);
                self.diagnostics.record(
                    DiagnosticEvent::new(
                        DiagnosticLevel::WARN,
                        job.op,
                        DiagnosticStage::LateReceipt,
                        DiagnosticOutcome::Revoked,
                        job.op_id,
                    )
                    .vault(job.vault_id.clone())
                    .related_op(job.related_op_id),
                );
                self.release_access_refs(
                    s,
                    selected
                        .source
                        .local_reference()
                        .map(str::to_owned)
                        .into_iter()
                        .collect(),
                    reply,
                );
                return None;
            }
            s.clear_inspected_remote();
            let Some(recent) = self.recent() else {
                s.access.reading.remove(&token);
                s.issue(AccessIssueKind::SaveFailed);
                self.release_access_refs(
                    s,
                    selected
                        .source
                        .local_reference()
                        .map(str::to_owned)
                        .into_iter()
                        .collect(),
                    reply,
                );
                return None;
            };
            let (v, retry_resolved_auth) = Self::build_checked_record(
                s,
                recent,
                mode,
                &selected,
                remote_version.clone(),
                header,
                now_ms,
            );
            Some((recent, v, retry_resolved_auth))
        });
        let Some((recent, v, retry_resolved_auth)) = planned else {
            return;
        };
        let store_result = recent.store_entry(v.clone(), mode == Inspect::Open);
        self.edit_access(reply, |s, reply| {
            let active = s.access.reading.remove(&token).is_some();
            let source_enabled = s.is_source_kind_enabled(selected.source.kind());
            let background_ok = !job.is_background_restore()
                || (s.unlocked.is_none()
                    && s.access.source_mode != Some(SourceMode::OfflineCache)
                    && !s.has_foreground_access_work()
                    && s.access.target.as_ref().is_some_and(|t| {
                        Some(t.id.as_str()) == job.vault_id.as_deref()
                            && t.source == selected.source
                    }));
            if !(active
                && source_enabled
                && s.epoch == job.epoch
                && !s.access.stopped
                && background_ok)
            {
                self.diagnostics.record(
                    DiagnosticEvent::new(
                        DiagnosticLevel::WARN,
                        job.op,
                        DiagnosticStage::LateReceipt,
                        DiagnosticOutcome::Revoked,
                        job.op_id,
                    )
                    .vault(job.vault_id.clone())
                    .related_op(job.related_op_id),
                );
                if let Ok(released) = store_result {
                    self.release_access_refs(s, released, reply);
                }
            } else {
                match store_result {
                    Ok(released) => {
                        self.commit_checked_record(
                            s,
                            mode,
                            v,
                            retry_resolved_auth,
                            Some(diag),
                            released,
                            reply,
                        );
                        if let Some((writable, bytes)) = remote_bytes
                            && s.access.source_mode != Some(SourceMode::OfflineCache)
                            && let Some(target) = s.access.target.as_ref()
                            && target.source == selected.source
                        {
                            s.access.inspected_remote = Some(InspectedRemote {
                                epoch: s.epoch,
                                vault_id: target.id.clone(),
                                source: target.source.clone(),
                                identity: target.identity.clone(),
                                remote_version,
                                writable,
                                bytes,
                            });
                        }
                    }
                    Err(_) => {
                        let (op, op_id, related_op_id) = diag;
                        self.diagnostics.record(
                            DiagnosticEvent::new(
                                DiagnosticLevel::ERROR,
                                op,
                                DiagnosticStage::RustVerify,
                                DiagnosticOutcome::Failed,
                                op_id,
                            )
                            .vault(Some(v.id))
                            .related_op(related_op_id)
                            .reason(Some(DiagnosticReason::RecentSaveFailed)),
                        );
                        s.issue(AccessIssueKind::SaveFailed);
                    }
                }
            }
            self.release_access_refs(
                s,
                selected
                    .source
                    .local_reference()
                    .map(str::to_owned)
                    .into_iter()
                    .collect(),
                reply,
            );
        });
    }

    fn apply_finished_read_state(
        &self,
        s: &mut State,
        token: Token,
        job: Job,
        result: Result<Decoded, OpenError>,
        _now_ms: u64,
        reply: &mut Reply,
    ) {
        let active = s.access.reading.remove(&token).is_some();
        let selected = job.file.clone().expect("read jobs have a file reference");
        let source_enabled = s.is_source_kind_enabled(selected.source.kind());
        let background_ok = !job.is_background_restore()
            || (s.unlocked.is_none()
                && s.access.source_mode != Some(SourceMode::OfflineCache)
                && !s.has_foreground_access_work()
                && s.access.target.as_ref().is_some_and(|t| {
                    Some(t.id.as_str()) == job.vault_id.as_deref() && t.source == selected.source
                }));
        if active && source_enabled && s.epoch == job.epoch && !s.access.stopped && background_ok {
            match result {
                Err(error) => {
                    if let Some(id) = job.vault_id.as_ref() {
                        s.access.last_failure_op_id.insert(id.clone(), job.op_id);
                    }
                    self.file_failure(s, &job.task, error, reply);
                    if job.external_headless {
                        s.quick.auto_unlock.disarm();
                        reply.effects.push(Effect::ActivateWindow);
                    }
                }
                Ok(Decoded::Header { .. }) => unreachable!("header handled off-lock"),
                Ok(Decoded::Migratable {
                    source_version,
                    target_version,
                    identity,
                    bytes,
                }) => {
                    self.clear_pending_migration_in(s, reply);
                    let id = s.token();
                    s.access.pending_migration =
                        Some(super::super::super::migrate::PendingMigration {
                            id,
                            file_name: selected.display_name.clone(),
                            source_identity: identity,
                            source_version,
                            target_version,
                            source_kdf: Some(crate::KdfKind::AesKdf),
                            source_bytes: bytes,
                            key_file: None,
                            key_file_canonical: None,
                        });
                    s.access.issue = None;
                    reply.events.push(Event::AccessChanged);
                }
                Ok(Decoded::NeedKey { file, task }) => {
                    self.queue_unlock_key_file(s, &job, file, task, reply);
                }
                Ok(Decoded::Unlocked(_)) => unreachable!("unlocked handled off-lock"),
            }
        } else {
            self.diagnostics.record(
                DiagnosticEvent::new(
                    DiagnosticLevel::WARN,
                    job.op,
                    DiagnosticStage::LateReceipt,
                    DiagnosticOutcome::Revoked,
                    job.op_id,
                )
                .vault(job.vault_id.clone())
                .related_op(job.related_op_id),
            );
        }
        self.release_access_refs(
            s,
            selected
                .source
                .local_reference()
                .map(str::to_owned)
                .into_iter()
                .collect(),
            reply,
        );
    }

    fn queue_unlock_key_file(
        &self,
        s: &mut State,
        job: &Job,
        file: FileSelection,
        task: Task,
        reply: &mut Reply,
    ) {
        self.diagnostics.record(
            DiagnosticEvent::new(
                DiagnosticLevel::INFO,
                job.op,
                DiagnosticStage::FileRead,
                DiagnosticOutcome::Started,
                job.op_id,
            )
            .vault(job.vault_id.clone())
            .related_op(job.related_op_id)
            .meta(DiagnosticMeta {
                has_key_file: Some(true),
                ..DiagnosticMeta::default()
            }),
        );
        let mut next_job = Job::new(
            s.epoch,
            job.op_id,
            job.vault_id.clone(),
            job.related_op_id,
            task,
        );
        next_job.external_headless = job.external_headless;
        s.begin(self, next_job, file, reply);
    }
}
