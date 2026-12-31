//! Unified Autofill & Auto-Type policy catalog, KDBX persistence, and inheritance resolver.
//! Policies live in `Meta.CustomData` and materialize standard KDBX Auto-Type fields plus
//! `keeva.url_match_mode` on bound groups and entries so KeePass clients stay compatible.

use std::collections::{HashMap, HashSet};

use keepass::Database;
use keepass::db::{AutoType, CustomDataItem, CustomDataValue, EntryId, GroupId, Times};
use serde::{Deserialize, Serialize};

use super::autotype::DEFAULT_AUTOTYPE_SEQUENCE;
use super::requests::nonce;
use crate::kdbx::writer::{WriteError, history::HistoryLimits};
use crate::session::workspace::trash_groups;

pub const META_POLICIES_KEY: &str = "keeva.fill_policies.v1";
pub const POLICY_ID_KEY: &str = "keeva.fill_policy_id";
pub const URL_MATCH_MODE_KEY: &str = "keeva.url_match_mode";

pub const MAX_CUSTOM_POLICIES: usize = 64;
pub const MAX_POLICY_NAME_BYTES: usize = 128;
pub const MAX_POLICY_ID_BYTES: usize = 128;
pub const MAX_POLICY_SEQUENCE_BYTES: usize = 2048;

pub const BUILTIN_STANDARD_ID: &str = "builtin:standard";
pub const BUILTIN_TWO_STEP_ID: &str = "builtin:two_step";
pub const BUILTIN_WITH_TOTP_ID: &str = "builtin:with_totp";
pub const BUILTIN_EXACT_HOST_ID: &str = "builtin:exact_host";
pub const BUILTIN_FULL_URL_ID: &str = "builtin:full_url";
pub const BUILTIN_AUTOTYPE_DISABLED_ID: &str = "builtin:autotype_disabled";

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum UrlMatchMode {
    #[default]
    Domain,
    Host,
    Url,
}

impl UrlMatchMode {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Domain => "domain",
            Self::Host => "host",
            Self::Url => "url",
        }
    }

    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "domain" => Some(Self::Domain),
            "host" => Some(Self::Host),
            "url" => Some(Self::Url),
            _ => None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FillPolicy {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub builtin: bool,
    pub autotype_enabled: bool,
    #[serde(default)]
    pub autotype_sequence: String,
    #[serde(default)]
    pub url_match_mode: UrlMatchMode,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum PolicyAssignment {
    Inherit,
    Policy {
        policy_id: String,
    },
    Custom {
        autotype_enabled: Option<bool>,
        autotype_sequence: Option<String>,
        url_match_mode: Option<UrlMatchMode>,
    },
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct InheritedFillPolicy {
    pub effective_autotype_enabled: bool,
    pub disabled_by_group_name: Option<String>,
    pub effective_sequence: String,
    pub effective_url_match_mode: UrlMatchMode,
    pub source_policy_id: Option<String>,
    pub source_group_name: Option<String>,
}

impl Default for InheritedFillPolicy {
    fn default() -> Self {
        Self {
            effective_autotype_enabled: true,
            disabled_by_group_name: None,
            effective_sequence: DEFAULT_AUTOTYPE_SEQUENCE.to_owned(),
            effective_url_match_mode: UrlMatchMode::Domain,
            source_policy_id: None,
            source_group_name: None,
        }
    }
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct FillPolicyImpact {
    pub affected_groups: u64,
    pub affected_entries: u64,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GroupFillPolicyView {
    pub group_id: String,
    pub group_name: String,
    pub assignment: PolicyAssignment,
    pub inherited: InheritedFillPolicy,
    pub inheriting_entries: u64,
    pub overridden_entries: u64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum PolicyError {
    InvalidName,
    DuplicateName,
    InvalidSequence,
    NotFound,
    BuiltinImmutable,
    Limit,
    Write(WriteError),
}

impl From<WriteError> for PolicyError {
    fn from(value: WriteError) -> Self {
        Self::Write(value)
    }
}

pub fn builtin_policies() -> Vec<FillPolicy> {
    vec![
        FillPolicy {
            id: BUILTIN_STANDARD_ID.to_owned(),
            name: "Standard login".to_owned(),
            builtin: true,
            autotype_enabled: true,
            autotype_sequence: String::new(),
            url_match_mode: UrlMatchMode::Domain,
        },
        FillPolicy {
            id: BUILTIN_TWO_STEP_ID.to_owned(),
            name: "Two-step login".to_owned(),
            builtin: true,
            autotype_enabled: true,
            autotype_sequence: "{USERNAME}{ENTER}{DELAY 1000}{PASSWORD}{ENTER}".to_owned(),
            url_match_mode: UrlMatchMode::Domain,
        },
        FillPolicy {
            id: BUILTIN_WITH_TOTP_ID.to_owned(),
            name: "Login with TOTP".to_owned(),
            builtin: true,
            autotype_enabled: true,
            autotype_sequence: "{USERNAME}{TAB}{PASSWORD}{TAB}{TOTP}{ENTER}".to_owned(),
            url_match_mode: UrlMatchMode::Domain,
        },
        FillPolicy {
            id: BUILTIN_EXACT_HOST_ID.to_owned(),
            name: "Exact host".to_owned(),
            builtin: true,
            autotype_enabled: true,
            autotype_sequence: String::new(),
            url_match_mode: UrlMatchMode::Host,
        },
        FillPolicy {
            id: BUILTIN_FULL_URL_ID.to_owned(),
            name: "Full URL".to_owned(),
            builtin: true,
            autotype_enabled: true,
            autotype_sequence: String::new(),
            url_match_mode: UrlMatchMode::Url,
        },
        FillPolicy {
            id: BUILTIN_AUTOTYPE_DISABLED_ID.to_owned(),
            name: "Auto-Type disabled".to_owned(),
            builtin: true,
            autotype_enabled: false,
            autotype_sequence: String::new(),
            url_match_mode: UrlMatchMode::Domain,
        },
    ]
}

pub fn is_builtin_id(id: &str) -> bool {
    id.starts_with("builtin:")
}

pub(crate) fn read_custom_string<'a>(
    map: &'a HashMap<String, CustomDataItem>,
    key: &str,
) -> Option<&'a str> {
    match map.get(key)?.value.as_ref()? {
        CustomDataValue::String(value) => {
            let trimmed = value.trim();
            (!trimmed.is_empty()).then_some(trimmed)
        }
        CustomDataValue::Binary(_) => None,
    }
}

pub(crate) fn supports_custom_data_timestamps(db: &Database) -> bool {
    matches!(
        db.config.version,
        keepass::config::DatabaseVersion::KDB4(minor) if minor >= 1
    )
}

pub(crate) fn write_custom_string(
    map: &mut HashMap<String, CustomDataItem>,
    key: &str,
    value: Option<&str>,
    timestamp_custom_data: bool,
) {
    match value.map(str::trim).filter(|s| !s.is_empty()) {
        Some(text) => {
            map.insert(
                key.to_owned(),
                CustomDataItem {
                    value: Some(CustomDataValue::String(text.to_owned())),
                    last_modification_time: timestamp_custom_data.then(Times::now),
                },
            );
        }
        None => {
            map.remove(key);
        }
    }
}

pub(crate) fn read_url_match_mode(map: &HashMap<String, CustomDataItem>) -> Option<UrlMatchMode> {
    read_custom_string(map, URL_MATCH_MODE_KEY).and_then(UrlMatchMode::parse)
}

pub(crate) fn read_policy_id(map: &HashMap<String, CustomDataItem>) -> Option<&str> {
    read_custom_string(map, POLICY_ID_KEY)
}

pub(crate) fn read_custom_policies(db: &Database) -> Vec<FillPolicy> {
    let Some(raw) = read_custom_string(&db.meta.custom_data, META_POLICIES_KEY) else {
        return Vec::new();
    };
    let Ok(mut list) = serde_json::from_str::<Vec<FillPolicy>>(raw) else {
        return Vec::new();
    };
    list.retain(|p| !p.id.trim().is_empty() && !is_builtin_id(&p.id) && !p.name.trim().is_empty());
    for policy in &mut list {
        policy.builtin = false;
    }
    list
}

fn write_custom_policies(db: &mut Database, policies: &[FillPolicy]) -> Result<(), PolicyError> {
    if policies.is_empty() {
        db.meta.custom_data.remove(META_POLICIES_KEY);
        return Ok(());
    }
    let stored: Vec<FillPolicy> = policies
        .iter()
        .map(|p| FillPolicy {
            id: p.id.clone(),
            name: p.name.clone(),
            builtin: false,
            autotype_enabled: p.autotype_enabled,
            autotype_sequence: p.autotype_sequence.clone(),
            url_match_mode: p.url_match_mode,
        })
        .collect();
    let json = serde_json::to_string(&stored).map_err(|_| PolicyError::Write(WriteError::Edit))?;
    let timestamp_custom_data = supports_custom_data_timestamps(db);
    write_custom_string(
        &mut db.meta.custom_data,
        META_POLICIES_KEY,
        Some(&json),
        timestamp_custom_data,
    );
    Ok(())
}

pub fn all_policies(db: &Database) -> Vec<FillPolicy> {
    let mut out = builtin_policies();
    out.extend(read_custom_policies(db));
    out
}

pub fn find_policy(db: &Database, id: &str) -> Option<FillPolicy> {
    if let Some(builtin) = builtin_policies().into_iter().find(|p| p.id == id) {
        return Some(builtin);
    }
    read_custom_policies(db).into_iter().find(|p| p.id == id)
}

pub fn resolve_inherited_policy(db: &Database, start_group_id: GroupId) -> InheritedFillPolicy {
    let mut group_enabled: Option<bool> = None;
    let mut disabled_by_group_name: Option<String> = None;
    let mut group_sequence: Option<String> = None;
    let mut group_url_mode: Option<UrlMatchMode> = None;
    let mut source_policy_id: Option<String> = None;
    let mut source_group_name: Option<String> = None;

    let mut current = Some(start_group_id);
    while let Some(group_id) = current {
        let Some(group) = db.group(group_id) else {
            break;
        };
        let group_name = group.name.trim().to_owned();
        if group.enable_autotype == Some(false) && disabled_by_group_name.is_none() {
            disabled_by_group_name = Some(group_name.clone());
        }
        if group_enabled.is_none() {
            group_enabled = group.enable_autotype;
        }
        if group_sequence.is_none() {
            group_sequence = group
                .default_autotype_sequence
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(str::to_owned);
        }
        if group_url_mode.is_none() {
            group_url_mode = read_url_match_mode(&group.custom_data);
        }
        if source_policy_id.is_none()
            && let Some(policy_id) = read_policy_id(&group.custom_data)
        {
            source_policy_id = Some(policy_id.to_owned());
            source_group_name = Some(group_name);
        }
        current = group.parent().map(|p| p.id());
    }

    let effective_autotype_enabled = if disabled_by_group_name.is_some() {
        false
    } else {
        group_enabled.unwrap_or(true)
    };
    InheritedFillPolicy {
        effective_autotype_enabled,
        disabled_by_group_name,
        effective_sequence: group_sequence.unwrap_or_else(|| DEFAULT_AUTOTYPE_SEQUENCE.to_owned()),
        effective_url_match_mode: group_url_mode.unwrap_or_default(),
        source_policy_id,
        source_group_name,
    }
}

pub(crate) fn resolve_entry_url_match_mode(
    db: &Database,
    entry: &keepass::db::EntryRef<'_>,
) -> UrlMatchMode {
    if let Some(mode) = read_url_match_mode(&entry.custom_data) {
        return mode;
    }
    let mut current = Some(entry.parent().id());
    while let Some(group_id) = current {
        let Some(group) = db.group(group_id) else {
            break;
        };
        if let Some(mode) = read_url_match_mode(&group.custom_data) {
            return mode;
        }
        current = group.parent().map(|p| p.id());
    }
    UrlMatchMode::Domain
}

fn entry_has_override(entry: &keepass::db::EntryRef<'_>) -> bool {
    if read_policy_id(&entry.custom_data).is_some()
        || read_url_match_mode(&entry.custom_data).is_some()
    {
        return true;
    }
    entry.autotype.as_ref().is_some_and(|at| {
        !at.enabled
            || at
                .default_sequence
                .as_deref()
                .is_some_and(|s| !s.trim().is_empty())
    })
}

fn collect_descendant_group_ids(db: &Database, root_id: GroupId) -> Vec<GroupId> {
    let mut result = Vec::new();
    let mut stack = vec![root_id];
    while let Some(id) = stack.pop() {
        result.push(id);
        if let Some(group) = db.group(id) {
            for child in group.groups() {
                stack.push(child.id());
            }
        }
    }
    result
}

pub fn policy_impact(db: &Database, policy_id: &str) -> FillPolicyImpact {
    let mut affected_groups = 0u64;
    let mut affected_entries = 0u64;
    for group in db.iter_all_groups() {
        if read_policy_id(&group.custom_data) == Some(policy_id) {
            affected_groups = affected_groups.saturating_add(1);
        }
    }
    for entry in db.iter_all_entries() {
        if read_policy_id(&entry.custom_data) == Some(policy_id) {
            affected_entries = affected_entries.saturating_add(1);
        }
    }
    FillPolicyImpact {
        affected_groups,
        affected_entries,
    }
}

pub fn group_policy_view(db: &Database, group_id: GroupId) -> Option<GroupFillPolicyView> {
    let group = db.group(group_id)?;
    let assignment = if let Some(policy_id) = read_policy_id(&group.custom_data) {
        PolicyAssignment::Policy {
            policy_id: policy_id.to_owned(),
        }
    } else {
        let url_match_mode = read_url_match_mode(&group.custom_data);
        let autotype_enabled = group.enable_autotype;
        let autotype_sequence = group
            .default_autotype_sequence
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_owned);
        if url_match_mode.is_none() && autotype_enabled.is_none() && autotype_sequence.is_none() {
            PolicyAssignment::Inherit
        } else {
            PolicyAssignment::Custom {
                autotype_enabled,
                autotype_sequence,
                url_match_mode,
            }
        }
    };
    let inherited = match group.parent() {
        Some(parent) => resolve_inherited_policy(db, parent.id()),
        None => InheritedFillPolicy::default(),
    };
    let trash = trash_groups(db);
    let subtree: HashSet<GroupId> = collect_descendant_group_ids(db, group_id)
        .into_iter()
        .filter(|id| !trash.contains(id))
        .collect();
    let mut inheriting_entries = 0u64;
    let mut overridden_entries = 0u64;
    for entry in db.iter_all_entries() {
        if !subtree.contains(&entry.parent().id()) {
            continue;
        }
        if entry_has_override(&entry) {
            overridden_entries = overridden_entries.saturating_add(1);
        } else {
            inheriting_entries = inheriting_entries.saturating_add(1);
        }
    }
    Some(GroupFillPolicyView {
        group_id: group_id.uuid().to_string(),
        group_name: group.name.clone(),
        assignment,
        inherited,
        inheriting_entries,
        overridden_entries,
    })
}

fn validate_policy_fields(
    name: &str,
    autotype_sequence: &str,
    existing_id: Option<&str>,
    current: &[FillPolicy],
) -> Result<(String, String), PolicyError> {
    let trimmed_name = name.trim();
    if trimmed_name.is_empty()
        || trimmed_name.len() > MAX_POLICY_NAME_BYTES
        || trimmed_name.chars().any(char::is_control)
    {
        return Err(PolicyError::InvalidName);
    }
    let lowered = trimmed_name.to_lowercase();
    if current
        .iter()
        .any(|p| Some(p.id.as_str()) != existing_id && p.name.to_lowercase() == lowered)
    {
        return Err(PolicyError::DuplicateName);
    }
    if autotype_sequence.len() > MAX_POLICY_SEQUENCE_BYTES
        || autotype_sequence.chars().any(char::is_control)
    {
        return Err(PolicyError::InvalidSequence);
    }
    Ok((trimmed_name.to_owned(), autotype_sequence.trim().to_owned()))
}

pub(crate) fn materialized_sequence(autotype_enabled: bool, sequence: &str) -> Option<String> {
    if !autotype_enabled {
        return None;
    }
    let trimmed = sequence.trim();
    if trimmed.is_empty() {
        Some(DEFAULT_AUTOTYPE_SEQUENCE.to_owned())
    } else {
        Some(trimmed.to_owned())
    }
}

fn apply_policy_to_group(
    group: &mut keepass::db::GroupMut<'_>,
    policy: &FillPolicy,
    timestamp_custom_data: bool,
) {
    group.enable_autotype = Some(policy.autotype_enabled);
    group.default_autotype_sequence =
        materialized_sequence(policy.autotype_enabled, &policy.autotype_sequence);
    write_custom_string(
        &mut group.custom_data,
        POLICY_ID_KEY,
        Some(&policy.id),
        timestamp_custom_data,
    );
    write_custom_string(
        &mut group.custom_data,
        URL_MATCH_MODE_KEY,
        Some(policy.url_match_mode.as_str()),
        timestamp_custom_data,
    );
    group.times.last_modification = Some(Times::now());
}

fn record_entry_history(entry: &mut keepass::db::EntryMut<'_>) {
    let history = entry.history.take();
    let previous = (*entry).clone();
    entry.history = history;
    entry.history.get_or_insert_default().append_entry(previous);
}

fn apply_policy_to_entry(
    entry: &mut keepass::db::EntryMut<'_>,
    policy: &FillPolicy,
    timestamp_custom_data: bool,
) {
    record_entry_history(entry);
    let (associations, obfuscation) = entry
        .autotype
        .take()
        .map(|a| (a.associations, a.data_transfer_obfuscation))
        .unwrap_or_default();
    entry.autotype = Some(AutoType {
        enabled: policy.autotype_enabled,
        default_sequence: materialized_sequence(policy.autotype_enabled, &policy.autotype_sequence),
        data_transfer_obfuscation: obfuscation,
        associations,
    });
    write_custom_string(
        &mut entry.custom_data,
        POLICY_ID_KEY,
        Some(&policy.id),
        timestamp_custom_data,
    );
    write_custom_string(
        &mut entry.custom_data,
        URL_MATCH_MODE_KEY,
        Some(policy.url_match_mode.as_str()),
        timestamp_custom_data,
    );
    entry.times.last_modification = Some(Times::now());
}

fn apply_assignment_to_group(
    group: &mut keepass::db::GroupMut<'_>,
    assignment: &PolicyAssignment,
    resolved_policy: Option<&FillPolicy>,
    timestamp_custom_data: bool,
) -> Result<(), PolicyError> {
    match assignment {
        PolicyAssignment::Inherit => {
            group.enable_autotype = None;
            group.default_autotype_sequence = None;
            write_custom_string(&mut group.custom_data, POLICY_ID_KEY, None, false);
            write_custom_string(&mut group.custom_data, URL_MATCH_MODE_KEY, None, false);
            group.times.last_modification = Some(Times::now());
        }
        PolicyAssignment::Policy { .. } => {
            let policy = resolved_policy.ok_or(PolicyError::NotFound)?;
            apply_policy_to_group(group, policy, timestamp_custom_data);
        }
        PolicyAssignment::Custom {
            autotype_enabled,
            autotype_sequence,
            url_match_mode,
        } => {
            if let Some(seq) = autotype_sequence.as_deref()
                && (seq.len() > MAX_POLICY_SEQUENCE_BYTES || seq.chars().any(char::is_control))
            {
                return Err(PolicyError::InvalidSequence);
            }
            group.enable_autotype = *autotype_enabled;
            group.default_autotype_sequence = autotype_sequence
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(str::to_owned);
            write_custom_string(&mut group.custom_data, POLICY_ID_KEY, None, false);
            write_custom_string(
                &mut group.custom_data,
                URL_MATCH_MODE_KEY,
                url_match_mode.map(UrlMatchMode::as_str),
                timestamp_custom_data,
            );
            group.times.last_modification = Some(Times::now());
        }
    }
    Ok(())
}

fn apply_assignment_to_entry(
    entry: &mut keepass::db::EntryMut<'_>,
    assignment: &PolicyAssignment,
    resolved_policy: Option<&FillPolicy>,
    timestamp_custom_data: bool,
) -> Result<bool, PolicyError> {
    match assignment {
        PolicyAssignment::Inherit => {
            let already_inherit = read_policy_id(&entry.custom_data).is_none()
                && read_url_match_mode(&entry.custom_data).is_none()
                && entry.autotype.as_ref().is_none_or(|at| {
                    at.enabled
                        && at
                            .default_sequence
                            .as_deref()
                            .is_none_or(|s| s.trim().is_empty())
                });
            if already_inherit {
                return Ok(false);
            }
            record_entry_history(entry);
            write_custom_string(&mut entry.custom_data, POLICY_ID_KEY, None, false);
            write_custom_string(&mut entry.custom_data, URL_MATCH_MODE_KEY, None, false);
            if let Some(prev) = entry.autotype.take()
                && !prev.associations.is_empty()
            {
                entry.autotype = Some(AutoType {
                    enabled: true,
                    default_sequence: None,
                    data_transfer_obfuscation: prev.data_transfer_obfuscation,
                    associations: prev.associations,
                });
            }
            entry.times.last_modification = Some(Times::now());
            Ok(true)
        }
        PolicyAssignment::Policy { .. } => {
            let policy = resolved_policy.ok_or(PolicyError::NotFound)?;
            apply_policy_to_entry(entry, policy, timestamp_custom_data);
            Ok(true)
        }
        PolicyAssignment::Custom {
            autotype_enabled,
            autotype_sequence,
            url_match_mode,
        } => {
            if let Some(seq) = autotype_sequence.as_deref()
                && (seq.len() > MAX_POLICY_SEQUENCE_BYTES || seq.chars().any(char::is_control))
            {
                return Err(PolicyError::InvalidSequence);
            }
            record_entry_history(entry);
            write_custom_string(&mut entry.custom_data, POLICY_ID_KEY, None, false);
            write_custom_string(
                &mut entry.custom_data,
                URL_MATCH_MODE_KEY,
                url_match_mode.map(UrlMatchMode::as_str),
                timestamp_custom_data,
            );
            let (associations, obfuscation) = entry
                .autotype
                .take()
                .map(|a| (a.associations, a.data_transfer_obfuscation))
                .unwrap_or_default();
            let seq = autotype_sequence
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(str::to_owned);
            let is_empty_inherit =
                autotype_enabled.is_none() && seq.is_none() && associations.is_empty();
            if !is_empty_inherit {
                entry.autotype = Some(AutoType {
                    enabled: autotype_enabled.unwrap_or(true),
                    default_sequence: seq,
                    data_transfer_obfuscation: obfuscation,
                    associations,
                });
            }
            entry.times.last_modification = Some(Times::now());
            Ok(true)
        }
    }
}

/// Creates a custom policy or updates an existing one in place, propagating updates to every
/// bound group and entry in the same database mutation.
pub(crate) fn save_custom_policy(
    db: &mut Database,
    id: Option<&str>,
    name: &str,
    autotype_enabled: bool,
    autotype_sequence: &str,
    url_match_mode: UrlMatchMode,
    limits: &HistoryLimits,
) -> Result<(FillPolicy, FillPolicyImpact), PolicyError> {
    if let Some(existing_id) = id
        && is_builtin_id(existing_id)
    {
        return Err(PolicyError::BuiltinImmutable);
    }
    let mut policies = read_custom_policies(db);
    let (clean_name, clean_seq) = validate_policy_fields(name, autotype_sequence, id, &policies)?;

    let (saved, is_update) = if let Some(existing_id) = id {
        let Some(policy) = policies.iter_mut().find(|p| p.id == existing_id) else {
            return Err(PolicyError::NotFound);
        };
        policy.name = clean_name;
        policy.autotype_enabled = autotype_enabled;
        policy.autotype_sequence = clean_seq;
        policy.url_match_mode = url_match_mode;
        (policy.clone(), true)
    } else {
        if policies.len() >= MAX_CUSTOM_POLICIES {
            return Err(PolicyError::Limit);
        }
        let new_id = nonce().ok_or(PolicyError::Write(WriteError::Edit))?;
        let policy = FillPolicy {
            id: new_id,
            name: clean_name,
            builtin: false,
            autotype_enabled,
            autotype_sequence: clean_seq,
            url_match_mode,
        };
        policies.push(policy.clone());
        (policy, false)
    };

    write_custom_policies(db, &policies)?;
    if !is_update {
        return Ok((saved, FillPolicyImpact::default()));
    }

    let bound_groups: Vec<GroupId> = db
        .iter_all_groups()
        .filter(|g| read_policy_id(&g.custom_data) == Some(saved.id.as_str()))
        .map(|g| g.id())
        .collect();
    let bound_entries: Vec<EntryId> = db
        .iter_all_entries()
        .filter(|e| read_policy_id(&e.custom_data) == Some(saved.id.as_str()))
        .map(|e| e.id())
        .collect();

    let timestamp_custom_data = supports_custom_data_timestamps(db);
    for group_id in &bound_groups {
        if let Some(mut group) = db.group_mut(*group_id) {
            apply_policy_to_group(&mut group, &saved, timestamp_custom_data);
        }
    }
    for entry_id in &bound_entries {
        if let Some(mut entry) = db.entry_mut(*entry_id) {
            apply_policy_to_entry(&mut entry, &saved, timestamp_custom_data);
        }
        limits.trim(db, *entry_id)?;
    }

    Ok((
        saved,
        FillPolicyImpact {
            affected_groups: bound_groups.len() as u64,
            affected_entries: bound_entries.len() as u64,
        },
    ))
}

/// Deletes a custom policy and strips its `policy_id` tag from bound objects while keeping
/// their materialized KDBX `autotype` and `url_match_mode` values intact.
pub(crate) fn delete_custom_policy(
    db: &mut Database,
    id: &str,
) -> Result<FillPolicyImpact, PolicyError> {
    if is_builtin_id(id) {
        return Err(PolicyError::BuiltinImmutable);
    }
    let mut policies = read_custom_policies(db);
    let before = policies.len();
    policies.retain(|p| p.id != id);
    if policies.len() == before {
        return Err(PolicyError::NotFound);
    }
    write_custom_policies(db, &policies)?;

    let bound_groups: Vec<GroupId> = db
        .iter_all_groups()
        .filter(|g| read_policy_id(&g.custom_data) == Some(id))
        .map(|g| g.id())
        .collect();
    let bound_entries: Vec<EntryId> = db
        .iter_all_entries()
        .filter(|e| read_policy_id(&e.custom_data) == Some(id))
        .map(|e| e.id())
        .collect();
    for group_id in &bound_groups {
        if let Some(mut group) = db.group_mut(*group_id) {
            write_custom_string(&mut group.custom_data, POLICY_ID_KEY, None, false);
            group.times.last_modification = Some(Times::now());
        }
    }
    for entry_id in &bound_entries {
        if let Some(mut entry) = db.entry_mut(*entry_id) {
            write_custom_string(&mut entry.custom_data, POLICY_ID_KEY, None, false);
            entry.times.last_modification = Some(Times::now());
        }
    }
    Ok(FillPolicyImpact {
        affected_groups: bound_groups.len() as u64,
        affected_entries: bound_entries.len() as u64,
    })
}

pub(crate) fn set_group_policy(
    db: &mut Database,
    group_id: GroupId,
    assignment: &PolicyAssignment,
    reset_overridden_entries: bool,
    limits: &HistoryLimits,
) -> Result<FillPolicyImpact, PolicyError> {
    if db.group(group_id).is_none() {
        return Err(PolicyError::NotFound);
    }
    let resolved_policy = match assignment {
        PolicyAssignment::Policy { policy_id } => {
            Some(find_policy(db, policy_id).ok_or(PolicyError::NotFound)?)
        }
        _ => None,
    };
    let timestamp_custom_data = supports_custom_data_timestamps(db);
    {
        let mut group = db.group_mut(group_id).ok_or(PolicyError::NotFound)?;
        apply_assignment_to_group(
            &mut group,
            assignment,
            resolved_policy.as_ref(),
            timestamp_custom_data,
        )?;
    }

    let mut affected_entries = 0u64;
    if reset_overridden_entries {
        let trash = trash_groups(db);
        let subtree: HashSet<GroupId> = collect_descendant_group_ids(db, group_id)
            .into_iter()
            .filter(|id| !trash.contains(id))
            .collect();
        let entry_ids: Vec<EntryId> = db
            .iter_all_entries()
            .filter(|e| subtree.contains(&e.parent().id()))
            .map(|e| e.id())
            .collect();
        for entry_id in entry_ids {
            let changed = if let Some(mut entry) = db.entry_mut(entry_id) {
                apply_assignment_to_entry(
                    &mut entry,
                    &PolicyAssignment::Inherit,
                    None,
                    timestamp_custom_data,
                )?
            } else {
                false
            };
            if changed {
                limits.trim(db, entry_id)?;
                affected_entries = affected_entries.saturating_add(1);
            }
        }
    }
    Ok(FillPolicyImpact {
        affected_groups: 1,
        affected_entries,
    })
}

pub(crate) fn set_entries_policy(
    db: &mut Database,
    entry_ids: &[EntryId],
    assignment: &PolicyAssignment,
    limits: &HistoryLimits,
) -> Result<FillPolicyImpact, PolicyError> {
    if entry_ids.is_empty() {
        return Ok(FillPolicyImpact::default());
    }
    let resolved_policy = match assignment {
        PolicyAssignment::Policy { policy_id } => {
            Some(find_policy(db, policy_id).ok_or(PolicyError::NotFound)?)
        }
        _ => None,
    };
    let timestamp_custom_data = supports_custom_data_timestamps(db);
    let mut seen = HashSet::new();
    let mut affected_entries = 0u64;
    for &entry_id in entry_ids {
        if !seen.insert(entry_id) {
            continue;
        }
        let Some(mut entry) = db.entry_mut(entry_id) else {
            continue;
        };
        if apply_assignment_to_entry(
            &mut entry,
            assignment,
            resolved_policy.as_ref(),
            timestamp_custom_data,
        )? {
            limits.trim(db, entry_id)?;
            affected_entries = affected_entries.saturating_add(1);
        }
    }
    Ok(FillPolicyImpact {
        affected_groups: 0,
        affected_entries,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use keepass::db::{AutoTypeAssociation, fields};

    fn sample_db() -> (Database, GroupId, GroupId, EntryId, EntryId) {
        let mut db = Database::new();
        let (work_id, sub_id, e1_id, e2_id) = {
            let mut root = db.root_mut();
            let mut work = root.add_group();
            work.name = "Work".into();
            let mut e1 = work.add_entry();
            e1.set_unprotected(fields::TITLE, "ERP");
            e1.set_unprotected(fields::URL, "https://corp.example/erp");
            e1.autotype = Some(AutoType {
                enabled: true,
                default_sequence: None,
                data_transfer_obfuscation: Default::default(),
                associations: vec![AutoTypeAssociation {
                    window: "*ERP*".into(),
                    sequence: String::new(),
                }],
            });
            let e1_id = e1.id();

            let mut sub = work.add_group();
            sub.name = "Finance".into();
            let mut e2 = sub.add_entry();
            e2.set_unprotected(fields::TITLE, "Payroll");
            let e2_id = e2.id();
            let sub_id = sub.id();
            (work.id(), sub_id, e1_id, e2_id)
        };
        (db, work_id, sub_id, e1_id, e2_id)
    }

    #[test]
    fn custom_policy_create_edit_propagates_to_groups_and_entries_and_delete_preserves_materialized()
     {
        let (mut db, work_id, sub_id, e1_id, e2_id) = sample_db();
        let limits = HistoryLimits::read(&db).unwrap();

        let (created, impact) = save_custom_policy(
            &mut db,
            None,
            "Corp SSO",
            true,
            "{USERNAME}{TAB}{S:Tenant}{TAB}{PASSWORD}{ENTER}",
            UrlMatchMode::Host,
            &limits,
        )
        .unwrap();
        assert_eq!(impact, FillPolicyImpact::default());
        assert!(!created.builtin);
        assert_eq!(all_policies(&db).len(), builtin_policies().len() + 1);

        let assignment = PolicyAssignment::Policy {
            policy_id: created.id.clone(),
        };
        set_group_policy(&mut db, work_id, &assignment, false, &limits).unwrap();
        set_entries_policy(&mut db, &[e1_id], &assignment, &limits).unwrap();

        let view = group_policy_view(&db, work_id).unwrap();
        assert_eq!(view.overridden_entries, 1);
        assert_eq!(view.inheriting_entries, 1);

        let sub_inherited = resolve_inherited_policy(&db, sub_id);
        assert_eq!(
            sub_inherited.effective_sequence,
            "{USERNAME}{TAB}{S:Tenant}{TAB}{PASSWORD}{ENTER}"
        );
        assert_eq!(sub_inherited.effective_url_match_mode, UrlMatchMode::Host);
        assert_eq!(
            sub_inherited.source_policy_id.as_deref(),
            Some(created.id.as_str())
        );

        let before_edit = policy_impact(&db, &created.id);
        assert_eq!(
            before_edit,
            FillPolicyImpact {
                affected_groups: 1,
                affected_entries: 1,
            }
        );

        // Live-linked edit updates existing policy in place and syncs all bound objects.
        let (updated, edit_impact) = save_custom_policy(
            &mut db,
            Some(&created.id),
            "Corp SSO v2",
            true,
            "{USERNAME}{ENTER}{DELAY 500}{PASSWORD}{ENTER}",
            UrlMatchMode::Url,
            &limits,
        )
        .unwrap();
        assert_eq!(updated.id, created.id);
        assert_eq!(
            edit_impact,
            FillPolicyImpact {
                affected_groups: 1,
                affected_entries: 1,
            }
        );

        let work = db.group(work_id).unwrap();
        assert_eq!(
            work.default_autotype_sequence.as_deref(),
            Some("{USERNAME}{ENTER}{DELAY 500}{PASSWORD}{ENTER}")
        );
        assert_eq!(
            read_url_match_mode(&work.custom_data),
            Some(UrlMatchMode::Url)
        );

        let e1 = db.entry(e1_id).unwrap();
        let e1_at = e1.autotype.as_ref().unwrap();
        assert_eq!(
            e1_at.default_sequence.as_deref(),
            Some("{USERNAME}{ENTER}{DELAY 500}{PASSWORD}{ENTER}")
        );
        // Existing window associations stay intact across policy edits.
        assert_eq!(e1_at.associations.len(), 1);
        assert_eq!(e1_at.associations[0].window, "*ERP*");
        assert_eq!(e1.history.as_ref().map_or(0, |h| h.get_entries().len()), 2);

        // Entry e2 inherits the live-updated parent group policy.
        assert_eq!(
            resolve_entry_url_match_mode(&db, &db.entry(e2_id).unwrap()),
            UrlMatchMode::Url
        );

        // Deleting strips policy_id while retaining materialized KDBX settings.
        let del_impact = delete_custom_policy(&mut db, &created.id).unwrap();
        assert_eq!(
            del_impact,
            FillPolicyImpact {
                affected_groups: 1,
                affected_entries: 1,
            }
        );
        assert!(find_policy(&db, &created.id).is_none());
        let e1_after = db.entry(e1_id).unwrap();
        assert!(read_policy_id(&e1_after.custom_data).is_none());
        assert_eq!(
            e1_after
                .autotype
                .as_ref()
                .unwrap()
                .default_sequence
                .as_deref(),
            Some("{USERNAME}{ENTER}{DELAY 500}{PASSWORD}{ENTER}")
        );
        assert_eq!(
            read_url_match_mode(&e1_after.custom_data),
            Some(UrlMatchMode::Url)
        );
    }

    #[test]
    fn binding_standard_policy_materializes_default_sequence_to_override_parent_group() {
        let (mut db, work_id, _, e1_id, _) = sample_db();
        let limits = HistoryLimits::read(&db).unwrap();
        set_group_policy(
            &mut db,
            work_id,
            &PolicyAssignment::Policy {
                policy_id: BUILTIN_TWO_STEP_ID.into(),
            },
            false,
            &limits,
        )
        .unwrap();
        set_entries_policy(
            &mut db,
            &[e1_id],
            &PolicyAssignment::Policy {
                policy_id: BUILTIN_STANDARD_ID.into(),
            },
            &limits,
        )
        .unwrap();
        let e1 = db.entry(e1_id).unwrap();
        assert_eq!(
            e1.autotype.as_ref().unwrap().default_sequence.as_deref(),
            Some(DEFAULT_AUTOTYPE_SEQUENCE)
        );
        assert_eq!(resolve_entry_url_match_mode(&db, &e1), UrlMatchMode::Domain);

        // Resetting overridden entries brings e1 back to inherit while keeping window associations.
        let reset = set_group_policy(
            &mut db,
            work_id,
            &PolicyAssignment::Policy {
                policy_id: BUILTIN_TWO_STEP_ID.into(),
            },
            true,
            &limits,
        )
        .unwrap();
        assert_eq!(reset.affected_entries, 1);
        let e1 = db.entry(e1_id).unwrap();
        assert!(read_policy_id(&e1.custom_data).is_none());
        assert_eq!(e1.autotype.as_ref().unwrap().associations.len(), 1);
        assert!(e1.autotype.as_ref().unwrap().default_sequence.is_none());
    }

    #[test]
    fn builtin_policies_are_immutable_and_duplicate_names_fail() {
        let (mut db, _, _, _, _) = sample_db();
        let limits = HistoryLimits::read(&db).unwrap();
        assert_eq!(
            save_custom_policy(
                &mut db,
                Some(BUILTIN_STANDARD_ID),
                "Hacked",
                true,
                "",
                UrlMatchMode::Domain,
                &limits,
            ),
            Err(PolicyError::BuiltinImmutable)
        );
        assert_eq!(
            delete_custom_policy(&mut db, BUILTIN_STANDARD_ID),
            Err(PolicyError::BuiltinImmutable)
        );
        save_custom_policy(
            &mut db,
            None,
            "My Rule",
            true,
            "",
            UrlMatchMode::Host,
            &limits,
        )
        .unwrap();
        assert_eq!(
            save_custom_policy(
                &mut db,
                None,
                "my rule",
                true,
                "",
                UrlMatchMode::Url,
                &limits
            ),
            Err(PolicyError::DuplicateName)
        );
    }

    #[test]
    fn policies_round_trip_through_certified_kdbx_write_and_reload() {
        use keepass::{
            DatabaseKey,
            config::{DatabaseVersion, KdfConfig},
        };
        use sha2::{Digest, Sha256};

        for minor in [0, 1] {
            let password = "synthetic-policy-password";
            let mut initial_db = Database::new();
            initial_db.config.version = DatabaseVersion::KDB4(minor);
            initial_db.config.kdf_config = KdfConfig::Aes { rounds: 10 };
            initial_db.meta.database_name = Some("PolicyTest".to_owned());
            let mut initial = Vec::new();
            initial_db
                .save(&mut initial, DatabaseKey::new().with_password(password))
                .unwrap();
            let digest: [u8; 32] = Sha256::digest(password.as_bytes()).into();
            let source =
                crate::kdbx::writer::CertifiedSource::open(&initial, &digest, None).unwrap();
            let mut policy_id = String::new();
            let prepared = source
                .prepare(|db| {
                    let limits = HistoryLimits::read(db)?;
                    let (created, _) = save_custom_policy(
                        db,
                        None,
                        "Corp Path",
                        true,
                        "{USERNAME}{TAB}{S:Tenant}{TAB}{PASSWORD}{ENTER}",
                        UrlMatchMode::Url,
                        &limits,
                    )
                    .map_err(|_| WriteError::Edit)?;
                    policy_id = created.id.clone();
                    let root_id = db.root().id();
                    let (group_id, entry_id) = {
                        let mut root = db.root_mut();
                        let mut g = root.add_group();
                        g.name = "Corp".into();
                        let mut e = g.add_entry();
                        e.set_unprotected(fields::TITLE, "OA");
                        e.set_unprotected(fields::URL, "https://corp.example.com/oa");
                        let eid = e.id();
                        (g.id(), eid)
                    };
                    let assignment = PolicyAssignment::Policy {
                        policy_id: created.id,
                    };
                    set_group_policy(db, group_id, &assignment, false, &limits)
                        .map_err(|_| WriteError::Edit)?;
                    set_entries_policy(db, &[entry_id], &assignment, &limits)
                        .map_err(|_| WriteError::Edit)?;
                    assert_ne!(root_id, group_id);
                    Ok(())
                })
                .unwrap();
            let reloaded = crate::kdbx::read(prepared.encrypted_bytes(), password).unwrap();
            let custom = read_custom_policies(&reloaded);
            assert_eq!(custom.len(), 1);
            assert_eq!(custom[0].id, policy_id);
            assert_eq!(custom[0].url_match_mode, UrlMatchMode::Url);
            assert_eq!(
                reloaded
                    .meta
                    .custom_data
                    .get(META_POLICIES_KEY)
                    .unwrap()
                    .last_modification_time
                    .is_some(),
                minor >= 1
            );
            let corp = reloaded
                .iter_all_groups()
                .find(|g| g.name == "Corp")
                .expect("Corp group survived round-trip");
            assert_eq!(read_policy_id(&corp.custom_data), Some(policy_id.as_str()));
            assert_eq!(
                corp.custom_data
                    .get(POLICY_ID_KEY)
                    .unwrap()
                    .last_modification_time
                    .is_some(),
                minor >= 1
            );
            assert_eq!(
                read_url_match_mode(&corp.custom_data),
                Some(UrlMatchMode::Url)
            );
            assert_eq!(
                corp.default_autotype_sequence.as_deref(),
                Some("{USERNAME}{TAB}{S:Tenant}{TAB}{PASSWORD}{ENTER}")
            );
            let oa = reloaded
                .iter_all_entries()
                .find(|e| e.get_title() == Some("OA"))
                .expect("OA entry survived round-trip");
            assert_eq!(read_policy_id(&oa.custom_data), Some(policy_id.as_str()));
            assert_eq!(
                oa.custom_data
                    .get(POLICY_ID_KEY)
                    .unwrap()
                    .last_modification_time
                    .is_some(),
                minor >= 1
            );
            assert_eq!(
                read_url_match_mode(&oa.custom_data),
                Some(UrlMatchMode::Url)
            );
        }
    }
}
