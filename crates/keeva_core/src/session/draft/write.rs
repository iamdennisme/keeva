//! Prepare and authenticate an encrypted draft candidate before publication.
use keepass::db::{Entry, EntryId, Times, Value};

use super::{model::reserved, *};
use crate::kdbx::{
    MAX_BINARY_BYTES, MAX_DATABASE_BYTES, check_database_limits,
    writer::{CertifiedSource, PreparedCandidate, WriteError, history::HistoryLimits},
};
use crate::session::totp;

#[derive(Debug, PartialEq, Eq)]
pub(in crate::session) enum CandidateError {
    Draft(Error),
    NoChanges,
    Write(WriteError),
}

struct AttachmentAddition<'a> {
    name: &'a str,
    bytes: Zeroizing<Vec<u8>>,
}

impl From<Error> for CandidateError {
    fn from(error: Error) -> Self {
        Self::Draft(error)
    }
}

impl From<WriteError> for CandidateError {
    fn from(error: WriteError) -> Self {
        Self::Write(error)
    }
}

impl Core {
    pub(in crate::session) fn prepare_draft_candidate(
        &self,
        session: &str,
        revision: &Revision,
        identity: &FileIdentity,
        encrypted: &[u8],
    ) -> Result<PreparedCandidate, CandidateError> {
        if encrypted.len() > MAX_DATABASE_BYTES {
            return Err(WriteError::ResourceLimit.into());
        }
        let base: [u8; 32] = Sha256::digest(encrypted).into();
        let (binding, payload, digest, key_file, kdf_key) = self.with(|state| {
            let unlocked = authorized(state.unlocked.as_ref(), session)?;
            let auth = unlocked.draft_auth.as_ref().ok_or(Error::Unavailable)?;
            let record = unlocked.drafts.current_record(session, auth, revision)?;
            let key_file = auth.authorized_source_factor(identity, &base)?;
            if !record.binding.dirty {
                return Err(CandidateError::NoChanges);
            }
            let payload = &record.payload;
            if payload.form.title_required() {
                return Err(Error::TitleRequired.into());
            }
            Ok((
                record.binding.clone(),
                payload.clone(),
                unlocked.digest.clone(),
                key_file,
                auth.kdf_key().cloned(),
            ))
        })?;

        // Preparation may reauthenticate and re-encrypt. Arm no write here, and
        // release the state lock so a system lock can revoke these results.
        let source = CertifiedSource::open_cached(
            encrypted,
            &digest,
            key_file.as_ref().map(|k| k.as_str()),
            kdf_key.as_ref(),
        )?;
        drop((digest, key_file, kdf_key));
        let additions = self.open_draft_attachments(session, revision, &payload.form)?;
        let candidate =
            source.prepare(|database| apply(database, &binding, &payload, &additions))?;
        self.with(|state| {
            let unlocked = authorized(state.unlocked.as_ref(), session)?;
            let auth = unlocked.draft_auth.as_ref().ok_or(Error::Unavailable)?;
            unlocked.drafts.current_record(session, auth, revision)?;
            Ok(candidate)
        })
    }

    fn open_draft_attachments<'a>(
        &self,
        session: &str,
        revision: &Revision,
        form: &'a Form,
    ) -> Result<Vec<AttachmentAddition<'a>>, Error> {
        let mut additions = Vec::new();
        for attachment in &form.attachments {
            let Some(id) = attachment.blob else { continue };
            let mut bytes = Zeroizing::new(Vec::new());
            bytes
                .try_reserve_exact(attachment.size)
                .map_err(|_| Error::Limit)?;
            for index in 0..attachment.size.div_ceil(CHUNK_BYTES) {
                // Fetch a bounded slice so a system lock never waits on the complete file.
                let chunk = self.with(|state| {
                    let unlocked = authorized(state.unlocked.as_ref(), session)?;
                    let auth = unlocked.draft_auth.as_ref().ok_or(Error::Unavailable)?;
                    unlocked.drafts.current_record(session, auth, revision)?;
                    unlocked
                        .drafts
                        .uploads
                        .open_chunk(revision.draft, id, index)
                })?;
                if chunk.len() > attachment.size.saturating_sub(bytes.len()) {
                    return Err(Error::ProtectionFailed);
                }
                bytes.extend_from_slice(&chunk);
            }
            if bytes.len() != attachment.size {
                return Err(Error::ProtectionFailed);
            }
            additions.push(AttachmentAddition {
                name: attachment.name.as_str(),
                bytes,
            });
        }
        Ok(additions)
    }
}

fn apply(
    database: &mut Database,
    binding: &Binding,
    payload: &Payload,
    additions: &[AttachmentAddition<'_>],
) -> Result<(), WriteError> {
    let form = &payload.form;
    let group = GroupId::from_uuid(form.group);
    if !editable_group(database, form.group) {
        return Err(WriteError::Edit);
    }
    let timestamp_custom_data = crate::autofill::policy::supports_custom_data_timestamps(database);
    let Some(uuid) = binding.entry else {
        let template = form.template.ok_or(WriteError::Edit)?;
        let id = EntryId::from_uuid(binding.draft);
        {
            let mut parent = database.group_mut(group).ok_or(WriteError::Edit)?;
            // Retry of this exact new draft prepares the same object identifier.
            let mut entry = parent.add_entry_with_id(id).map_err(|_| WriteError::Edit)?;
            set_form(&mut entry, payload, timestamp_custom_data);
            entry.set_unprotected("Keeva.Type", template.key());
        }
        return apply_attachments(database, id, &[], additions);
    };
    let id = EntryId::from_uuid(uuid);
    let entry = database.entry(id).ok_or(WriteError::Edit)?;
    let previous_parent = entry.parent().id();
    if !editable_group(database, previous_parent.uuid()) {
        return Err(WriteError::Edit);
    }

    let _ = counted_len(&(form, &payload.totp), MAX_DRAFT_BYTES)
        .map_err(|_| WriteError::ResourceLimit)?;

    let removals: Vec<_> = entry
        .attachments_named()
        .filter(|(name, _)| {
            !form
                .attachments
                .iter()
                .any(|item| item.name.as_str() == *name && item.blob.is_none())
        })
        .map(|(name, _)| Zeroizing::new(name.to_owned()))
        .collect();
    let limits = HistoryLimits::read(database)?;
    let mut entry = database.entry_mut(id).ok_or(WriteError::Edit)?;
    let history = entry.history.take();
    let previous = (*entry).clone();
    entry.history = history;
    entry.history.get_or_insert_default().append_entry(previous);
    set_form(&mut entry, payload, timestamp_custom_data);
    entry.times.last_modification = Some(Times::now());
    if previous_parent != group {
        entry.move_to(group).map_err(|_| WriteError::Edit)?;
        entry.times.location_changed = Some(Times::now());
    }
    apply_attachments(database, id, &removals, additions)?;
    limits.trim(database, id)
}

fn apply_attachments(
    database: &mut Database,
    id: EntryId,
    removals: &[Zeroizing<String>],
    additions: &[AttachmentAddition<'_>],
) -> Result<(), WriteError> {
    if removals.is_empty() && additions.is_empty() {
        return Ok(());
    }
    let mut total_bytes = database
        .iter_all_attachments()
        .try_fold(0_usize, |acc, att| acc.checked_add(att.data.len()))
        .ok_or(WriteError::ResourceLimit)?;
    for addition in additions {
        total_bytes = total_bytes
            .checked_add(addition.bytes.len())
            .ok_or(WriteError::ResourceLimit)?;
        if total_bytes > MAX_BINARY_BYTES {
            return Err(WriteError::ResourceLimit);
        }
    }
    let removals: Vec<_> = removals.iter().map(|name| name.as_str()).collect();
    let additions: Vec<_> = additions
        .iter()
        .map(|addition| (addition.name, addition.bytes.as_slice()))
        .collect();
    if !database.edit_entry_attachments_without_history(id, &removals, &additions) {
        return Err(WriteError::Edit);
    }
    check_database_limits(database).map_err(|_| WriteError::ResourceLimit)?;
    Ok(())
}

fn set_form(entry: &mut Entry, payload: &Payload, timestamp_custom_data: bool) {
    let form = &payload.form;
    entry.fields.retain(|name, _| {
        reserved(name) || form.fields.iter().any(|field| name == field.name.as_str())
    });
    for field in &form.fields {
        let name = field.name.as_str();
        let value = field.value.as_str();
        let unchanged = entry.fields.get(name).is_some_and(|stored| {
            stored.get() == value && stored.is_protected() == field.protected
        });
        if !unchanged {
            let value = if field.protected {
                Value::protected(value)
            } else {
                Value::unprotected(value)
            };
            entry.set(name, value);
        }
    }
    if !entry
        .tags
        .iter()
        .map(String::as_str)
        .eq(form.tags.iter().map(|tag| tag.as_str()))
    {
        entry.tags = form
            .tags
            .iter()
            .map(|tag| tag.as_str().to_owned())
            .collect();
    }
    match &payload.totp {
        TotpEdit::Unchanged => {}
        TotpEdit::Set(uri) => entry.set_protected(totp::FIELD, uri.as_str()),
        TotpEdit::Remove => {
            entry.fields.remove(totp::FIELD);
        }
    }
    if matches!(payload.passkey, PasskeyEdit::Remove) {
        crate::passkey::remove_passkey_fields(entry);
    }
    let at = &form.autotype;
    crate::autofill::policy::write_custom_string(
        &mut entry.custom_data,
        crate::autofill::policy::POLICY_ID_KEY,
        at.policy_id.as_deref(),
        timestamp_custom_data,
    );
    crate::autofill::policy::write_custom_string(
        &mut entry.custom_data,
        crate::autofill::policy::URL_MATCH_MODE_KEY,
        at.url_match_mode
            .map(crate::autofill::policy::UrlMatchMode::as_str),
        timestamp_custom_data,
    );
    let default_seq = if at.policy_id.is_some() {
        crate::autofill::policy::materialized_sequence(at.enabled, &at.default_sequence)
    } else {
        let trimmed = at.default_sequence.trim();
        (!trimmed.is_empty()).then(|| trimmed.to_owned())
    };
    let associations: Vec<keepass::db::AutoTypeAssociation> = at
        .associations
        .iter()
        .filter(|a| !a.window.trim().is_empty())
        .map(|a| keepass::db::AutoTypeAssociation {
            window: a.window.trim().to_owned(),
            sequence: a.sequence.trim().to_owned(),
        })
        .collect();
    let is_default_at =
        at.enabled && at.policy_id.is_none() && default_seq.is_none() && associations.is_empty();
    if entry.autotype.is_some() || !is_default_at {
        let obfuscation = entry
            .autotype
            .as_ref()
            .map(|a| a.data_transfer_obfuscation.clone())
            .unwrap_or_default();
        entry.autotype = Some(keepass::db::AutoType {
            enabled: at.enabled,
            default_sequence: default_seq,
            data_transfer_obfuscation: obfuscation,
            associations,
        });
    }
}

#[cfg(test)]
mod tests;
