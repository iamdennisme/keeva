//! FRB 绑定入口。只放对 UI 开放的函数与视图类型。
//!
//! `#[frb(sync)]` allowlist (for F11 enforcement). Remaining sync endpoints must never block on
//! disk I/O or spawn per-call OS threads; reply side effects run through `HostRuntime`'s bounded
//! background `SyncEffectWorker` (pure `WakeAt` replies schedule directly on `WakeScheduler`):
//! - Pure reads / validation / formatting: `access_view`, `autofill_view`,
//!   `autofill_web_totp_bind_view`, `autofill_can_save_web_totp_bind`, `close_request_active`,
//!   `generator_character_classes_*`, `generator_limits`, `generator_generate_{random,phrase}`,
//!   `generator_discard`, `autofill_web_passkey_create_view`, `passkey_cancel_create`,
//!   `list_connections`, `resolve_remote_submit`, `remote_error_for_unavailable`, `remote_browse`,
//!   `workspace_read_totp`, `workspace_read_totp_codes`, `password_strength`,
//!   `dropbox_redirect_uri`, `settings_projection`, `workspace_start`, `workspace_browse`,
//!   `workspace_draft_groups`, `workspace_entry`, `workspace_reveal`, `workspace_icon`,
//!   `workspace_{begin,resume,update,discard}_draft`, `workspace_fill_draft_password`,
//!   `workspace_preview_draft_totp_manual`, `workspace_refresh_draft_totp_preview`,
//!   `workspace_{begin,confirm}_draft_totp_candidate`, `workspace_history`,
//!   `workspace_history_{entry,reveal}`, `workspace_attachments`, `draft_save_issue_{retryable,blocks_save}`,
//!   `save_block_kind`, `workspace_library_settings`, `workspace_preview_library_settings`,
//!   `workspace_cancel_library_settings`, `workspace_validate_credentials_detail`,
//!   `{format,parse}_history_{count,size_mib}`, `workspace_structure_undo_state`,
//!   `workspace_preview_structure`, `workspace_structure_destinations`,
//!   `workspace_cancel_structure_preview`, `workspace_transfer_status`.
//! - UI lifecycle / close coordination: `take_ui_bootstrap`, `detach_ui`, `request_close`,
//!   `decide_close`.
//! - Non-blocking `dispatch_reply` commands (side effects queued on `SyncEffectWorker`):
//!   `report_window_visibility`, `report_auto_quick_unlock_input`,
//!   `arm_auto_quick_unlock_for_autofill`, `autofill_{cancel,dismiss}_web_totp_bind`,
//!   `generator_copy`, `menu_snapshot`, `menu_execute`, `autofill_cancel_web_passkey_create`,
//!   `report_activity`, `workspace_copy_totp`, `copy_dropbox_redirect_uri`, `workspace_copy`,
//!   `workspace_open_website`, `workspace_decide_draft_attachment`,
//!   `workspace_cancel_draft_totp_setup`, `workspace_history_copy`,
//!   `workspace_clear_credential_key_file`, `workspace_import_{clear_key_file,cancel}`.

pub mod access;
pub mod autofill;
mod autofill_conversions;
pub mod close;
pub mod diagnostics;
pub mod generator;
pub mod menu;
pub mod passkey;
pub mod remote;
pub mod session;
pub(crate) mod session_conversions;
pub mod session_views;
pub mod totp;
pub mod ui;
pub mod vault;
mod vault_conversions;
pub mod workspace;
pub mod workspace_draft;
mod workspace_draft_conversions;
pub mod workspace_media;
pub mod workspace_save;
mod workspace_save_conversions;
pub mod workspace_structure;
pub mod workspace_transfer;
