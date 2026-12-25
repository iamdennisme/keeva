//! UI subscription hub pushing state updates to attached Flutter engines
//! and buffering consumable notices while the main engine is destroyed.

use std::collections::{HashMap, VecDeque};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};

use crate::api::session_views::EventView;

const MAX_PENDING_NOTICES: usize = 16;
pub(crate) const MAIN_WINDOW_ID: &str = "main";

#[allow(clippy::enum_variant_names)]
#[cfg_attr(target_os = "android", allow(dead_code))]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum UiLaunchIntent {
    OpenMain,
    OpenGenerator,
    OpenSettings,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub(crate) enum UiDomain {
    Access,
    Workspace,
    Settings,
    Autofill,
    Diagnostics,
}

impl UiDomain {
    pub(crate) const ALL: [Self; 5] = [
        Self::Access,
        Self::Workspace,
        Self::Settings,
        Self::Autofill,
        Self::Diagnostics,
    ];
}

#[derive(Clone)]
pub(crate) struct UiUpdate {
    pub(crate) state_seq: u64,
    pub(crate) changed: bool,
    pub(crate) domains: Vec<UiDomain>,
    pub(crate) events: Vec<EventView>,
    pub(crate) intent: Option<UiLaunchIntent>,
}

pub(crate) struct UiBootstrap {
    pub(crate) state_seq: u64,
    pub(crate) initial_intent: Option<UiLaunchIntent>,
    pub(crate) pending_notices: Vec<EventView>,
    pub(crate) is_reattach: bool,
}

pub(crate) type UiSink = Box<dyn Fn(UiUpdate) -> bool + Send + Sync>;
type SharedUiSink = Arc<dyn Fn(UiUpdate) -> bool + Send + Sync>;

struct SinkEntry {
    id: u64,
    sink: SharedUiSink,
}

struct Inner {
    next_sink_id: u64,
    sinks: HashMap<String, SinkEntry>,
    pending_notices: VecDeque<EventView>,
    pending_intent: Option<UiLaunchIntent>,
    has_ever_attached_main: bool,
}

pub(crate) struct UiSubscriptionHub {
    state_seq: AtomicU64,
    inner: Mutex<Inner>,
}

fn is_bufferable_notice(event: &EventView) -> bool {
    matches!(
        event,
        EventView::Locked { .. }
            | EventView::ClipboardCleared
            | EventView::RecentSaveFailed
            | EventView::ConnectionFailed { .. }
    )
}

impl UiSubscriptionHub {
    pub(crate) fn new() -> Self {
        Self {
            state_seq: AtomicU64::new(0),
            inner: Mutex::new(Inner {
                next_sink_id: 1,
                sinks: HashMap::new(),
                pending_notices: VecDeque::new(),
                pending_intent: None,
                has_ever_attached_main: false,
            }),
        }
    }

    pub(crate) fn current_seq(&self) -> u64 {
        self.state_seq.load(Ordering::Acquire)
    }

    pub(crate) fn is_main_attached(&self) -> bool {
        self.inner
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .sinks
            .contains_key(MAIN_WINDOW_ID)
    }

    pub(crate) fn attach(&self, window_id: String, sink: UiSink) {
        let mut guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        let id = guard.next_sink_id;
        guard.next_sink_id = guard.next_sink_id.wrapping_add(1).max(1);
        guard.sinks.insert(
            window_id,
            SinkEntry {
                id,
                sink: Arc::from(sink),
            },
        );
    }

    pub(crate) fn take_bootstrap(&self, window_id: &str) -> UiBootstrap {
        let mut guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        let is_main = window_id == MAIN_WINDOW_ID;
        let is_reattach = is_main && guard.has_ever_attached_main;
        if is_main {
            guard.has_ever_attached_main = true;
        }
        let (initial_intent, pending_notices) = if is_main {
            (
                guard.pending_intent.take(),
                guard.pending_notices.drain(..).collect(),
            )
        } else {
            (None, Vec::new())
        };
        UiBootstrap {
            state_seq: self.current_seq(),
            initial_intent,
            pending_notices,
            is_reattach,
        }
    }

    pub(crate) fn detach(&self, window_id: &str) {
        self.inner
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .sinks
            .remove(window_id);
    }

    #[cfg_attr(target_os = "android", allow(dead_code))]
    pub(crate) fn set_launch_intent(&self, intent: UiLaunchIntent) {
        let target = {
            let mut guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
            if let Some(entry) = guard.sinks.get(MAIN_WINDOW_ID) {
                let seq = self.state_seq.fetch_add(1, Ordering::AcqRel) + 1;
                Some((seq, entry.id, Arc::clone(&entry.sink)))
            } else {
                guard.pending_intent = Some(intent);
                None
            }
        };
        if let Some((seq, id, sink)) = target {
            let update = UiUpdate {
                state_seq: seq,
                changed: false,
                domains: Vec::new(),
                events: Vec::new(),
                intent: Some(intent),
            };
            if !sink(update) {
                let mut guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
                if guard.sinks.get(MAIN_WINDOW_ID).is_some_and(|e| e.id == id) {
                    guard.sinks.remove(MAIN_WINDOW_ID);
                }
                if !guard.sinks.contains_key(MAIN_WINDOW_ID) {
                    guard.pending_intent = Some(intent);
                }
            }
        }
    }

    pub(crate) fn publish_domain(&self, domain: UiDomain) -> u64 {
        self.publish_with_domains(true, vec![domain], Vec::new())
    }

    #[cfg(test)]
    pub(crate) fn publish(&self, changed: bool, events: Vec<EventView>) -> u64 {
        let domains = if changed {
            UiDomain::ALL.to_vec()
        } else {
            Vec::new()
        };
        self.publish_with_domains(changed, domains, events)
    }

    pub(crate) fn publish_with_domains(
        &self,
        changed: bool,
        domains: Vec<UiDomain>,
        events: Vec<EventView>,
    ) -> u64 {
        if !changed && domains.is_empty() && events.is_empty() {
            return 0;
        }
        debug_assert!(
            !changed || !domains.is_empty(),
            "changed UI updates must declare at least one UiDomain"
        );
        let seq = self.state_seq.fetch_add(1, Ordering::AcqRel) + 1;
        let targets: Vec<(String, u64, SharedUiSink)> = {
            let mut guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
            if !guard.sinks.contains_key(MAIN_WINDOW_ID) {
                for event in &events {
                    if is_bufferable_notice(event) {
                        if guard.pending_notices.len() >= MAX_PENDING_NOTICES {
                            guard.pending_notices.pop_front();
                        }
                        guard.pending_notices.push_back(event.clone());
                    }
                }
            }
            guard
                .sinks
                .iter()
                .map(|(window_id, entry)| (window_id.clone(), entry.id, Arc::clone(&entry.sink)))
                .collect()
        };
        if !targets.is_empty() {
            let update = UiUpdate {
                state_seq: seq,
                changed,
                domains,
                events,
                intent: None,
            };
            let mut failed = Vec::new();
            for (window_id, id, sink) in targets {
                if !sink(update.clone()) {
                    failed.push((window_id, id));
                }
            }
            if !failed.is_empty() {
                let mut guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
                for (window_id, id) in failed {
                    if guard.sinks.get(&window_id).is_some_and(|e| e.id == id) {
                        guard.sinks.remove(&window_id);
                    }
                }
            }
        }
        seq
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::api::session_views::LockReasonView;
    use std::sync::Arc;

    #[test]
    fn buffers_notices_and_intent_while_main_is_detached_and_flags_reattach() {
        let hub = UiSubscriptionHub::new();
        let received = Arc::new(Mutex::new(Vec::<UiUpdate>::new()));
        let rec1 = Arc::clone(&received);
        hub.attach(
            MAIN_WINDOW_ID.to_owned(),
            Box::new(move |u| {
                rec1.lock().unwrap().push(u);
                true
            }),
        );
        let b1 = hub.take_bootstrap(MAIN_WINDOW_ID);
        assert!(!b1.is_reattach);
        assert!(b1.initial_intent.is_none());
        assert!(b1.pending_notices.is_empty());

        hub.detach(MAIN_WINDOW_ID);
        assert!(!hub.is_main_attached());

        hub.publish(
            true,
            vec![
                EventView::Locked {
                    reason: LockReasonView::Idle,
                },
                EventView::ClipboardCleared,
            ],
        );
        hub.set_launch_intent(UiLaunchIntent::OpenGenerator);

        hub.attach(MAIN_WINDOW_ID.to_owned(), Box::new(|_| true));
        let b2 = hub.take_bootstrap(MAIN_WINDOW_ID);
        assert!(b2.is_reattach);
        assert_eq!(b2.initial_intent, Some(UiLaunchIntent::OpenGenerator));
        assert_eq!(b2.pending_notices.len(), 2);
        assert!(matches!(
            b2.pending_notices[0],
            EventView::Locked {
                reason: LockReasonView::Idle
            }
        ));
        assert!(matches!(b2.pending_notices[1], EventView::ClipboardCleared));
    }

    #[test]
    fn sink_callback_may_reenter_hub_without_deadlock() {
        let hub = Arc::new(UiSubscriptionHub::new());
        let hub_in_sink = Arc::clone(&hub);
        let saw_attached = Arc::new(Mutex::new(Vec::<bool>::new()));
        let saw_ref = Arc::clone(&saw_attached);
        hub.attach(
            MAIN_WINDOW_ID.to_owned(),
            Box::new(move |_| {
                saw_ref.lock().unwrap().push(hub_in_sink.is_main_attached());
                true
            }),
        );
        hub.publish_domain(UiDomain::Access);
        hub.set_launch_intent(UiLaunchIntent::OpenMain);
        assert_eq!(*saw_attached.lock().unwrap(), vec![true, true]);
    }

    #[test]
    fn domain_scoped_publish_emits_only_target_domain() {
        let hub = UiSubscriptionHub::new();
        let seen = Arc::new(Mutex::new(Vec::<Vec<UiDomain>>::new()));
        let seen_ref = Arc::clone(&seen);
        hub.attach(
            MAIN_WINDOW_ID.to_owned(),
            Box::new(move |u| {
                seen_ref.lock().unwrap().push(u.domains);
                true
            }),
        );
        hub.publish_domain(UiDomain::Settings);
        hub.publish_domain(UiDomain::Diagnostics);
        hub.publish_domain(UiDomain::Workspace);
        let recorded = seen.lock().unwrap().clone();
        assert_eq!(
            recorded,
            vec![
                vec![UiDomain::Settings],
                vec![UiDomain::Diagnostics],
                vec![UiDomain::Workspace],
            ]
        );
    }

    #[test]
    fn noop_publish_returns_zero_without_aliasing_latest_seq() {
        let hub = UiSubscriptionHub::new();
        let seq = hub.publish_domain(UiDomain::Settings);
        assert!(seq > 0);
        assert_eq!(hub.publish_with_domains(false, Vec::new(), Vec::new()), 0);
    }
}
