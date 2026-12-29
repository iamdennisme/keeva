//! Window title and app identifier matching for desktop Auto-Type.
//! Uses iterative wildcard matching to prevent regex backtracking DoS.

use std::fmt;

use keepass::Database;
use keepass::db::{EntryId, fields};
use serde::Deserialize;

use crate::autofill::lookup::SnapshotLookup;
use crate::autofill::requests::public_summary;

#[derive(Clone, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DesktopWindowTarget {
    pub window_handle: String,
    #[serde(default)]
    pub window_title: String,
    #[serde(default)]
    pub app_id: Option<String>,
    #[serde(default)]
    pub app_name: Option<String>,
}

impl fmt::Debug for DesktopWindowTarget {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("DesktopWindowTarget")
            .field("has_handle", &!self.window_handle.is_empty())
            .field("has_title", &!self.window_title.is_empty())
            .field("has_app_id", &self.app_id.is_some())
            .field("has_app_name", &self.app_name.is_some())
            .finish()
    }
}

#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd)]
pub enum AutoTypeMatchLevel {
    Association,
    Title,
    Manual,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct MatchedAutoType {
    pub(crate) entry_id: EntryId,
    pub(crate) group: String,
    pub(crate) title: String,
    pub(crate) username: String,
    pub(crate) match_level: AutoTypeMatchLevel,
    pub(crate) matched_pattern: Option<String>,
    pub(crate) sequence: String,
}

/// Rejects Keeva's own desktop windows across macOS, Windows, and Linux.
pub fn is_own_desktop_window(target: &DesktopWindowTarget) -> bool {
    if let Some(app_id) = target.app_id.as_deref() {
        let lower = app_id.trim().to_ascii_lowercase();
        if lower == "tech.taicheng.keeva" || lower == "keeva" || lower == "keeva.exe" {
            return true;
        }
    }
    false
}

/// Case-insensitive iterative wildcard match supporting `*` (any substring) and `?` (any char).
pub fn wildcard_match(pattern: &str, text: &str) -> bool {
    let pat: Vec<char> = pattern.chars().flat_map(char::to_lowercase).collect();
    let txt: Vec<char> = text.chars().flat_map(char::to_lowercase).collect();
    let mut pi = 0usize;
    let mut ti = 0usize;
    let mut star_idx: Option<usize> = None;
    let mut match_idx = 0usize;

    while ti < txt.len() {
        if pi < pat.len() && (pat[pi] == '?' || pat[pi] == txt[ti]) {
            pi += 1;
            ti += 1;
        } else if pi < pat.len() && pat[pi] == '*' {
            star_idx = Some(pi);
            match_idx = ti;
            pi += 1;
        } else if let Some(star) = star_idx {
            pi = star + 1;
            match_idx += 1;
            ti = match_idx;
        } else {
            return false;
        }
    }
    while pi < pat.len() && pat[pi] == '*' {
        pi += 1;
    }
    pi == pat.len()
}

fn contains_ci(haystack: &str, needle: &str) -> bool {
    if needle.is_empty() {
        return false;
    }
    let h = haystack.to_lowercase();
    let n = needle.to_lowercase();
    h.contains(&n)
}

fn matches_pattern(pattern: &str, target: &DesktopWindowTarget) -> bool {
    let trimmed = pattern.trim();
    if trimmed.is_empty() {
        return false;
    }
    if wildcard_match(trimmed, &target.window_title) {
        return true;
    }
    if let Some(app_id) = target.app_id.as_deref()
        && wildcard_match(trimmed, app_id)
    {
        return true;
    }
    if let Some(app_name) = target.app_name.as_deref()
        && wildcard_match(trimmed, app_name)
    {
        return true;
    }
    false
}

pub(crate) fn match_desktop_entries(
    lookup: &SnapshotLookup,
    database: &Database,
    target: &DesktopWindowTarget,
    search: Option<&str>,
) -> Vec<MatchedAutoType> {
    let search_trimmed = search.map(str::trim).filter(|s| !s.is_empty());
    let mut matches = Vec::new();
    for cached in lookup.entries() {
        let Some(entry) = database.entry(cached.entry_id) else {
            continue;
        };
        let title = public_summary(&entry, fields::TITLE);
        let username = public_summary(&entry, fields::USERNAME);
        let url = public_summary(&entry, fields::URL);
        let group = entry.parent().id().uuid().to_string();

        if !cached.autotype_enabled {
            continue;
        }

        if let Some(q) = search_trimmed {
            if contains_ci(&title, q) || contains_ci(&username, q) || contains_ci(&url, q) {
                if let Some((pattern, custom_seq)) = cached
                    .autotype_associations
                    .iter()
                    .find(|(pat, _)| matches_pattern(pat, target))
                {
                    let sequence = custom_seq
                        .as_deref()
                        .filter(|s| !s.trim().is_empty())
                        .unwrap_or(&cached.autotype_default_sequence)
                        .to_owned();
                    matches.push(MatchedAutoType {
                        entry_id: cached.entry_id,
                        group,
                        title,
                        username,
                        match_level: AutoTypeMatchLevel::Association,
                        matched_pattern: Some(pattern.clone()),
                        sequence,
                    });
                } else {
                    matches.push(MatchedAutoType {
                        entry_id: cached.entry_id,
                        group,
                        title,
                        username,
                        match_level: AutoTypeMatchLevel::Manual,
                        matched_pattern: None,
                        sequence: cached.autotype_default_sequence.clone(),
                    });
                }
            }
            continue;
        }

        if let Some((pattern, custom_seq)) = cached
            .autotype_associations
            .iter()
            .find(|(pat, _)| matches_pattern(pat, target))
        {
            let sequence = custom_seq
                .as_deref()
                .filter(|s| !s.trim().is_empty())
                .unwrap_or(&cached.autotype_default_sequence)
                .to_owned();
            matches.push(MatchedAutoType {
                entry_id: cached.entry_id,
                group,
                title,
                username,
                match_level: AutoTypeMatchLevel::Association,
                matched_pattern: Some(pattern.clone()),
                sequence,
            });
            continue;
        }

        let trimmed_title = title.trim();
        if !trimmed_title.is_empty()
            && !target.window_title.trim().is_empty()
            && contains_ci(&target.window_title, trimmed_title)
        {
            matches.push(MatchedAutoType {
                entry_id: cached.entry_id,
                group,
                title,
                username,
                match_level: AutoTypeMatchLevel::Title,
                matched_pattern: None,
                sequence: cached.autotype_default_sequence.clone(),
            });
        }
    }

    matches.sort_by(|a, b| {
        a.match_level
            .cmp(&b.match_level)
            .then(a.title.cmp(&b.title))
            .then(a.username.cmp(&b.username))
            .then(a.entry_id.uuid().cmp(&b.entry_id.uuid()))
    });
    matches
}
