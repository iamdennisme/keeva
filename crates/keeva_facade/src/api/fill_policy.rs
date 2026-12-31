//! Unified Autofill & Auto-Type policy queries and authenticated save commands.

use keeva_core::{
    FillPolicy, FillPolicyImpact, GroupFillPolicyView as CoreGroupFillPolicyView,
    InheritedFillPolicy, PolicyAssignment, UrlMatchMode, save,
};

use super::session::core;
use super::ui::dispatch_reply_wait_events;
use super::workspace_save::{DraftSaveIssueView, last_save_event, save_issue_from_event};

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum UrlMatchModeView {
    #[default]
    Domain,
    Host,
    Url,
}

impl From<UrlMatchMode> for UrlMatchModeView {
    fn from(mode: UrlMatchMode) -> Self {
        match mode {
            UrlMatchMode::Domain => Self::Domain,
            UrlMatchMode::Host => Self::Host,
            UrlMatchMode::Url => Self::Url,
        }
    }
}

impl From<UrlMatchModeView> for UrlMatchMode {
    fn from(mode: UrlMatchModeView) -> Self {
        match mode {
            UrlMatchModeView::Domain => Self::Domain,
            UrlMatchModeView::Host => Self::Host,
            UrlMatchModeView::Url => Self::Url,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct FillPolicyView {
    pub id: String,
    pub name: String,
    pub builtin: bool,
    pub autotype_enabled: bool,
    pub autotype_sequence: String,
    pub url_match_mode: UrlMatchModeView,
}

impl From<FillPolicy> for FillPolicyView {
    fn from(value: FillPolicy) -> Self {
        Self {
            id: value.id,
            name: value.name,
            builtin: value.builtin,
            autotype_enabled: value.autotype_enabled,
            autotype_sequence: value.autotype_sequence,
            url_match_mode: value.url_match_mode.into(),
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct FillPolicyImpactView {
    pub affected_groups: u64,
    pub affected_entries: u64,
}

impl From<FillPolicyImpact> for FillPolicyImpactView {
    fn from(value: FillPolicyImpact) -> Self {
        Self {
            affected_groups: value.affected_groups,
            affected_entries: value.affected_entries,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct InheritedFillPolicyView {
    pub effective_autotype_enabled: bool,
    pub disabled_by_group_name: Option<String>,
    pub effective_sequence: String,
    pub effective_url_match_mode: UrlMatchModeView,
    pub source_policy_id: Option<String>,
    pub source_group_name: Option<String>,
}

impl From<InheritedFillPolicy> for InheritedFillPolicyView {
    fn from(value: InheritedFillPolicy) -> Self {
        Self {
            effective_autotype_enabled: value.effective_autotype_enabled,
            disabled_by_group_name: value.disabled_by_group_name,
            effective_sequence: value.effective_sequence,
            effective_url_match_mode: value.effective_url_match_mode.into(),
            source_policy_id: value.source_policy_id,
            source_group_name: value.source_group_name,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum PolicyAssignmentView {
    Inherit,
    Policy {
        policy_id: String,
    },
    Custom {
        autotype_enabled: Option<bool>,
        autotype_sequence: Option<String>,
        url_match_mode: Option<UrlMatchModeView>,
    },
}

impl From<PolicyAssignment> for PolicyAssignmentView {
    fn from(value: PolicyAssignment) -> Self {
        match value {
            PolicyAssignment::Inherit => Self::Inherit,
            PolicyAssignment::Policy { policy_id } => Self::Policy { policy_id },
            PolicyAssignment::Custom {
                autotype_enabled,
                autotype_sequence,
                url_match_mode,
            } => Self::Custom {
                autotype_enabled,
                autotype_sequence,
                url_match_mode: url_match_mode.map(Into::into),
            },
        }
    }
}

impl From<PolicyAssignmentView> for PolicyAssignment {
    fn from(value: PolicyAssignmentView) -> Self {
        match value {
            PolicyAssignmentView::Inherit => Self::Inherit,
            PolicyAssignmentView::Policy { policy_id } => Self::Policy { policy_id },
            PolicyAssignmentView::Custom {
                autotype_enabled,
                autotype_sequence,
                url_match_mode,
            } => Self::Custom {
                autotype_enabled,
                autotype_sequence,
                url_match_mode: url_match_mode.map(Into::into),
            },
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct GroupFillPolicyView {
    pub group_id: String,
    pub group_name: String,
    pub assignment: PolicyAssignmentView,
    pub inherited: InheritedFillPolicyView,
    pub inheriting_entries: u64,
    pub overridden_entries: u64,
}

impl From<CoreGroupFillPolicyView> for GroupFillPolicyView {
    fn from(value: CoreGroupFillPolicyView) -> Self {
        Self {
            group_id: value.group_id,
            group_name: value.group_name,
            assignment: value.assignment.into(),
            inherited: value.inherited.into(),
            inheriting_entries: value.inheriting_entries,
            overridden_entries: value.overridden_entries,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SaveFillPolicyInput {
    pub id: Option<String>,
    pub name: String,
    pub autotype_enabled: bool,
    pub autotype_sequence: String,
    pub url_match_mode: UrlMatchModeView,
}

fn policy_saved_from_events(
    events: Vec<keeva_core::Event>,
) -> Result<FillPolicyImpactView, DraftSaveIssueView> {
    match last_save_event(events) {
        Some(save::Event::FillPolicySaved {
            affected_groups,
            affected_entries,
        }) => Ok(FillPolicyImpactView {
            affected_groups,
            affected_entries,
        }),
        other => Err(save_issue_from_event(other)),
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn fill_policies(session: String) -> Result<Vec<FillPolicyView>, DraftSaveIssueView> {
    Ok(core()
        .fill_policies(&session)?
        .into_iter()
        .map(Into::into)
        .collect())
}

#[flutter_rust_bridge::frb(sync)]
pub fn fill_policy_impact(
    session: String,
    policy_id: String,
) -> Result<FillPolicyImpactView, DraftSaveIssueView> {
    Ok(core().fill_policy_impact(&session, &policy_id)?.into())
}

#[flutter_rust_bridge::frb(sync)]
pub fn group_fill_policy(
    session: String,
    group_id: String,
) -> Result<GroupFillPolicyView, DraftSaveIssueView> {
    Ok(core().group_fill_policy(&session, &group_id)?.into())
}

pub fn save_fill_policy(
    session: String,
    input: SaveFillPolicyInput,
) -> Result<FillPolicyImpactView, DraftSaveIssueView> {
    let reply = core().save_fill_policy(
        &session,
        input.id,
        input.name,
        input.autotype_enabled,
        input.autotype_sequence,
        input.url_match_mode.into(),
    )?;
    policy_saved_from_events(dispatch_reply_wait_events(reply))
}

pub fn delete_fill_policy(
    session: String,
    policy_id: String,
) -> Result<FillPolicyImpactView, DraftSaveIssueView> {
    let reply = core().delete_fill_policy(&session, policy_id)?;
    policy_saved_from_events(dispatch_reply_wait_events(reply))
}

pub fn set_group_fill_policy(
    session: String,
    group_id: String,
    assignment: PolicyAssignmentView,
    reset_overridden_entries: bool,
) -> Result<FillPolicyImpactView, DraftSaveIssueView> {
    let reply = core().set_group_fill_policy(
        &session,
        group_id,
        assignment.into(),
        reset_overridden_entries,
    )?;
    policy_saved_from_events(dispatch_reply_wait_events(reply))
}
