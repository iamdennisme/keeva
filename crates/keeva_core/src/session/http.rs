//! Internal HTTP task execution and receipt routing for session workflows.

use super::*;
use crate::http::{HttpError, HttpResponse, HttpTransport};

pub(super) enum Receipt {
    WebAuthOpened {
        token: Token,
        result: Result<Zeroizing<String>, WebAuthError>,
    },
    KeychainRead {
        token: Token,
        result: Result<Zeroizing<Vec<u8>>, KeychainError>,
    },
    KeychainStored {
        token: Token,
        result: Result<(), KeychainError>,
    },
    HttpResponse {
        token: Token,
        result: Result<HttpResponse, HttpError>,
        detail: Option<SystemErrorDetail>,
    },
}

impl TryFrom<Outcome> for Receipt {
    type Error = ();

    fn try_from(outcome: Outcome) -> Result<Self, Self::Error> {
        match outcome.into_parts().0 {
            Outcome::WebAuthOpened { token, result } => Ok(Self::WebAuthOpened { token, result }),
            Outcome::KeychainRead { token, result } => Ok(Self::KeychainRead { token, result }),
            Outcome::KeychainStored { token, result } => Ok(Self::KeychainStored { token, result }),
            _ => Err(()),
        }
    }
}

impl Core {
    /// Execute one Core-owned HTTP task without holding the session lock during transport I/O.
    pub fn run_http_task(&self, token: Token, transport: &dyn HttpTransport, now_ms: u64) -> Reply {
        let task = self.with(|state| {
            let permitted = !state.access.stopped
                && state
                    .connections
                    .active_http_tasks
                    .get(&token)
                    .is_some_and(|task| {
                        (task.survives_lock || task.epoch == state.epoch)
                            && (!task.mutating || task.claimed)
                    });
            if !permitted {
                return None;
            }
            state
                .connections
                .active_http_tasks
                .remove(&token)
                .map(|task| (task.epoch, task.survives_lock, task.request))
        });
        let Some((task_epoch, survives_lock, request)) = task else {
            return Reply::default();
        };
        let started_ms = self.clock.monotonic_ms();
        let (result, detail) = crate::http::execute(request, transport, self.clock.as_ref());
        let elapsed_ms = self.clock.monotonic_ms().saturating_sub(started_ms);
        let completed_ms = now_ms.saturating_add(elapsed_ms);
        self.complete_http_task(
            token,
            task_epoch,
            survives_lock,
            result,
            detail,
            completed_ms,
        )
    }

    fn complete_http_task(
        &self,
        token: Token,
        task_epoch: u64,
        survives_lock: bool,
        result: Result<HttpResponse, HttpError>,
        detail: Option<SystemErrorDetail>,
        now_ms: u64,
    ) -> Reply {
        self.track_access(|| {
            enum HttpOwner {
                OAuthAuth,
                Remote,
                None,
            }
            let owner = self.with(|state| {
                let effective_survives_lock =
                    survives_lock || state.connections.remote.http_task_survives_lock(token);
                if (!effective_survives_lock && state.epoch != task_epoch) || state.access.stopped {
                    return HttpOwner::None;
                }
                match state.tokens.owner(token) {
                    Some(TokenOwner::OAuthAuth)
                        if state.connections.oauth_auth.owns_http(token) =>
                    {
                        HttpOwner::OAuthAuth
                    }
                    Some(TokenOwner::Remote) if state.connections.remote.owns_http(token) => {
                        HttpOwner::Remote
                    }
                    _ => HttpOwner::None,
                }
            });
            let mut reply = match owner {
                HttpOwner::OAuthAuth => self.report_oauth_http(token, result, detail, now_ms),
                HttpOwner::Remote => self.report_remote_http(token, result, detail, now_ms),
                HttpOwner::None => Reply::default(),
            };
            self.autofill_after_report(now_ms, None, false, &mut reply);
            reply
        })
    }
}
