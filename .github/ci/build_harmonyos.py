from __future__ import annotations

import argparse
import base64
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import traceback
from datetime import datetime, timedelta, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / '.github' / 'ci'))

from app_build import BuildVariant, add_variant_argument, get_beijing_build_number
from fetch_official_source import harmony_module, verify_pinned
from configure_native_signing import prepared_native_signing


def get_app_bundle_name(root: Path, override_bundle_id: str = '') -> str:
    app_json_path = root / 'harmonyos' / 'AppScope' / 'app.json5'
    text = app_json_path.read_text(encoding='utf-8')
    if override_bundle_id:
        updated = re.sub(r'"bundleName":\s*"[^"]*"', f'"bundleName": "{override_bundle_id}"', text)
        app_json_path.write_text(updated, encoding='utf-8')
        return override_bundle_id
    m = re.search(r'"bundleName":\s*"([^"]+)"', text)
    return m.group(1) if m else 'com.never88gone.redlook'


def sync_harmonyos_version(root: Path, base_version: str = "1.0.0", build_num: str = None) -> str:
    if not build_num:
        build_num = get_beijing_build_number()
    app_json_path = root / 'harmonyos' / 'AppScope' / 'app.json5'
    if app_json_path.exists():
        text = app_json_path.read_text(encoding='utf-8')
        text = re.sub(r'"versionCode":\s*\d+', f'"versionCode": {build_num}', text)
        text = re.sub(r'"versionName":\s*"[^"]*"', f'"versionName": "{base_version}"', text)
        app_json_path.write_text(text, encoding='utf-8')
        print(f"[INFO] 注入 HarmonyOS app.json5 版本信息: versionName={base_version}, versionCode={build_num}", flush=True)

    constants_path = root / 'harmonyos' / 'entry' / 'src' / 'main' / 'ets' / 'common' / 'Constants.ets'
    if constants_path.exists():
        text = constants_path.read_text(encoding='utf-8')
        text = re.sub(r"APP_VERSION:\s*string\s*=\s*'[^']*'", f"APP_VERSION: string = '{base_version}'", text)
        text = re.sub(r"APP_BUILD_NUMBER:\s*string\s*=\s*'[^']*'", f"APP_BUILD_NUMBER: string = '{build_num}'", text)
        constants_path.write_text(text, encoding='utf-8')

    return build_num


def sync_release_notes(root: Path):
    src_release = root / 'release.md'
    dest_release = root / 'harmonyos' / 'entry' / 'src' / 'main' / 'resources' / 'rawfile' / 'release.md'
    if src_release.is_file():
        dest_release.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src_release, dest_release)
        print("[INFO] 已同步 release.md 至 HarmonyOS rawfile 目录", flush=True)


def sync_official_js(root: Path):
    source_template = root / 'assets' / 'sources' / 'hongguo.js'
    target_rawfile = root / 'harmonyos' / 'entry' / 'src' / 'main' / 'resources' / 'rawfile' / 'sources' / 'hongguo.js'
    target_ets = root / 'harmonyos' / 'entry' / 'src' / 'main' / 'ets' / 'core' / 'js' / 'sources' / 'hongguo.js'

    data = source_template.read_bytes()
    verify_pinned(data)
    target_rawfile.parent.mkdir(parents=True, exist_ok=True)
    target_rawfile.write_bytes(data)
    target_ets.parent.mkdir(parents=True, exist_ok=True)
    target_ets.write_bytes(harmony_module(data))
    print("[INFO] 已同步 hongguo.js 至 rawfile 与 ets 目录", flush=True)


def profile_matches_bundle(profile_path: Path, bundle_name: str) -> bool:
    if not profile_path.is_file():
        return False
    raw = profile_path.read_bytes()
    return f'"bundle-name":"{bundle_name}"'.encode('utf-8') in raw or f'"bundle-name": "{bundle_name}"'.encode('utf-8') in raw


def _decode_b64_to_file(b64_text: str, dest: Path) -> Path:
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_bytes(base64.b64decode(b64_text.strip()))
    return dest


def _load_env_signing(harmony_dir: Path) -> dict | None:
    raw_json = os.environ.get('HARMONYOS_SIGNING_CONFIG', '').strip()
    if raw_json:
        cfg = json.loads(raw_json)
    else:
        keystore_b64 = os.environ.get('HARMONYOS_KEYSTORE_BASE64', '').strip()
        cert_b64 = os.environ.get('HARMONYOS_CERT_BASE64', '').strip()
        profile_b64 = os.environ.get('HARMONYOS_PROFILE_BASE64', '').strip()
        if not (keystore_b64 and cert_b64 and profile_b64):
            return None
        cfg = {
            'storeFileBase64': keystore_b64,
            'storePassword': os.environ.get('HARMONYOS_KEYSTORE_PASSWORD', '').strip(),
            'keyAlias': os.environ.get('HARMONYOS_KEY_ALIAS', '').strip(),
            'keyPassword': os.environ.get('HARMONYOS_KEY_PASSWORD', '').strip(),
            'certBase64': cert_b64,
            'profileBase64': profile_b64,
            'signAlg': os.environ.get('HARMONYOS_SIGN_ALG', 'SHA256withECDSA').strip() or 'SHA256withECDSA',
        }

    mat_dir = harmony_dir / 'material'
    store_rel = 'material/ci_signing.p12'
    cert_rel = 'material/ci_signing.cer'
    prof_rel = 'material/ci_signing.p7b'

    if cfg.get('storeFileBase64'):
        _decode_b64_to_file(cfg['storeFileBase64'], harmony_dir / store_rel)
    if cfg.get('certBase64'):
        _decode_b64_to_file(cfg['certBase64'], harmony_dir / cert_rel)
    if cfg.get('profileBase64'):
        _decode_b64_to_file(cfg['profileBase64'], harmony_dir / prof_rel)

    return {
        'storeFile': store_rel,
        'storePassword': cfg.get('storePassword', ''),
        'keyAlias': cfg.get('keyAlias', ''),
        'keyPassword': cfg.get('keyPassword', ''),
        'signAlg': cfg.get('signAlg', 'SHA256withECDSA'),
        'profile': prof_rel,
        'certpath': cert_rel,
    }


def _find_matching_local_profile(harmony_dir: Path, bundle_name: str, current_profile: str) -> str | None:
    if current_profile:
        candidate = harmony_dir / current_profile
        if profile_matches_bundle(candidate, bundle_name):
            return current_profile
    for search_dir in (harmony_dir, harmony_dir / 'material'):
        if not search_dir.is_dir():
            continue
        for p7b in sorted(search_dir.glob('*.p7b')):
            if profile_matches_bundle(p7b, bundle_name):
                return p7b.relative_to(harmony_dir).as_posix()
    return None


def prepare_build_profile(harmony_dir: Path, bundle_name: str, require_signed_app: bool) -> tuple[str | None, bool]:
    """
    Prepare build-profile.json5 for the current build.
    Returns (original_profile_text_if_modified, is_signed).
    """
    profile_path = harmony_dir / 'build-profile.json5'
    if not profile_path.is_file():
        return None, False

    original_text = profile_path.read_text(encoding='utf-8')
    env_material = _load_env_signing(harmony_dir)
    if env_material:
        prof_file = harmony_dir / env_material['profile']
        if not profile_matches_bundle(prof_file, bundle_name):
            raise SystemExit(
                f"错误：环境变量注入的 .p7b Profile 未包含目标包名 {bundle_name}，请核对 HARMONYOS_PROFILE_BASE64！"
            )
        profile_obj = json.loads(original_text)
        profile_obj['app']['signingConfigs'] = [
            {
                'name': 'default',
                'type': 'HarmonyOS',
                'material': env_material,
            },
            {
                'name': 'release',
                'type': 'HarmonyOS',
                'material': env_material,
            },
        ]
        profile_path.write_text(json.dumps(profile_obj, indent=2, ensure_ascii=False) + '\n', encoding='utf-8')
        print(f"[INFO] 已从环境变量注入 {bundle_name} 发布签名配置", flush=True)
        return original_text, True

    try:
        profile_obj = json.loads(original_text)
        configs = profile_obj.get('app', {}).get('signingConfigs', [])
        pref_name = 'release' if require_signed_app else 'default'
        ordered = sorted(configs, key=lambda c: 0 if c.get('name') == pref_name else 1)
        for cfg in ordered:
            mat = cfg.get('material', {})
            store_rel = mat.get('storeFile', 'thl.p12')
            prof_rel = mat.get('profile', '')
            cert_rel = mat.get('certpath', '')
            store_exists = (harmony_dir / store_rel).is_file()
            cert_exists = (harmony_dir / cert_rel).is_file()
            matched_prof = _find_matching_local_profile(harmony_dir, bundle_name, prof_rel) if store_exists else None
            if store_exists and cert_exists and matched_prof:
                changed = False
                if matched_prof != prof_rel:
                    mat['profile'] = matched_prof
                    changed = True
                for other_cfg in configs:
                    if other_cfg is cfg:
                        continue
                    other_mat = other_cfg.get('material', {})
                    other_prof = other_mat.get('profile', '')
                    if not (other_prof and profile_matches_bundle(harmony_dir / other_prof, bundle_name)):
                        other_cfg['material'] = dict(mat)
                        changed = True
                if changed:
                    profile_path.write_text(json.dumps(profile_obj, indent=2, ensure_ascii=False) + '\n', encoding='utf-8')
                    print(f"[INFO] 自动匹配到本地签名 Profile: {matched_prof} ({bundle_name})", flush=True)
                    return original_text, True
                return None, True
    except Exception:
        pass

    if require_signed_app:
        raise SystemExit(
            f"错误：构建 AGC 发布包 (.app) 需要匹配包名 {bundle_name} 的签名证书与 Profile。\n"
            "请在 GitHub Secrets 配置 HARMONYOS_KEYSTORE_BASE64 / HARMONYOS_KEYSTORE_PASSWORD / HARMONYOS_KEY_ALIAS / HARMONYOS_KEY_PASSWORD / HARMONYOS_CERT_BASE64 / HARMONYOS_PROFILE_BASE64，\n"
            "或在本地 harmonyos/ 目录放置对应的 release/debug .p7b 与 .cer/.p12 文件。"
        )

    print(f"[WARN] 未检测到匹配 {bundle_name} 的签名 Profile/证书，自动调整 build-profile.json5 为免签名模式完成构建", flush=True)
    cleaned_profile = re.sub(r'"signingConfig":\s*"[^"]*",?\s*', '', original_text)
    profile_path.write_text(cleaned_profile, encoding='utf-8')
    return original_text, False


def find_hvigor_command(harmony_dir: Path):
    which_hvigorw = shutil.which('hvigorw')
    if which_hvigorw:
        return [which_hvigorw]

    which_hvigor = shutil.which('hvigor')
    if which_hvigor:
        return [which_hvigor]

    if os.name == 'nt':
        deveco_node = Path(r"D:\Program Files\Huawei\DevEco Studio\tools\node\node.exe")
        deveco_hvigorw = Path(r"D:\Program Files\Huawei\DevEco Studio\tools\hvigor\bin\hvigorw.js")
        if deveco_node.is_file() and deveco_hvigorw.is_file():
            return [str(deveco_node), str(deveco_hvigorw)]

    if os.name != 'nt':
        sdk_home = os.environ.get('HOS_SDK_HOME') or os.environ.get('DEVECO_SDK_HOME')
        if sdk_home:
            candidate = Path(sdk_home).parent / 'bin' / 'hvigorw'
            if candidate.is_file():
                return [str(candidate)]
        home_cli = Path.home() / 'ohos-sdk' / 'command-line-tools' / 'bin' / 'hvigorw'
        if home_cli.is_file():
            return [str(home_cli)]

    local_script = harmony_dir / ('hvigorw.bat' if os.name == 'nt' else 'hvigorw')
    if local_script.is_file():
        return [str(local_script)]

    return ['hvigorw']


def export_artifact(src_file: Path, dest_file: Path, checksums: list[str], label: str) -> None:
    dest_file.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(src_file, dest_file)
    digest = hashlib.sha256(dest_file.read_bytes()).hexdigest()
    print(f"[SUCCESS] {label} 产物已导出至: {dest_file}", flush=True)
    print(f"[SHA256] {digest}  {dest_file.name}", flush=True)
    checksums.append(f"{digest}  {dest_file.name}")


def main():
    root = ROOT
    harmony_dir = root / 'harmonyos'
    os.environ["TZ"] = "Asia/Shanghai"

    parser = argparse.ArgumentParser(description='Build HarmonyOS NEXT HAP / APP')
    add_variant_argument(parser)
    parser.add_argument(
        '--format',
        choices=['hap', 'app', 'both'],
        default='hap',
        help='构建产物格式: hap (GitHub Release/侧载), app (AGC内部分发 .app), both (同时构建)'
    )
    parser.add_argument(
        '--build-mode',
        choices=['default', 'debug', 'release'],
        default='default',
        help='构建模式，默认 hap 使用 default，app 强制使用 release'
    )
    parser.add_argument(
        '--bundle-id',
        default='',
        help='可选覆盖 app.json5 bundleName（默认使用仓库内配置）'
    )
    options = parser.parse_args()
    variant = BuildVariant(options.all_sources)

    print("========================================", flush=True)
    print(f"  开始执行 HarmonyOS NEXT 自动化构建 ({options.format})", flush=True)
    print("========================================", flush=True)

    bundle_name = get_app_bundle_name(root, options.bundle_id.strip())
    beijing_build = get_beijing_build_number()
    beijing_date = datetime.now(timezone(timedelta(hours=8))).strftime('%Y%m%d')
    sync_harmonyos_version(root, "1.0.0", beijing_build)
    sync_release_notes(root)
    sync_official_js(root)

    env = os.environ.copy()
    env['TZ'] = 'Asia/Shanghai'
    if os.name == 'nt':
        deveco_jbr = Path(r"D:\Program Files\Huawei\DevEco Studio\jbr")
        if deveco_jbr.is_dir():
            env['JAVA_HOME'] = str(deveco_jbr)
            env['PATH'] = str(deveco_jbr / 'bin') + os.pathsep + env.get('PATH', '')
        deveco_node = Path(r"D:\Program Files\Huawei\DevEco Studio\tools\node")
        if deveco_node.is_dir():
            env['PATH'] = str(deveco_node) + os.pathsep + env.get('PATH', '')
        deveco_sdk = Path(r"D:\Program Files\Huawei\DevEco Studio\sdk")
        if deveco_sdk.is_dir():
            env['DEVECO_SDK_HOME'] = str(deveco_sdk)
    else:
        sdk_home = env.get('HOS_SDK_HOME') or env.get('DEVECO_SDK_HOME') or env.get('OHOS_BASE_SDK_HOME')
        if not sdk_home:
            candidate_sdk = Path.home() / 'ohos-sdk' / 'command-line-tools' / 'sdk'
            if candidate_sdk.is_dir():
                sdk_home = str(candidate_sdk)
        if sdk_home:
            env['DEVECO_SDK_HOME'] = sdk_home
            env['HOS_SDK_HOME'] = sdk_home
            local_props = harmony_dir / 'local.properties'
            if not local_props.exists():
                local_props.write_text(f"hwsdk.dir={sdk_home}\nsdk.dir={sdk_home}\n", encoding='utf-8')
                print(f"[INFO] 自动写入 local.properties: hwsdk.dir={sdk_home}", flush=True)

    require_signed_app = options.format in ('app', 'both')
    profile_path = harmony_dir / 'build-profile.json5'
    original_profile, is_signed = prepare_build_profile(harmony_dir, bundle_name, require_signed_app)
    hvigor_cmd = find_hvigor_command(harmony_dir)
    output_dir = root / 'dist' / 'harmonyos'
    output_dir.mkdir(parents=True, exist_ok=True)
    checksums: list[str] = []

    try:
        with prepared_native_signing('harmonyos', root=root):
            if options.format in ('hap', 'both'):
                hap_mode = 'release' if options.build_mode == 'release' else 'default'
                build_args = [
                    *hvigor_cmd,
                    '--mode', 'module',
                    '-p', 'module=entry@default',
                    '-p', 'product=default',
                ]
                if hap_mode == 'release':
                    build_args.extend(['-p', 'buildMode=release'])
                build_args.extend(['assembleHap', '--no-daemon'])
                print(f"[EXEC] {' '.join(build_args)}", flush=True)
                subprocess.run(build_args, cwd=harmony_dir, env=env, check=True)

                hap_search_paths = [
                    harmony_dir / 'entry' / 'build' / 'default' / 'outputs' / 'default' / 'entry-default-signed.hap',
                    harmony_dir / 'entry' / 'build' / 'default' / 'outputs' / 'default' / 'entry-default-unsigned.hap',
                ]
                target_hap = next((p for p in hap_search_paths if p.is_file()), None)
                if not target_hap:
                    all_haps = list(harmony_dir.glob('**/*.hap'))
                    if all_haps:
                        target_hap = all_haps[0]
                if not target_hap:
                    raise SystemExit("错误：未在构建输出目录找到生成的 .hap 文件！")

                hap_suffix = 'signed' if is_signed else 'unsigned'
                hap_dest = output_dir / f'{variant.slug}-1.0.0+{beijing_build}-{beijing_date}-harmonyos-{hap_suffix}.hap'
                export_artifact(target_hap, hap_dest, checksums, f"HAP ({'已签名' if is_signed else '未签名'})")

            if options.format in ('app', 'both'):
                app_args = [
                    *hvigor_cmd,
                    '--mode', 'project',
                    '-p', 'product=release',
                    '-p', 'buildMode=release',
                    'assembleApp',
                    '--no-daemon',
                ]
                print(f"[EXEC] {' '.join(app_args)}", flush=True)
                subprocess.run(app_args, cwd=harmony_dir, env=env, check=True)

                app_search_paths = [
                    harmony_dir / 'build' / 'outputs' / 'release' / 'harmonyos-release-signed.app',
                    harmony_dir / 'build' / 'outputs' / 'default' / 'harmonyos-default-signed.app',
                ]
                target_app = next((p for p in app_search_paths if p.is_file()), None)
                if not target_app:
                    signed_apps = sorted(harmony_dir.glob('**/*-signed.app'))
                    target_app = signed_apps[0] if signed_apps else next(iter(sorted(harmony_dir.glob('**/*.app'))), None)
                if not target_app:
                    raise SystemExit("错误：未在构建输出目录找到生成的 .app 文件！")

                app_dest = output_dir / f'{variant.slug}-1.0.0-harmonyos-release.app'
                export_artifact(target_app, app_dest, checksums, f"APP ({bundle_name})")
    finally:
        if original_profile is not None and profile_path.is_file():
            profile_path.write_text(original_profile, encoding='utf-8')
            print("[INFO] 已恢复 build-profile.json5 原始追踪状态", flush=True)

    if checksums:
        (output_dir / 'SHA256SUMS.txt').write_text('\n'.join(checksums) + '\n', encoding='ascii')


if __name__ == '__main__':
    try:
        main()
    except Exception:
        traceback.print_exc()
        sys.exit(1)
