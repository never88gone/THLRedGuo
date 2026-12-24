#!/usr/bin/env python3
"""运行糖葫芦 Haw 本地调试命令，使用打包时的 JS 校验和 Flutter 构建选项。"""

import argparse
import hashlib
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CI_DIR = ROOT / '.github' / 'ci'


def flutter_command(command, variant):
    start = 1 if command[0] == 'fvm' else 0
    if len(command) <= start + 1 or Path(command[start]).stem != 'flutter':
        return command
    if command[start + 1] not in ('run', 'test', 'drive', 'build'):
        return command
    if any(arg.startswith(('ALL_SOURCES=', '--dart-define=ALL_SOURCES=')) for arg in command):
        return command
    split = command.index('--') if '--' in command else len(command)
    return [*command[:split], *variant.flutter_arguments, *command[split:]]


def main(argv=None):
    parser = argparse.ArgumentParser(
        description=__doc__,
        epilog='示例  python3 tool/local_debug.py flutter run -d <设备编号>',
    )
    parser.add_argument('--check', action='store_true', help='只校验本地数据源模板')
    parser.add_argument('--all-sources', action='store_true', help='使用打包工具定义的全部源构建选项')
    parser.add_argument('command', nargs=argparse.REMAINDER, help='要运行的命令和参数')
    args = parser.parse_args(argv)
    command = args.command
    if command[:1] == ['--']:
        command = command[1:]
    if args.check and command:
        parser.error('--check 不执行其他命令')
    if not args.check and not command:
        parser.error('请指定调试命令或使用 --check')

    sys.path.insert(0, str(CI_DIR))
    try:
        from app_build import BuildVariant
        from fetch_official_source import SOURCE, verify_pinned
    except ImportError as error:
        parser.exit(1, f'打包工具加载失败，请检查 .github/ci 下的依赖（{error.name}）。\n')
    finally:
        sys.path.pop(0)

    try:
        data = SOURCE.read_bytes()
        verify_pinned(data)
    except FileNotFoundError as error:
        parser.exit(1, f'缺少文件 {Path(error.filename).name}，请检查当前版本的数据源和校验文件。\n')
    except (OSError, ValueError):
        parser.exit(1, '数据源读取或校验失败，未启动调试命令。\n')

    print(f'内置数据源校验通过  SHA256 {hashlib.sha256(data).hexdigest()[:12]}', flush=True)
    print('本地调试未加载红果签名配置。', flush=True)
    if args.check:
        return 0
    env = os.environ.copy()
    env.pop('HONGGUO_SIGNING_CONFIG', None)
    command = flutter_command(command, BuildVariant(args.all_sources))
    try:
        result = subprocess.run(command, cwd=ROOT, env=env)
    except KeyboardInterrupt:
        return 130
    except FileNotFoundError:
        parser.exit(127, '未找到调试命令，请检查本地工具路径。\n')
    except OSError:
        parser.exit(126, '无法执行调试命令，请检查文件权限。\n')
    return result.returncode if result.returncode >= 0 else 128 - result.returncode


if __name__ == '__main__':
    sys.exit(main())
