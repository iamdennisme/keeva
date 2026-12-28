#!/usr/bin/env python3
"""Drive Keeva Passkey Lab cases against a target Android device or emulator."""

import argparse
import json
import re
import subprocess
import time
import xml.etree.ElementTree as ET
from pathlib import Path

PKG = "tech.taicheng.keeva.passkeylab"
KEEVA_PKG = "tech.taicheng.keeva"
CREDMAN_PKG = "com.android.credentialmanager"

DEFAULT_LOCKED_SMOKE_CASES = [
    "create_standard",
    "compat_whatsapp_probe_prf",
    "compat_whatsapp_prf_eval",
    "compat_unknown_extensions",
    "compat_null_optional_fields_create",
    "compat_null_optional_fields_get",
    "compat_b64_variants",
    "compat_missing_optional_text",
    "get_discoverable",
    "neg_rs256_only",
    "neg_cross_platform",
    "neg_public_suffix_rpid",
    "neg_short_challenge",
]

LOG_RE = re.compile(
    r"PasskeyLab|CredentialManager|CredentialSelector|CredMan|Keeva|AndroidRuntime|System\.err|Flutter",
    re.IGNORECASE,
)


def adb(serial, *args, timeout=30):
    return subprocess.run(
        ["adb", "-s", serial, *args],
        capture_output=True,
        text=True,
        timeout=timeout,
    )


def dump_ui_texts(serial, out_xml):
    adb(serial, "shell", "uiautomator", "dump", "/sdcard/passkey_lab_ui.xml", timeout=20)
    r = adb(serial, "pull", "/sdcard/passkey_lab_ui.xml", str(out_xml), timeout=15)
    if r.returncode != 0 or not out_xml.exists():
        return []
    try:
        root = ET.fromstring(out_xml.read_text(encoding="utf-8", errors="replace"))
    except ET.ParseError:
        return []
    return [(n.attrib.get("text") or "").strip() for n in root.iter("node") if (n.attrib.get("text") or "").strip()]


def get_resumed_lines(serial):
    return [
        line.strip()
        for line in adb(serial, "shell", "dumpsys", "activity", "activities").stdout.splitlines()
        if "topResumedActivity" in line or "mResumedActivity" in line
    ]


def is_credman_sheet(resumed_lines):
    return any(
        "CredentialSelectorActivity" in line or "CredentialChooserActivity" in line
        for line in resumed_lines
    )


def run_case(serial, case_id, out_dir, cold_keeva=False, wait_sec=3.5):
    for _ in range(2):
        if is_credman_sheet(get_resumed_lines(serial)):
            adb(serial, "shell", "input", "keyevent", "KEYCODE_BACK")
            time.sleep(0.4)
        else:
            break
    adb(serial, "shell", "am", "force-stop", CREDMAN_PKG)
    adb(serial, "shell", "am", "force-stop", PKG)
    if cold_keeva:
        adb(serial, "shell", "am", "force-stop", KEEVA_PKG)
    adb(serial, "shell", "input", "keyevent", "KEYCODE_HOME")
    time.sleep(0.6)
    adb(serial, "logcat", "-c")
    adb(
        serial,
        "shell",
        "am",
        "start",
        "-W",
        "-S",
        "--activity-clear-task",
        "-n",
        f"{PKG}/.MainActivity",
        "--es",
        "case",
        case_id,
    )
    time.sleep(wait_sec)
    resumed = get_resumed_lines(serial)
    log_raw = adb(serial, "logcat", "-d").stdout
    filtered = [line for line in log_raw.splitlines() if LOG_RE.search(line)]
    (out_dir / f"{case_id}.log").write_text("\n".join(filtered) + "\n", encoding="utf-8")
    texts = dump_ui_texts(serial, out_dir / f"{case_id}.xml")
    lab_lines = [line for line in filtered if "PasskeyLab:" in line]
    sheet_shown = is_credman_sheet(resumed)
    error_lines = [line for line in lab_lines if "ERROR " in line or "BUILD_REQ_REJECTED" in line or "RESULT " in line]
    return {
        "case": case_id,
        "sheet_shown": sheet_shown,
        "resumed": resumed[:2],
        "ui_texts": texts[:12],
        "lab_results": error_lines,
        "cred_status": [
            line
            for line in filtered
            if "Provider status changed:" in line or "Status changed for:" in line or "Remote provider responded" in line
        ][-4:],
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--serial", required=True)
    parser.add_argument("--phase", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--apk", default="")
    parser.add_argument("--cases", nargs="*", default=DEFAULT_LOCKED_SMOKE_CASES)
    args = parser.parse_args()

    out_dir = Path(args.out) / args.phase
    out_dir.mkdir(parents=True, exist_ok=True)
    if args.apk:
        res = adb(args.serial, "install", "-r", args.apk, timeout=60)
        if res.returncode != 0:
            raise SystemExit(f"Install failed: {res.stderr or res.stdout}")

    rows = []
    for idx, case_id in enumerate(args.cases):
        row = run_case(args.serial, case_id, out_dir, cold_keeva=(idx == 0))
        rows.append(row)
        print(
            f"[{args.phase}] {case_id}: sheet={row['sheet_shown']} "
            f"res={row['lab_results'][-1] if row['lab_results'] else 'SHEET_OPEN'}"
        )

    (out_dir / "summary.json").write_text(json.dumps(rows, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    md_lines = [
        f"# Passkey Lab Report ({args.phase})",
        "",
        "| Case | Sheet Shown | Outcome / UI |",
        "| --- | --- | --- |",
    ]
    for r in rows:
        outcome = r["lab_results"][-1] if r["lab_results"] else " / ".join(r["ui_texts"][:5])
        outcome = outcome.replace("|", "\\|")
        md_lines.append(f"| `{r['case']}` | `{r['sheet_shown']}` | {outcome} |")
    (out_dir / "summary.md").write_text("\n".join(md_lines) + "\n", encoding="utf-8")
    print("Saved report to", out_dir / "summary.md")


if __name__ == "__main__":
    main()
