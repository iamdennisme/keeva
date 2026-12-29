//! Unified credential save transaction used by both browser extensions and Android.
use keepass::Database;
use keepass::db::{EntryId, Times, fields};
use zeroize::{Zeroize, Zeroizing};

use super::{Core, Error, Event, Operation, Reply, State, Token};
use crate::kdbx::writer::{WriteError, history::HistoryLimits};
use crate::session::Unlocked;

#[derive(Clone)]
pub(crate) struct CredentialSaveOperation {
    pub(crate) save_id: String,
    pub(crate) snapshot: Token,
    pub(crate) target: CredentialSaveTargetOp,
    pub(crate) password: Zeroizing<String>,
}

#[derive(Clone)]
pub(crate) enum CredentialSaveTargetOp {
    UpdateExisting {
        entry_id: EntryId,
        username: Option<String>,
    },
    NewLogin {
        entry_id: EntryId,
        title: String,
        username: String,
        url: String,
    },
}

pub(crate) struct VerifiedCredentialSave {
    pub(crate) save_id: String,
    pub(crate) epoch: u64,
    pub(crate) library: String,
    pub(crate) old_snapshot: Token,
    pub(crate) new_snapshot: Token,
    pub(crate) entry_id: EntryId,
    pub(crate) entry_ref: String,
    pub(crate) group_ref: String,
    pub(crate) updated: bool,
}

impl CredentialSaveOperation {
    pub(super) fn revoke(&mut self) {
        self.password.zeroize();
    }

    pub(super) fn entry_id(&self) -> EntryId {
        match self.target {
            CredentialSaveTargetOp::UpdateExisting { entry_id, .. }
            | CredentialSaveTargetOp::NewLogin { entry_id, .. } => entry_id,
        }
    }

    pub(super) fn updated(&self) -> bool {
        matches!(self.target, CredentialSaveTargetOp::UpdateExisting { .. })
    }

    pub(super) fn is_current(&self, vault: &Unlocked) -> bool {
        vault.snapshot == self.snapshot
    }

    pub(super) fn apply(&self, database: &mut Database) -> Result<(), WriteError> {
        match &self.target {
            CredentialSaveTargetOp::UpdateExisting { entry_id, username } => {
                crate::kdbx::check_database_limits(database)
                    .map_err(|_| WriteError::ResourceLimit)?;
                let limits = HistoryLimits::read(database)?;
                let mut entry = database.entry_mut(*entry_id).ok_or(WriteError::Edit)?;
                let history = entry.history.take();
                let previous = (*entry).clone();
                entry.history = history;
                entry.history.get_or_insert_default().append_entry(previous);
                entry.set_protected(fields::PASSWORD, self.password.as_str());
                if let Some(u) = username.as_deref().filter(|u| !u.is_empty()) {
                    let current_empty = entry
                        .fields
                        .get(fields::USERNAME)
                        .is_none_or(|v| v.get().trim().is_empty());
                    if current_empty {
                        entry.set_unprotected(fields::USERNAME, u);
                    }
                }
                entry.times.last_modification = Some(Times::now());
                limits.trim(database, *entry_id)?;
                crate::kdbx::check_database_limits(database).map_err(|_| WriteError::ResourceLimit)
            }
            CredentialSaveTargetOp::NewLogin {
                entry_id,
                title,
                username,
                url,
            } => {
                let mut root = database.root_mut();
                let mut entry = root
                    .add_entry_with_id(*entry_id)
                    .map_err(|_| WriteError::Edit)?;
                entry.set_unprotected(fields::TITLE, title.as_str());
                entry.set_unprotected(fields::USERNAME, username.as_str());
                entry.set_unprotected(fields::URL, url.as_str());
                entry.set_protected(fields::PASSWORD, self.password.as_str());
                Ok(())
            }
        }
    }

    pub(super) fn event(&self, database: &Database, session: &str) -> Option<Event> {
        Some(Event::CredentialSaved {
            save_id: self.save_id.clone(),
            entry: format!("{session}/{}", self.entry_id().uuid()),
            group: database
                .entry(self.entry_id())?
                .parent()
                .id()
                .uuid()
                .to_string(),
            updated: self.updated(),
        })
    }
}

impl Core {
    /// Retry only the authenticated readback of one unresolved credential save.
    /// Never issue another write.
    pub fn retry_credential_save_readback(
        &self,
        session: &str,
        save_id: &str,
    ) -> Result<Reply, Error> {
        self.with(|state| {
            super::save_workspace(state, session)?;
            let pending = state.save.pending.as_ref().ok_or(Error::Stale)?;
            if !pending.is_unresolved() {
                return Err(Error::Busy);
            }
            if !matches!(
                &pending.operation,
                Operation::CredentialSave(operation) if operation.save_id == save_id
            ) {
                return Err(Error::Stale);
            }
            self.retry_save(state, session, |operation| {
                matches!(
                    operation,
                    Operation::CredentialSave(operation) if operation.save_id == save_id
                )
            })?
            .ok_or(Error::Stale)
        })
    }

    pub(in crate::session) fn start_credential_save(
        &self,
        state: &mut State,
        session: &str,
        operation: CredentialSaveOperation,
    ) -> Result<Reply, Error> {
        let vault = super::save_workspace(state, session)?;
        if !operation.is_current(vault) {
            return Err(Error::Stale);
        }
        let original = state.non_draft_source(session)?;
        let reply = self.start_save(
            state,
            session,
            Operation::CredentialSave(operation),
            original,
        )?;
        state.save.verified_credential = None;
        state.save.failed_credential = None;
        Ok(reply)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::session::{Effect, FileIdentity, FileRead, Outcome};
    use keepass::{DatabaseKey, config::KdfConfig};

    const NEW_PASS: &str = "Synthetic-New-Password-99!";

    fn read(core: &Core, reply: Reply, bytes: &[u8], identity: &FileIdentity) -> Reply {
        let token = reply
            .effects
            .into_iter()
            .find_map(|effect| match effect {
                Effect::ReadFile { token, .. } => Some(token),
                _ => None,
            })
            .expect("authenticated save must request a file read");
        core.report_save_receipt(
            Outcome::FileRead {
                token,
                result: Ok(FileRead {
                    bytes: Zeroizing::new(bytes.to_vec()),
                    identity: Some(identity.clone()),
                    writable: Some(true),
                }),
            },
            None,
        )
    }

    #[test]
    fn update_existing_appends_history_preserves_fields_and_fills_blank_username() {
        let mut db = Database::new();
        db.config.kdf_config = KdfConfig::Aes { rounds: 10 };
        let id = {
            let mut root = db.root_mut();
            let mut entry = root.add_entry();
            entry.set_unprotected(fields::TITLE, "Synthetic account");
            entry.set_unprotected(fields::USERNAME, "");
            entry.set_unprotected(fields::URL, "https://example.test/account");
            entry.set_protected(fields::PASSWORD, "Old-Synthetic-Pass");
            entry.set_unprotected("Synthetic custom", "Preserved custom");
            entry.tags = vec!["synthetic-tag".into()];
            entry.times.last_modification = Some(Times::epoch());
            entry.id()
        };
        let mut bytes = Vec::new();
        db.save(
            &mut bytes,
            DatabaseKey::new().with_password(crate::session::tests::PASSWORD),
        )
        .unwrap();
        let core = Core::new();
        let dir = tempfile::tempdir().unwrap();
        core.start(std::sync::Arc::new(keeva_platform::MemoryAppStorage::new()));
        crate::session::tests::unlock_fixture(
            &core,
            dir.path(),
            &bytes,
            crate::session::tests::PASSWORD,
            0,
        );
        let (session, old_snapshot) = core.with(|state| {
            let live = state.unlocked.as_ref().unwrap();
            (live.workspace.clone(), live.snapshot)
        });
        let identity = FileIdentity {
            scope: "test".into(),
            value: "fixture".into(),
        };
        let reply = core
            .with(|state| {
                core.start_credential_save(
                    state,
                    &session,
                    CredentialSaveOperation {
                        save_id: "synthetic-cred-update".into(),
                        snapshot: old_snapshot,
                        target: CredentialSaveTargetOp::UpdateExisting {
                            entry_id: id,
                            username: Some("alice@example.test".into()),
                        },
                        password: Zeroizing::new(NEW_PASS.into()),
                    },
                )
            })
            .expect("credential save must start");
        let candidate = read(&core, reply, &bytes, &identity);
        let (token, candidate) = candidate
            .effects
            .into_iter()
            .find_map(|effect| match effect {
                Effect::AtomicReplace { token, bytes, .. } => Some((token, bytes)),
                _ => None,
            })
            .expect("must request atomic replacement");
        let decoded = Database::open(
            &mut candidate.as_slice(),
            DatabaseKey::new().with_password(crate::session::tests::PASSWORD),
        )
        .unwrap();
        let entry = decoded.entry(id).unwrap();
        assert!(
            entry
                .fields
                .get(fields::PASSWORD)
                .is_some_and(|v| v.is_protected() && v.get() == NEW_PASS)
        );
        assert!(
            entry
                .fields
                .get(fields::USERNAME)
                .is_some_and(|v| !v.is_protected() && v.get() == "alice@example.test")
        );
        assert!(
            entry
                .fields
                .get("Synthetic custom")
                .is_some_and(|v| !v.is_protected() && v.get() == "Preserved custom")
        );
        assert_ne!(entry.times.last_modification, Some(Times::epoch()));
        let history = entry
            .history
            .as_ref()
            .expect("update must append previous entry to history");
        assert_eq!(history.get_entries().len(), 1);
        assert_eq!(
            history.get_entries()[0]
                .fields
                .get(fields::PASSWORD)
                .map(|v| v.get().as_str()),
            Some("Old-Synthetic-Pass")
        );
        assert!(core.claim_effect(token));
        let published = FileIdentity {
            scope: "test".into(),
            value: "published".into(),
        };
        let reply = core.report_save_receipt(
            Outcome::FileReplaced {
                token,
                result: Ok(Some(published.clone())),
            },
            None,
        );
        let reply = read(&core, reply, &candidate, &published);
        assert!(reply.events.iter().any(|event| matches!(
            event,
            crate::session::Event::Save(super::super::Event::CredentialSaved {
                save_id,
                updated: true,
                ..
            }) if save_id == "synthetic-cred-update"
        )));
        core.with(|state| {
            let receipt = state
                .save
                .verified_credential
                .as_ref()
                .expect("verified receipt recorded");
            assert_eq!(receipt.save_id, "synthetic-cred-update");
            assert!(receipt.updated);
            assert_eq!(receipt.entry_id, id);
        });
    }

    #[test]
    fn new_login_creates_root_entry_with_protected_password_and_lock_scrubs_pending() {
        let bytes = crate::session::tests::fixture();
        let core = Core::new();
        let dir = tempfile::tempdir().unwrap();
        core.start(std::sync::Arc::new(keeva_platform::MemoryAppStorage::new()));
        crate::session::tests::unlock_fixture(
            &core,
            dir.path(),
            &bytes,
            crate::session::tests::PASSWORD,
            0,
        );
        let (session, snapshot, root) = core.with(|state| {
            let live = state.unlocked.as_ref().unwrap();
            (
                live.workspace.clone(),
                live.snapshot,
                live.database.root().id(),
            )
        });
        let id = EntryId::new();
        let reply = core
            .with(|state| {
                core.start_credential_save(
                    state,
                    &session,
                    CredentialSaveOperation {
                        save_id: "synthetic-cred-new".into(),
                        snapshot,
                        target: CredentialSaveTargetOp::NewLogin {
                            entry_id: id,
                            title: "Synthetic Site".into(),
                            username: "bob@example.test".into(),
                            url: "https://example.test/signup".into(),
                        },
                        password: Zeroizing::new(NEW_PASS.into()),
                    },
                )
            })
            .unwrap();
        let identity = FileIdentity {
            scope: "test".into(),
            value: "fixture".into(),
        };
        let reply = read(&core, reply, &bytes, &identity);
        let (token, candidate) = reply
            .effects
            .into_iter()
            .find_map(|effect| match effect {
                Effect::AtomicReplace { token, bytes, .. } => Some((token, bytes)),
                _ => None,
            })
            .unwrap();
        let decoded = Database::open(
            &mut candidate.as_slice(),
            DatabaseKey::new().with_password(crate::session::tests::PASSWORD),
        )
        .unwrap();
        let entry = decoded.entry(id).expect("new entry created");
        assert_eq!(entry.parent().id(), root);
        assert_eq!(entry.fields.len(), 4);
        assert!(
            entry
                .fields
                .get(fields::PASSWORD)
                .is_some_and(|v| v.is_protected() && v.get() == NEW_PASS)
        );
        assert!(core.claim_effect(token));
        core.lock();
        core.with(|state| {
            let pending = state.save.pending.as_ref().expect("claimed write retained");
            let Operation::CredentialSave(op) = &pending.operation else {
                panic!("expected CredentialSave operation");
            };
            assert!(op.password.is_empty(), "lock must scrub pending password");
        });
    }
}
