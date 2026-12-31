//! Saves one learned Android `androidapp://<package>` association through the authenticated save transaction.
use keepass::Database;
use keepass::db::{EntryId, Times, fields};

use super::{Core, Error, Event, Operation, Reply, State, Token};
use crate::autofill::lookup::{CachedUrl, collect_extra_system_urls};
use crate::autofill::system::allowlist::sanitize_package_name;
use crate::kdbx::writer::{WriteError, history::HistoryLimits};
use crate::session::Unlocked;

#[derive(Clone)]
pub(in crate::session) struct SystemAppAssociationOperation {
    pub(in crate::session) snapshot: Token,
    pub(in crate::session) entry_id: EntryId,
    pub(in crate::session) app_id: String,
}

impl SystemAppAssociationOperation {
    pub(super) fn is_current(&self, vault: &Unlocked) -> bool {
        vault.snapshot == self.snapshot
    }

    pub(super) fn entry_id(&self) -> EntryId {
        self.entry_id
    }

    pub(super) fn apply(&self, database: &mut Database) -> Result<(), WriteError> {
        let app_id = sanitize_package_name(Some(&self.app_id)).ok_or(WriteError::Edit)?;
        let target_url = format!("androidapp://{app_id}");
        crate::kdbx::check_database_limits(database).map_err(|_| WriteError::ResourceLimit)?;
        let limits = HistoryLimits::read(database)?;
        let already_linked = {
            let entry = database.entry(self.entry_id).ok_or(WriteError::Edit)?;
            let standard_linked = entry
                .fields
                .get(fields::URL)
                .filter(|v| !v.is_protected())
                .is_some_and(|v| {
                    CachedUrl::parse(v.get().as_str()) == CachedUrl::AndroidApp(app_id.clone())
                });
            let extra_linked = collect_extra_system_urls(&entry)
                .iter()
                .any(|u| *u == CachedUrl::AndroidApp(app_id.clone()));
            standard_linked || extra_linked
        };
        if already_linked {
            return Ok(());
        }
        let mut entry = database.entry_mut(self.entry_id).ok_or(WriteError::Edit)?;
        let history = entry.history.take();
        let previous = (*entry).clone();
        entry.history = history;
        entry.history.get_or_insert_default().append_entry(previous);

        let standard_empty = entry
            .fields
            .get(fields::URL)
            .is_none_or(|v| !v.is_protected() && v.get().as_str().trim().is_empty());
        if standard_empty {
            entry.set_unprotected(fields::URL, &target_url);
        } else {
            let key = next_kp2a_url_key(|k| entry.fields.contains_key(k));
            entry.set_unprotected(&key, &target_url);
        }
        entry.times.last_modification = Some(Times::now());
        limits.trim(database, self.entry_id)?;
        crate::kdbx::check_database_limits(database).map_err(|_| WriteError::ResourceLimit)
    }

    pub(super) fn event(&self, database: &Database, session: &str) -> Option<Event> {
        Some(Event::SystemAppAssociationSaved {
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

fn next_kp2a_url_key(has_key: impl Fn(&str) -> bool) -> String {
    if !has_key("KP2A_URL") {
        return "KP2A_URL".to_owned();
    }
    let mut index = 2usize;
    loop {
        let candidate = format!("KP2A_URL_{index}");
        if !has_key(&candidate) {
            return candidate;
        }
        index += 1;
    }
}

impl Core {
    pub(in crate::session) fn start_system_app_association_save(
        &self,
        state: &mut State,
        session: &str,
        operation: SystemAppAssociationOperation,
    ) -> Result<Reply, Error> {
        let vault = super::save_workspace(state, session)?;
        if !operation.is_current(vault) {
            return Err(Error::Stale);
        }
        let original = state.non_draft_source(session)?;
        self.start_save(
            state,
            session,
            Operation::SystemAppAssociation(operation),
            original,
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample_database(url: Option<&str>) -> (Database, EntryId) {
        let mut db = Database::new();
        let entry_id = {
            let mut root = db.root_mut();
            let mut entry = root.add_entry();
            entry.set_unprotected(fields::TITLE, "Tax App");
            entry.set_unprotected(fields::USERNAME, "alice");
            entry.set_protected(fields::PASSWORD, "synthetic-pw");
            if let Some(url) = url {
                entry.set_unprotected(fields::URL, url);
            }
            entry.id()
        };
        (db, entry_id)
    }

    #[test]
    fn apply_writes_url_when_empty_and_kp2a_url_when_present_with_dedup() {
        let (mut db_empty, id_empty) = sample_database(None);
        SystemAppAssociationOperation {
            snapshot: 1,
            entry_id: id_empty,
            app_id: "cn.gov.chinatax.gt4.app".into(),
        }
        .apply(&mut db_empty)
        .unwrap();
        let entry = db_empty.entry(id_empty).unwrap();
        assert_eq!(
            entry.fields.get(fields::URL).map(|v| v.get().as_str()),
            Some("androidapp://cn.gov.chinatax.gt4.app")
        );
        assert_eq!(
            entry.history.as_ref().map_or(0, |h| h.get_entries().len()),
            1
        );

        let (mut db_web, id_web) = sample_database(Some("https://etax.chinatax.gov.cn"));
        SystemAppAssociationOperation {
            snapshot: 1,
            entry_id: id_web,
            app_id: "cn.gov.chinatax.gt4.app".into(),
        }
        .apply(&mut db_web)
        .unwrap();
        let entry = db_web.entry(id_web).unwrap();
        assert_eq!(
            entry.fields.get(fields::URL).map(|v| v.get().as_str()),
            Some("https://etax.chinatax.gov.cn")
        );
        assert_eq!(
            entry.fields.get("KP2A_URL").map(|v| v.get().as_str()),
            Some("androidapp://cn.gov.chinatax.gt4.app")
        );
        assert_eq!(
            entry.history.as_ref().map_or(0, |h| h.get_entries().len()),
            1
        );

        // Idempotent no-op when already linked.
        SystemAppAssociationOperation {
            snapshot: 2,
            entry_id: id_web,
            app_id: "cn.gov.chinatax.gt4.app".into(),
        }
        .apply(&mut db_web)
        .unwrap();
        let entry = db_web.entry(id_web).unwrap();
        assert!(!entry.fields.contains_key("KP2A_URL_2"));
        assert_eq!(
            entry.history.as_ref().map_or(0, |h| h.get_entries().len()),
            1
        );

        // Second distinct app uses KP2A_URL_2.
        SystemAppAssociationOperation {
            snapshot: 3,
            entry_id: id_web,
            app_id: "com.example.other".into(),
        }
        .apply(&mut db_web)
        .unwrap();
        let entry = db_web.entry(id_web).unwrap();
        assert_eq!(
            entry.fields.get("KP2A_URL_2").map(|v| v.get().as_str()),
            Some("androidapp://com.example.other")
        );
        assert_eq!(
            entry.history.as_ref().map_or(0, |h| h.get_entries().len()),
            2
        );
    }
}
