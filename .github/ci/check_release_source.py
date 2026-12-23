import argparse
from io import BytesIO
from pathlib import Path
from zipfile import ZipFile

from fetch_official_source import PIN, check_template, harmony_module


def verify_package(path, checksum):
    with ZipFile(path) as archive:
        scripts = [item for item in archive.infolist() if item.filename.lower().rsplit('/', 1)[-1] == 'hongguo.js']
        modules = [item for item in archive.infolist() if item.filename.lower().endswith('.hap')]
        if str(path).lower().endswith('.app'):
            if scripts or len(modules) != 1:
                raise ValueError('Expected exactly one embedded HarmonyOS application module')
            return verify_package(BytesIO(archive.read(modules[0])), checksum)
        if len(scripts) != 1:
            raise ValueError('Expected exactly one packaged official template')
        check_template(archive.read(scripts[0]), checksum)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('platform', choices=['android', 'ios', 'tvos', 'harmonyos'])
    platform = parser.parse_args().platform
    folder = Path('dist') / platform
    checksum = PIN.read_text(encoding='ascii').strip()
    if platform == 'harmonyos':
        root = Path('harmonyos/entry/src/main')
        raw = (root / 'resources/rawfile/sources/hongguo.js').read_bytes()
        check_template(raw, checksum)
        ets = (root / 'ets/core/js/sources/hongguo.js').read_bytes()
        if ets != harmony_module(raw):
            raise SystemExit('Unexpected HarmonyOS source')
    extensions = {'android': ('.apk',), 'ios': ('.ipa', '.zip'),
                  'tvos': ('.ipa', '.zip'), 'harmonyos': ('.hap', '.app')}[platform]
    packages = [path for path in folder.glob('*') if path.suffix.lower() in extensions]
    if platform in ('ios', 'tvos') and not any(p.suffix.lower() == '.ipa' for p in packages):
        raise SystemExit('No IPA to verify')
    if not packages:
        raise SystemExit('No installable package to verify')
    for package in packages:
        verify_package(package, checksum)
    print('Verified unsigned release templates:', len(packages))


if __name__ == '__main__':
    main()
