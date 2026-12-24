//! Narrow structural primitives used by the adapter's witnessed inverse commands.
//! No undo stack, transport policy, or saved database snapshots live here.
use super::*;
use std::collections::HashSet;

impl Database {
    /// Restore the recorded previous parent of a node returned to the recycle bin.
    pub fn restore_entry_previous_parent(&mut self, id: EntryId, previous: Option<GroupId>) {
        let previous = previous.filter(|parent| self.groups.contains_key(parent));
        if let Some(entry) = self.entries.get_mut(&id) {
            entry.previous_parent_group = previous;
        }
    }

    /// Group counterpart of restoring the previous parent for a recycled entry.
    pub fn restore_group_previous_parent(&mut self, id: GroupId, previous: Option<GroupId>) {
        let previous = previous.filter(|parent| self.groups.contains_key(parent));
        if let Some(group) = self.groups.get_mut(&id) {
            group.previous_parent_group = previous;
        }
    }

    /// Relocate a set atomically after validating every parent/slot. Slots are
    /// absolute entry indexes; all targets are detached before ascending insertion.
    pub fn place_entries_exact(
        &mut self,
        placements: &[(EntryId, GroupId, usize)],
        newly_created: &[EntryId],
    ) -> bool {
        let mut targets = HashSet::new();
        for &(id, parent, _) in placements {
            if !targets.insert(id)
                || !self.entries.contains_key(&id)
                || !self.groups.contains_key(&parent)
            {
                return false;
            }
        }
        let mut ordered = placements.to_vec();
        ordered.sort_by_key(|&(id, parent, slot)| (parent.uuid(), slot, id.uuid()));
        if ordered
            .windows(2)
            .any(|w| matches!(w, [a, b] if a.1 == b.1 && a.2 == b.2))
        {
            return false;
        }
        let mut inserted = std::collections::HashMap::new();
        for &(_, parent, slot) in &ordered {
            let Some(group) = self.groups.get(&parent) else {
                return false;
            };
            let remaining = group
                .entries
                .iter()
                .filter(|id| !targets.contains(id))
                .count();
            let count = inserted.entry(parent).or_insert(0usize);
            if slot > remaining + *count {
                return false;
            }
            *count += 1;
        }
        for &(id, _, _) in &ordered {
            let Some(entry) = self.entries.get(&id) else {
                return false;
            };
            if let Some(group) = self.groups.get_mut(&entry.parent) {
                group.entries.shift_remove(&id);
            }
        }
        for (id, parent, slot) in ordered {
            let Some(entry) = self.entries.get_mut(&id) else {
                return false;
            };
            if !newly_created.contains(&id) {
                entry.previous_parent_group = Some(entry.parent);
                entry.times.location_changed = Some(Times::now());
            }
            entry.parent = parent;
            if let Some(group) = self.groups.get_mut(&parent) {
                group.entries.shift_insert(slot, id);
            }
        }
        true
    }

    /// Group counterpart. The effective recycle bin is excluded from logical
    /// positions; cycle checks use the final simultaneous parent graph.
    pub fn place_groups_exact(
        &mut self,
        placements: &[(GroupId, GroupId, usize)],
        excluded: Option<GroupId>,
        newly_created: &[GroupId],
    ) -> bool {
        let mut targets = HashSet::new();
        for &(id, parent, _) in placements {
            if id == self.root
                || Some(id) == excluded
                || !targets.insert(id)
                || !self.groups.contains_key(&id)
                || !self.groups.contains_key(&parent)
            {
                return false;
            }
        }
        for &(id, parent, _) in placements {
            let mut current = Some(parent);
            let mut count = 0;
            while let Some(next) = current {
                if next == id || count >= self.groups.len() {
                    return false;
                }
                count += 1;
                current = placements
                    .iter()
                    .find(|p| p.0 == next)
                    .map(|p| p.1)
                    .or_else(|| self.groups.get(&next).and_then(|g| g.parent));
            }
        }
        let mut ordered = placements.to_vec();
        ordered.sort_by_key(|&(id, parent, slot)| (parent.uuid(), slot, id.uuid()));
        if ordered
            .windows(2)
            .any(|w| matches!(w, [a, b] if a.1 == b.1 && a.2 == b.2))
        {
            return false;
        }
        let mut inserted = std::collections::HashMap::new();
        for &(_, parent, slot) in &ordered {
            let Some(group) = self.groups.get(&parent) else {
                return false;
            };
            let remaining = group
                .groups
                .iter()
                .filter(|id| !targets.contains(id) && Some(**id) != excluded)
                .count();
            let count = inserted.entry(parent).or_insert(0usize);
            if slot > remaining + *count {
                return false;
            }
            *count += 1;
        }
        for &(id, _, _) in &ordered {
            let old = self.groups.get(&id).and_then(|g| g.parent);
            if let Some(old) = old.and_then(|p| self.groups.get_mut(&p)) {
                old.groups.shift_remove(&id);
            }
        }
        for (id, parent, slot) in ordered {
            let Some(group) = self.groups.get_mut(&id) else {
                return false;
            };
            if !newly_created.contains(&id) {
                group.previous_parent_group = group.parent;
                group.times.location_changed = Some(Times::now());
            }
            group.parent = Some(parent);
            let Some(parent) = self.groups.get_mut(&parent) else {
                return false;
            };
            let physical = parent
                .groups
                .iter()
                .enumerate()
                .filter(|(_, id)| Some(**id) != excluded)
                .nth(slot)
                .map_or(parent.groups.len(), |(index, _)| index);
            parent.groups.shift_insert(physical, id);
        }
        true
    }
}

#[allow(clippy::indexing_slicing, clippy::unwrap_used)]
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn keeva_exact_placements_preflight_slots_cycles_and_leave_failure_unchanged() {
        let mut db = Database::new();
        let root = db.root;
        let left = db.root_mut().add_group().id();
        let right = db.root_mut().add_group().id();
        let child = db.group_mut(left).unwrap().add_group().id();
        let one = db.group_mut(left).unwrap().add_entry().id();
        let two = db.group_mut(left).unwrap().add_entry().id();
        let three = db.group_mut(left).unwrap().add_entry().id();
        let before = db.clone();
        assert!(!db.place_entries_exact(&[(one, right, 1)], &[]));
        assert!(db == before);
        assert!(!db.place_groups_exact(&[(left, child, 0)], None, &[]));
        assert!(db == before);
        assert!(!db.place_entries_exact(&[(one, right, 0), (three, right, 0)], &[]));
        assert!(db == before);
        assert!(db.place_entries_exact(&[(one, right, 0), (three, right, 1)], &[]));
        assert!(db.place_entries_exact(&[(three, left, 2), (one, left, 0)], &[]));
        assert!(db.groups[&left].entry_ids().collect::<Vec<_>>() == [one, two, three]);
        assert!(db.entries[&one].previous_parent_group == Some(right));
        let fresh = db.group_mut(left).unwrap().add_entry().id();
        assert!(db.place_entries_exact(&[(fresh, left, 1)], &[fresh]));
        assert!(db.entries[&fresh].previous_parent_group.is_none());
        assert!(db.groups[&root].group_ids().collect::<Vec<_>>() == [left, right]);
    }
}
