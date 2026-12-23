import argparse
import hashlib
import json
import os
import plistlib
import re
import subprocess
from pathlib import Path
from zipfile import ZipFile

from prepare_official_source import TOKENS, is_ci, parse_configuration

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'assets/sources/hongguo.js'
MANIFEST = 'hongguo-source.json'
FLUTTER_IPA_SOURCE = 'Frameworks/App.framework/flutter_assets/assets/sources/hongguo.js'


def digest(data):
    return hashlib.sha256(data).hexdigest()


def git_value(*arguments):
    result = subprocess.run(['git', *arguments], cwd=ROOT, capture_output=True, text=True)
    return result.stdout.strip() if result.returncode == 0 else ''


def write_bundle(bundle):
    data = SOURCE.read_bytes()
    if len(data) < 1000 or not re.search(rb'id:\s*"hongguo"', data[:2000]):
        raise ValueError('Official source is missing or invalid')
    version = re.search(rb'version:\s*"([^"]+)"', data[:2000])
    metadata = {
        'id': 'hongguo', 'sha256': digest(data),
        'sourceVersion': version.group(1).decode() if version else '',
        'sourceCommit': git_value('log', '-1', '--format=%h', '--', '.github/ci/official-source.sha256'),
        'appCommit': os.environ.get('GITHUB_SHA') or git_value('rev-parse', 'HEAD'),
    }
    bundle.mkdir(parents=True, exist_ok=True)
    (bundle / 'hongguo.js').write_bytes(data)
    (bundle / MANIFEST).write_text(json.dumps(metadata, ensure_ascii=False, indent=2) + '\n')
    verify_bytes(data, (bundle / MANIFEST).read_bytes(), data)
    print('Official source bundled:', metadata['sha256'], 'commit:', metadata['sourceCommit'])
    return metadata


def verify_bytes(data, manifest, expected):
    metadata = json.loads(manifest)
    if data != expected or metadata.get('id') != 'hongguo' or metadata.get('sha256') != digest(data):
        raise ValueError('Packaged official source does not match repository or manifest')
    return metadata


def verify_flutter_source(data, expected=None, *, template_only=False):
    expected = SOURCE.read_bytes() if expected is None else expected
    if data != expected:
        raise ValueError('Packaged Flutter source does not match the prepared official source')
    configurations = re.findall(
        rb'const builtInConfiguration=\{id:"([^"\r\n]*)",material:"([^"\r\n]*)"\};',
        data,
    )
    if len(configurations) != 1:
        raise ValueError('Packaged Flutter source configuration is missing or invalid')
    values = dict(zip(TOKENS, (value.decode('ascii') for value in configurations[0])))
    if template_only:
        if values != TOKENS or any(data.count(token.encode()) != 1 for token in TOKENS.values()):
            raise ValueError('Desktop packages require an unsigned source template')
    elif any(token.encode() in data for token in TOKENS.values()):
        if not (is_ci() and os.environ.get('GITHUB_EVENT_NAME') == 'pull_request' and values == TOKENS):
            raise ValueError('Packaged Flutter source still contains signing placeholders')
    else:
        parse_configuration(json.dumps(values))
    version = re.search(rb'version:\s*"([^"]+)"', data[:2000])
    if len(data) < 1000 or not re.search(rb'id:\s*"hongguo"', data[:2000]) or not version:
        raise ValueError('Packaged Flutter official source metadata is invalid')
    metadata = {'sourceVersion': version.group(1).decode(), 'sha256': digest(data)}
    print('Packaged Flutter official source verified:', metadata['sourceVersion'], metadata['sha256'])
    return metadata


def verify_flutter_archive(path, source_path, *, template_only=False):
    prefix = source_path.rsplit('/', 1)[0] + '/'
    with ZipFile(path) as archive:
        scripts = [name for name in archive.namelist() if name.startswith(prefix) and name.endswith('.js')]
        if scripts != [source_path]:
            raise ValueError('Flutter package must contain only the official source script')
        return verify_flutter_source(archive.read(source_path), template_only=template_only)


def verify_flutter_directory(directory):
    scripts = sorted(path.relative_to(directory).as_posix() for path in directory.rglob('*.js') if path.is_file())
    if scripts != ['hongguo.js']:
        raise ValueError('Flutter bundle must contain only the official source script')
    return verify_flutter_source((directory / 'hongguo.js').read_bytes(), template_only=True)


def inspect_ipa(path, require_manifest=True):
    with ZipFile(path) as archive:
        infos = [n for n in archive.namelist() if re.fullmatch(r'Payload/[^/]+\.app/Info.plist', n)]
        if len(infos) != 1:
            raise ValueError('IPA must contain exactly one app')
        prefix = infos[0].rsplit('/', 1)[0] + '/'
        info = plistlib.loads(archive.read(infos[0]))
        if info.get('CFBundleSupportedPlatforms') == ['iPhoneOS']:
            data = archive.read(prefix + FLUTTER_IPA_SOURCE)
            manifest = None
        else:
            data = archive.read(prefix + 'hongguo.js')
            manifest = archive.read(prefix + MANIFEST) if require_manifest else None
        return data, manifest, info


def _validate_clean_appstore_metadata(info, files, expected_bundle_id, allowed_platforms=('AppleTVOS',)):
    platforms = info.get('CFBundleSupportedPlatforms') or []
    if len(platforms) != 1 or platforms[0] not in allowed_platforms:
        raise ValueError(f'App Store clean check requires platform in {allowed_platforms}, got {platforms}')
    if info.get('CFBundleIdentifier') != expected_bundle_id:
        raise ValueError(
            f'App Store bundle identifier mismatch: expected {expected_bundle_id}, got {info.get("CFBundleIdentifier")}'
        )
    if 'LSRequiresIPhoneOS' in info:
        raise ValueError('tvOS App Store Info.plist must not declare LSRequiresIPhoneOS')
    forbidden = [
        name for name in files
        if name.lower().endswith('.js') or Path(name).name == MANIFEST
    ]
    if forbidden:
        raise ValueError(f'App Store package must not bundle any JS source or manifest: {forbidden}')
    basenames = {Path(name).name for name in files}
    if 'PrivacyInfo.xcprivacy' not in basenames:
        raise ValueError('App Store package must include PrivacyInfo.xcprivacy')


def verify_clean_appstore(bundle=None, ipa=None, expected_bundle_id='com.never88gone.thlredhaw'):
    if ipa:
        with ZipFile(ipa) as archive:
            infos = [n for n in archive.namelist() if re.fullmatch(r'Payload/[^/]+\.app/Info\.plist', n)]
            if len(infos) != 1:
                raise ValueError('IPA must contain exactly one app')
            prefix = infos[0].rsplit('/', 1)[0] + '/'
            info = plistlib.loads(archive.read(infos[0]))
            app_files = [n[len(prefix):] for n in archive.namelist() if n.startswith(prefix) and not n.endswith('/')]
            _validate_clean_appstore_metadata(info, app_files, expected_bundle_id, allowed_platforms=('AppleTVOS',))
            if 'Assets.car' not in {Path(name).name for name in app_files}:
                raise ValueError('App Store IPA must contain compiled Assets.car')
            return info
    if bundle:
        bundle_path = Path(bundle)
        info_path = bundle_path / 'Info.plist'
        if not info_path.is_file():
            raise ValueError(f'Missing Info.plist in bundle: {bundle_path}')
        info = plistlib.loads(info_path.read_bytes())
        app_files = [
            path.relative_to(bundle_path).as_posix()
            for path in bundle_path.rglob('*')
            if path.is_file()
        ]
        _validate_clean_appstore_metadata(
            info,
            app_files,
            expected_bundle_id,
            allowed_platforms=('AppleTVOS', 'AppleTVSimulator'),
        )
        return info
    raise ValueError('verify-clean requires --bundle or --ipa')


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=['write', 'verify', 'verify-ios', 'verify-clean'])
    parser.add_argument('--bundle', type=Path)
    parser.add_argument('--ipa', type=Path)
    parser.add_argument('--bundle-id', default=None)
    args = parser.parse_args()
    if args.action == 'write':
        if not args.bundle:
            parser.error('write requires --bundle')
        write_bundle(args.bundle)
        return
    if args.action == 'verify-clean':
        if not args.bundle and not args.ipa:
            parser.error('verify-clean requires --bundle or --ipa')
        expected_id = args.bundle_id or 'com.never88gone.thlredhaw'
        info = verify_clean_appstore(bundle=args.bundle, ipa=args.ipa, expected_bundle_id=expected_id)
        print('Clean App Store package verified:', info.get('CFBundleIdentifier'), info.get('CFBundleShortVersionString'))
        return
    if args.action == 'verify-ios':
        if not args.ipa:
            parser.error('verify-ios requires --ipa')
        data, _, info = inspect_ipa(args.ipa)
        if info.get('CFBundleSupportedPlatforms') != ['iPhoneOS']:
            raise ValueError('Expected an iOS application')
        verify_flutter_source(data)
        return
    if args.ipa:
        data, manifest, info = inspect_ipa(args.ipa)
        allowed_ids = {args.bundle_id} if args.bundle_id else {'com.never88gone.redlook', 'com.never88gone.thlredhaw'}
        if info.get('CFBundleIdentifier') not in allowed_ids or info.get('CFBundleSupportedPlatforms') != ['AppleTVOS']:
            raise ValueError('IPA is not the intended tvOS app')
    elif args.bundle:
        data, manifest = (args.bundle / 'hongguo.js').read_bytes(), (args.bundle / MANIFEST).read_bytes()
    else:
        parser.error('verify requires --bundle or --ipa')
    metadata = verify_bytes(data, manifest, SOURCE.read_bytes())
    print('Official source verified:', metadata['sha256'])


if __name__ == '__main__':
    main()
