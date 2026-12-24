import base64
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

import configure_native_signing as signing


class NativeSigningTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        for target in signing.TARGETS:
            path = signing.target_path(target, root=self.root)
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(signing.clean_template(target), encoding='utf-8')
        self.pin = self.root / 'official-source.sha256'
        self.checksum = 'a' * 64
        self.pin.write_text(self.checksum + '\n', encoding='ascii')
        self.raw_id = b'123456789'
        self.raw_material = bytes(range(32))
        self.id_b64 = base64.b64encode(self.raw_id).decode('ascii')
        self.material_b64 = base64.b64encode(self.raw_material).decode('ascii')
        self.config_json = json.dumps({'id': self.id_b64, 'material': self.material_b64})

    def test_repo_templates_are_clean(self):
        signing.verify_clean_targets('all', root=signing.ROOT)

    def test_parse_configuration_validation(self):
        parsed = signing.parse_configuration(self.config_json)
        self.assertEqual(parsed['id'], self.raw_id)
        self.assertEqual(parsed['material'], self.raw_material)
        bad_payloads = [
            '',
            '{}',
            json.dumps({'id': '__THL_HONGGUO_SIGNING_ID_BASE64__', 'material': self.material_b64}),
            json.dumps({'id': base64.b64encode(b'short').decode(), 'material': self.material_b64}),
            json.dumps({'id': self.id_b64, 'material': base64.b64encode(b'short').decode()}),
            json.dumps({'id': self.id_b64, 'material': self.material_b64, 'extra': '1'}),
        ]
        for payload in bad_payloads:
            with self.assertRaises(ValueError):
                signing.parse_configuration(payload)

    def test_inject_obfuscates_unmasks_cleanly_and_restores(self):
        with patch.dict(os.environ, {'HONGGUO_SIGNING_CONFIG': self.config_json}, clear=True):
            self.assertTrue(
                signing.inject_targets('all', root=self.root, pin_file=self.pin, require=True)
            )

        for target in signing.TARGETS:
            content = signing.target_path(target, root=self.root).read_text(encoding='utf-8')
            self.assertNotIn(self.id_b64, content)
            self.assertNotIn(self.material_b64, content)
            with self.assertRaises(ValueError):
                signing.verify_clean_targets(target, root=self.root)

        dart_text = signing.target_path('flutter', root=self.root).read_text(encoding='utf-8')
        self.assertIn(f"pinnedSourceSha256 = '{self.checksum}'", dart_text)
        mask = [int(x) for x in re.search(r'_mask = <int>\[([^\]]+)\]', dart_text).group(1).split(',')]
        masked_id = [int(x) for x in re.search(r'_maskedId = <int>\[([^\]]+)\]', dart_text).group(1).split(',')]
        masked_mat = [int(x) for x in re.search(r'_maskedMaterial = <int>\[([^\]]+)\]', dart_text).group(1).split(',')]
        self.assertEqual(bytes(masked_id[i] ^ mask[i % len(mask)] for i in range(len(masked_id))), self.raw_id)
        self.assertEqual(bytes(masked_mat[i] ^ mask[i % len(mask)] for i in range(len(masked_mat))), self.raw_material)

        harmony_text = signing.target_path('harmonyos', root=self.root).read_text(encoding='utf-8')
        node_bin = None
        for candidate in ('node',):
            if os.system(f'which {candidate} >/dev/null 2>&1') == 0:
                node_bin = candidate
        if node_bin:
            js_eval = (
                harmony_text.replace('export interface NativeHongguoSigningConfig {', '/*')
                .replace('  material: string;\n}', '*/')
                .replace(': number[]', '')
                .replace(': string', '')
                .replace('export function getNativeHongguoSigningConfig(): NativeHongguoSigningConfig | null {', 'function getNativeHongguoSigningConfig() {')
                + '\nconsole.log(JSON.stringify(getNativeHongguoSigningConfig()));\n'
            )
            proc = subprocess.run([node_bin, '-e', js_eval], capture_output=True, text=True, check=True)
            out = json.loads(proc.stdout.strip())
            self.assertEqual(out['id'], self.id_b64)
            self.assertEqual(out['material'], self.material_b64)

        signing.restore_targets('all', root=self.root)
        signing.verify_clean_targets('all', root=self.root)

    def test_context_manager_restores_on_failure(self):
        with patch.dict(os.environ, {'HONGGUO_SIGNING_CONFIG': self.config_json}, clear=True):
            with self.assertRaises(RuntimeError):
                with signing.prepared_native_signing('all', root=self.root, pin_file=self.pin, require=True) as ok:
                    self.assertTrue(ok)
                    raise RuntimeError('simulated build failure')
        signing.verify_clean_targets('all', root=self.root)

    def test_missing_config_behavior_for_ci_release_and_pr(self):
        with patch.dict(os.environ, {'CI': 'true', 'GITHUB_EVENT_NAME': 'pull_request', 'GITHUB_REF': 'refs/pull/1/merge'}, clear=True):
            self.assertFalse(signing.inject_targets('flutter', root=self.root, pin_file=self.pin))
        signing.verify_clean_targets('flutter', root=self.root)

        with patch.dict(os.environ, {'CI': 'true', 'GITHUB_EVENT_NAME': 'push', 'GITHUB_REF': 'refs/heads/main'}, clear=True):
            with self.assertRaises(ValueError):
                signing.inject_targets('flutter', root=self.root, pin_file=self.pin)

    def test_local_publicinfo_fallback_when_not_ci(self):
        workspace = self.root / 'sub/repo'
        for target in signing.TARGETS:
            p = signing.target_path(target, root=workspace)
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text(signing.clean_template(target), encoding='utf-8')
        publicinfo = self.root / 'publicinfo' / 'THLRedGuo-signing.json'
        publicinfo.parent.mkdir(parents=True, exist_ok=True)
        publicinfo.write_text(self.config_json, encoding='utf-8')
        with patch.dict(os.environ, {}, clear=True):
            with signing.prepared_native_signing('flutter', root=workspace, pin_file=self.pin) as ok:
                self.assertTrue(ok)
                self.assertNotEqual(
                    signing.target_path('flutter', root=workspace).read_text(encoding='utf-8'),
                    signing.clean_template('flutter'),
                )
        signing.verify_clean_targets('flutter', root=workspace)

    def test_local_source_uses_local_script_hash_and_rejects_ci(self):
        local_source = self.root / 'assets' / 'sources' / 'hongguo.js'
        local_source.parent.mkdir(parents=True, exist_ok=True)
        script_bytes = (b'const meta = { id: "hongguo" };\n' + b'x' * 1200)
        local_source.write_bytes(script_bytes)
        expected_hash = hashlib.sha256(script_bytes).hexdigest()
        self.assertNotEqual(expected_hash, self.checksum)

        with patch.dict(os.environ, {'HONGGUO_SIGNING_CONFIG': self.config_json}, clear=True):
            self.assertTrue(
                signing.inject_targets(
                    'all', root=self.root, pin_file=self.pin, require=True, local_source=True
                )
            )
            dart_text = signing.target_path('flutter', root=self.root).read_text(encoding='utf-8')
            swift_text = signing.target_path('tvos', root=self.root).read_text(encoding='utf-8')
            self.assertIn(f"pinnedSourceSha256 = '{expected_hash}'", dart_text)
            self.assertIn(f'"{expected_hash}"', swift_text)

        with patch.dict(os.environ, {'CI': 'true', 'HONGGUO_SIGNING_CONFIG': self.config_json}, clear=True):
            with self.assertRaises(ValueError):
                signing.inject_targets(
                    'flutter', root=self.root, pin_file=self.pin, require=True, local_source=True
                )

        signing.restore_targets('all', root=self.root)
        signing.verify_clean_targets('all', root=self.root)


if __name__ == '__main__':
    unittest.main()
