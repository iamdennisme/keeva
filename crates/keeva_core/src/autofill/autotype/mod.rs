//! Platform-neutral desktop global Auto-Type engine.
//! Matching and sequence expansion live entirely here with zero OS `cfg` branches.
//! Plaintext secrets stay in `Zeroizing<String>` and never appear in `Debug` or UI views.

mod engine;
mod matcher;
mod sequence;
#[cfg(test)]
mod tests;

pub(crate) use engine::AutoTypeState;
pub use engine::{
    AutoTypeCandidateView, AutoTypePhase, AutoTypeSettings, AutoTypeTriggerResult, AutoTypeView,
};
pub use matcher::{AutoTypeMatchLevel, DesktopWindowTarget, is_own_desktop_window, wildcard_match};
pub use sequence::{DEFAULT_AUTOTYPE_SEQUENCE, SequenceError, expand_sequence};

/// Max steps permitted in one expanded Auto-Type sequence.
pub const MAX_AUTOTYPE_STEPS: usize = 512;
/// Max total delay across one expanded sequence in milliseconds.
pub const MAX_AUTOTYPE_TOTAL_DELAY_MS: u32 = 15_000;
/// Max TTL for a pending Auto-Type picker/confirmation session.
pub const AUTOTYPE_SESSION_TTL_MS: u64 = 60_000;
