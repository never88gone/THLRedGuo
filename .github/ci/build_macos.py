#!/usr/bin/env python3
from __future__ import annotations

import argparse
import base64
import hashlib
import os
import platform
import plistlib
import re
import shutil
import ssl
import subprocess
import sys
import tempfile
import time
from pathlib import Path

from app_build import BuildVariant, add_variant_argument, sync_project_version, get_beijing_build_number

from source_manifest import SOURCE, verify_flutter_directory, verify_flutter_source
from configure_native_signing import prepared_native_signing

root = Path(__file__).resolve().parents[2]


def run(cmd, **kwargs):
    print("Executing: " + (" ".join(cmd) if isinstance(cmd, list) else cmd), flush=True)
    subprocess.run(cmd, cwd=kwargs.pop("cwd", root), check=True, **kwargs)


def get_developer_id_identity():
    """仅查找可用于独立 DMG 分发的 Developer ID Application 证书，不选用 Mac App Store 证书。"""
    try:
        sign_res = subprocess.run(["security", "find-identity", "-v", "-p", "codesigning"], capture_output=True, text=True)
        id_match = re.search(r'"(Developer ID Application:[^"]+)"', sign_res.stdout)
        return id_match.group(1) if id_match else None
    except Exception:
        return None


def get_certificate_der_set(identity: str) -> set[bytes]:
    if not identity:
        return set()
    cn = re.sub(r'\s*\([A-Z0-9]+\)\s*$', '', identity).strip()
    targets = [identity] + ([cn] if cn and cn != identity else [])
    ders: set[bytes] = set()
    for target in targets:
        try:
            res = subprocess.run(
                ["security", "find-certificate", "-a", "-c", target, "-p"],
                capture_output=True,
                text=True,
            )
            if res.returncode != 0 or not res.stdout:
                continue
            for block in re.findall(
                r"-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----",
                res.stdout,
                flags=re.DOTALL,
            ):
                ders.add(ssl.PEM_cert_to_DER_cert(block + "\n"))
        except Exception:
            continue
    return ders


def _read_app_bundle_id(app_path: Path) -> str:
    info_plist = app_path / "Contents" / "Info.plist"
    if info_plist.exists():
        info = plistlib.loads(info_plist.read_bytes())
        bundle_id = info.get("CFBundleIdentifier")
        if isinstance(bundle_id, str) and bundle_id.strip():
            return bundle_id.strip()
    return "com.never88gone.redlook"


def _extract_team_id(identity: str | None) -> str | None:
    if not identity:
        return None
    team_match = re.search(r"\(([A-Z0-9]+)\)\s*$", identity)
    return team_match.group(1) if team_match else None


def find_developer_id_profile(
    identity: str | None = None,
    bundle_id: str = "com.never88gone.redlook",
    team_id: str | None = None,
):
    profiles_dir = Path.home() / "Library" / "MobileDevice" / "Provisioning Profiles"
    if not profiles_dir.exists():
        return None
    cert_ders = get_certificate_der_set(identity) if identity else set()
    resolved_team = team_id or _extract_team_id(identity)
    for candidate in sorted(profiles_dir.glob("*.provisionprofile")):
        try:
            res = subprocess.run(["security", "cms", "-D", "-i", str(candidate)], capture_output=True)
            if res.returncode != 0:
                continue
            plist = plistlib.loads(res.stdout)
            if plist.get("ProvisionedDevices"):
                continue
            entitlements = plist.get("Entitlements") or {}
            app_id = entitlements.get("com.apple.application-identifier")
            if not isinstance(app_id, str):
                continue
            if resolved_team:
                if app_id != f"{resolved_team}.{bundle_id}":
                    continue
            elif not app_id.endswith(f".{bundle_id}"):
                continue
            if not entitlements.get("com.apple.developer.ubiquity-kvstore-identifier"):
                continue
            certs = plist.get("DeveloperCertificates") or []
            if not certs:
                continue
            if cert_ders:
                if not any(bytes(c) in cert_ders for c in certs):
                    continue
            elif "macOS_dis" in candidate.name or "appstore" in candidate.name.lower():
                continue
            return candidate
        except Exception:
            continue
    return None


def _build_resolved_entitlements(app_path: Path, output_plist: Path, allow_icloud: bool, team_id: str | None):
    entitlements_path = root / "macos" / "Runner" / "Release.entitlements"
    data = plistlib.loads(entitlements_path.read_bytes())

    if allow_icloud and team_id:
        bundle_id = _read_app_bundle_id(app_path)
        data["com.apple.application-identifier"] = f"{team_id}.{bundle_id}"
        data["com.apple.developer.team-identifier"] = team_id
        kv = data.get("com.apple.developer.ubiquity-kvstore-identifier")
        if isinstance(kv, str):
            kv = kv.replace("$(TeamIdentifierPrefix)", f"{team_id}.")
            kv = kv.replace("$(CFBundleIdentifier)", bundle_id)
            data["com.apple.developer.ubiquity-kvstore-identifier"] = kv
        else:
            data["com.apple.developer.ubiquity-kvstore-identifier"] = f"{team_id}.{bundle_id}"
    else:
        data.pop("com.apple.developer.ubiquity-kvstore-identifier", None)
        data.pop("com.apple.application-identifier", None)
        data.pop("com.apple.developer.team-identifier", None)

    output_plist.write_bytes(plistlib.dumps(data))


def _collect_nested_sign_targets(contents_dir: Path) -> list[Path]:
    targets = []
    search_roots = [
        contents_dir / "Frameworks",
        contents_dir / "PlugIns",
        contents_dir / "Helpers",
        contents_dir / "Library",
    ]
    extensions = {".dylib", ".so", ".bundle", ".xpc", ".appex", ".framework"}
    for base in search_roots:
        if not base.exists():
            continue
        for item in base.rglob("*"):
            if item.is_symlink():
                continue
            if item.suffix in extensions or (
                item.is_file()
                and item.parent.name in ("MacOS", "Helpers")
                and os.access(item, os.X_OK)
            ):
                targets.append(item)
    # 先签最深层嵌套文件，再签外层 framework/bundle，避免内外层签名不一致
    targets.sort(key=lambda p: (len(p.parts), str(p)), reverse=True)
    return targets


def sign_and_prepare_app(app_path: Path):
    """清理不兼容 DMG 分发的 App Store 配置，并按从内到外顺序完成规范签名与严格校验。"""
    contents_dir = app_path / "Contents"

    # 移除任何 AppleDouble 隐藏文件，防止 codesign 校验或执行异常
    for apple_double in app_path.rglob("._*"):
        apple_double.unlink(missing_ok=True)

    # 移除可能混入的 App Store 描述文件；仅在持有匹配 Developer ID 描述文件时再嵌入
    embedded_dest = contents_dir / "embedded.provisionprofile"
    if embedded_dest.exists():
        embedded_dest.unlink()

    macos_dir = contents_dir / "MacOS"
    if macos_dir.exists():
        for exe in macos_dir.iterdir():
            if exe.is_file() and not exe.is_symlink():
                exe.chmod(exe.stat().st_mode | 0o755)

    bundle_id = _read_app_bundle_id(app_path)
    identity = get_developer_id_identity()
    team_id = _extract_team_id(identity)
    profile = find_developer_id_profile(identity=identity, bundle_id=bundle_id, team_id=team_id) if identity else None

    if identity and profile and profile.exists():
        shutil.copy2(profile, embedded_dest)
        print(f"已嵌入 Developer ID 描述文件 -> {embedded_dest} (来源: {profile.name})")

    sign_target = identity if identity else "-"
    use_runtime = identity is not None
    allow_icloud = bool(identity and profile and team_id)

    if identity:
        print(f"正在使用 Developer ID 对 macOS 应用包体执行全量签名 [{identity}]...")
    else:
        print("[NOTE] 未检测到 Developer ID Application 证书（Apple Distribution 仅限 App Store）。"
              "将使用纯净 Ad-Hoc 签名并剥离受限权限与 App Store 描述文件，确保 DMG 安装包可正常启动。")

    with tempfile.TemporaryDirectory() as tmp_dir:
        resolved_entitlements = Path(tmp_dir) / "resolved.entitlements"
        _build_resolved_entitlements(app_path, resolved_entitlements, allow_icloud, team_id)

        nested_targets = _collect_nested_sign_targets(contents_dir)
        for target in nested_targets:
            cmd = ["codesign", "--force", "--sign", sign_target]
            if use_runtime:
                cmd.extend(["--options", "runtime", "--timestamp"])
            cmd.append(str(target))
            subprocess.run(cmd, check=True)

        app_cmd = [
            "codesign", "--force",
            "--sign", sign_target,
            "--entitlements", str(resolved_entitlements),
        ]
        if use_runtime:
            app_cmd.extend(["--options", "runtime", "--timestamp"])
        app_cmd.append(str(app_path))
        subprocess.run(app_cmd, check=True)

    run(["codesign", "--verify", "--deep", "--strict", "--verbose=4", str(app_path)])
    print(f"macOS 应用签名校验通过: {app_path}")


def create_dmg(app_path: Path, dmg_target: Path, volume_name: str = "糖葫芦Haw"):
    """使用 macOS 原生 hdiutil 命令生成标准的拖拽安装 DMG 镜像包"""
    if dmg_target.exists():
        dmg_target.unlink()

    staging_dir = dmg_target.parent / f"dmg_staging_{int(time.time())}"
    if staging_dir.exists():
        shutil.rmtree(staging_dir)
    staging_dir.mkdir(parents=True, exist_ok=True)

    try:
        dest_app = staging_dir / app_path.name
        run(["ditto", str(app_path), str(dest_app)])
        verify_flutter_directory(
            dest_app / 'Contents' / 'Frameworks' / 'App.framework' / 'Resources' / 'flutter_assets' / 'assets' / 'sources'
        )

        app_link = staging_dir / "Applications"
        if not app_link.exists():
            os.symlink("/Applications", app_link)

        cmd = [
            "hdiutil", "create",
            "-volname", volume_name,
            "-srcfolder", str(staging_dir),
            "-ov",
            "-format", "UDZO",
            str(dmg_target),
        ]
        print(f"正在创建 macOS DMG 磁盘镜像安装包 -> {dmg_target}...")
        run(cmd)
        run(['hdiutil', 'verify', str(dmg_target)])

        # 仅在配置了 Developer ID Application 证书时对 DMG 镜像进行代码签名
        try:
            identity = get_developer_id_identity()
            if identity:
                print(f"正在对 DMG 安装包进行代码签名 [{identity}]...")
                subprocess.run(["codesign", "--force", "--sign", identity, "--timestamp", str(dmg_target)], check=True)
        except Exception as e:
            print(f"[NOTE] 跳过 DMG 签名: {e}")

        print(f"已生成 macOS DMG 安装包: {dmg_target}")
    finally:
        if staging_dir.exists():
            shutil.rmtree(staging_dir, ignore_errors=True)


def _resolve_notary_key_file(key_id: str, tmp_dir: Path) -> Path | None:
    default_key = Path.home() / ".appstoreconnect" / "private_keys" / f"AuthKey_{key_id}.p8"
    if default_key.exists():
        return default_key
    raw_key = os.environ.get("APP_STORE_CONNECT_PRIVATE_KEY", "").strip()
    if not raw_key:
        return None
    if "BEGIN PRIVATE KEY" not in raw_key:
        raw_key = base64.b64decode(raw_key).decode("utf-8")
    temp_key = tmp_dir / f"AuthKey_{key_id}.p8"
    temp_key.write_text(raw_key, encoding="utf-8")
    temp_key.chmod(0o600)
    return temp_key


def notarize_dmg_if_configured(dmg_target: Path):
    if not get_developer_id_identity():
        return
    key_id = os.environ.get("APP_STORE_CONNECT_KEY_ID", "").strip()
    issuer_id = os.environ.get("APP_STORE_CONNECT_ISSUER_ID", "").strip()
    if not key_id or not issuer_id:
        return
    with tempfile.TemporaryDirectory() as tmp_dir:
        key_file = _resolve_notary_key_file(key_id, Path(tmp_dir))
        if not key_file:
            return
        print(f"正在提交 macOS DMG 进行 Apple 公证 -> {dmg_target.name}...")
        run([
            "xcrun", "notarytool", "submit", str(dmg_target),
            "--key", str(key_file),
            "--key-id", key_id,
            "--issuer", issuer_id,
            "--wait",
        ])
        run(["xcrun", "stapler", "staple", str(dmg_target)])
        run(["xcrun", "stapler", "validate", str(dmg_target)])
        print(f"macOS DMG 公证装订完成: {dmg_target}")


def main():
    if platform.system() != "Darwin":
        raise SystemExit("macOS 构建仅支持 macOS 系统。")

    parser = argparse.ArgumentParser(description="糖葫芦Haw macOS 自动化构建与打包脚本")
    parser.add_argument("--clean", action="store_true", help="构建前清理产物")
    parser.add_argument("--export-options", type=Path, help="使用指定的 ExportOptions.plist 归档")
    add_variant_argument(parser)
    options = parser.parse_args()
    variant = BuildVariant(options.all_sources)

    flutter = shutil.which("flutter")
    xcodebuild = shutil.which("xcodebuild")
    if not flutter or not xcodebuild:
        raise SystemExit("请先确保 Flutter 与 Xcode 命令行工具已正确安装并加入 PATH。")

    beijing_build = get_beijing_build_number()
    verify_flutter_source(SOURCE.read_bytes())
    with prepared_native_signing('flutter', root=root):
        sync_project_version(root, "1.0.0", build_number=beijing_build)
        build(options, variant, flutter, xcodebuild, beijing_build)


def build(options, variant, flutter, xcodebuild, beijing_build):
    run([flutter, "pub", "get"])
    # 关键：先执行 flutter build macos --config-only 生成 ephemeral 依赖与 xcfilelist，避免 clean CI 环境下 xcodebuild 报错
    run([flutter, "build", "macos", "--config-only", "--release", *variant.flutter_arguments])
    run(["pod", "install"], cwd=root / "macos")

    # 兜底确保 ephemeral 下的关键 xcfilelist 文件存在
    ephemeral_dir = root / "macos" / "Flutter" / "ephemeral"
    ephemeral_dir.mkdir(parents=True, exist_ok=True)
    for fname in ["FlutterInputs.xcfilelist", "FlutterOutputs.xcfilelist"]:
        fpath = ephemeral_dir / fname
        if not fpath.exists():
            fpath.touch()

    version_match = re.search(r'^version:\s*(\S+)', (root / "pubspec.yaml").read_text(), re.MULTILINE)
    version = version_match.group(1) if version_match else "1.0.0"
    output_dir = root / "dist" / "macos"
    output_dir.mkdir(parents=True, exist_ok=True)
    artifacts = []

    os.environ["TZ"] = "Asia/Shanghai"
    os.environ["BUILD_NUMBER"] = beijing_build

    entitlements_path = root / "macos" / "Runner" / "Release.entitlements"
    orig_entitlements = entitlements_path.read_text()
    stripped_entitlements = re.sub(
        r'\s*<key>com\.apple\.developer\.ubiquity-kvstore-identifier</key>\s*<string>[^<]+</string>',
        '',
        orig_entitlements
    )
    if stripped_entitlements != orig_entitlements:
        entitlements_path.write_text(stripped_entitlements)

    try:
        archive_path = root / "build" / "macos" / "Runner.xcarchive"
        if archive_path.exists():
            shutil.rmtree(archive_path)
        archive_path.parent.mkdir(parents=True, exist_ok=True)

        run([
            flutter, "build", "macos", "--config-only", "--release",
            "--no-pub", "--build-name=1.0.0", f"--build-number={beijing_build}",
            *variant.flutter_arguments,
        ])

        archive_cmd = [
            xcodebuild,
            "archive",
            "-workspace", str(root / "macos" / "Runner.xcworkspace"),
            "-scheme", "Runner",
            "-configuration", "Release",
            "-destination", "generic/platform=macOS",
            "-archivePath", str(archive_path),
            "MARKETING_VERSION=1.0.0",
            f"CURRENT_PROJECT_VERSION={beijing_build}",
            f"BUILD_NUMBER={beijing_build}",
            "CODE_SIGN_IDENTITY=-",
            "CODE_SIGNING_REQUIRED=NO",
            "CODE_SIGNING_ALLOWED=NO",
            "PROVISIONING_PROFILE_SPECIFIER=",
        ]
        if options.clean:
            archive_cmd.insert(archive_cmd.index("archive") + 1, "clean")
        print(f"开始归档 macOS 工程 -> {archive_path}...")
        run(archive_cmd)

        app_candidates = list((archive_path / "Products" / "Applications").glob("*.app"))
        if not app_candidates:
            raise SystemExit("归档产物中未找到 .app 目录。")
        target_app = app_candidates[0]
    finally:
        if entitlements_path.read_text() != orig_entitlements:
            entitlements_path.write_text(orig_entitlements)

    sign_and_prepare_app(target_app)
    dmg_target = output_dir / f"{variant.slug}-{version}-macos.dmg"
    create_dmg(target_app, dmg_target)
    notarize_dmg_if_configured(dmg_target)
    artifacts.append(dmg_target)

    checksums = []
    for artifact in sorted(output_dir.glob(f"*-{version}-macos*")):
        digest = hashlib.sha256()
        with artifact.open("rb") as stream:
            for chunk in iter(lambda: stream.read(1024 * 1024), b""):
                digest.update(chunk)
        checksums.append(f"{digest.hexdigest()}  {artifact.name}")
        print(artifact)
    (output_dir / "SHA256SUMS.txt").write_text("\n".join(checksums) + "\n", encoding="ascii")
    print("macOS DMG 构建打包完成！")


if __name__ == "__main__":
    main()
