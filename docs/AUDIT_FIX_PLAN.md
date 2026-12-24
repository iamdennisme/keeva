# Keeva v1.1.1 Audit Fix Plan (`audit/v1.1.1`)

Baseline: `release/v1.1.1` (`e07754167`), audit head `f07c3d426`, worktree `.worktrees/arch-audit-v1.2.0`.

## Wave Dependency Graph

```mermaid
flowchart TD
    F0["F0: Plan & TSV log"] --> F1["F1: Facade/NativeHost/AppStorage/IPC/JNI/C-ABI"]
    F0 --> F2["F2: Windows & Linux C++ & CMake"]
    F0 --> F3["F3: macOS & Android native hosts"]
    F0 --> F5["F5: vendor/keepass pool & clippy"]
    F1 --> F4["F4: Chrome WASM & core UI copy"]
    F2 --> F4
    F3 --> F4
    F5 --> F4
    F1 --> F6["F6: Core correctness, TOCTOU & lock I/O"]
    F5 --> F6
    F4 --> F7["F7: Facade FRB API cleanup & sync offload"]
    F6 --> F7
    F7 --> F8["F8: Flutter races, perf & boundaries"]
    F7 --> F9["F9: Interop, CI/release, secrets, Makefile, docs"]
    F8 --> F10["F10: Flutter tests, real-Rust E2E & verify-keeva"]
    F9 --> F10
    F10 --> F11["F11: Static gates & planted-violation tests"]
    F11 --> F12["F12: Independent full verification"]
```

## Units

- [x] **F0**: Bootstrap `docs/AUDIT_FIX_PLAN.md` and `target/audit-fix.tsv`
- [x] **F1** (Wave 1, parallel): Rust Facade, Native Host, AppStorage & Bridge Hardening
  - Scope: `crates/keeva_native_host/**`, `crates/keeva_facade/src/{app_storage.rs,c_api.rs,android_platform_jni.rs,android_tls.rs,local_ipc/**,runtime/{mod.rs,secure_store.rs}}`
  - Gate: `cargo clippy --workspace --all-targets --locked -- -D warnings && cargo test --locked -p keeva_native_host -p keeva_facade`
- [x] **F2** (Wave 1, parallel): Windows & Linux C++ Native Hosts & CMake Fixes
  - Scope: `app/windows/**`, `app/linux/**`
  - Gate: `python3 -B tools/check_arch.py && python3 -B -m unittest discover -s tools/tests -p 'test_check_*installer.py'`
- [x] **F3** (Wave 1, parallel): macOS & Android Native Hosts Hardening
  - Scope: `app/macos/**`, `app/android/**`
  - Gate: `make test-swift && make test-android`
- [x] **F5** (Wave 1, parallel): `vendor/keepass` Bounded Parallel Argon2id Pool, Soundness & Clippy Clean
  - Scope: `vendor/keepass/**`
  - Gate: `cargo test --manifest-path vendor/keepass/Cargo.toml && cargo clippy --manifest-path vendor/keepass/Cargo.toml --all-targets -- -D warnings`
- [x] **F4** (Wave 2, parallel): Chrome Extension & WASM Perf, Security, Reliability & `WEB_TOTP_ERRORS` Boundary
  - Scope: `extensions/chrome/**`, `crates/keeva_core/src/autofill/protocol_constants.rs` (+ `autofill/mod.rs` tests if needed)
  - Gate: `make test-extension && cargo test --locked -p keeva_core autofill::`
- [x] **F6** (Wave 2, parallel): Rust Core Correctness, Off-Lock TOCTOU Races, Lock-Hold I/O & Settings Resilience
  - Scope: `crates/keeva_core/src/{remote/dropbox*,transfer/**,settings.rs,recent.rs,autofill/registration.rs,session.rs,session/**}`, `crates/keeva_core/tests/**`
  - Gate: `cargo test --locked -p keeva_core && cargo clippy --locked -p keeva_core --all-targets -- -D warnings`
- [x] **F7** (Wave 3, serial): Facade FRB API Cleanup, Dead API Deletion & Blocking Sync Offload
  - Scope: `crates/keeva_facade/src/api/**`, `crates/keeva_facade/src/runtime/{mod.rs,ui_hub.rs}`, `crates/keeva_facade/src/frb_generated.*`, `app/lib/src/rust/**`, minimal caller updates
  - Gate: `make check-rust && cargo test --locked -p keeva_facade && (cd app && flutter analyze && flutter test test/effect_host_test.dart test/workspace_library_credentials_test.dart)`
- [x] **F8** (Wave 4, parallel): Flutter Concurrency, Lifecycle, Domain-Routing, Perf & Boundary Fixes
  - Scope: `app/lib/**` (non-generated), targeted `app/test/*` regression tests (not `app/test/support/**` or `app/test_shots/**`)
  - Gate: `(cd app && flutter analyze && flutter test)`
- [x] **F9** (Wave 4, parallel): Interop, CI/Release, Secrets Sync, Makefile & Docs Alignment
  - Scope: `tests/interop/**`, `tools/sync_github_secrets.py`, `tools/tests/test_check_sync_github_secrets.py`, `tools/android/check_16kb_alignment.py`, `tools/tests/test_check_android_16kb.py`, `.github/workflows/{ci,release}.yml`, `Makefile`, `docs/ARCHITECTURE*.md`
  - Gate: `python3 -B -m unittest discover -s tools/tests -p 'test_check_*.py' && cargo test --manifest-path tests/interop/Cargo.toml --no-run && ruby -ryaml -e 'YAML.load_file(".github/workflows/ci.yml"); YAML.load_file(".github/workflows/release.yml")'`
- [x] **F10** (Wave 5, serial): Flutter Test Overhaul, Real-Rust Flow Tests & Real-Window E2E (`verify-keeva`)
  - Scope: `app/test/**`, `app/test_shots/**`, `app/integration_test/**`, `.agents/skills/verify-keeva/**`
  - Gate: `(cd app && flutter analyze && flutter test) && make test-ui`
- [x] **F11** (Wave 5, serial): Static Regression Gates & Planted-Violation Tests
  - Scope: `tools/check_arch.py`, `tools/check_ui.py`, `tools/tests/test_check_*.py`, `crates/keeva_platform/tests/contract.rs`
  - Gate: `make check && cargo test --locked -p keeva_platform --test contract`
- [x] **F11b** (Wave 5, serial): Pre-Verification Hygiene (`vendor/keepass/keeva.patch` offline sync, `cargo fmt --all`, `keeva_chrome_noise` warning, `check-rust-android`)
- [x] **F12** (Wave 6, serial, fresh read-only verifier): Full End-to-End Verification & Trail Audit
  - Gate: `make check && make test`, `vendor/keepass` test+clippy, `make test-swift`, `make test-android`, `make test-extension`, `make test-ui`, `make shots`
