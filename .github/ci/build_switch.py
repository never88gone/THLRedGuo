from __future__ import annotations

import argparse
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / '.github' / 'ci'))

from configure_native_signing import prepared_native_signing
from fetch_official_source import verify_pinned

SWITCH_DIR = ROOT / 'switch'
ROMFS_SOURCES_DIR = SWITCH_DIR / 'romfs' / 'js' / 'sources'
TARGET_SOURCE = ROMFS_SOURCES_DIR / 'hongguo.js'


def locate_unsigned_source(explicit_path: Path | None) -> Path:
    candidates = []
    if explicit_path is not None:
        candidates.append(explicit_path)
    candidates.extend([
        ROOT / 'assets' / 'sources' / 'hongguo.js',
        ROOT.parent / 'thlredguojs' / 'sources' / 'hongguo.js',
    ])
    for path in candidates:
        if path.is_file():
            data = path.read_bytes()
            verify_pinned(data)
            return path
    raise FileNotFoundError('未找到通过 SHA-256 校验的无密钥 hongguo.js 模板')


def copy_source_temporarily(source_path: Path) -> None:
    ROMFS_SOURCES_DIR.mkdir(parents=True, exist_ok=True)
    shutil.copy2(source_path, TARGET_SOURCE)
    print(f'[INFO] 已临时放置官方模板至 {TARGET_SOURCE.relative_to(ROOT)}', flush=True)


def cleanup_temporary_source() -> None:
    TARGET_SOURCE.unlink(missing_ok=True)
    if ROMFS_SOURCES_DIR.is_dir() and not any(ROMFS_SOURCES_DIR.iterdir()):
        ROMFS_SOURCES_DIR.rmdir()
    for build_name in ('build-switch', 'build-desktop'):
        copied = SWITCH_DIR / build_name / 'resources' / 'js' / 'sources' / 'hongguo.js'
        copied.unlink(missing_ok=True)


def build_desktop() -> None:
    cmd = [
        'cmake', '-S', str(SWITCH_DIR), '-B', str(SWITCH_DIR / 'build-desktop'), '-G', 'Ninja',
        '-DPLATFORM_SWITCH=OFF', '-DPLATFORM_DESKTOP=ON',
        '-DUSE_BOREALIS=ON', '-DUSE_QUICKJS=ON',
        '-DUSE_SYSTEM_CURL=ON', '-DUSE_SYSTEM_MPV=ON',
        '-DUSE_MBEDTLS=ON', '-DUSE_SYSTEM_GLFW=OFF',
        '-DCMAKE_PREFIX_PATH=/opt/homebrew;/opt/homebrew/opt/mbedtls@3;/opt/homebrew/opt/mpv',
        '-DCMAKE_BUILD_TYPE=Release',
    ]
    subprocess.run(cmd, check=True)
    subprocess.run(['cmake', '--build', str(SWITCH_DIR / 'build-desktop'), '-j'], check=True)


def build_switch_nro(in_docker: bool) -> None:
    inner = (
        'cmake -B build-switch -G Ninja '
        '-DCMAKE_TOOLCHAIN_FILE="$DEVKITPRO/cmake/Switch.cmake" '
        '-DPLATFORM_SWITCH=ON -DPLATFORM_DESKTOP=OFF '
        '-DUSE_BOREALIS=ON -DUSE_QUICKJS=ON '
        '-DUSE_SYSTEM_CURL=ON -DUSE_SYSTEM_MPV=ON -DUSE_MBEDTLS=ON '
        '-DCMAKE_BUILD_TYPE=Release && '
        'cmake --build build-switch -j$(nproc) && '
        'mkdir -p ../dist/switch && '
        'cp build-switch/THLRedLookSwitch.nro ../dist/switch/THLRedLook-1.0.0-switch.nro'
    )
    if in_docker:
        subprocess.run([
            'docker', 'run', '--rm',
            '-v', f'{ROOT}:/workspace',
            '-w', '/workspace/switch',
            'devkitpro/devkita64:latest',
            'bash', '-lc', inner,
        ], check=True)
    else:
        subprocess.run(['bash', '-lc', inner], cwd=SWITCH_DIR, check=True)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument('--target', choices=['switch', 'desktop', 'both'], default='switch')
    parser.add_argument('--source', type=Path)
    parser.add_argument('--docker', action='store_true')
    parser.add_argument('--require-signing', action='store_true')
    parser.add_argument('--keep-built-source', action='store_true')
    args = parser.parse_args()

    source_path = locate_unsigned_source(args.source)
    try:
        copy_source_temporarily(source_path)
        with prepared_native_signing('switch', root=ROOT, require=args.require_signing):
            if args.target in ('desktop', 'both'):
                build_desktop()
            if args.target in ('switch', 'both'):
                build_switch_nro(in_docker=args.docker)
    finally:
        if not args.keep_built_source:
            cleanup_temporary_source()


if __name__ == '__main__':
    main()
