<div align="center">
  <img src="design/keeva-mark.png" alt="Keeva" width="80" height="80" />
  <h1>Keeva</h1>
  <p>Cross-platform, local-first KeePass password manager.</p>
  <p>
    <a href="https://github.com/iamdennisme/keeva/releases"><img src="https://img.shields.io/github/v/release/iamdennisme/keeva?style=flat-square&color=18181B" alt="Latest release" /></a>
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-Apache--2.0-52525B?style=flat-square" alt="Apache-2.0" /></a>
    <a href="https://github.com/iamdennisme/keeva/actions/workflows/ci.yml"><img src="https://github.com/iamdennisme/keeva/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
    <a href="https://t.me/+Z3Kn1Tr4pSQwYjcx"><img src="https://img.shields.io/badge/Telegram-Join%20Group-26A5E4?style=flat-square&logo=telegram&logoColor=white" alt="Telegram Group" /></a>
  </p>
  <p>
    <a href="https://keeva.taicheng.tech/">Website</a> ·
    <a href="#download">Download</a> ·
    <a href="CHANGELOG.md">Changelog</a> ·
    <a href="docs/ARCHITECTURE.md">Architecture</a> ·
    <a href="https://t.me/+Z3Kn1Tr4pSQwYjcx"><strong>Telegram</strong></a>
  </p>
  <p><strong>English</strong> · <a href="README.zh-CN.md">简体中文</a></p>
</div>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/hero-dark.png" />
  <source media="(prefers-color-scheme: light)" srcset="docs/screenshots/hero-light.png" />
  <img src="docs/screenshots/hero-light.png" alt="Keeva macOS immersive workspace and Android mobile interface" width="100%" />
</picture>

<p align="center"><sub>macOS immersive workspace &amp; Android · Liquid Glass</sub></p>

> [!TIP]
> **Join the [Keeva Telegram group](https://t.me/+Z3Kn1Tr4pSQwYjcx)** for direct, fast help with autofill, sync, or device issues, plus feature discussions and early feedback on upcoming builds.

## Overview

| Pillar | What you get |
| --- | --- |
| **Cross-platform** | macOS, Windows, Linux, Android, plus Chrome, Edge, and Firefox extensions. |
| **Local cache** | Encrypted offline cache keeps remote vaults and codes readable. |
| **Personal ownership** | No accounts, subscriptions, or servers. Standard KDBX moves anywhere. |
| **Liquid Glass UI** | Six light and dark themes, four icon packs, and Geist Mono font. |

## Dedicated TOTP view

Live batch codes, pinned favorites, expiry warnings, standalone TOTP-only entries, quick QR setup, and optional unlock landing.

![Keeva dedicated TOTP authenticator view across macOS and Android](docs/screenshots/totp-showcase.png)

## Six Liquid Glass themes across macOS &amp; Windows 11

Native immersive titlebars on macOS and Windows 11, paired with six light and dark Liquid Glass palettes, standard material mode, and four icon packs.

![Keeva six Liquid Glass themes across macOS and Windows 11](docs/screenshots/themes-showcase.png)

<details>
<summary>More screenshots: core workflows and Android mobile</summary>

![Quick unlock with keyfiles, remote vault browser, and password generator](docs/screenshots/features-workflow.png)

![Keeva Android interface: biometric unlock, TOTP and passkeys, and Emerald light list](docs/screenshots/mobile-showcase.png)

</details>

## Everyday capabilities

- **Lossless KDBX 4.0 / 4.1.** Nested groups, tag filters, Pinyin search, version history, in-memory previews, undo and redo, and dedicated TOTP and Passkeys views.
- **Local, Dropbox, OneDrive, and WebDAV.** Separate vault and cloud storage management with HTTPS on public hosts, optional direct HTTP on private LAN addresses, conflict checks, and an encrypted offline cache.
- **Automatic encrypted backup.** Mirror encrypted `.kdbx` files after saves to a local folder, WebDAV, Dropbox, or OneDrive without copying `.keyx` keyfiles.
- **Quick unlock and signed updates.** Biometrics, keyrings, and keyfiles. Closing desktop windows keeps vaults unlocked in low memory. Settings opens separately, and updates verify signatures locally.
- **Autofill and desktop Auto-Type.** Chrome, Edge, and Firefox pair locally, save or update passwords from web forms, and handle inline passkeys. Desktop adds global Auto-Type across macOS, Windows, and Linux with hotkey and window matching. Android supports system autofill and Credential Manager password saving.
- **Generator and migration.** Built-in password and passphrase generator. Import 1Password `.1pux`, Enpass JSON, Bitwarden JSON, and CSV. Export KDBX 4.1 backups or plaintext CSV.

## Download

Get the latest installers from [GitHub Releases](https://github.com/iamdennisme/keeva/releases). Replace `<version>` with the release number.

| Platform | Requirement | Package |
| --- | --- | --- |
| macOS | 15.0+ (`arm64`) | `Keeva-<version>-macos-arm64.dmg` |
| Windows | 11 22H2+ (`x64`) | `Keeva-<version>-windows-x64-setup.exe` and `Keeva-<version>-windows-x64-portable.zip` (no-install ZIP) |
| Linux | `x64` desktop | `Keeva-<version>-linux-x64.deb`, `Keeva-<version>-linux-x64.tar.gz`, and local Arch Linux [AUR PKGBUILD](packaging/aur/README.md) |
| Android | 12 / API 31+ (`arm64-v8a`) | `Keeva-<version>-android-arm64.apk` |
| Chrome | Desktop Chrome | `Keeva-<version>-chrome-extension.zip` |
| Edge | Desktop Microsoft Edge | `Keeva-<version>-edge-extension.zip` |
| Firefox | Desktop Firefox 128+ | `Keeva-<version>-firefox-extension.xpi` |

<details>
<summary>Verify checksums and install browser extensions</summary>

1. Verify downloads against `SHA256SUMS.txt`.
2. Load extracted Chrome folders at `chrome://extensions` and Edge folders at `edge://extensions` with Developer mode enabled.
3. Load the `.xpi` file in Firefox at `about:debugging#/runtime/this-firefox`.
4. Install Keeva desktop on the same computer for local pairing.
5. The Windows portable `.zip` runs without installing and stores app data in `user-data\` next to `Keeva.exe` (keep `user-data\` when upgrading). Updates open GitHub Releases instead of running the installer, and browser extension registration is managed per-user from Autofill settings.

</details>

## Privacy and security

- **Verified saves.** Checks conflicts before writing and decrypts back after saving.
- **Clean locks.** Locking, switching vaults, sleep, or quitting clears sensitive memory.
- **Clipboard and screen defense.** Timed clears remove only Keeva copies. Supported platforms block capture.
- **Zero telemetry, signed updates.** Updates verify signatures from GitHub Releases. Diagnostic logs stay off and local.

Read [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for layer boundaries, security internals, and source build instructions.

## Star History

<a href="https://www.star-history.com/#iamdennisme/keeva&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=iamdennisme/keeva&type=Date&theme=dark" />
    <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/svg?repos=iamdennisme/keeva&type=Date" />
    <img alt="Star History Chart" src="https://api.star-history.com/svg?repos=iamdennisme/keeva&type=Date" width="100%" />
  </picture>
</a>

## Community and license

Join the [Telegram group](https://t.me/+Z3Kn1Tr4pSQwYjcx) for quick discussion and troubleshooting, or report bugs and request features in [GitHub Issues](https://github.com/iamdennisme/keeva/issues). Report security vulnerabilities privately via [SECURITY.md](.github/SECURITY.md) without real vaults or credentials.

Source code is licensed under [Apache-2.0](LICENSE). See [NOTICE](NOTICE) and [third-party notices](docs/THIRD_PARTY_NOTICES.md) for bundled assets and vendored code. Geist Mono uses SIL OFL, and MiSans fonts retain Xiaomi's font license.

Friend link: [LINUX DO](https://linux.do/)
