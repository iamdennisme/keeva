# Passkey

Passkey creation and assertion let users register and sign in with WebAuthn credentials stored inside the current Keeva vault. The UI displays the calling app/browser origin and RP ID, warns when the origin is not browser-verified, blocks unsafe writes (such as read-only vaults), requires overwrite confirmation before replacing an existing passkey, and completes registration or assertion only after Rust confirms persistence or user consent.

## Sub-features

- `origin-card`: Shows `rpId`, `originLabel`, optional `appId`, and `passkey-origin-unverified-warning` when `originVerifiedByBrowser` is false.
- `create-block-and-overwrite`: Shows `passkey-create-blocked` on read-only/blocked vaults and requires `passkey-overwrite-confirm` before replacing an existing passkey.
- `create-save-gate`: Calls `completePasskeyCreate` only after Rust emits `SaveEventView.passkeyCreated`; never completes on failed or uncertain saves.
- `assert-confirm`: Lists `PasskeyAssertFlowView` candidates keyed by `ValueKey('passkey-assert-<token>')`; requires the confirmation dialog (`确认使用通行密钥？` -> `确认登录`) when `requiresConfirmation` is true, and completes immediately otherwise.

## How to get to it (user POV)

- Android Credential Manager invokes `AutofillFlowPage` with `mode: 'passkey_create'` or `mode: 'passkey_assert'` (or `'passkey_auth'`).
- Desktop Chrome extension triggers `WebPasskeyCreate` confirmation inside the main window when creating a web passkey.

## Driving it with keeva_ctl

Preconditions: Run `keeva_ctl.py launch --run-id <run-id>` and verify `keeva_ctl.py doctor --run-id <run-id>` exits `0`.

- Run passkey Flutter flow and Rust core tests:
  ```sh
  python3 -B .agents/skills/verify-keeva/scripts/keeva_ctl.py drive \
    --run-id <run-id> \
    --feature passkey \
    --with-tests
  ```
- Inspect widget keys during assertion and creation flows:
  - `Key('passkey-origin-unverified-warning')`
  - `Key('passkey-create-blocked')`
  - `Key('passkey-overwrite-confirm')`
  - `Key('passkey-create-new-submit')`
  - `Key('passkey-create-error')`
  - `Key('passkey-assert-error')`
  - `ValueKey('passkey-assert-<token>')`

## Gotchas

- `passkey` is a headless flow feature on macOS; `make test-ui` does not trigger Android Credential Manager sheets directly.
- Never claim real browser/Android OS WebAuthn completion was verified from mocked `AndroidFillBridge` widget tests; report honestly what ran via `flutter test` and `cargo test`.
