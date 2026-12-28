//! UI subscription hub pushing state updates to attached Flutter engines
//! and buffering consumable notices while the main engine is destroyed.

use std::collections::{HashMap, VecDeque};
use std::sync::{Arc, Mutex};

use crate::api::ui::GlobalNoticeView;

const MAX_PENDING_NOTICES: usize = 16;
pub(crate) const MAIN_WINDOW_ID: &str = "main";

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub(crate) struct DomainRevisions {
    pub(crate) access: u64,
    pub(crate) workspace: u64,
    pub(crate) settings: u64,
    pub(crate) autofill: u64,
    pub(crate) diagnostics: u64,
    pub(crate) update: u64,
}

impl DomainRevisions {
    pub(crate) fn bump(&mut self, domain: UiDomain) {
        match domain {
            UiDomain::Access => self.access = self.access.saturating_add(1),
            UiDomain::Workspace => self.workspace = self.workspace.saturating_add(1),
            UiDomain::Settings => self.settings = self.settings.saturating_add(1),
            UiDomain::Autofill => self.autofill = self.autofill.saturating_add(1),
            UiDomain::Diagnostics => self.diagnostics = self.diagnostics.saturating_add(1),
            UiDomain::Update => self.update = self.update.saturating_add(1),
        }
    }

    pub(crate) fn bump_many(&mut self, domains: &[UiDomain]) {
        for &domain in domains {
            self.bump(domain);
        }
    }
}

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
    Update,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) enum UiPushFrame {
    Bootstrap {
        revisions: DomainRevisions,
        initial_intent: Option<UiLaunchIntent>,
        pending_notices: Vec<GlobalNoticeView>,
        is_reattach: bool,
    },
    Delta {
        revisions: DomainRevisions,
        notices: Vec<GlobalNoticeView>,
        intent: Option<UiLaunchIntent>,
    },
}

/// Callback invoked with pushed UI frames.
/// Sinks must not call `attach`, `publish_*`, or `set_launch_intent` reentrantly;
/// read-only queries (`is_main_attached`) and `UiSubscriptionHub::detach` directly
/// (not `HostRuntime::detach_ui("main")`, which dispatches a visibility reply)
/// are safe because `inner` is unlocked.
pub(crate) type UiSink = Box<dyn Fn(UiPushFrame) -> bool + Send + Sync>;
type SharedUiSink = Arc<dyn Fn(UiPushFrame) -> bool + Send + Sync>;

struct SinkEntry {
    id: u64,
    sink: SharedUiSink,
    send_lock: Arc<Mutex<()>>,
}

struct Inner {
    next_sink_id: u64,
    revisions: DomainRevisions,
    sinks: HashMap<String, SinkEntry>,
    pending_notices: VecDeque<GlobalNoticeView>,
    pending_intent: Option<UiLaunchIntent>,
    has_ever_attached_main: bool,
}

pub(crate) struct UiSubscriptionHub {
    // Serializes all "main" attach/publish/intent sends and rollbacks.
    // Strict lock order: main_send_lock -> inner (drop inner before invoking sink).
    main_send_lock: Mutex<()>,
    inner: Mutex<Inner>,
}

fn is_bufferable_notice(notice: &GlobalNoticeView) -> bool {
    matches!(
        notice,
        GlobalNoticeView::Locked { .. }
            | GlobalNoticeView::ClipboardCleared
            | GlobalNoticeView::RecentSaveFailed
            | GlobalNoticeView::ConnectionFailed { .. }
    )
}

fn push_pending_notices(queue: &mut VecDeque<GlobalNoticeView>, notices: &[GlobalNoticeView]) {
    for notice in notices {
        if is_bufferable_notice(notice) {
            if queue.len() >= MAX_PENDING_NOTICES {
                queue.pop_front();
            }
            queue.push_back(notice.clone());
        }
    }
}

impl UiSubscriptionHub {
    pub(crate) fn new() -> Self {
        Self {
            main_send_lock: Mutex::new(()),
            inner: Mutex::new(Inner {
                next_sink_id: 1,
                revisions: DomainRevisions::default(),
                sinks: HashMap::new(),
                pending_notices: VecDeque::new(),
                pending_intent: None,
                has_ever_attached_main: false,
            }),
        }
    }

    pub(crate) fn is_main_attached(&self) -> bool {
        self.inner
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .sinks
            .contains_key(MAIN_WINDOW_ID)
    }

    pub(crate) fn attach(&self, window_id: String, sink: UiSink) {
        let sink: SharedUiSink = Arc::from(sink);
        let is_main = window_id == MAIN_WINDOW_ID;
        let _main_guard = is_main.then(|| {
            self.main_send_lock
                .lock()
                .unwrap_or_else(|e| e.into_inner())
        });
        let send_lock = Arc::new(Mutex::new(()));
        // For secondary windows, lock the brand-new per-sink mutex before registering
        // so Bootstrap is always frame #0. For main, _main_guard serializes all sends.
        let secondary_guard =
            (!is_main).then(|| send_lock.lock().unwrap_or_else(|e| e.into_inner()));
        let (id, revisions, is_reattach, initial_intent, pending_notices, replaced_entry) = {
            let mut guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
            let id = guard.next_sink_id;
            guard.next_sink_id = guard.next_sink_id.wrapping_add(1).max(1);
            let revisions = guard.revisions;
            let (is_reattach, initial_intent, pending_notices) = if is_main {
                let is_reattach = guard.has_ever_attached_main;
                guard.has_ever_attached_main = true;
                (
                    is_reattach,
                    guard.pending_intent.take(),
                    guard.pending_notices.drain(..).collect::<Vec<_>>(),
                )
            } else {
                (false, None, Vec::new())
            };
            let replaced_entry = guard.sinks.insert(
                window_id.clone(),
                SinkEntry {
                    id,
                    sink: Arc::clone(&sink),
                    send_lock: Arc::clone(&send_lock),
                },
            );
            (
                id,
                revisions,
                is_reattach,
                initial_intent,
                pending_notices,
                replaced_entry,
            )
        };
        drop(replaced_entry);
        let ok = sink(UiPushFrame::Bootstrap {
            revisions,
            initial_intent,
            pending_notices: pending_notices.clone(),
            is_reattach,
        });
        drop(secondary_guard);
        if !ok {
            let mut guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
            if guard.sinks.get(&window_id).is_some_and(|e| e.id == id) {
                guard.sinks.remove(&window_id);
            }
            if is_main && !guard.sinks.contains_key(MAIN_WINDOW_ID) {
                if guard.pending_intent.is_none() {
                    guard.pending_intent = initial_intent;
                }
                for notice in pending_notices.into_iter().rev() {
                    if guard.pending_notices.len() >= MAX_PENDING_NOTICES {
                        break;
                    }
                    guard.pending_notices.push_front(notice);
                }
                guard.has_ever_attached_main = is_reattach;
            }
        }
    }

    pub(crate) fn detach(&self, window_id: &str) -> bool {
        self.inner
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .sinks
            .remove(window_id)
            .is_some()
    }

    #[cfg_attr(target_os = "android", allow(dead_code))]
    pub(crate) fn set_launch_intent(&self, intent: UiLaunchIntent) {
        let _main_guard = self
            .main_send_lock
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        let main_target = {
            let mut guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
            let revisions = guard.revisions;
            if let Some(entry) = guard.sinks.get(MAIN_WINDOW_ID) {
                Some((revisions, entry.id, Arc::clone(&entry.sink)))
            } else {
                guard.pending_intent = Some(intent);
                None
            }
        };
        if let Some((revisions, id, sink)) = main_target {
            let ok = sink(UiPushFrame::Delta {
                revisions,
                notices: Vec::new(),
                intent: Some(intent),
            });
            if !ok {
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

    pub(crate) fn publish_domain(&self, domain: UiDomain) {
        self.publish_domains_and_notices(&[domain], Vec::new());
    }

    pub(crate) fn publish_domains_and_notices(
        &self,
        domains: &[UiDomain],
        notices: Vec<GlobalNoticeView>,
    ) {
        if domains.is_empty() && notices.is_empty() {
            return;
        }
        let main_guard = self
            .main_send_lock
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        let (revisions, main_target, secondary_targets) = {
            let mut guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
            guard.revisions.bump_many(domains);
            let revisions = guard.revisions;
            let main_target = if let Some(entry) = guard.sinks.get(MAIN_WINDOW_ID) {
                Some((entry.id, Arc::clone(&entry.sink)))
            } else {
                push_pending_notices(&mut guard.pending_notices, &notices);
                None
            };
            let secondary_targets: Vec<(String, u64, SharedUiSink, Arc<Mutex<()>>)> = guard
                .sinks
                .iter()
                .filter(|(window_id, _)| window_id.as_str() != MAIN_WINDOW_ID)
                .map(|(window_id, entry)| {
                    (
                        window_id.clone(),
                        entry.id,
                        Arc::clone(&entry.sink),
                        Arc::clone(&entry.send_lock),
                    )
                })
                .collect();
            (revisions, main_target, secondary_targets)
        };
        if let Some((id, sink)) = main_target {
            let ok = sink(UiPushFrame::Delta {
                revisions,
                notices: notices.clone(),
                intent: None,
            });
            if !ok {
                let mut guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
                if guard.sinks.get(MAIN_WINDOW_ID).is_some_and(|e| e.id == id) {
                    guard.sinks.remove(MAIN_WINDOW_ID);
                }
                if !guard.sinks.contains_key(MAIN_WINDOW_ID) {
                    push_pending_notices(&mut guard.pending_notices, &notices);
                }
            }
        }
        drop(main_guard);
        if !secondary_targets.is_empty() {
            let mut failed = Vec::new();
            for (window_id, id, sink, send_lock) in secondary_targets {
                let send_guard = send_lock.lock().unwrap_or_else(|e| e.into_inner());
                let ok = sink(UiPushFrame::Delta {
                    revisions,
                    notices: notices.clone(),
                    intent: None,
                });
                drop(send_guard);
                if !ok {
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
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::api::remote::RemoteErrorView;
    use crate::api::session_views::{ClipboardFieldView, ClipboardSourceView, LockReasonView};
    use std::sync::Arc;
    use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
    use std::thread;

    #[test]
    fn buffers_notices_and_intent_while_main_is_detached_and_flags_reattach() {
        let hub = UiSubscriptionHub::new();
        let frames1 = Arc::new(Mutex::new(Vec::<UiPushFrame>::new()));
        let rec1 = Arc::clone(&frames1);
        hub.attach(
            MAIN_WINDOW_ID.to_owned(),
            Box::new(move |f| {
                rec1.lock().unwrap().push(f);
                true
            }),
        );
        match frames1.lock().unwrap().first().expect("bootstrap frame") {
            UiPushFrame::Bootstrap {
                is_reattach,
                initial_intent,
                pending_notices,
                ..
            } => {
                assert!(!is_reattach);
                assert!(initial_intent.is_none());
                assert!(pending_notices.is_empty());
            }
            UiPushFrame::Delta { .. } => panic!("expected bootstrap as frame 0"),
        }

        hub.detach(MAIN_WINDOW_ID);
        assert!(!hub.is_main_attached());

        hub.publish_domains_and_notices(
            &[UiDomain::Access],
            vec![
                GlobalNoticeView::Locked {
                    reason: LockReasonView::Idle,
                },
                GlobalNoticeView::ClipboardCleared,
                GlobalNoticeView::RecentSaveFailed,
                GlobalNoticeView::ConnectionFailed {
                    error: RemoteErrorView::NetworkUnavailable,
                },
                GlobalNoticeView::VaultEntriesUpdated,
            ],
        );
        hub.set_launch_intent(UiLaunchIntent::OpenGenerator);

        let frames2 = Arc::new(Mutex::new(Vec::<UiPushFrame>::new()));
        let rec2 = Arc::clone(&frames2);
        hub.attach(
            MAIN_WINDOW_ID.to_owned(),
            Box::new(move |f| {
                rec2.lock().unwrap().push(f);
                true
            }),
        );
        match frames2.lock().unwrap().first().expect("reattach bootstrap") {
            UiPushFrame::Bootstrap {
                is_reattach,
                initial_intent,
                pending_notices,
                revisions,
            } => {
                assert!(*is_reattach);
                assert_eq!(*initial_intent, Some(UiLaunchIntent::OpenGenerator));
                assert_eq!(revisions.access, 1);
                assert!(!pending_notices.contains(&GlobalNoticeView::VaultEntriesUpdated));
                assert_eq!(
                    pending_notices,
                    &vec![
                        GlobalNoticeView::Locked {
                            reason: LockReasonView::Idle,
                        },
                        GlobalNoticeView::ClipboardCleared,
                        GlobalNoticeView::RecentSaveFailed,
                        GlobalNoticeView::ConnectionFailed {
                            error: RemoteErrorView::NetworkUnavailable,
                        },
                    ]
                );
            }
            UiPushFrame::Delta { .. } => panic!("expected bootstrap as frame 0"),
        }

        // Second reattach drains cleanly with empty notices and no intent.
        hub.detach(MAIN_WINDOW_ID);
        let frames3 = Arc::new(Mutex::new(Vec::<UiPushFrame>::new()));
        let rec3 = Arc::clone(&frames3);
        hub.attach(
            MAIN_WINDOW_ID.to_owned(),
            Box::new(move |f| {
                rec3.lock().unwrap().push(f);
                true
            }),
        );
        match frames3.lock().unwrap().first().expect("third bootstrap") {
            UiPushFrame::Bootstrap {
                is_reattach,
                initial_intent,
                pending_notices,
                ..
            } => {
                assert!(*is_reattach);
                assert!(initial_intent.is_none());
                assert!(pending_notices.is_empty());
            }
            UiPushFrame::Delta { .. } => panic!("expected bootstrap as frame 0"),
        }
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
        assert_eq!(*saw_attached.lock().unwrap(), vec![true, true, true]);
    }

    #[test]
    fn domain_revisions_isolate_domains_and_pure_notices_bump_zero() {
        let hub = UiSubscriptionHub::new();
        let seen = Arc::new(Mutex::new(Vec::<DomainRevisions>::new()));
        let seen_ref = Arc::clone(&seen);
        hub.attach(
            MAIN_WINDOW_ID.to_owned(),
            Box::new(move |frame| {
                let revs = match frame {
                    UiPushFrame::Bootstrap { revisions, .. }
                    | UiPushFrame::Delta { revisions, .. } => revisions,
                };
                seen_ref.lock().unwrap().push(revs);
                true
            }),
        );
        hub.publish_domain(UiDomain::Settings);
        hub.publish_domains_and_notices(
            &[],
            vec![GlobalNoticeView::ClipboardCopied {
                source: ClipboardSourceView::Entry,
                field: ClipboardFieldView::Password,
                clear_after_ms: 30_000,
            }],
        );
        hub.publish_domains_and_notices(&[], vec![GlobalNoticeView::AttachmentExported]);
        hub.publish_domain(UiDomain::Diagnostics);
        hub.publish_domain(UiDomain::Workspace);
        let recorded = seen.lock().unwrap().clone();
        assert_eq!(
            recorded,
            vec![
                DomainRevisions::default(),
                DomainRevisions {
                    settings: 1,
                    ..Default::default()
                },
                DomainRevisions {
                    settings: 1,
                    ..Default::default()
                },
                DomainRevisions {
                    settings: 1,
                    ..Default::default()
                },
                DomainRevisions {
                    settings: 1,
                    diagnostics: 1,
                    ..Default::default()
                },
                DomainRevisions {
                    settings: 1,
                    workspace: 1,
                    diagnostics: 1,
                    ..Default::default()
                },
            ]
        );
    }

    #[test]
    fn noop_publish_sends_no_frames_and_bumps_zero_revisions() {
        let hub = UiSubscriptionHub::new();
        let seen = Arc::new(Mutex::new(Vec::<UiPushFrame>::new()));
        let seen_ref = Arc::clone(&seen);
        hub.attach(
            MAIN_WINDOW_ID.to_owned(),
            Box::new(move |f| {
                seen_ref.lock().unwrap().push(f);
                true
            }),
        );
        hub.publish_domain(UiDomain::Settings);
        hub.publish_domains_and_notices(&[], Vec::new());
        let recorded = seen.lock().unwrap().clone();
        assert_eq!(recorded.len(), 2, "expected bootstrap + 1 settings delta");
        match &recorded[1] {
            UiPushFrame::Delta {
                revisions,
                notices,
                intent,
            } => {
                assert_eq!(
                    *revisions,
                    DomainRevisions {
                        settings: 1,
                        ..Default::default()
                    }
                );
                assert!(notices.is_empty());
                assert!(intent.is_none());
            }
            UiPushFrame::Bootstrap { .. } => panic!("expected delta"),
        }
    }

    #[test]
    fn failed_bootstrap_rolls_back_pending_notices_and_intent() {
        let hub = UiSubscriptionHub::new();
        hub.publish_domains_and_notices(
            &[UiDomain::Access],
            vec![GlobalNoticeView::ClipboardCleared],
        );
        hub.set_launch_intent(UiLaunchIntent::OpenSettings);

        let attempted = Arc::new(AtomicBool::new(false));
        let attempted_ref = Arc::clone(&attempted);
        hub.attach(
            MAIN_WINDOW_ID.to_owned(),
            Box::new(move |frame| {
                assert!(matches!(frame, UiPushFrame::Bootstrap { .. }));
                attempted_ref.store(true, Ordering::Release);
                false
            }),
        );
        assert!(attempted.load(Ordering::Acquire));
        assert!(!hub.is_main_attached());

        let recovered = Arc::new(Mutex::new(Vec::<UiPushFrame>::new()));
        let recovered_ref = Arc::clone(&recovered);
        hub.attach(
            MAIN_WINDOW_ID.to_owned(),
            Box::new(move |frame| {
                recovered_ref.lock().unwrap().push(frame);
                true
            }),
        );
        match recovered
            .lock()
            .unwrap()
            .first()
            .expect("recovered bootstrap")
        {
            UiPushFrame::Bootstrap {
                revisions,
                initial_intent,
                pending_notices,
                is_reattach,
            } => {
                assert!(!is_reattach);
                assert_eq!(revisions.access, 1);
                assert_eq!(*initial_intent, Some(UiLaunchIntent::OpenSettings));
                assert_eq!(pending_notices, &vec![GlobalNoticeView::ClipboardCleared]);
            }
            UiPushFrame::Delta { .. } => panic!("expected bootstrap"),
        }
    }

    #[test]
    fn atomic_attach_under_concurrent_publishes_never_loses_or_duplicates_notices() {
        const TOTAL_ACCESS_BUMPS: usize = 60;
        const TOTAL_NOTICES: usize = 12;

        let hub = Arc::new(UiSubscriptionHub::new());
        let seen_notices = Arc::new(Mutex::new(0usize));
        let seen_intents = Arc::new(Mutex::new(0usize));
        let max_access = Arc::new(AtomicU64::new(0));
        let done = Arc::new(AtomicBool::new(false));

        let hub_pub = Arc::clone(&hub);
        let pub_thread = thread::spawn(move || {
            for i in 0..TOTAL_ACCESS_BUMPS {
                let notices = if i < TOTAL_NOTICES {
                    vec![GlobalNoticeView::ClipboardCleared]
                } else {
                    Vec::new()
                };
                hub_pub.publish_domains_and_notices(&[UiDomain::Access], notices);
                thread::yield_now();
            }
        });

        let hub_intent = Arc::clone(&hub);
        let intent_thread = thread::spawn(move || {
            hub_intent.set_launch_intent(UiLaunchIntent::OpenGenerator);
        });

        let hub_attach = Arc::clone(&hub);
        let done_attach = Arc::clone(&done);
        let notices_attach = Arc::clone(&seen_notices);
        let intents_attach = Arc::clone(&seen_intents);
        let max_access_attach = Arc::clone(&max_access);
        let attach_thread = thread::spawn(move || {
            let mut iterations = 0usize;
            while iterations < 10 || !done_attach.load(Ordering::Acquire) {
                let local_state = Arc::new(Mutex::new((true, Vec::<UiPushFrame>::new())));
                let local_ref = Arc::clone(&local_state);
                let hub_reenter = Arc::clone(&hub_attach);
                hub_attach.attach(
                    MAIN_WINDOW_ID.to_owned(),
                    Box::new(move |frame| {
                        let _ = hub_reenter.is_main_attached();
                        let mut st = local_ref.lock().unwrap();
                        if !st.0 {
                            return false;
                        }
                        st.1.push(frame);
                        true
                    }),
                );
                thread::yield_now();
                hub_attach.detach(MAIN_WINDOW_ID);

                let frames = {
                    let mut st = local_state.lock().unwrap();
                    st.0 = false;
                    std::mem::take(&mut st.1)
                };
                assert!(!frames.is_empty(), "attach must always deliver Bootstrap");
                assert!(
                    matches!(frames[0], UiPushFrame::Bootstrap { .. }),
                    "frame #0 must always be Bootstrap"
                );
                let mut local_notice_count = 0usize;
                let mut local_intent_count = 0usize;
                for frame in &frames {
                    match frame {
                        UiPushFrame::Bootstrap {
                            revisions,
                            initial_intent,
                            pending_notices,
                            ..
                        } => {
                            max_access_attach.fetch_max(revisions.access, Ordering::AcqRel);
                            local_notice_count += pending_notices.len();
                            if initial_intent.is_some() {
                                local_intent_count += 1;
                            }
                        }
                        UiPushFrame::Delta {
                            revisions,
                            notices,
                            intent,
                        } => {
                            max_access_attach.fetch_max(revisions.access, Ordering::AcqRel);
                            local_notice_count += notices.len();
                            if intent.is_some() {
                                local_intent_count += 1;
                            }
                        }
                    }
                }
                *notices_attach.lock().unwrap() += local_notice_count;
                *intents_attach.lock().unwrap() += local_intent_count;
                iterations += 1;
            }
        });

        pub_thread.join().unwrap();
        intent_thread.join().unwrap();
        done.store(true, Ordering::Release);
        attach_thread.join().unwrap();

        // Final attach drains anything buffered while "main" was detached after the last loop iteration.
        let final_frames = Arc::new(Mutex::new(Vec::<UiPushFrame>::new()));
        let final_ref = Arc::clone(&final_frames);
        hub.attach(
            MAIN_WINDOW_ID.to_owned(),
            Box::new(move |frame| {
                final_ref.lock().unwrap().push(frame);
                true
            }),
        );
        for frame in final_frames.lock().unwrap().iter() {
            match frame {
                UiPushFrame::Bootstrap {
                    revisions,
                    initial_intent,
                    pending_notices,
                    ..
                } => {
                    max_access.fetch_max(revisions.access, Ordering::AcqRel);
                    *seen_notices.lock().unwrap() += pending_notices.len();
                    if initial_intent.is_some() {
                        *seen_intents.lock().unwrap() += 1;
                    }
                }
                UiPushFrame::Delta {
                    revisions,
                    notices,
                    intent,
                } => {
                    max_access.fetch_max(revisions.access, Ordering::AcqRel);
                    *seen_notices.lock().unwrap() += notices.len();
                    if intent.is_some() {
                        *seen_intents.lock().unwrap() += 1;
                    }
                }
            }
        }

        assert_eq!(*seen_notices.lock().unwrap(), TOTAL_NOTICES);
        assert_eq!(*seen_intents.lock().unwrap(), 1);
        assert_eq!(
            max_access.load(Ordering::Acquire),
            TOTAL_ACCESS_BUMPS as u64
        );
    }

    #[test]
    fn concurrent_attach_during_failed_bootstrap_preserves_intent_notices_and_reattach() {
        use std::sync::mpsc;
        use std::time::Duration;

        let hub = Arc::new(UiSubscriptionHub::new());
        hub.publish_domains_and_notices(
            &[UiDomain::Access],
            vec![GlobalNoticeView::ClipboardCleared],
        );
        hub.set_launch_intent(UiLaunchIntent::OpenSettings);

        let (started_tx, started_rx) = mpsc::channel();
        let (release_tx, release_rx) = mpsc::channel();
        let release_rx = Arc::new(Mutex::new(release_rx));
        let sink_c_entered = Arc::new(AtomicBool::new(false));

        let hub_a = Arc::clone(&hub);
        let release_a = Arc::clone(&release_rx);
        let thread_a = thread::spawn(move || {
            hub_a.attach(
                MAIN_WINDOW_ID.to_owned(),
                Box::new(move |frame| {
                    assert!(matches!(frame, UiPushFrame::Bootstrap { .. }));
                    started_tx.send(()).unwrap();
                    release_a.lock().unwrap().recv().unwrap();
                    false
                }),
            );
        });

        started_rx.recv().unwrap();

        let hub_c = Arc::clone(&hub);
        let sink_c_entered_ref = Arc::clone(&sink_c_entered);
        let frames_c = Arc::new(Mutex::new(Vec::<UiPushFrame>::new()));
        let frames_c_ref = Arc::clone(&frames_c);
        let (c_started_tx, c_started_rx) = mpsc::channel();
        let thread_c = thread::spawn(move || {
            c_started_tx.send(()).unwrap();
            hub_c.attach(
                MAIN_WINDOW_ID.to_owned(),
                Box::new(move |frame| {
                    sink_c_entered_ref.store(true, Ordering::Release);
                    frames_c_ref.lock().unwrap().push(frame);
                    true
                }),
            );
        });

        c_started_rx.recv().unwrap();
        thread::sleep(Duration::from_millis(20));
        assert!(
            !sink_c_entered.load(Ordering::Acquire),
            "sinkC must wait for sinkA Bootstrap rollback under main_send_lock"
        );

        release_tx.send(()).unwrap();
        thread_a.join().unwrap();
        thread_c.join().unwrap();

        assert!(hub.is_main_attached());
        match frames_c
            .lock()
            .unwrap()
            .first()
            .expect("sinkC bootstrap frame")
        {
            UiPushFrame::Bootstrap {
                revisions,
                initial_intent,
                pending_notices,
                is_reattach,
            } => {
                assert!(!is_reattach);
                assert_eq!(revisions.access, 1);
                assert_eq!(*initial_intent, Some(UiLaunchIntent::OpenSettings));
                assert_eq!(pending_notices, &vec![GlobalNoticeView::ClipboardCleared]);
            }
            UiPushFrame::Delta { .. } => panic!("expected bootstrap frame"),
        }
    }

    #[test]
    fn concurrent_publish_and_intent_failure_preserves_fifo_order_and_latest_intent() {
        use std::sync::mpsc;
        use std::time::Duration;

        let hub = Arc::new(UiSubscriptionHub::new());
        let n1 = GlobalNoticeView::Locked {
            reason: LockReasonView::Idle,
        };
        let n2 = GlobalNoticeView::ClipboardCleared;

        let (started_tx, started_rx) = mpsc::channel();
        let (release_tx, release_rx) = mpsc::channel();
        let release_rx = Arc::new(Mutex::new(release_rx));
        let release_a = Arc::clone(&release_rx);
        let blocked_first = Arc::new(AtomicBool::new(false));
        let blocked_first_ref = Arc::clone(&blocked_first);
        hub.attach(
            MAIN_WINDOW_ID.to_owned(),
            Box::new(move |frame| match frame {
                UiPushFrame::Bootstrap { .. } => true,
                UiPushFrame::Delta { .. } => {
                    if !blocked_first_ref.swap(true, Ordering::AcqRel) {
                        started_tx.send(()).unwrap();
                        release_a.lock().unwrap().recv().unwrap();
                    }
                    false
                }
            }),
        );

        let hub_1 = Arc::clone(&hub);
        let n1_send = n1.clone();
        let t1 = thread::spawn(move || {
            hub_1.publish_domains_and_notices(&[UiDomain::Access], vec![n1_send]);
        });

        started_rx.recv().unwrap();

        let (t2_started_tx, t2_started_rx) = mpsc::channel();
        let hub_2 = Arc::clone(&hub);
        let n2_send = n2.clone();
        let t2 = thread::spawn(move || {
            t2_started_tx.send(()).unwrap();
            hub_2.publish_domains_and_notices(&[UiDomain::Access], vec![n2_send]);
        });

        t2_started_rx.recv().unwrap();
        thread::sleep(Duration::from_millis(20));
        release_tx.send(()).unwrap();
        t1.join().unwrap();
        t2.join().unwrap();

        let frames_c = Arc::new(Mutex::new(Vec::<UiPushFrame>::new()));
        let frames_c_ref = Arc::clone(&frames_c);
        hub.attach(
            MAIN_WINDOW_ID.to_owned(),
            Box::new(move |frame| {
                frames_c_ref.lock().unwrap().push(frame);
                true
            }),
        );
        match frames_c.lock().unwrap().first().expect("sinkC bootstrap") {
            UiPushFrame::Bootstrap {
                pending_notices, ..
            } => {
                assert_eq!(pending_notices, &vec![n1, n2]);
            }
            UiPushFrame::Delta { .. } => panic!("expected bootstrap frame"),
        }

        // Verify a newer launch intent is never overwritten by an older failing send.
        let (intent_started_tx, intent_started_rx) = mpsc::channel();
        let (intent_release_tx, intent_release_rx) = mpsc::channel();
        let intent_release_rx = Arc::new(Mutex::new(intent_release_rx));
        let intent_release_a = Arc::clone(&intent_release_rx);
        let intent_blocked_first = Arc::new(AtomicBool::new(false));
        let intent_blocked_first_ref = Arc::clone(&intent_blocked_first);
        hub.attach(
            MAIN_WINDOW_ID.to_owned(),
            Box::new(move |frame| match frame {
                UiPushFrame::Bootstrap { .. } => true,
                UiPushFrame::Delta { .. } => {
                    if !intent_blocked_first_ref.swap(true, Ordering::AcqRel) {
                        intent_started_tx.send(()).unwrap();
                        intent_release_a.lock().unwrap().recv().unwrap();
                    }
                    false
                }
            }),
        );

        let hub_i1 = Arc::clone(&hub);
        let ti1 = thread::spawn(move || {
            hub_i1.set_launch_intent(UiLaunchIntent::OpenGenerator);
        });

        intent_started_rx.recv().unwrap();

        let (ti2_started_tx, ti2_started_rx) = mpsc::channel();
        let hub_i2 = Arc::clone(&hub);
        let ti2 = thread::spawn(move || {
            ti2_started_tx.send(()).unwrap();
            hub_i2.set_launch_intent(UiLaunchIntent::OpenSettings);
        });

        ti2_started_rx.recv().unwrap();
        thread::sleep(Duration::from_millis(20));
        intent_release_tx.send(()).unwrap();
        ti1.join().unwrap();
        ti2.join().unwrap();

        let frames_c2 = Arc::new(Mutex::new(Vec::<UiPushFrame>::new()));
        let frames_c2_ref = Arc::clone(&frames_c2);
        hub.attach(
            MAIN_WINDOW_ID.to_owned(),
            Box::new(move |frame| {
                frames_c2_ref.lock().unwrap().push(frame);
                true
            }),
        );
        match frames_c2.lock().unwrap().first().expect("sinkC2 bootstrap") {
            UiPushFrame::Bootstrap { initial_intent, .. } => {
                assert_eq!(*initial_intent, Some(UiLaunchIntent::OpenSettings));
            }
            UiPushFrame::Delta { .. } => panic!("expected bootstrap frame"),
        }
    }

    #[test]
    fn detach_returns_whether_a_sink_was_removed() {
        let hub = UiSubscriptionHub::new();
        assert!(!hub.detach(MAIN_WINDOW_ID));

        hub.attach(MAIN_WINDOW_ID.to_owned(), Box::new(|_| true));
        assert!(hub.detach(MAIN_WINDOW_ID));
        assert!(!hub.detach(MAIN_WINDOW_ID));
    }

    #[test]
    fn replacing_active_main_sink_drops_previous_sink_after_releasing_inner_lock() {
        let hub = Arc::new(UiSubscriptionHub::new());
        struct DropObserver {
            hub: Arc<UiSubscriptionHub>,
            saw_unlocked: Arc<AtomicBool>,
        }
        impl Drop for DropObserver {
            fn drop(&mut self) {
                self.saw_unlocked
                    .store(self.hub.is_main_attached(), Ordering::Release);
            }
        }

        let saw_unlocked = Arc::new(AtomicBool::new(false));
        let observer = DropObserver {
            hub: Arc::clone(&hub),
            saw_unlocked: Arc::clone(&saw_unlocked),
        };
        hub.attach(
            MAIN_WINDOW_ID.to_owned(),
            Box::new(move |_| {
                let _ = &observer;
                true
            }),
        );

        let frames = Arc::new(Mutex::new(Vec::<UiPushFrame>::new()));
        let rec = Arc::clone(&frames);
        hub.attach(
            MAIN_WINDOW_ID.to_owned(),
            Box::new(move |frame| {
                rec.lock().unwrap().push(frame);
                true
            }),
        );

        assert!(saw_unlocked.load(Ordering::Acquire));
        assert!(matches!(
            frames.lock().unwrap().first(),
            Some(UiPushFrame::Bootstrap {
                is_reattach: true,
                ..
            })
        ));
    }
}
