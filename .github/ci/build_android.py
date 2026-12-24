import argparse
import os
import platform
import shutil
import subprocess
import sys
import time
from pathlib import Path

from fetch_official_source import SOURCE, verify_pinned
from configure_native_signing import prepared_native_signing
from build_mirrors import china_mirror_environment, mirrored_pub_lockfile
from app_build import BuildVariant, add_variant_argument, sync_project_version, get_beijing_build_number

root = Path(__file__).resolve().parents[2]


def main():
    beijing_build = get_beijing_build_number()
    os.environ["TZ"] = "Asia/Shanghai"
    parser = argparse.ArgumentParser()
    parser.add_argument('--abi', action='append', choices=['arm64-v8a', 'armeabi-v7a', 'x86_64'])
    parser.add_argument('--cn-mirrors', action='store_true', help='使用 Flutter 中国镜像和阿里云 Maven 镜像')
    add_variant_argument(parser)
    options = parser.parse_args()
    variant = BuildVariant(options.all_sources)
    environment = os.environ.copy()
    environment['TZ'] = 'Asia/Shanghai'
    if platform.system() == 'Darwin':
        environment['LANG'] = 'en_US.UTF-8'
        environment['LC_ALL'] = 'en_US.UTF-8'
    flutter = shutil.which('flutter')
    if not flutter:
        raise SystemExit('请先将 Flutter SDK 的 bin 目录加入 PATH。')
    abi_args = [item for abi in options.abi or [] for item in ['--abi', abi]]
    verify_pinned(SOURCE.read_bytes())
    with (
        prepared_native_signing('flutter', root=root),
        china_mirror_environment(environment, options.cn_mirrors) as env,
        mirrored_pub_lockfile(root, env),
    ):
        sync_project_version(root, "1.0.0", build_number=beijing_build)
        if options.cn_mirrors:
            print('本次构建启用国内依赖镜像，保留官方 Maven 仓库备用。', flush=True)
        subprocess.run([flutter, 'pub', 'get'], cwd=root, env=env, check=True)
        build_args = [
            flutter,
            'build',
            'apk',
            '--release',
            '--split-per-abi',
            '--no-pub',
            '--android-skip-build-dependency-validation',
            '--build-name=1.0.0',
            f'--build-number={beijing_build}',
            *variant.flutter_arguments,
        ]
        if options.abi:
            targets = {'arm64-v8a': 'android-arm64', 'armeabi-v7a': 'android-arm', 'x86_64': 'android-x64'}
            build_args += ['--target-platform', ','.join(targets[abi] for abi in options.abi)]
        run_apk_build_with_retry(build_args, root, env)
        subprocess.run([sys.executable, str(root / '.github' / 'ci' / 'package_release.py'), '--platform', 'android', *abi_args, *variant.arguments],
                       cwd=root, env=env, check=True)


def run_apk_build_with_retry(build_args, cwd, env, max_attempts=3):
    for attempt in range(1, max_attempts + 1):
        try:
            subprocess.run(build_args, cwd=cwd, env=env, check=True)
            return
        except subprocess.CalledProcessError:
            if attempt >= max_attempts:
                raise
            wait_seconds = 15 * attempt
            print(f'Gradle 构建第 {attempt} 次失败，等待 {wait_seconds}s 后重试...', flush=True)
            time.sleep(wait_seconds)


if __name__ == '__main__':
    main()
