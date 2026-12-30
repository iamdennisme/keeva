"""Offline unit tests for tools/update_privileged_browsers.py."""
from __future__ import annotations

import json
from pathlib import Path
import sys
import tempfile
import unittest

TOOLS = Path(__file__).resolve().parents[1]
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

import update_privileged_browsers as mod  # noqa: E402

REPO = TOOLS.parent
FP_A = ':'.join(['AA'] * 32)
FP_B = ':'.join(['BB'] * 32)
FP_C_LOWER = ':'.join(['cc'] * 32)
FP_C_UPPER = ':'.join(['CC'] * 32)


def _synthetic_source() -> str:
    return json.dumps({
        'apps': [
            {
                'type': 'ios',
                'info': {'package_name': 'com.example.ios', 'signatures': [{'build': 'release', 'cert_fingerprint_sha256': FP_A}]},
            },
            {
                'type': 'android',
                'info': {
                    'package_name': 'com.example.zeta',
                    'signatures': [
                        {'build': 'userdebug', 'cert_fingerprint_sha256': FP_B},
                        {'build': 'release', 'cert_fingerprint_sha256': FP_C_LOWER},
                        {'build': 'release', 'cert_fingerprint_sha256': FP_C_UPPER},
                        {'build': 'release', 'cert_fingerprint_sha256': 'NOT:A:VALID:FP'},
                    ],
                },
            },
            {
                'type': 'android',
                'info': {
                    'package_name': 'com.example.alpha',
                    'signatures': [
                        {'build': 'release', 'cert_fingerprint_sha256': FP_A},
                    ],
                },
            },
            {
                'type': 'android',
                'info': {
                    'package_name': 'com.example.alpha',
                    'signatures': [
                        {'build': 'release', 'cert_fingerprint_sha256': FP_A},
                        {'build': 'release', 'cert_fingerprint_sha256': FP_B},
                    ],
                },
            },
            {
                'type': 'android',
                'info': {
                    'package_name': 'com.example.debugonly',
                    'signatures': [
                        {'build': 'debug', 'cert_fingerprint_sha256': FP_A},
                    ],
                },
            },
            {
                'type': 'android',
                'info': {
                    'package_name': 'invalid..pkg',
                    'signatures': [
                        {'build': 'release', 'cert_fingerprint_sha256': FP_A},
                    ],
                },
            },
        ],
    })


class PrivilegedBrowsersSyncTest(unittest.TestCase):
    def test_normalizes_filters_deduplicates_and_sorts_release_android_apps(self):
        compact, stats = mod.normalize_privileged_apps(_synthetic_source())
        self.assertEqual(stats, {'app_count': 2, 'signature_count': 3})
        parsed = json.loads(compact)
        self.assertEqual([a['info']['package_name'] for a in parsed['apps']], [
            'com.example.alpha',
            'com.example.zeta',
        ])
        self.assertEqual(parsed['apps'][0]['info']['signatures'], [
            {'build': 'release', 'cert_fingerprint_sha256': FP_A},
            {'build': 'release', 'cert_fingerprint_sha256': FP_B},
        ])
        self.assertEqual(parsed['apps'][1]['info']['signatures'], [
            {'build': 'release', 'cert_fingerprint_sha256': FP_C_UPPER},
        ])

    def test_rejects_empty_or_invalid_source(self):
        with self.assertRaises(ValueError):
            mod.normalize_privileged_apps('{"apps":[]}')
        with self.assertRaises(ValueError):
            mod.normalize_privileged_apps('{"apps":[{"type":"ios","info":{}}]}')
        with self.assertRaises(ValueError):
            mod.normalize_privileged_apps('[]')

    def test_cli_write_check_and_tamper_detection(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            src = root / 'source.json'
            out = root / 'out.json'
            meta = root / 'meta.json'
            src.write_text(_synthetic_source(), encoding='utf-8')

            self.assertEqual(mod.main([
                '--input', str(src),
                '--output', str(out),
                '--metadata', str(meta),
            ]), 0)
            self.assertEqual(mod.main([
                '--input', str(src),
                '--output', str(out),
                '--metadata', str(meta),
                '--check',
            ]), 0)
            self.assertEqual(mod.main([
                '--output', str(out),
                '--metadata', str(meta),
                '--check',
            ]), 0)

            out.write_bytes(out.read_bytes() + b' ')
            with self.assertRaises(ValueError):
                mod.verify_committed(out, meta)

    def test_committed_resource_matches_metadata_offline(self):
        res_dir = REPO / 'crates' / 'keeva_core' / 'resources'
        out = res_dir / 'privileged_android_browsers.json'
        meta = res_dir / 'PRIVILEGED_BROWSERS_SOURCE.json'
        mod.verify_committed(out, meta)
        parsed = json.loads(out.read_text(encoding='utf-8'))
        self.assertGreaterEqual(len(parsed['apps']), 22)


if __name__ == '__main__':
    unittest.main()
