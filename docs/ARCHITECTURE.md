# Architecture and development

**English** | [简体中文](ARCHITECTURE.zh-CN.md) · [README](../README.md) · [Changelog](../CHANGELOG.md) · [Security](../.github/SECURITY.md)

[![CI](https://github.com/iamdennisme/keeva/actions/workflows/ci.yml/badge.svg)](https://github.com/iamdennisme/keeva/actions/workflows/ci.yml)

[Design](#design) · [Security model](#security-model) · [Platform baselines](#platform-baselines) · [Building from source](#building-from-source) · [Repository layout](#repository-layout)

## Design

Keeva keeps business rules, cryptography, and host state machines inside Rust. Flutter renders the UI, and native hosts expose thin OS calls behind a shared contract.

```mermaid
flowchart TD
    UI["Flutter UI (app/lib)"] -->|"Typed intents & projections (FRB)"| Facade["Rust Facade & HostRuntime (crates/keeva_facade)"]
    UI -.->|"Window & menu channel"| Channel["Thin UI channel (app/lib/platform)"]
    Facade -->|"Rules & state machines"| Core["Rust Core (crates/keeva_core)"]
    Facade -->|"HTTPS / TLS (rustls-platform-verifier)"| Remote["WebDAV / Dropbox / OneDrive"]
    Core -->|"Stateless operations & opaque tokens"| Platform["Platform Contract (crates/keeva_platform)"]
    Platform -->|"C-ABI (desktop) / JNI (Android)"| Hosts["Native Hosts (Swift / Kotlin / C++)"]
    Hosts <-->|"Local IPC / Native Messaging (Noise WASM)"| Ext["Chrome Extension (extensions/chrome)"]
```

### Layer boundaries

Dependencies flow strictly downward. Replacing Flutter requires only a new UI consumer, and adding an OS requires only stateless handlers for the platform contract.

| Layer | Location | Owns | Never does |
| --- | --- | --- | --- |
| Flutter UI | [`app/lib/`](../app/lib/) | Presentation, navigation, unsubmitted input, `DomainRevisions` and `GlobalNoticeView` stream listeners | Business rules, vault IO, HTTPS requests |
| Rust Facade | [`crates/keeva_facade/`](../crates/keeva_facade/) | Async-first FRB boundary, `HostRuntime`, `AppStorage`, `LocalIpcServer`, OS-verified TLS (`rustls-platform-verifier`) | UI state, passing URLs or secrets across Dart FFI |
| Rust Core | [`crates/keeva_core/`](../crates/keeva_core/) | Pure `std` KDBX 4.0 and 4.1 codec, business rules, shared Android/Chrome form classifier, `KVSE\x01` SecureStore envelope, `epoch` and `generation` revocation | `std::fs`, `unsafe` code, OS `cfg` branches, HTTP or FRB dependencies |
| Native Host Helper | [`crates/keeva_native_host/`](../crates/keeva_native_host/) | Unified desktop Chrome Native Messaging Helper speaking framed local IPC to `HostRuntime` | Parsing vaults or holding persistent state |
| Platform Contract | [`crates/keeva_platform/`](../crates/keeva_platform/) | Stateless atomic operations, opaque tokens, neutral keychain policy, cross-end contract tests | Stateful sessions, direct network calls |
| Native Hosts | [`app/`](../app/) | Thin C-ABI (desktop) and JNI (Android) OS primitives, keyrings, screen capture, autofill | Vault parsing, codec envelopes, direct remote HTTP |

On desktop, closing the main window keeps the Rust session unlocked while tearing down the main Flutter engine to lower memory usage. Reopening from the tray, Dock, or Settings intent attaches a fresh single-engine UI view to the live session (persisting window bounds in Rust `AppStorage`).

Rust and Flutter communicate over a single push stream plus strongly typed command outcomes. Calling `attach_ui` atomically registers the sink and emits `UiPushFrame::Bootstrap` as frame 0, then pushes monotonic `DomainRevisions` across five domains (`access`, `workspace`, `settings`, `autofill`, `diagnostics`). Attaching the UI sink belongs exclusively to FRB `attach_ui`, while desktop native hosts call unidirectional `keeva_host_detach_ui` only when hiding or destroying the engine, decoupled from `keeva/ui/events`. Cross-domain notifications and launch intents travel through `GlobalNoticeView` and `UiLaunchIntentView` on the same stream, while each FRB command returns its own typed outcome instead of untyped event lists.

Static and contract checks run through [`tools/check_arch.py`](../tools/check_arch.py), [`tools/check_ui.py`](../tools/check_ui.py), [`tools/gen_tokens.py`](../tools/gen_tokens.py) with `--check`, and [`crates/keeva_platform/tests/contract.rs`](../crates/keeva_platform/tests/contract.rs). They verify layer boundaries, design tokens, feedback primitives, zero skipped tests, and capability parity across platforms.

## Security model

### Write verification

- Before saving, Rust checks source identity and content hash to block external overwrites while keeping the draft intact.
- Native hosts perform atomic replace and flush using `F_FULLFSYNC` on macOS, `fd.sync()` on Android SAF, `FlushFileBuffers` with `ReplaceFileW` on Windows, and `renameat` with `fsync` on Linux.
- After flushing, Rust reads the vault back and decrypts it before confirming success.
- Uncertain IO or network outcomes (`OutcomeUncertain`) trigger read-back verification instead of blind retries.

### Memory and revocation

- Locking, switching vaults, idle timeout, screen lock, sleep, or shutdown zeroizes drafts and decoded secrets via `Zeroizing`.
- Lifecycle transitions increment monotonic `epoch` and `generation` counters so late platform or network callbacks are dropped.
- Argon2id KDF buffers allocate OS-mapped memory blocks in the patched [`vendor/keepass/`](../vendor/keepass/) crate.

### Remote transport and offline cache

- WebDAV requires HTTPS on public hosts and allows direct (proxy-bypassing, same-origin) HTTP strictly on literal private LAN, loopback, and Tailscale CGNAT addresses. It blocks HTTPS-to-HTTP downgrades, applies bounded streaming decompression when proxies ignore `Accept-Encoding: identity` with `gzip`/`deflate` (stripping stale wire length headers), prefers strong or unquoted `ETag` values with `If-Match` (falling back to prewrite full-ciphertext SHA-256 verification, unconditional `PUT`, and full readback verification when the server omits or weakens `ETag`), and checks target existence before creating a new vault.
- Dropbox uses PKCE OAuth (`keeva://auth/dropbox` on macOS/Android; loopback `http://127.0.0.1:28741/auth/dropbox` on Windows/Linux), checks conflicts with `update(rev)` and `strict_conflict`, and supports a custom App Key.
- OneDrive uses OAuth 2.0 PKCE against Microsoft identity platform v2.0 (`keeva://auth/onedrive` on macOS and Android, dual-stack loopback `http://localhost:28741/auth/onedrive` on Windows and Linux), binds each connection to `/v1.0/me/drive` account and drive identifiers, checks `DriveItem.eTag` with `If-Match` across direct puts and upload sessions, and supports a custom Client ID.
- Verified remote vaults keep an encrypted local read-only cache for offline unlock, search, copy, and TOTP reads without touching the remote copy.

### OS and browser isolation

- Sensitive clipboard writes carry ownership tokens so timed clearing removes only Keeva's entry. Linux also sets `x-kde-passwordManagerHint`.
- macOS enables `EnableSecureEventInput` and `NSWindow.sharingType = .none`. Android release builds set `FLAG_SECURE` and `android:allowBackup="false"`. Windows sets `WDA_EXCLUDEFROMCAPTURE`.
- The Chrome extension in [`extensions/chrome/`](../extensions/chrome/) pairs over Native Messaging with the unified Rust helper and WASM Noise encryption, shares the pure-Rust form classifier and protocol constants compiled into WASM, decodes QR codes uniformly with zeroized WASM `rqrr`, performs two-phase read-only credential release, relays same-origin multi-step forms, and blocks HTTPS downgrades.
- Keeva sends no telemetry. Diagnostic logging stays off by default, writes only local files, and redacts every field outside an allowlist.

### KDBX and keyfiles

- Supports KeePass XML v1.0 and v2.0, 32-byte binary, 64-character hex, and SHA-256 keyfiles, plus local `.keyx` generation.
- Preserves unknown fields, custom icons, UUIDs, protection flags, and metadata on save. Saves are blocked when a lossless round-trip cannot be guaranteed.
- Accepts bounded KDBX 4 `EndOfHeader` markers on open and writes the standard marker on save.
- Previews bounded text and static PNG, JPEG, and simple WebP attachments in memory without writing temporary files.

## Platform baselines

| Platform | Target baseline | Host and OS scope |
| --- | --- | --- |
| macOS | 15.0+ (`arm64`) | Swift host, C-ABI bridge, Touch ID (`biometryCurrentSet`), Data Protection Keychain, single-frame screen QR scan, tray, single-engine Settings, Rust Native Messaging Helper, drag-to-Applications DMG |
| Windows | 11 22H2+ (`x64` or `arm64`) | Win32 C++ runner, C-ABI bridge, DPAPI for `DeviceUnlocked` credentials and TPM + Windows Hello for `BiometricProtected` credentials, single-frame screen QR scan, tray, single-engine Settings, Named Pipe IPC, Rust Native Messaging Helper, Rust + Direct2D single-file `setup.exe` and unpacked portable `.zip` |
| Linux | `x64` or `arm64` desktop | GTK3 C++ runner, C-ABI bridge, `libsecret-1` keyring, XDG Desktop Portal screen QR scan, tray, single-engine Settings, Unix Domain Socket IPC, Rust Native Messaging Helper, `.deb` and `.tar.gz` |
| Android | 12 / API 31+ (`arm64-v8a`, 16 KB pages) | Kotlin host, JNI bridge, SAF IO, Keystore biometrics, camera and gallery QR scan, `AutofillService`, `CredentialProviderService` (Android 14 / API 34+) |
| Chrome | Desktop Chrome | Rust and WASM Noise pairing, two-phase read-only fill, same-origin relay, webpage QR scan, WebAuthn passkey chooser |

> [!NOTE]
> Passing `make check`, `make test`, `make test-swift`, `make test-linux`, `make test-android`, or `make test-extension` does not certify real-device hardware, signed packages, or OS service acceptance. Manual checklists are tracked in GitHub Issues.

## Building from source

Use only synthetic KDBX files from `test-vaults/` during development and testing. Never open real vaults. In Mainland China, export `KEEVA_CARGO_ARGS='--config config/cargo-china.toml'` when needed.

```sh
fenv install
make check    # Tokens, UI lints, arch boundaries, rustfmt/clippy, dart format/analyze
make test     # Rust workspace + fake-platform flows, Flutter widget and unit tests
```

<details>
<summary>Prerequisites and platform SDKs</summary>

- Rust pinned in [`rust-toolchain.toml`](../rust-toolchain.toml), with `rustfmt` and `clippy`.
- Flutter pinned in [`.flutter-version`](../.flutter-version) via [fenv](https://github.com/gavinliu/fenv). Override with `FLUTTER=flutter DART=dart` if needed.
- Python 3 (plus `Pillow` for packaging, showcase generation, website asset sync, and installer tests).
- macOS requires Xcode.
- Windows requires Visual Studio and CMake (for building and packaging `setup.exe`).
- Linux requires `clang`, `cmake`, `ninja-build`, `pkg-config`, `libgtk-3-dev`, `libsecret-1-dev`, `libayatana-appindicator3-dev`, `libgdk-pixbuf-2.0-dev`, `libpng-dev`, and `liblzma-dev`.
- Android requires the Android SDK, NDK `28.2.13676358`, and the `aarch64-linux-android` Rust target.
- Chrome extension builds require Node.js and the `wasm32-unknown-unknown` Rust target.

</details>

<details>
<summary>Platform builds, native tests, and asset commands</summary>

```sh
# macOS (Apple Silicon)
make build-rust && make build-macos
make build-macos-release
make test-swift

# Linux (x64 or arm64)
make build-rust-linux && make build-linux
make build-linux-release
make test-linux
make package-linux && make test-package-linux

# Android (arm64-v8a, 16 KB page aligned)
make build-rust-android && make build-android
make build-android-release
make test-android

# Chrome extension (load extensions/chrome/ unpacked in chrome://extensions)
make build-extension && make test-extension

# Cross-tool KDBX interoperability
make test-interop

# Promotional screenshots and website asset sync
make showcase && python3 -B tools/sync_website_assets.py
```

On Windows 11 (`x64` or `arm64`), run C++/WinRT native tests with `make test-windows` and package installers with `make package-windows`. See [`Makefile`](../Makefile) for all code generation (`make tokens`, `make icons`, `make frb`), verification, and packaging targets.

</details>

<details>
<summary>Optional local configuration (cloud OAuth client IDs and release signing)</summary>

The repository does not bundle Dropbox or OneDrive OAuth client identifiers. Inject them at build time through `.env` or set custom values at runtime in **Settings** under **Advanced**.

1. Copy [`.env.example`](../.env.example) to `.env` (gitignored).
2. For Dropbox, create a Scoped Access app in the [Dropbox App Console](https://www.dropbox.com/developers/apps) with Redirect URIs `keeva://auth/dropbox` (macOS and Android) and `http://127.0.0.1:28741/auth/dropbox` (Windows and Linux), and scopes `account_info.read`, `files.metadata.read`, `files.content.read`, and `files.content.write`. Set `KEEVA_DROPBOX_CLIENT_ID` in `.env` to the public App key, not the App secret.
3. For Microsoft OneDrive, register a public client application in the [Microsoft Entra Admin Center](https://entra.microsoft.com/) supporting **Accounts in any organizational directory and personal Microsoft accounts**. Add **Mobile and desktop applications** redirect URIs `keeva://auth/onedrive` and `http://localhost:28741/auth/onedrive`, enable Microsoft Graph delegated permissions `offline_access`, `User.Read`, and `Files.ReadWrite`, and set `KEEVA_ONEDRIVE_CLIENT_ID` in `.env` to the public Application (client) ID.

Debug builds and automated tests do not need release signing. For signed macOS or Android release builds, copy [`.signing.env.example`](../.signing.env.example) to `.signing.env` and set mode `600`:

```sh
cp .signing.env.example .signing.env
chmod 600 .signing.env
```

</details>

## Repository layout

| Path | Responsibility |
| --- | --- |
| [`app/`](../app/) | Shared Flutter UI and native platform hosts (macOS, Android, Windows, Linux) |
| [`crates/keeva_core/`](../crates/keeva_core/) | Business rules, KDBX codec, state machines, `epoch` and `generation` revocation |
| [`crates/keeva_facade/`](../crates/keeva_facade/) | FRB facade, `HostRuntime`, `LocalIpcServer`, and shared HTTPS transport |
| [`crates/keeva_native_host/`](../crates/keeva_native_host/) | Unified desktop Chrome Native Messaging Helper over local IPC |
| [`crates/keeva_platform/`](../crates/keeva_platform/) | Stateless platform operations, outcome types, and cross-end contract tests |
| [`extensions/chrome/`](../extensions/chrome/) | Chrome autofill extension and Rust/WASM Noise pairing module |
| [`vendor/keepass/`](../vendor/keepass/) | Patched `keepass-rs` with bounded parsing limits and OS-mapped Argon2id memory |
| [`design/`](../design/) | [Tokens](../design/tokens.json), [glyphs](../design/glyphs.json), [app icon](../design/keeva_icon.svg), and brand mark |
| [`docs/`](./) | Architecture docs, [third-party notices](THIRD_PARTY_NOTICES.md), and [`screenshots/`](screenshots/) |
| [`website/`](../website/) | Bilingual static website and privacy policy |
| [`installer/`](../installer/) | Shared macOS, Windows, and Linux installer specification |
| [`tools/`](../tools/) | Generators, architecture and UI checks, showcase sync, signing, and packaging scripts |
| [`AGENTS.md`](../AGENTS.md) | Repository rules and safety boundaries |
