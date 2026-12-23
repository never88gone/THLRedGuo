import argparse
import hashlib
import os
import re
import shutil
import zipfile
from pathlib import Path

from app_build import BuildVariant, add_variant_argument
from source_manifest import verify_flutter_archive, verify_flutter_directory

root = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser()
parser.add_argument('--platform', choices=['android', 'windows'], required=True)
parser.add_argument('--abi', action='append', choices=['arm64-v8a', 'armeabi-v7a', 'x86_64'])
add_variant_argument(parser)
options = parser.parse_args()
variant = BuildVariant(options.all_sources)
match = re.search(r'^version:\s*([\w.+-]+)\s*$', (root / 'pubspec.yaml').read_text(encoding='utf-8'), re.MULTILINE)
if not match:
    raise SystemExit('pubspec.yaml 缺少合法版本号。')
version = match.group(1)
output = root / 'dist' / options.platform
output.mkdir(parents=True, exist_ok=True)
artifacts = []

if options.platform == 'android':
    for abi in options.abi or ['arm64-v8a', 'armeabi-v7a', 'x86_64']:
        source = root / 'build' / 'app' / 'outputs' / 'flutter-apk' / f'app-{abi}-release.apk'
        if not source.is_file():
            raise SystemExit('缺少 APK：' + str(source))
        with zipfile.ZipFile(source) as archive:
            names = set(archive.namelist())
            required = [f'lib/{abi}/{library}' for library in
                        ['libflutter.so', 'libapp.so', 'libmpv.so', 'libffmpegkit.so']]
            missing = set(required) - names
            if missing:
                raise SystemExit('APK 缺少原生库：' + ', '.join(sorted(missing)))
        target = output / f'{variant.slug}-{version}-{abi}.apk'
        shutil.copy2(source, target)
        verify_flutter_archive(target, 'assets/flutter_assets/assets/sources/hongguo.js')
        artifacts.append(target)
else:
    candidates = [
        root / 'build' / 'windows' / 'x64' / 'runner' / 'Release',
        root / 'build' / 'windows' / 'runner' / 'Release',
    ]
    bundle = next((c for c in candidates if c.is_dir()), candidates[0])

    if os.name == 'nt' and bundle.is_dir():
        system_dir = Path(os.environ.get('WINDIR', 'C:\\Windows')) / 'System32'
        for dll in ['msvcp140.dll', 'msvcp140_1.dll', 'msvcp140_2.dll',
                    'vcruntime140.dll', 'vcruntime140_1.dll', 'concrt140.dll']:
            target_dll = bundle / dll
            if not target_dll.exists():
                src = system_dir / dll
                if src.is_file():
                    try:
                        shutil.copy2(src, target_dll)
                    except Exception:
                        pass

    exe_name = f'{variant.slug}.exe'
    actual_exe = None
    for candidate in [exe_name, 'THLRedLook.exe', 'zhenguojian.exe', 'hongguojian.exe']:
        if (bundle / candidate).is_file():
            actual_exe = candidate
            break
    if not actual_exe:
        raise SystemExit(f'Windows 绿色包缺少可执行文件：{exe_name}')

    required = ['flutter_windows.dll', 'libffmpegkit.dll', 'libmpv-2.dll',
                'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll',
                'data/icudtl.dat', 'data/app.so']
    missing = [name for name in required if not (bundle / name).is_file()]
    if missing:
        raise SystemExit('Windows 绿色包缺少文件：' + ', '.join(missing))

    verify_flutter_directory(bundle / 'data/flutter_assets/assets/sources')
    package_root = variant.slug
    target = output / f'{variant.slug}-{version}-windows-x64.zip'
    with zipfile.ZipFile(target, 'w', zipfile.ZIP_DEFLATED) as archive:
        for source in sorted(bundle.rglob('*')):
            if source.is_file():
                relative = source.relative_to(bundle).as_posix()
                if relative in ('zhenguojian.exe', 'THLRedLook.exe', 'hongguojian.exe'):
                    relative = variant.slug + '.exe'
                archive.write(source, f'{package_root}/{relative}')
    verify_flutter_archive(target, f'{package_root}/data/flutter_assets/assets/sources/hongguo.js', template_only=True)
    artifacts.append(target)

checksums = []
for artifact in sorted(output.glob(f'*-{version}-*')):
    digest = hashlib.sha256()
    with artifact.open('rb') as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b''):
            digest.update(chunk)
    checksums.append(f'{digest.hexdigest()}  {artifact.name}')
    print(artifact)
(output / 'SHA256SUMS.txt').write_text('\n'.join(checksums) + '\n', encoding='ascii')
