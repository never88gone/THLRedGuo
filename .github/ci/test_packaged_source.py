import io
import json
import os
import plistlib
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
from zipfile import ZipFile

import source_manifest as manifest
from fetch_official_source import TOKENS


class PackagedSourceTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.source = self.root / 'assets/sources/hongguo.js'
        self.source.parent.mkdir(parents=True)
        self.template = (
            'const meta={id:"hongguo",version:"synthetic"};\n'
            'const builtInConfiguration={id:"' + TOKENS['id'] + '",material:"' + TOKENS['material'] + '"};\n'
            + ' ' * 1000
        ).encode()
        self.configured = self.template.replace(TOKENS['material'].encode(), b'synthetic')
        self.source.write_bytes(self.template)
        self.pin = self.root / 'official-source.sha256'
        self.pin.write_text(manifest.digest(self.template))
        patches = [patch('fetch_official_source.PIN', self.pin),
                   patch.object(manifest, 'SOURCE', self.source),
                   patch.dict(os.environ, {'CI': 'true', 'GITHUB_EVENT_NAME': 'push'}, clear=True),
                   patch('sys.stdout', new_callable=io.StringIO)]
        for item in patches:
            item.start()
            self.addCleanup(item.stop)

    def archive(self, source_path, data, extra=None):
        path = self.root / 'package.zip'
        with ZipFile(path, 'w') as archive:
            archive.writestr(source_path, data)
            if extra:
                archive.writestr(extra, b'synthetic unexpected source')
        return path

    def test_all_builds_require_identical_unsigned_templates(self):
        for event in ['push', 'workflow_dispatch', 'pull_request', '']:
            with self.subTest(event=event), patch.dict(os.environ, {'GITHUB_EVENT_NAME': event}):
                self.assertEqual(manifest.verify_flutter_source(self.template),
                                 {'sourceVersion': 'synthetic', 'sha256': manifest.digest(self.template)})
                for data in [self.template + b' ', self.configured, b'']:
                    with self.assertRaises(ValueError):
                        manifest.verify_flutter_source(data)

    def test_tampered_workspace_or_manifest_cannot_authorize_a_changed_bundle(self):
        for data in [self.template + b' ', self.configured]:
            self.source.write_bytes(data)
            meta = json.dumps({'id': 'hongguo', 'sha256': manifest.digest(data)}).encode()
            with self.assertRaises(ValueError):
                manifest.verify_flutter_source(data)
            with self.assertRaises(ValueError):
                manifest.verify_bytes(data, meta, data)
            with self.assertRaises(ValueError):
                manifest.write_bundle(self.root / 'Example.app')
            self.assertFalse((self.root / 'Example.app/hongguo.js').exists())

    def test_android_and_windows_archive_paths(self):
        for source_path in ['assets/flutter_assets/assets/sources/hongguo.js',
                            'THLRedLook/data/flutter_assets/assets/sources/hongguo.js']:
            with self.subTest(path=source_path):
                path = self.archive(source_path, self.template)
                self.assertEqual(manifest.verify_flutter_archive(path, source_path)['sha256'], manifest.digest(self.template))

    def test_archive_rejects_additional_or_missing_source(self):
        source_path = 'assets/flutter_assets/assets/sources/hongguo.js'
        path = self.archive(source_path, self.template, 'assets/flutter_assets/assets/sources/unexpected.js')
        with self.assertRaises(ValueError):
            manifest.verify_flutter_archive(path, source_path)
        path = self.archive('wrong/hongguo.js', self.template)
        with self.assertRaises(ValueError):
            manifest.verify_flutter_archive(path, source_path)

    def test_macos_staged_app_directory(self):
        directory = self.root / 'Example.app/Contents/Frameworks/App.framework/Resources/flutter_assets/assets/sources'
        directory.mkdir(parents=True)
        (directory / 'hongguo.js').write_bytes(self.configured)
        with self.assertRaises(ValueError):
            manifest.verify_flutter_directory(directory)
        self.source.write_bytes(self.template)
        (directory / 'hongguo.js').write_bytes(self.template)
        self.assertEqual(manifest.verify_flutter_directory(directory)['sha256'], manifest.digest(self.template))
        (directory / 'unexpected.js').write_bytes(b'synthetic')
        with self.assertRaises(ValueError):
            manifest.verify_flutter_directory(directory)

    def test_packaging_entrypoints_validate_final_android_and_windows_archives(self):
        tools = self.root / '.github/ci'
        tools.mkdir(parents=True)
        shutil.copy2(self.pin, tools / self.pin.name)
        for name in ['package_release.py', 'source_manifest.py', 'fetch_official_source.py', 'app_build.py']:
            shutil.copy2(Path(__file__).parent / name, tools / name)
        (self.root / 'pubspec.yaml').write_text('version: 1.0.0+1\n')
        bundle = self.root / 'build/windows/x64/runner/Release'
        for name in ['THLRedLook.exe', 'flutter_windows.dll', 'libffmpegkit.dll', 'libmpv-2.dll',
                     'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll',
                     'data/icudtl.dat', 'data/app.so',
                     'data/flutter_assets/assets/sources/hongguo.js']:
            path = bundle / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(self.template if name.endswith('hongguo.js') else b'synthetic')
        apk = self.root / 'build/app/outputs/flutter-apk/app-arm64-v8a-release.apk'
        apk.parent.mkdir(parents=True)
        with ZipFile(apk, 'w') as archive:
            for name in ['libflutter.so', 'libapp.so', 'libmpv.so', 'libffmpegkit.so']:
                archive.writestr('lib/arm64-v8a/' + name, b'synthetic')
            archive.writestr('assets/flutter_assets/assets/sources/hongguo.js', self.template)
        for platform in ['android', 'windows']:
            args = ['--abi', 'arm64-v8a'] if platform == 'android' else []
            command = [sys.executable, str(tools / 'package_release.py'), '--platform', platform, *args]
            result = subprocess.run(command, cwd=self.root, capture_output=True)
            self.assertEqual(result.returncode, 0, result.stderr.decode())
            self.assertIn(b'Packaged Flutter official source verified:', result.stdout)
            if platform == 'windows':
                win_zip = self.root / 'dist/windows/THLRedLook-1.0.0+1-windows-x64.zip'
                self.assertTrue(win_zip.is_file())
                with ZipFile(win_zip) as archive:
                    names = set(archive.namelist())
                    self.assertIn('THLRedLook/THLRedLook.exe', names)
                    self.assertIn('THLRedLook/vcruntime140_1.dll', names)
                    self.assertTrue(all(n.startswith('THLRedLook/') for n in names))
            self.source.write_bytes(self.configured)
            result = subprocess.run(command, cwd=self.root, capture_output=True)
            self.assertNotEqual(result.returncode, 0)
            self.source.write_bytes(self.template)

        (bundle / 'vcruntime140_1.dll').unlink()
        missing_dll = subprocess.run(
            [sys.executable, str(tools / 'package_release.py'), '--platform', 'windows'],
            cwd=self.root,
            capture_output=True,
        )
        self.assertNotEqual(missing_dll.returncode, 0)

    def test_inspect_ipa_supports_ios_and_tvos_bundles(self):
        ios_ipa = self.root / 'ios.ipa'
        with ZipFile(ios_ipa, 'w') as archive:
            archive.writestr(
                'Payload/Runner.app/Info.plist',
                plistlib.dumps({
                    'CFBundleIdentifier': 'com.never88gone.redlook',
                    'CFBundleSupportedPlatforms': ['iPhoneOS'],
                    'CFBundleVersion': '123456',
                    'CFBundleShortVersionString': '1.0.0',
                }),
            )
            archive.writestr(f'Payload/Runner.app/{manifest.FLUTTER_IPA_SOURCE}', self.template)

        data, meta_bytes, info = manifest.inspect_ipa(ios_ipa)
        self.assertIsNone(meta_bytes)
        self.assertEqual(info['CFBundleSupportedPlatforms'], ['iPhoneOS'])
        self.assertEqual(manifest.verify_flutter_source(data)['sha256'], manifest.digest(self.template))

        with patch.object(sys, 'argv', ['source_manifest.py', 'verify-ios', '--ipa', str(ios_ipa)]):
            manifest.main()
            self.source.write_bytes(self.configured)
            with self.assertRaises(ValueError):
                manifest.main()
            self.source.write_bytes(self.configured)

        tvos_ipa = self.root / 'tvos.ipa'
        tv_meta = json.dumps({'id': 'hongguo', 'sha256': manifest.digest(self.template)}).encode()
        with ZipFile(tvos_ipa, 'w') as archive:
            archive.writestr(
                'Payload/THLRedLook.app/Info.plist',
                plistlib.dumps({
                    'CFBundleIdentifier': 'com.never88gone.redlook',
                    'CFBundleSupportedPlatforms': ['AppleTVOS'],
                    'CFBundleVersion': '654321',
                    'CFBundleShortVersionString': '1.0.0',
                }),
            )
            archive.writestr('Payload/THLRedLook.app/hongguo.js', self.template)
            archive.writestr(f'Payload/THLRedLook.app/{manifest.MANIFEST}', tv_meta)

        with patch.object(sys, 'argv', ['source_manifest.py', 'verify-ios', '--ipa', str(tvos_ipa)]):
            with self.assertRaises(ValueError):
                manifest.main()
        tv_data, tv_manifest_bytes, tv_info = manifest.inspect_ipa(tvos_ipa)
        self.assertEqual(tv_info['CFBundleSupportedPlatforms'], ['AppleTVOS'])
        self.assertEqual(manifest.verify_bytes(tv_data, tv_manifest_bytes, self.template)['id'], 'hongguo')

    def test_verify_clean_appstore_enforces_no_builtin_source_and_compliance(self):
        clean_ipa = self.root / 'thlredhaw_clean.ipa'
        with ZipFile(clean_ipa, 'w') as archive:
            archive.writestr(
                'Payload/THLRedHaw.app/Info.plist',
                plistlib.dumps({
                    'CFBundleIdentifier': 'com.never88gone.thlredhaw',
                    'CFBundleSupportedPlatforms': ['AppleTVOS'],
                    'CFBundleVersion': '20261214180000',
                    'CFBundleShortVersionString': '1.0.1',
                }),
            )
            archive.writestr('Payload/THLRedHaw.app/PrivacyInfo.xcprivacy', b'<plist/>')
            archive.writestr('Payload/THLRedHaw.app/Assets.car', b'synthetic')

        info = manifest.verify_clean_appstore(ipa=clean_ipa)
        self.assertEqual(info['CFBundleShortVersionString'], '1.0.1')

        dirty_js_ipa = self.root / 'thlredhaw_dirty_js.ipa'
        with ZipFile(dirty_js_ipa, 'w') as archive:
            archive.writestr(
                'Payload/THLRedHaw.app/Info.plist',
                plistlib.dumps({
                    'CFBundleIdentifier': 'com.never88gone.thlredhaw',
                    'CFBundleSupportedPlatforms': ['AppleTVOS'],
                }),
            )
            archive.writestr('Payload/THLRedHaw.app/PrivacyInfo.xcprivacy', b'<plist/>')
            archive.writestr('Payload/THLRedHaw.app/Assets.car', b'synthetic')
            archive.writestr('Payload/THLRedHaw.app/hongguo.js', self.template)

        with self.assertRaises(ValueError):
            manifest.verify_clean_appstore(ipa=dirty_js_ipa)

        missing_privacy_bundle = self.root / 'THLRedHaw_no_privacy.app'
        missing_privacy_bundle.mkdir()
        (missing_privacy_bundle / 'Info.plist').write_bytes(plistlib.dumps({
            'CFBundleIdentifier': 'com.never88gone.thlredhaw',
            'CFBundleSupportedPlatforms': ['AppleTVOS'],
        }))
        with self.assertRaises(ValueError):
            manifest.verify_clean_appstore(bundle=missing_privacy_bundle)

        iphone_key_bundle = self.root / 'THLRedHaw_ios_key.app'
        iphone_key_bundle.mkdir()
        (iphone_key_bundle / 'Info.plist').write_bytes(plistlib.dumps({
            'CFBundleIdentifier': 'com.never88gone.thlredhaw',
            'CFBundleSupportedPlatforms': ['AppleTVOS'],
            'LSRequiresIPhoneOS': True,
        }))
        (iphone_key_bundle / 'PrivacyInfo.xcprivacy').write_bytes(b'<plist/>')
        with self.assertRaises(ValueError):
            manifest.verify_clean_appstore(bundle=iphone_key_bundle)

    def test_publish_testflight_supports_clean_thlredhaw_without_builtin_source(self):
        import publish_testflight

        clean_ipa = self.root / 'thlredhaw_pub.ipa'
        with ZipFile(clean_ipa, 'w') as archive:
            archive.writestr(
                'Payload/THLRedHaw.app/Info.plist',
                plistlib.dumps({
                    'CFBundleIdentifier': 'com.never88gone.thlredhaw',
                    'CFBundleSupportedPlatforms': ['AppleTVOS'],
                    'CFBundleVersion': '20261214192000',
                    'CFBundleShortVersionString': '1.0.0',
                }),
            )
            archive.writestr('Payload/THLRedHaw.app/PrivacyInfo.xcprivacy', b'<plist/>')
            archive.writestr('Payload/THLRedHaw.app/Assets.car', b'synthetic')

        info, platform, metadata = publish_testflight.validate_distribution_ipa(clean_ipa)
        self.assertEqual(platform, 'TV_OS')
        self.assertEqual(info['CFBundleIdentifier'], 'com.never88gone.thlredhaw')
        self.assertEqual(metadata, {'mode': 'clean_appstore', 'bundleId': 'com.never88gone.thlredhaw'})

        calls = []

        def fake_request(path, method='GET', body=None):
            calls.append((method, path, body))
            if path == '/builds/b1/betaBuildLocalizations':
                return {'data': []}
            if path == '/builds/b1/buildBetaDetail':
                return {'data': {'attributes': {'externalBuildState': 'IN_BETA_TESTING'}}}
            if path == '/betaGroups/g1/relationships/builds?limit=200':
                return {'data': [{'id': 'b1'}]}
            return {'data': {}}

        result = publish_testflight.distribute_build(
            fake_request,
            'b1',
            {'id': 'g1', 'attributes': {'name': '外部测试', 'publicLink': 'https://testflight.apple.com/join/gXR6FFtw'}},
            '20261214192000',
            '1.0.0',
            metadata,
            platform='TV_OS',
            notes='纯净版测试更新说明',
        )
        self.assertEqual(result['status'], 'published')
        posted_notes = next(body['data']['attributes']['whatsNew'] for m, p, body in calls if p == '/betaBuildLocalizations')
        self.assertEqual(posted_notes, '纯净版测试更新说明')

        wrong_bundle_ipa = self.root / 'unknown.ipa'
        with ZipFile(wrong_bundle_ipa, 'w') as archive:
            archive.writestr(
                'Payload/Other.app/Info.plist',
                plistlib.dumps({
                    'CFBundleIdentifier': 'com.example.other',
                    'CFBundleSupportedPlatforms': ['AppleTVOS'],
                }),
            )
        with self.assertRaises(ValueError):
            publish_testflight.validate_distribution_ipa(wrong_bundle_ipa)

    def test_publish_testflight_accepts_thlredhaw_with_builtin_official_source(self):
        import publish_testflight

        orig_source = manifest.SOURCE
        orig_pub_source = publish_testflight.SOURCE
        try:
            manifest.SOURCE = self.source
            publish_testflight.SOURCE = self.source
            builtin_ipa = self.root / 'thlredhaw_builtin.ipa'
            meta = json.dumps({'id': 'hongguo', 'sha256': manifest.digest(self.template)}).encode()
            with ZipFile(builtin_ipa, 'w') as archive:
                archive.writestr(
                    'Payload/THLRedHaw.app/Info.plist',
                    plistlib.dumps({
                        'CFBundleIdentifier': 'com.never88gone.thlredhaw',
                        'CFBundleSupportedPlatforms': ['AppleTVOS'],
                        'CFBundleVersion': '20261215091000',
                        'CFBundleShortVersionString': '1.0.0',
                    }),
                )
                archive.writestr('Payload/THLRedHaw.app/PrivacyInfo.xcprivacy', b'<plist/>')
                archive.writestr('Payload/THLRedHaw.app/hongguo.js', self.template)
                archive.writestr(f'Payload/THLRedHaw.app/{manifest.MANIFEST}', meta)

            info, platform, metadata = publish_testflight.validate_distribution_ipa(builtin_ipa)
            self.assertEqual(platform, 'TV_OS')
            self.assertEqual(info['CFBundleIdentifier'], 'com.never88gone.thlredhaw')
            self.assertEqual(metadata['sha256'], manifest.digest(self.template))
        finally:
            manifest.SOURCE = orig_source
            publish_testflight.SOURCE = orig_pub_source


if __name__ == '__main__':
    unittest.main()
