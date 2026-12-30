//! Saves one learned desktop Auto-Type window association through the authenticated save transaction.
use keepass::Database;
use keepass::db::{AutoType, AutoTypeAssociation, EntryId, Times};

use super::{Core, Error, Event, Operation, Reply, State, Token};
use crate::kdbx::writer::{WriteError, history::HistoryLimits};
use crate::session::Unlocked;

#[derive(Clone)]
pub(in crate::session) struct AutoTypeAssociationOperation {
    pub(in crate::session) snapshot: Token,
    pub(in crate::session) entry_id: EntryId,
    pub(in crate::session) pattern: String,
}

impl AutoTypeAssociationOperation {
    pub(super) fn is_current(&self, vault: &Unlocked) -> bool {
        vault.snapshot == self.snapshot
    }

    pub(super) fn entry_id(&self) -> EntryId {
        self.entry_id
    }

    pub(super) fn apply(&self, database: &mut Database) -> Result<(), WriteError> {
        let needle = self.pattern.trim().to_lowercase();
        if needle.is_empty() {
            return Err(WriteError::Edit);
        }
        crate::kdbx::check_database_limits(database).map_err(|_| WriteError::ResourceLimit)?;
        let limits = HistoryLimits::read(database)?;
        let mut entry = database.entry_mut(self.entry_id).ok_or(WriteError::Edit)?;
        if let Some(at) = entry.autotype.as_ref()
            && at.enabled
            && at
                .associations
                .iter()
                .any(|assoc| assoc.window.trim().to_lowercase() == needle)
        {
            return Ok(());
        }
        let history = entry.history.take();
        let previous = (*entry).clone();
        entry.history = history;
        entry.history.get_or_insert_default().append_entry(previous);
        let autotype = entry.autotype.get_or_insert_with(|| AutoType {
            enabled: true,
            default_sequence: None,
            data_transfer_obfuscation: Default::default(),
            associations: Vec::new(),
        });
        autotype.enabled = true;
        if !autotype
            .associations
            .iter()
            .any(|assoc| assoc.window.trim().to_lowercase() == needle)
        {
            autotype.associations.push(AutoTypeAssociation {
                window: self.pattern.clone(),
                sequence: String::new(),
            });
        }
        entry.times.last_modification = Some(Times::now());
        limits.trim(database, self.entry_id)?;
        crate::kdbx::check_database_limits(database).map_err(|_| WriteError::ResourceLimit)
    }

    pub(super) fn event(&self, database: &Database, session: &str) -> Option<Event> {
        Some(Event::AutoTypeAssociationSaved {
            entry: format!("{session}/{}", self.entry_id.uuid()),
            group: database
                .entry(self.entry_id)?
                .parent()
                .id()
                .uuid()
                .to_string(),
        })
    }
}

impl Core {
    pub(in crate::session) fn start_autotype_association_save(
        &self,
        state: &mut State,
        session: &str,
        operation: AutoTypeAssociationOperation,
    ) -> Result<Reply, Error> {
        let vault = super::save_workspace(state, session)?;
        if !operation.is_current(vault) {
            return Err(Error::Stale);
        }
        let original = state.non_draft_source(session)?;
        self.start_save(
            state,
            session,
            Operation::AutoTypeAssociation(operation),
            original,
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use keepass::db::fields;

    fn sample_database() -> (Database, EntryId) {
        let mut db = Database::new();
        let entry_id = {
            let mut root = db.root_mut();
            let mut entry = root.add_entry();
            entry.set_unprotected(fields::TITLE, "VPN Client");
            entry.set_unprotected(fields::USERNAME, "alice");
            entry.set_protected(fields::PASSWORD, "synthetic-pw");
            entry.id()
        };
        (db, entry_id)
    }

    #[test]
    fn apply_appends_association_records_history_and_deduplicates_case_insensitively() {
        let (mut db, entry_id) = sample_database();
        let op = AutoTypeAssociationOperation {
            snapshot: 1,
            entry_id,
            pattern: "*CorpVPN*".into(),
        };
        op.apply(&mut db).unwrap();
        let entry = db.entry(entry_id).unwrap();
        assert_eq!(
            entry.history.as_ref().map_or(0, |h| h.get_entries().len()),
            1
        );
        let at = entry.autotype.as_ref().unwrap();
        assert!(at.enabled);
        assert_eq!(at.associations.len(), 1);
        assert_eq!(at.associations[0].window, "*CorpVPN*");
        assert_eq!(at.associations[0].sequence, "");

        let dup = AutoTypeAssociationOperation {
            snapshot: 2,
            entry_id,
            pattern: "*corpvpn*".into(),
        };
        dup.apply(&mut db).unwrap();
        let entry = db.entry(entry_id).unwrap();
        assert_eq!(
            entry.history.as_ref().map_or(0, |h| h.get_entries().len()),
            1
        );
        assert_eq!(entry.autotype.as_ref().unwrap().associations.len(), 1);
    }
}
