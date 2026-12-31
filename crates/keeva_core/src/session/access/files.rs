//! File grants, checked identity and decryption flow.
use super::*;

mod decode;
mod offline;
mod read_finish;
mod receipts;
mod record;
#[cfg(test)]
mod tests;
mod unlock;

pub(in crate::session) use decode::{AuthenticatedRead, CheckedHeader, CreatedMetadata};
use decode::{Decoded, take_matching_inspected_remote};
use offline::stored_selection;
