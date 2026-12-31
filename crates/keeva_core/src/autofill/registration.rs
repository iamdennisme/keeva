//! Persists the user's autofill setting and owns the local IPC listener lifecycle.
use super::AutofillIssue;
use crate::write_json;
use keeva_platform::{AppStorage, Effect, FileError, Outcome, Token};
use serde::{Deserialize, Serialize};
use std::{io, sync::Arc};

const SETTINGS: &str = "chrome-registration.json";
const MAX_SETTINGS_BYTES: usize = 64 * 1024;
const ENDPOINT: &str = "ipc.sock";

#[derive(Default, Serialize, Deserialize)]
struct Stored {
    enabled: bool,
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Listener {
    Off,
    Starting { token: Token, obsolete: bool },
    On,
    NeedsStop,
    Stopping(Token),
}

pub(crate) struct Registration {
    storage: Arc<dyn AppStorage>,
    stored: Stored,
    listener: Listener,
    shutdown: bool,
    issue: Option<AutofillIssue>,
    dirty: bool,
}

impl Registration {
    pub(crate) fn new(storage: Arc<dyn AppStorage>) -> Self {
        let loaded = match storage.read_bounded(SETTINGS, MAX_SETTINGS_BYTES) {
            Ok(Some(data)) => serde_json::from_slice(&data).map_err(io::Error::other),
            Ok(None) => Ok(Stored::default()),
            Err(error) => Err(error),
        };
        let dirty = loaded.is_err();
        Self {
            storage,
            stored: loaded.unwrap_or_default(),
            listener: Listener::Off,
            shutdown: false,
            issue: dirty.then_some(AutofillIssue::Connection),
            dirty,
        }
    }

    pub(crate) fn enabled(&self) -> bool {
        self.stored.enabled
    }

    pub(crate) fn busy(&self) -> bool {
        matches!(
            self.listener,
            Listener::Starting { .. } | Listener::Stopping(_)
        )
    }

    pub(crate) fn issue(&self) -> Option<AutofillIssue> {
        self.issue
    }

    pub(crate) fn accepts_ipc(&self) -> bool {
        self.listener == Listener::On
    }

    pub(crate) fn sync_listener(&mut self, can_listen: bool, token: Token) -> Vec<Effect> {
        if !can_listen {
            self.invalidate();
        }
        self.drive(can_listen, token)
    }

    pub(crate) fn set_enabled(&mut self, enabled: bool, token: Token) -> Vec<Effect> {
        if self.shutdown {
            return vec![];
        }
        self.issue = None;
        if !enabled {
            self.invalidate();
        }
        if self.stored.enabled != enabled || self.dirty {
            self.stored.enabled = enabled;
            self.dirty = write_json(&*self.storage, SETTINGS, &self.stored).is_err();
            if self.dirty {
                self.issue = Some(AutofillIssue::Connection);
            }
        }
        if enabled {
            vec![]
        } else {
            self.drive(false, token)
        }
    }

    pub(crate) fn shutdown(&mut self, token: Token) -> Vec<Effect> {
        self.shutdown = true;
        self.invalidate();
        self.drive(false, token)
    }

    fn invalidate(&mut self) {
        match &mut self.listener {
            Listener::Starting { obsolete, .. } => *obsolete = true,
            Listener::On => self.listener = Listener::NeedsStop,
            _ => (),
        }
    }

    fn drive(&mut self, can_listen: bool, token: Token) -> Vec<Effect> {
        match self.listener {
            Listener::NeedsStop => {
                self.listener = Listener::Stopping(token);
                vec![Effect::LocalIpcStop {
                    token,
                    endpoint: ENDPOINT.into(),
                }]
            }
            Listener::Off
                if can_listen && self.enabled() && !self.shutdown && self.issue.is_none() =>
            {
                self.listener = Listener::Starting {
                    token,
                    obsolete: false,
                };
                vec![Effect::LocalIpcListen {
                    token,
                    endpoint: ENDPOINT.into(),
                }]
            }
            _ => vec![],
        }
    }

    pub(crate) fn outcome(
        &mut self,
        outcome: &Outcome,
        can_listen: bool,
        next: Token,
    ) -> Vec<Effect> {
        match (self.listener, outcome) {
            (
                Listener::Starting { token, obsolete },
                Outcome::LocalIpcListening {
                    token: received,
                    result,
                },
            ) if token == *received => {
                self.listener = match result {
                    Ok(()) if obsolete => Listener::NeedsStop,
                    Ok(()) => Listener::On,
                    Err(_) => {
                        if !obsolete {
                            self.issue = Some(AutofillIssue::Connection);
                        }
                        Listener::Off
                    }
                };
            }
            (
                Listener::Stopping(token),
                Outcome::LocalIpcStopped {
                    token: received,
                    result,
                },
            ) if token == *received => match result {
                Ok(()) | Err(FileError::NotFound) => self.listener = Listener::Off,
                Err(_) => {
                    self.listener = Listener::NeedsStop;
                    self.issue = Some(AutofillIssue::Connection);
                    return vec![];
                }
            },
            _ => return vec![],
        }
        self.drive(can_listen, next)
    }
}

#[cfg(test)]
mod tests;
