# Android Passkey Lab

Standalone Android Credential Manager test app with a built-in WebAuthn RP verifier (canonical CBOR decoder, `clientDataJSON`, `authData`, COSE P-256 vs SPKI consistency, and real `SHA256withECDSA` assertion verification).

Package name: `tech.taicheng.keeva.passkeylab` (distinct from `tech.taicheng.keeva` so Keeva does not filter it as its own package).

## Build

Reuses the repository Gradle wrapper (no duplicate wrapper JAR):

```sh
echo "sdk.dir=$ANDROID_HOME" > tests/android_passkey/local.properties
app/android/gradlew -p tests/android_passkey :app:assembleDebug
```

## Automated Run

```sh
python3 tests/android_passkey/run_suite.py --serial emulator-5556 --phase post-fix --out /tmp/passkey-lab-results
```

Manual intent trigger for a single case:

```sh
adb shell am start -W -S -n tech.taicheng.keeva.passkeylab/.MainActivity --es case create_standard
adb shell am start -W -S -n tech.taicheng.keeva.passkeylab/.MainActivity --es tab autofill
adb shell am start -W -S -n tech.taicheng.keeva.passkeylab/.MainActivity --es section signup
adb shell am start -W -S -n tech.taicheng.keeva.passkeylab/.MainActivity --es action clear_store
```

## Pairing with Web Passkey Fixture

Start the local fixture server and forward it into the device or emulator:

```sh
make serve-fixtures
adb reverse tcp:8787 tcp:8787
```

Open `http://localhost:8787/passkey/` in a browser listed in `PRIVILEGED_ANDROID_BROWSERS_JSON` (for example Chrome, Firefox, Edge, or Brave). For web autofill and credential save-back, open `http://localhost:8787/autofill/` (or `http://127.0.0.1:8787/autofill/?case=U2` for a brand-new 0-match site). Pure AOSP system images without Chrome cannot exercise the `BrowserHttps` + `clientDataHash` path unless a privileged release browser APK is installed.

## Categories

- **Password & OTP (`--es tab autofill`, `--es section <id>`)**: 7 isolated cards (`AssistStructure` only sees the active card).
  - `login` (`1. Login`): Standard Username + Password autofill and `Submit (Save)` (`AutofillManager.commit()`).
  - `otp` (`2. OTP`): Standalone OTP/2FA (`2faAppOTPCode` / `smsOTPCode` / `one-time-code`) with live RFC 6238 TOTP verification (`JBSWY3DPEHPK3PXP`).
  - `combo` (`3. Combo`): Combined 3-field Login + OTP form.
  - `credman` (`4. CredMan Get`): Credential Manager `GetPasswordOption` and `Password + Passkey`.
  - `signup` (`5. Signup`): New-account signup form (`username` + 2x `newPassword` + `Submit (Save)`).
  - `change_pw` (`6. Change PW`): Change-password form (optional `username` + `password` + 2x `newPassword` + `Submit (Save)`).
  - `credman_save` (`7. CredMan Save`): Credential Manager `CreatePasswordRequest`.
- **Core (6)**: `create_standard`, `get_discoverable`, `get_allow_list`, `create_excluded`, `create_multi_account`, `cold_restart_assert`.
- **Compat (8)**: `compat_whatsapp_probe_prf`, `compat_whatsapp_prf_eval`, `compat_unknown_extensions`, `compat_null_optional_fields_create`, `compat_null_optional_fields_get`, `compat_b64_variants`, `compat_missing_optional_text`, `compat_cancel_flow`.
- **Negative (5)**: `neg_rs256_only`, `neg_cross_platform`, `neg_public_suffix_rpid`, `neg_short_challenge`, `neg_readonly_vault`.

## Read-Only Fixture Provider (`neg_readonly_vault`)

The app registers a read-only SAF `DocumentsProvider` (`Passkey Lab (Read-Only)`, authority `tech.taicheng.keeva.passkeylab.readonly`) serving `readonly-fixture.kdbx` (synthetic password `123456`) with `FLAGS = 0` (no `FLAG_SUPPORTS_WRITE`) and rejecting any non-`"r"` open mode. Open it from Keeva's local SAF picker before running `--es case neg_readonly_vault`.
