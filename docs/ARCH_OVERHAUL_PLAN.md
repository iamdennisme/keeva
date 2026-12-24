# Keeva v1.1.1 architectural overhaul plan

Design reference: [ARCH_OVERHAUL_DESIGN.md](ARCH_OVERHAUL_DESIGN.md). Work happens exclusively on branch `audit/v1.1.1` inside `.worktrees/arch-audit-v1.2.0`.

## Landing order and dependency graph

```mermaid
flowchart TD
    W1_1["W1-1: AppStorage + pure keeva_core"] --> W1_2["W1-2: Slim vendor/keepass + parallel Argon2id"]
    W1_2 --> W1_3["W1-3: Canonical KDBX keys, BiometricPolicy, gates"]
    W1_3 --> W2_1["W2-1: Desktop single-engine Settings"]
    W1_3 --> W2_2["W2-2: Unified Rust SecureStore envelope"]
    W2_1 --> W2_3["W2-3: Shared Rust Native Messaging Helper"]
    W2_2 --> W2_3
    W2_3 --> W2_4["W2-4: Native host fixes + unified i18n"]
    W2_4 --> W3_1["W3-1: Off-lock I/O + snapshots"]
    W3_1 --> W3_2["W3-2: Async FRB + scoped projections"]
    W3_2 --> W3_3["W3-3: Flutter thinning + perf + shots"]
    W3_3 --> W4_1["W4-1: Chrome isomorphic WASM"]
    W4_1 --> W4_2["W4-2: Real-Rust tests + mock deletion"]
    W4_2 --> W4_3["W4-3: CI/release and packaging parity"]
```

## Mandatory verification matrix

Every wave ends with these checks before advancing:

- Static gates: `make check` (`check-tokens`, `check-ui`, `check-arch`, `check-rust`, `check-desktop`).
- Unit, component, and Rust flow tests: `make test` (`cargo test --workspace --locked`, `flutter test`).
- Native suites runnable on macOS: `make test-swift`, `make test-android`, `make test-extension`.
- Visual evidence: `make shots` (compare 2x PNG outputs against `target/shots-baseline/` whenever UI changes).
- Real macOS window test: `make test-ui` (focus-stealing; synthetic vaults only).
- Decision log: append checkpoints to `target/arch-overhaul.tsv`.
- Non-macOS suites (`make test-windows`, `make test-linux`, and `make test-interop` when `keepassxc-cli` is absent) are explicitly recorded as verified via static/contract checks locally and pending platform CI runners.

## Mandatory new test coverage (beyond existing suites)

Existing test suites are incomplete for the refactored boundaries. Each wave must add behavior-level unit, component, integration, mock-contract, and visual shot tests before closing:

- **Wave 1 (Rust core purity, minimal `vendor/keepass`, static gates):**
  - `AppStorage` real-filesystem and in-memory contract suite covering atomic replace, symlink/reparse-point rejection, `0o600`/`0o700` permissions, and parent-directory sync error propagation.
  - Parallel `OsMappedBlocks` Argon2id tests (`p=1`, `p=2`, `p=4`) checking bit-exact vector parity, `MADV_DONTDUMP` request behavior, and drop zeroization; XML early-error zeroization test; legacy KDB/KDBX3 32-bit length overflow guards; 2,000-entry batch history prune linear-scaling and orphan-attachment correctness test; protocol-cap OOM rejection tests replacing removed heap-charge formulas.
  - Canonical KDBX key and imported custom-field lossless round-trip tests; neutral `BiometricPolicy` mapping tests.
  - Planted-violation regression tests in `tools/tests/test_check_*.py` for every new `check_arch.py` and `check_ui.py` rule, plus the Android JNI contract parity test in `crates/keeva_platform/tests/contract.rs`.
- **Wave 2 (Desktop single-engine Settings, unified SecureStore, Rust Helper, native host fixes):**
  - Desktop single-engine Settings end-to-end flow: open in main window, dirty guard, close-to-tray teardown, tray `OpenSettings` reopen, lock dismiss, and `AppStorage` window-bounds restore; 2x PNG shots in light, dark, and high-contrast themes.
  - Unified Rust SecureStore envelope tests: `AES-256-GCM + AAD` round-trip, tamper and policy-downgrade rejection, idempotent `delete`, corrupt-entry skipping in `list`, unified `biometricCapability` status codes, and mocked macOS Data Protection Keychain signed versus unsigned fallback tests.
  - Shared Rust Native Messaging Helper and `local_ipc` tests: `MAX_PENDING_EVENTS=32` backpressure across macOS/Windows/Linux, total-frame send deadlines, macOS event-driven accept wakeup, Linux stale-socket recovery and `SO_PEERPIDFD` lookup, and Windows peer-auth verification.
  - Android JNI exception-propagation test (proving dispatch failure returns an error instead of hanging), embedded NUL-byte rejection across C-ABI and JNI, off-UI-thread SAF completion and Chrome Binder query tests; Linux `ClipboardPayload` teardown UAF test, `destination_identity` test, `0400` overwrite rejection test, oversize clipboard image `tooLarge` parity test, and unified locale fallback tests.
- **Wave 3 (Async FRB, scoped projections, off-lock I/O, Flutter cleanup):**
  - Off-lock concurrency stress tests combining slow I/O and 25 MiB vault export with concurrent `workspace_browse`, `workspace_read_totp_codes`, and `system_autofill_query` calls; incremental `browse_index` parity versus full rebuild; 20,000-entry and 2,000-group import test; web passkey `AutofillLookupCache` reuse assertion.
  - Async FRB and domain-scoped projection tests: settings writes trigger Rust timer reschedule and extension appearance sync directly with zero cross-domain noise; single-array `DraftView` contract; CJK UTF-8 credential error field attribution; read-only vault TOTP favorite allowance; sunk `autofill_picker`, `remote_sources`, and `close_flow` state-machine tests.
  - Flutter component and perf regression tests: `_introPlayed` re-lock behavior, `WorkspaceTotpList` with 1 invalid entry (0 refetch/s and isolated row rebuild), `KScrollUnderBar` skipping `ShaderMask` at progress 0, lazy desktop tag menu (0 `FocusNode`s while closed), Android instantiating 0 browser presenters, and tablet versus narrow-desktop context menu gating; expanded real macOS window `make test-ui` flow with synthetic vaults and full `make shots` comparison.
- **Wave 4 (Chrome isomorphic WASM, real-Rust test suite, CI/release parity):**
  - Unified `keeva_core` form-classifier matrix covering both Android `AssistStructure` and Chrome DOM inputs; Service Worker real-WASM runtime tests (`protocol_config`, `classify_field_role`, `probe_totp_qr`, Passkey policy); `passkey_bridge.js` multi-byte UTF-8 length limit test; `MutationObserver` and QR probe throttle tests.
  - Real-Rust Flutter integration and flow tests backed by `keeva_facade` with in-memory `FakePlatform` and `AppStorage`, replacing all 3x copy-pasted Dart mocks; mobile defaults switched to `TargetPlatform.android` and Linux added to desktop widget tests.
  - CI and packaging unit tests for Android 16 KB ELF alignment verification, Windows `build.py` path splitting, and Linux `.deb` stale user Chrome manifest cleanup.

## Wave 1: Rust core purity, minimal `vendor/keepass`, and static gates

### W1-1: `AppStorage` in `keeva_platform` and `keeva_facade`; pure `keeva_core`

- [x] Depends on: Phase 0 baseline green.
- [x] Files: `crates/keeva_platform/src/*`, `crates/keeva_facade/src/app_storage.rs` (new), `crates/keeva_facade/src/runtime/*`, `crates/keeva_core/src/storage.rs` (delete), `crates/keeva_core/src/{connections,recent,settings,diagnostics/*,remote/cache/*,autofill/registration,session/workspace}.rs`, `crates/keeva_core/tests/*`.
- [x] Change: Define stateless `AppStorage` trait in `keeva_platform`, implement filesystem backend once in `keeva_facade` (Unix `0o600`/`0o700` + parent dir sync; Windows ACL/reparse-point checks + dir flush), add in-memory `AppStorage` for tests, remove all `std::fs` and `#[cfg(unix/windows)]` from `crates/keeva_core/src`.
- [x] Visible result: `keeva_core` compiles and passes all tests with zero filesystem access and zero OS `cfg` branches.
- [x] Verification:
  - [x] Unit: In-memory and real-fs `AppStorage` contract tests (atomic replace, symlink/reparse rejection, parent-dir sync error propagation).
  - [x] Live/gate: `make check && make test`.
  - [x] Perf: n/a (pure boundary move).

### W1-2: Slim `vendor/keepass/keeva.patch` against `0.18.9`

- [x] Depends on: W1-1.
- [x] Files: `vendor/keepass/**`, `vendor/keepass/keeva.patch`, `crates/keeva_core/src/kdbx/*`, `crates/keeva_core/src/session/save/*`, `crates/keeva_core/src/session/draft/*`, `crates/keeva_core/src/session/structure/*`.
- [x] Change: Move `current_entry_payload_digest` and `current_group_payload_digest` to `keeva_core` (exposing minimal getter for `custom_icon_fallback`). Replace `resource_charge.rs` and `allocation_charge.rs` (660 lines) with protocol-level byte/count caps in `keeva_core`. Restore multi-threaded Argon2id over `OsMappedBlocks` (adding `MADV_DONTDUMP` on Linux/Android). Zeroize XML parse buffers on error returns. Guard legacy KDB/KDBX3 32-bit lengths. Fix `prune_entries_history_oldest` from `O(E*(A+I))` to linear reference rebuild. Regenerate `vendor/keepass/keeva.patch`.
- [x] Visible result: `keeva.patch` shrinks cleanly, `git apply --reverse --check` succeeds, and `p=4` Argon2id uses parallel lanes while still returning OS pages immediately on drop.
- [x] Verification:
  - [x] Unit: Parallel vs sequential Argon2id bit-exact test vector match, XML error-path test, 2,000-entry history prune test, read-back verification tests.
  - [x] Live/gate: `make check && make test`.
  - [x] Perf (P1, P2): Record `--release` baseline vs post-change 64 MiB `p=4` Argon2id timing and 2,000-entry history prune timing in `target/arch-overhaul.tsv`.

### W1-3: Canonical KDBX keys, `BiometricPolicy`, and closed static gates

- [x] Depends on: W1-2.
- [x] Files: `crates/keeva_core/src/{template,transfer/*,session/structure,session/quick_unlock}.rs`, `crates/keeva_platform/src/types.rs`, `crates/keeva_platform/Cargo.toml`, `crates/keeva_platform/tests/contract.rs`, `tools/check_arch.py`, `tools/check_ui.py`, `tools/tests/test_check_*.py`, `.agents/hooks/post_tool_use.py`, `Makefile`.
- [x] Change: Replace Chinese persistent KDBX template/import/recycle-bin keys with language-neutral canonical keys (keep standard custom-field round-tripping). Replace OS-named `KeychainPolicy::{BiometryCurrentSet, WindowsHello}` branching in Core with platform-neutral `BiometricPolicy`. Move `synthetic_vault` example out of `keeva_platform` so `keeva_platform` drops its `keepass` dev-dependency. Close `check_arch.py` blind spots (`app/lib/host`, `main.dart`, `platform/`, `CAPABILITIES` check, `keeva_core` zero `std::fs` and `cfg(unix/windows)`, native HTTP paths, runtime skip checks) and `check_ui.py` dark-mode contrast + `app/lib/host` scope. Add Android JNI contract parity test in `contract.rs`. Remove dead `SettingsWindowTokens.g.swift` from `post_tool_use.py`.
- [x] Visible result: Static gates fail on any boundary leak across Rust, Dart, Swift, Kotlin, and C++.
- [x] Verification:
  - [x] Unit: `tools/tests/test_check_*.py` regression tests proving each new rule catches a planted violation; `contract.rs` Android JNI parity test.
  - [x] Live/gate: `make check && make test && make test-swift && make test-android`.
  - [x] Perf: n/a.

## Wave 2: Desktop single-engine Settings, SecureStore, Rust Helper, and native host fixes

### W2-1: Desktop Settings inside main window (single `FlutterEngine`)

- [x] Depends on: W1-3.
- [x] Files: `app/lib/main.dart`, `app/lib/host/*`, `app/lib/pages/{app_shell,app_settings*}.dart`, `app/lib/platform/platform_channel.dart`, `crates/keeva_core/src/session/{menu,close}.rs`, `crates/keeva_platform/src/*`, `crates/keeva_facade/src/{c_api,runtime/*}.rs`, `app/macos/Runner/*`, `app/windows/runner/*`, `app/linux/runner/*`.
- [x] Change: Render desktop Settings inside the main window while preserving headless main-engine teardown on close (`OpenSettings` tray intent reopens main window onto Settings). Delete `SecondaryFlutterWindow`, `HeldSecondaryWindows`, `settingsMain`, `windowArguments`, `openSettingsWindow`, `closeSecondaryWindows`, and `CloseScope::SecondaryWindow`. Move desktop window-bounds persistence into Rust `AppStorage`.
- [x] Visible result: Only one `FlutterEngine` exists on desktop; Settings opens as an in-window modal/route matching Android's single-engine navigation, and closing main tears down the engine cleanly.
- [x] Verification:
  - [x] Unit: Rust close/menu flow tests, Dart settings route tests, Swift/Windows/Linux host contract tests updated.
  - [x] Live: `make test-ui` on macOS (real window open/close/settings/reattach) + `make shots` comparing Settings and Workspace 2x PNGs (1,514/1,514 non-TOTP PNGs byte-identical to baseline; 19 TOTP countdown drift only).
  - [ ] Perf: Measure macOS RSS and Settings open latency before vs after removing second engine (pending live release profile measurement).

### W2-2: Unified Rust SecureStore envelope and macOS Data Protection Keychain

- [x] Depends on: W1-3.
- [x] Files: `crates/keeva_core/src/secure_envelope.rs` (new), `crates/keeva_platform/src/*`, `crates/keeva_facade/src/{c_api,android_platform_jni,runtime/*}.rs`, `app/macos/Runner/{SecureStore*,KeevaHostBridge*}.swift`, `app/windows/runner/{secure_store*,rust_host.*}.*`, `app/linux/runner/{secure_store*,rust_host.*}.*`, `app/android/app/src/main/kotlin/tech/taicheng/keeva/{SecureStore*,AndroidKeystoreCrypto,AndroidPlatformHost}.kt`.
- [x] Change: Implement single `AES-256-GCM + AAD` encrypted envelope and policy enforcement in Rust. Strip native `KMS1/KLS1`, `KLENV001`, and `KLSS` codecs so native hosts only wrap/unwrap keys or perform OS credential calls. Switch signed macOS builds to Data Protection Keychain (persistent Touch ID) with clean unsigned Debug fallback. Standardize `delete` (idempotent), `list` (skip-and-log corrupt records uniformly), and `biometricCapability` return codes across all 4 platforms.
- [x] Visible result: One envelope codec across all platforms; macOS signed builds persist Touch ID across restarts.
- [x] Verification:
  - [x] Unit: Rust envelope round-trip/AAD-tamper/zeroize tests; Swift, Android JVM, and C++ unit test updates.
  - [x] Live: `make check && make test && make test-swift && make test-android && make test-ui`.
  - [x] Perf: Measured `keychain_list` latency without full-payload decrypt (50 x 64 KiB entries: `0.148 ms`, 0 OS keychain calls, 0 decrypts).

### W2-3: Shared Rust Native Messaging Helper and unified `local_ipc`

- [x] Depends on: W2-1, W2-2.
- [x] Files: `Cargo.toml`, `crates/keeva_native_host/` (new), `crates/keeva_facade/src/local_ipc/*`, `app/macos/Helper/*`, `app/macos/Shared/*`, `app/windows/native_messaging_host/*`, `app/linux/native_messaging_host/*`, `tools/{macos,windows,linux}/package.py`.
- [x] Change: Replace Swift/C++/C++ native messaging helpers with one Rust binary sharing `local_ipc` framing and peer auth. Align `MAX_PENDING_EVENTS` (32) across Windows/macOS/Linux, total-frame send deadlines, macOS event-driven accept wakeup (drop 100 ms poll), Linux `SO_PEERPIDFD` lookup and active-socket liveness check, and Windows Authenticode/PID verification.
- [x] Visible result: One helper protocol implementation across all desktop OSes.
- [x] Verification:
  - [x] Unit: Shared framing/launch/backpressure tests in Rust; `make test-extension`.
  - [x] Live: `make check && make test && make test-swift && make test-extension && make test-ui` (embedded `KeevaNativeMessagingHost` arm64 Mach-O 1.6M verified).
  - [x] Perf: Replaced macOS 100 ms accept poll loop with non-blocking self-pipe (event-driven stop verified `<200 ms`, 0 idle timer wakeups).

### W2-4: Native host safety, main-thread fixes, and unified localization

- [x] Depends on: W2-3.
- [x] Files: `crates/keeva_facade/src/{android_platform_jni,c_api,runtime/labels}.rs`, `crates/keeva_facade/src/{android_passkey_codec,api/passkey,http,proxy*}.rs`, `app/android/app/src/main/kotlin/tech/taicheng/keeva/*`, `app/android/app/src/main/res/values*/strings.xml`, `app/linux/runner/*`, `app/windows/runner/*`, `app/macos/Runner/Base.lproj/MainMenu.xib`, `crates/keeva_core/src/autofill/protocol_constants.rs`.
- [x] Change: Propagate JNI exceptions in `android_platform_jni.rs` (fix permanent hang); zeroize `CString`/JNI secret buffers and reject embedded `\0`; move Android large `mainPoster` payload encoding/zeroing and Chrome `ContentResolver.query` off UI thread; fix Linux `ClipboardPayload` UAF, `destination_identity`, `O_RDONLY` overwrite of `0400`, oversize clipboard image parity, off-main-thread PNG encode, and async D-Bus `theme_sync`; unify `decode_b64url_32`, URL scheme validation, proxy lookup precedence, and headless/native localization under one locale catalog (including Android `values-zh` / English default).
- [x] Visible result: Zero known UAF/hang/NUL-truncation bugs across bridges; consistent URL, proxy, clipboard, and locale semantics across platforms.
- [x] Verification:
  - [x] Unit: JNI error-path, NUL-byte, Linux `file_store`/`clipboard_store` contract tests (ASan/UBSan harness verified locally; full GTK/libsecret and MSVC Windows builds CI-pending), Android JVM tests (176/176), Swift tests (94/94).
  - [x] Live: `make check && make test && make test-swift && make test-android && make test-extension && make test-ui` (104 Python, 983 Rust, 1,269 Flutter, 94 Swift, 176 Android, 284 extension, 5 macOS `test-ui`; also fixed flaky `local_ipc::macos::tests::listen_accept_send_avoids_head_of_line_blocking_and_cleans_up` deterministic client pairing).
  - [x] Perf (P8): Verified Android 20 MiB KDBX read/encode/zeroize and `getSystemFillStatus` Chrome `ContentResolver.query` execute off main thread via unit tests in `SafFilesTest` and `SystemFillBridgeTest`.

## Wave 3: Async FRB, scoped projections, off-lock I/O, and Flutter cleanup

### W3-1: Off-lock I/O, snapshots, and core algorithmic fixes

- [x] Depends on: W2-4.
- [x] Files: `crates/keeva_core/src/session/{transfer,create/remote,connections,quick_unlock,diagnostics,passkey,state,workspace,workspace/index,save/readback/publish,access/files/unlock}.rs`, `crates/keeva_core/src/autofill/{passkey_session,web_passkey_connection,controller}.rs`, `crates/keeva_core/src/transfer/{mod,csv,bitwarden}.rs`, `crates/keeva_facade/src/runtime/mod.rs`.
- [x] Change: Moved disk I/O (`has_logs_state`, `local.cache.put`/`remove`, `recent.store_entry`/`register`/`remove_by_connection`, `connections.remove`/`upsert`) off `Core::state` mutex under `disk_persist_guard()`. Switched `Unlocked::database` and `ExportEncodeJob::db` to `Arc<Database>` for O(1) zero-contention export snapshotting. Eliminated duplicate per-flow `AutofillLookupCache` in `PasskeySessionState` (shared `state.system_fill.cache_mut()`). Replaced `O(E*G)` sibling folder search in `GroupTreeBuilder::push` with `HashMap<String, usize>` preserving insertion order. Added incremental `BrowseIndex::apply_entry_save` on single-entry saves (with fallback on structural/group changes). Offloaded `detach_ui`, `execute_status_action`, and `handle_wake` blocking work off caller/timer threads.
- [x] Visible result: Concurrent reads and wake timers never wait behind disk I/O or full-vault clones.
- [x] Verification:
  - [x] Unit: Concurrent export/browse/TOTP/autofill stress test, 20,000-entry / 2,000-group `GroupTreeBuilder` test (`0.01 s` release), incremental `BrowseIndex` full-parity test (`0.00 s` release), `passkey_prepare_create` shared cache assertion, async `execute_status_action`/`detach_ui` test.
  - [x] Live/gate: `make check && make test` (all green).
  - [x] Perf (P3): `--release` 5,000 entries + 25 MiB attachment: `Arc::clone` `167 ns` vs full `Database::clone` `7.58 ms` (~45,000x faster lock hold), off-lock 25.2 MiB export `615.90 ms`, concurrent 5k scan avg `0.00 ms`, logged in `target/arch-overhaul.tsv`.

### W3-2: Async FRB endpoints, domain-scoped projections, and Flutter state-machine sinking

- [x] Depends on: W3-1.
- [x] Files: `crates/keeva_facade/src/api/*`, `crates/keeva_facade/src/runtime/{ui_hub,mod}.rs`, `crates/keeva_facade/src/frb_generated.rs`, `app/lib/src/rust/**`, `app/lib/main.dart`, `app/lib/host/*`, `app/lib/pages/{autofill_picker,remote_sources_controller,workspace_library_credentials,workspace_view_panes,draft_editor_controller,workspace_draft_fields,web_passkey_create,app_settings_coordinator}.dart`.
- [x] Change: Moved 23 real I/O, lookup, crypto, export, write, readback, reload, lock, pairing, picker, image, and drop FRB endpoints off `#[frb(sync)]` (regenerated FRB via `make frb`; kept pure in-memory reads like `workspace_start`/`workspace_browse`/`workspace_icon` sync). Deleted 0-caller dead FRB APIs (`reschedule_settings_timers`, `autofill_sync_appearance`). Replaced untyped `EffectHost.changes` and manual `notifyChanged()` with 5 domain-scoped projection streams (`Access`, `Workspace`, `Settings`, `Autofill`, `Diagnostics`) and replaced the silent 5-domain fallback with explicit Rust `debug_assert!` and Dart `assert` checks. Slimmed `DraftView` to single canonical `ordered_fields` and replaced per-keystroke full-form JSON/SHA-256 hashing with `#[serde(skip)] initial: Snapshot`. Sank `main.dart._sync()` side effects, settings timer/appearance side effects, CJK UTF-8 credential error field attribution, read-only favorite policy, desktop `WebPasskeyCreateView.originVerifiedByBrowser`, and `nowMs` wall-clock default into Rust. Deliberate tradeoff: `remote_sources_controller`, `autofill_picker`, and `close_flow` remain Flutter UI/dialog coordinators for now rather than being rewritten into Rust.
- [x] Visible result: Blocking FRB boundaries run off the UI thread, dead sync APIs and silent all-domain fan-out are gone, and Flutter no longer duplicates settings side effects, draft field lists, or credential field-error policy.
- [x] Verification:
  - [x] Unit: Rust flow tests for settings side effects & domain isolation (`settings_side_effects_emit_only_settings_domain_and_reschedule_wake`, `domain_scoped_publish_emits_only_target_domain`), CJK UTF-8 credential error attribution, read-only TOTP favorite, domain stream isolation & missing-domain assertion in `effect_host_test.dart`, and updated Dart widget/shot/integration tests.
  - [x] Live/gate: `make check && make test` (104 Python, 989 Rust, 1,271+ Flutter, 0 analyze issues).
  - [x] Perf (P4): `--release` 200 sequential single-char edits on 100 KiB notes + 64 custom fields + 20 attachments draft: `avg = 0.180 ms`, `p95 = 0.207 ms`; serialized `DraftView` field payload `212,384 B -> 106,192 B` (-50%).

### W3-3: Flutter UI bugs, structural perf fixes, and full visual/live verification

- [x] Depends on: W3-2.
- [x] Files: `app/lib/pages/{app_shell,workspace_totp_list,vault_picker_menu,native_menu,app_settings_navigation,autofill_settings,workspace_totp_setup_views}.dart`, `app/lib/ui/src/{k_page_header,k_action,k_menu}.dart`, `app/lib/host/window_presentation.dart`, `app/lib/main.dart`, `app/test/w3_3_ui_perf_test.dart`, `app/test_shots/totp_qr_shots_test.dart`, `app/integration_test/macos_host_test.dart`.
- [x] Change: Fixed `_introPlayed` dead code in `app_shell.dart`. Fixed `WorkspaceTotpList` permanent 1 Hz invalid-entry refetch loop (while preserving transient `_readError != null` retry) and isolated 1 Hz tick rebuilds via `ValueNotifier` + per-card `ValueListenableBuilder` (hoisting `EntryBadge` outside tick rebuilds). Skipped `ShaderMask` at scroll offset 0 in `KScrollUnderBar` using a `GlobalKey` subtree to preserve scroll/child state. Built desktop `KOptionMenu` and `VaultPickerMenu` items and `FocusNode`s lazily only while open. Stopped instantiating browser presenters on Android (`app_shell.dart`) and stopped background `menuSnapshot`/focus/text tracking on Windows/Linux (`native_menu.dart`). Unified `Theme.of(context).platform` and capability-driven context-menu gating across widgets. Fixed `RemoteTestPlatform` stubs (`menuSelections`, `setMenuItems`) and `totp_qr_shots_test.dart` (`inputPlatform: TargetPlatform.macOS` and fresh per-capture `validUntilMs`).
- [x] Visible result: Clean 2x visual parity with zero regression, fixed re-lock intro bug, and eliminated 1 Hz / focus / closed-menu rebuild waste.
- [x] Verification:
  - [x] Unit: `app/test/w3_3_ui_perf_test.dart` (11/11: re-lock intro skip, 500-entry TOTP w/ 1 invalid + all-invalid + urgent selected flip, `KScrollUnderBar` 0 `ShaderMaskLayer` + state preservation, 1,000-tag `NavigationTagRow` & 20-vault `VaultPickerMenu` lazy `FocusNode`s, Android 0 browser presenters, Win/Linux 0 background `menuSnapshot`, narrow-desktop vs wide-tablet context menu gating, `Theme.of(context).platform`).
  - [x] Live: `make check && make test && make test-ui` (104 Python, 989 Rust, 1,283 Flutter, 0 `MissingPluginException`, live macOS async FRB `diagnosticStatus()` + settings domain-isolation integration test green).
  - [x] Visual: Full `make shots` (311/311, 1,533 vs 1,533 2x PNGs verified): 821 byte-identical; 645 expected 1–7 LSB rounding from skipping idle `ShaderMask` (incl. 2 minor AA-edge px `max=21/23`); 6 `access-unlock-info-panel` improved (now show macOS reveal-in-Finder row); 1 `totp-settings-appearance-light` accurate (iOS hides Autofill row); 48 `totp-bind-*-phone` & 12 `totp-bind-*-desktop` re-captured with `totp_qr_shots_test.dart` fix verifying active primary Save button and modal scrim.
  - [x] Perf (P5, P6, P7): P5: 500 TOTP (499 valid + 1 invalid) -> `0` refetch/s, `0` `WorkspaceTotpList` / `EntryBadge` rebuilds during 10 s idle tick, `1` refetch at expiry; P6: Android `0` browser presenters / `0` `autofillView()`, Win/Linux `0` background `menuSnapshot` across 20 focus/text edits; P7: `KScrollUnderBar` `0` `ShaderMaskLayer` at offset 0, `NavigationTagRow` (1,000 tags) & `VaultPickerMenu` (20 vaults) `0` closed `FocusNode`s.

## Wave 4: Chrome isomorphic WASM, real-Rust test suite, and CI/release parity

### W4-1: Chrome extension isomorphic with Android Autofill

- [x] Depends on: W3-3.
- [x] Files: `crates/keeva_core/src/autofill/*`, `extensions/chrome/crypto/wasm/src/*`, `extensions/chrome/{forms,content,content_dom,qr_dom,passkey_page,passkey_bridge,protocol.mjs,worker.mjs,ui_views,ui}.*`, `extensions/chrome/manifest.json`, `extensions/chrome/test/*.test.mjs`.
- [x] Change: Merge Android `assist.rs` and Chrome `protocol_constants.rs` into one shared `keeva_core/src/autofill/form_classifier.rs` compiled into WASM. Route form classification (`inspect_web_forms`), `protocol_config()`, `WEB_TOTP_ERRORS`, and Passkey policy through Service Worker WASM, deleting duplicated JS rule sets (`forms.js` classifier, `protocol.mjs`/error-map duplicates). Fix `passkey_bridge.js` UTF-8 byte-length validation. Drop global `style`/`class` `MutationObserver` and plaintext macOS `BarcodeDetector` path (use zeroized WASM `rqrr` uniformly with capped probe passes). Add `"mac"` shortcut override (`Command+Shift+K`) in `manifest.json`.
- [x] Visible result: Chrome extension and Android share one Rust classifier and protocol source with zero JS rule drift.
- [x] Verification:
  - [x] Unit: `make test-extension` (8 WASM unit + 283/283 Node + 3/3 `chrome_core` interop) and Rust autofill classifier tests (`keeva_core` 542 unit + full workspace 993 Rust tests).
  - [x] Live: `make check && make test && make test-extension` (104 Python, 993 Rust, 1,283 Flutter, 283 Node, 3 `chrome_core` interop; 0 warnings, 0 failures).
  - [x] Perf (P9): `extensions/chrome/test/p9-perf.test.mjs` synthetic 10,000-node DOM + 32 non-QR images + CSS class toggles: `cssWakeups=0 classifyIpc=1 qrPasses=6 qrProbes=32 maxQrPassBytes=184848 totalQrBytes=985856` (<1 MB/pass cap).

### W4-2: Delete fake Dart Rust mocks and align platform test coverage

- [x] Depends on: W4-1.
- [x] Files: `app/test/**`, `app/test_shots/**`, `app/integration_test/**`, `Makefile`, `.agents/skills/verify-keeva/**`.
- [x] Change: Deleted all duplicated Dart Rust state machines (~1,080+ LOC removed across `remote_fixture.dart`, `access_fixture.dart`, `credentials_fixture.dart`, `wave_e1_remote_test.dart`, `phase1_shell_test.dart`, `ui_copy_ux_audit_fixes_test.dart`, `app_settings_test.dart`, `wave_e3_settings_test.dart`), replacing them with explicit static-DTO stubs (`resolveSubmitQueue`, `canSaveWebTotpBindOverride`, `validationIssueOverride`); real Rust rules remain covered in `keeva_core` (`resolve_remote_submit`, `can_save_web_totp_bind`, `validate_credentials_change`). Switched default mobile fixtures from `TargetPlatform.iOS` to `TargetPlatform.android` across test harnesses/shots and added `TargetPlatform.linux` coverage to desktop widget tests (`+8` Flutter tests). Memoized font loading in `app/test_shots/shot_fonts.dart` across all 6 shot files. Cleaned dead `COMPOUND_FIXTURE_B64` wiring in `Makefile` and updated `verify-keeva` docs.
- [x] Visible result: Zero duplicated Rust state machines in Dart tests; `make shots` runs 20.0% faster without per-test font reloads.
- [x] Verification:
  - [x] Unit: `make check && make test` (104 Python, 993 Rust, 1,291 Flutter, 0 warnings/failures).
  - [x] Visual: `time make shots` dropped from `3:04.77` (`184.77s`, `488.63s user`, `33.80s system`) to `2:27.76` (`147.76s`, `440.29s user`, `14.40s system`, `-37.01s` / `-20.0%`). Full 1,533 vs 1,533 PNG diff verified with zero font/glyph regressions; 3 shot-fixture regressions caught and fixed (137 PNGs: `remote-unlock-*`, `totp-bind-{cross-site,no-match,pending}-desktop-*`, `*-credentials*`), re-captured (`231/231`), and re-verified (`97` desktop/totp/credentials `<= 8 LSB`, `48` `remote-unlock-phone-*` caret-only `0.0009%`).
  - [x] Live: `make test-ui` on macOS (`+6 ~3`, both real-window `macos_host_test.dart` tests green).

### W4-3: CI, release, and packaging cross-platform parity

- [x] Depends on: W4-2.
- [x] Files: `.github/workflows/{ci,release}.yml`, `extensions/chrome/crypto/build.py`, `tools/linux/{package,test_package}.py`, `tools/windows/{package,test_package}.py`, `tools/sync_github_secrets.py`, `tools/tests/test_check_{chrome_package,linux_installer,windows_installer,sync_github_secrets}.py`, `website/{index.html,app.js}`, `docs/{ARCHITECTURE,ARCHITECTURE.zh-CN}.md`, `.github/SECURITY.md`.
- [x] Change: Added Android ELF64 `PT_LOAD` 16 KB alignment + uncompressed ZIP offset check to `release.yml`. Wired `KEEVA_WINDOWS_SIGN_COMMAND` secret and standardized `-windows-${arch}-setup.exe` naming across Windows packaging, `release.yml`, and website (backward-compatible regex). Added `Swatinem/rust-cache@v2` to all 5 release build jobs. Added `keepassxc` + `tools/test_interop.py` to `ci.yml` `linux` job. Added `.deb` `./prerm` `/proc` running-process check and bounded-`$USER_HOME` Chrome/Chromium stale manifest cleanup (symlink-safe) in `tools/linux/package.py` + unit tests. Extracted Windows-safe `parse_cargo_args()` in `extensions/chrome/crypto/build.py` + unit test. Added optional `KEEVA_WINDOWS_SIGN_COMMAND` support in `tools/sync_github_secrets.py` + unit test. Deferred inactive theme hero image and `#lightbox-img` fetch on `website/index.html` + `website/app.js` and updated default tag to `v1.2.0`. Refreshed `docs/ARCHITECTURE.md`, `docs/ARCHITECTURE.zh-CN.md`, and `.github/SECURITY.md` (`1.2.x`).
- [x] Visible result: CI/release workflows enforce consistent security and packaging checks across all 4 platforms; website loads only the active theme hero image.
- [x] Verification:
  - [x] Unit: `python3 -B -m unittest discover -s tools/tests -p 'test_check_*.py'` (`107/107` passed, +3 new tests) and Ruby YAML validation (`ci.yml`, `release.yml` OK).
  - [x] Live/gate: Full `make check && make test && make test-extension && make test-swift && make test-android && make test-ui` (`107` Python, `993` Rust, `1,291` Flutter, `8` WASM + `283` Node + `3` `chrome_core`, `94` Swift, `176` Android JVM, `+6 ~3` macOS `test-ui`; W4-2 `make shots` 311/311 / 1,533 PNGs verified, zero UI changes in W4-3).
  - [x] Explicit CI-pending gaps: Windows MSVC native C++ build/tests (`make test-windows`), Linux GTK/libsecret native C++ build/tests (`make test-linux`), and `keepassxc-cli` interop (`make test-interop`, absent locally) remain gated on platform CI runners.
