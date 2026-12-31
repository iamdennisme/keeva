//! Authenticated save operation for unified Autofill & Auto-Type policies.
use keepass::Database;
use keepass::db::{EntryId, GroupId};
use uuid::Uuid;

use super::super::workspace;
use super::{Core, Error, Event, Operation, Reply, State, Token};
use crate::autofill::policy::{
    self, FillPolicy, FillPolicyImpact, GroupFillPolicyView, PolicyAssignment, PolicyError,
    UrlMatchMode,
};
use crate::kdbx::writer::{WriteError, history::HistoryLimits};

#[derive(Clone)]
pub(in crate::session) enum FillPolicyCommand {
    Save {
        id: Option<String>,
        name: String,
        autotype_enabled: bool,
        autotype_sequence: String,
        url_match_mode: UrlMatchMode,
    },
    Delete {
        id: String,
    },
    SetGroup {
        group_id: GroupId,
        assignment: PolicyAssignment,
        reset_overridden_entries: bool,
    },
    SetEntries {
        entry_ids: Vec<EntryId>,
        assignment: PolicyAssignment,
    },
}

#[derive(Clone)]
pub(in crate::session) struct FillPolicyOperation {
    pub(in crate::session) snapshot: Token,
    pub(in crate::session) command: FillPolicyCommand,
}

impl From<PolicyError> for Error {
    fn from(error: PolicyError) -> Self {
        match error {
            PolicyError::InvalidName => Self::PolicyInvalidName,
            PolicyError::DuplicateName => Self::PolicyDuplicateName,
            PolicyError::InvalidSequence => Self::PolicyInvalidSequence,
            PolicyError::NotFound => Self::PolicyNotFound,
            PolicyError::BuiltinImmutable => Self::PolicyBuiltinImmutable,
            PolicyError::Limit => Self::Limit,
            PolicyError::Write(WriteError::ResourceLimit) => Self::Limit,
            PolicyError::Write(WriteError::SourceChanged) => Self::Conflict,
            PolicyError::Write(_) => Self::Candidate,
        }
    }
}

impl FillPolicyOperation {
    pub(super) fn is_current(&self, vault: &super::super::Unlocked) -> bool {
        vault.snapshot == self.snapshot
    }

    pub(super) fn apply(&self, database: &mut Database) -> Result<(), WriteError> {
        crate::kdbx::check_database_limits(database).map_err(|_| WriteError::ResourceLimit)?;
        let limits = HistoryLimits::read(database)?;
        let res = match &self.command {
            FillPolicyCommand::Save {
                id,
                name,
                autotype_enabled,
                autotype_sequence,
                url_match_mode,
            } => policy::save_custom_policy(
                database,
                id.as_deref(),
                name,
                *autotype_enabled,
                autotype_sequence,
                *url_match_mode,
                &limits,
            )
            .map(|(_, impact)| impact),
            FillPolicyCommand::Delete { id } => policy::delete_custom_policy(database, id),
            FillPolicyCommand::SetGroup {
                group_id,
                assignment,
                reset_overridden_entries,
            } => policy::set_group_policy(
                database,
                *group_id,
                assignment,
                *reset_overridden_entries,
                &limits,
            ),
            FillPolicyCommand::SetEntries {
                entry_ids,
                assignment,
            } => policy::set_entries_policy(database, entry_ids, assignment, &limits),
        };
        if let Err(err) = res {
            return match err {
                PolicyError::Write(w) => Err(w),
                PolicyError::Limit => Err(WriteError::ResourceLimit),
                _ => Err(WriteError::Edit),
            };
        }
        crate::kdbx::check_database_limits(database).map_err(|_| WriteError::ResourceLimit)
    }

    pub(super) fn impact_on(&self, before: &Database) -> FillPolicyImpact {
        match &self.command {
            FillPolicyCommand::Save { id: Some(id), .. } => policy::policy_impact(before, id),
            FillPolicyCommand::Save { id: None, .. } => FillPolicyImpact::default(),
            FillPolicyCommand::Delete { id } => policy::policy_impact(before, id),
            FillPolicyCommand::SetGroup {
                group_id,
                reset_overridden_entries,
                ..
            } => {
                let entries = if *reset_overridden_entries {
                    policy::group_policy_view(before, *group_id).map_or(0, |v| v.overridden_entries)
                } else {
                    0
                };
                FillPolicyImpact {
                    affected_groups: 1,
                    affected_entries: entries,
                }
            }
            FillPolicyCommand::SetEntries { entry_ids, .. } => FillPolicyImpact {
                affected_groups: 0,
                affected_entries: entry_ids.len() as u64,
            },
        }
    }

    pub(super) fn event(&self, impact: FillPolicyImpact) -> Event {
        Event::FillPolicySaved {
            affected_groups: impact.affected_groups,
            affected_entries: impact.affected_entries,
        }
    }
}

fn parse_group_id(raw: &str) -> Result<GroupId, Error> {
    let uuid = Uuid::parse_str(raw.trim()).map_err(|_| Error::PolicyNotFound)?;
    Ok(GroupId::from_uuid(uuid))
}

fn parse_entry_id(session: &str, raw: &str) -> Result<EntryId, Error> {
    let trimmed = raw.trim();
    let uuid_str = trimmed
        .strip_prefix(&format!("{session}/"))
        .unwrap_or(trimmed);
    let uuid = Uuid::parse_str(uuid_str).map_err(|_| Error::PolicyNotFound)?;
    Ok(EntryId::from_uuid(uuid))
}

impl Core {
    pub fn fill_policies(&self, session: &str) -> Result<Vec<FillPolicy>, Error> {
        self.with(|state| {
            let vault = workspace::unlocked(state, session).map_err(|_| Error::Stale)?;
            Ok(policy::all_policies(&vault.database))
        })
    }

    pub fn fill_policy_impact(
        &self,
        session: &str,
        policy_id: &str,
    ) -> Result<FillPolicyImpact, Error> {
        self.with(|state| {
            let vault = workspace::unlocked(state, session).map_err(|_| Error::Stale)?;
            Ok(policy::policy_impact(&vault.database, policy_id))
        })
    }

    pub fn group_fill_policy(
        &self,
        session: &str,
        group_id: &str,
    ) -> Result<GroupFillPolicyView, Error> {
        let gid = parse_group_id(group_id)?;
        self.with(|state| {
            let vault = workspace::unlocked(state, session).map_err(|_| Error::Stale)?;
            policy::group_policy_view(&vault.database, gid).ok_or(Error::PolicyNotFound)
        })
    }

    fn start_fill_policy_command(
        &self,
        state: &mut State,
        session: &str,
        command: FillPolicyCommand,
    ) -> Result<Reply, Error> {
        let vault = super::save_workspace(state, session)?;
        let snapshot = vault.snapshot;
        // Pre-validate against the current snapshot so UI receives exact typed error codes.
        let limits = HistoryLimits::read(&vault.database).map_err(super::operation::write_error)?;
        let mut scratch = (*vault.database).clone();
        match &command {
            FillPolicyCommand::Save {
                id,
                name,
                autotype_enabled,
                autotype_sequence,
                url_match_mode,
            } => {
                policy::save_custom_policy(
                    &mut scratch,
                    id.as_deref(),
                    name,
                    *autotype_enabled,
                    autotype_sequence,
                    *url_match_mode,
                    &limits,
                )?;
            }
            FillPolicyCommand::Delete { id } => {
                policy::delete_custom_policy(&mut scratch, id)?;
            }
            FillPolicyCommand::SetGroup {
                group_id,
                assignment,
                reset_overridden_entries,
            } => {
                policy::set_group_policy(
                    &mut scratch,
                    *group_id,
                    assignment,
                    *reset_overridden_entries,
                    &limits,
                )?;
            }
            FillPolicyCommand::SetEntries {
                entry_ids,
                assignment,
            } => {
                policy::set_entries_policy(&mut scratch, entry_ids, assignment, &limits)?;
            }
        }
        let original = state.non_draft_source(session)?;
        self.start_save(
            state,
            session,
            Operation::FillPolicy(FillPolicyOperation { snapshot, command }),
            original,
        )
    }

    pub fn save_fill_policy(
        &self,
        session: &str,
        id: Option<String>,
        name: String,
        autotype_enabled: bool,
        autotype_sequence: String,
        url_match_mode: UrlMatchMode,
    ) -> Result<Reply, Error> {
        self.with(|state| {
            self.start_fill_policy_command(
                state,
                session,
                FillPolicyCommand::Save {
                    id,
                    name,
                    autotype_enabled,
                    autotype_sequence,
                    url_match_mode,
                },
            )
        })
    }

    pub fn delete_fill_policy(&self, session: &str, policy_id: String) -> Result<Reply, Error> {
        self.with(|state| {
            self.start_fill_policy_command(
                state,
                session,
                FillPolicyCommand::Delete { id: policy_id },
            )
        })
    }

    pub fn set_group_fill_policy(
        &self,
        session: &str,
        group_id: String,
        assignment: PolicyAssignment,
        reset_overridden_entries: bool,
    ) -> Result<Reply, Error> {
        let gid = parse_group_id(&group_id)?;
        self.with(|state| {
            self.start_fill_policy_command(
                state,
                session,
                FillPolicyCommand::SetGroup {
                    group_id: gid,
                    assignment,
                    reset_overridden_entries,
                },
            )
        })
    }

    pub fn set_entries_fill_policy(
        &self,
        session: &str,
        entry_ids: Vec<String>,
        assignment: PolicyAssignment,
    ) -> Result<Reply, Error> {
        let mut parsed = Vec::with_capacity(entry_ids.len());
        for raw in &entry_ids {
            parsed.push(parse_entry_id(session, raw)?);
        }
        self.with(|state| {
            self.start_fill_policy_command(
                state,
                session,
                FillPolicyCommand::SetEntries {
                    entry_ids: parsed,
                    assignment,
                },
            )
        })
    }
}
