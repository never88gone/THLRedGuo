import argparse
from pathlib import Path
from zipfile import ZipFile

from fetch_official_source import PIN, check_template


def verify_package(path, checksum):
    with ZipFile(path) as archive:
        scripts = [item for item in archive.infolist() if item.filename.rsplit('/', 1)[-1] == 'hongguo.js']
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
        expected = raw if b'export default spider;' in raw else raw.rstrip() + b'\n\nexport { spider };\nexport default spider;\n'
        if ets != expected:
            raise SystemExit('Unexpected HarmonyOS source')
        return
    extension = '*.apk' if platform == 'android' else '*.ipa'
    packages = list(folder.glob(extension))
    if not packages:
        raise SystemExit('No installable package to verify')
    for package in packages:
        verify_package(package, checksum)
    print('Verified unsigned release templates:', len(packages))


if __name__ == '__main__':
    main()
