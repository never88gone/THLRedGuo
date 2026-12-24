#!/usr/bin/env python3
import argparse
import hashlib
import os
import platform
import re
import shutil
import subprocess
import sys
from pathlib import Path
from app_build import sync_project_version, get_beijing_tvos_build_number

from fetch_official_source import SOURCE, verify_pinned
from configure_native_signing import prepared_native_signing

root = Path(__file__).resolve().parents[2]

def run(cmd, **kwargs):
    print("Executing: " + " ".join(cmd), flush=True)
    subprocess.run(cmd, cwd=kwargs.pop("cwd", root), check=True, **kwargs)


def edition_config(edition: str) -> dict:
    return {
        "edition": "testflight",
        "scheme": "THLRedLook",
        "app_name": "THLRedLook.app",
        "prefix": "THLRedLook",
        "bundle_id": "com.never88gone.redlook",
        "version": "1.0.0",
        "info_plist": root / "tvos" / "THLRedLook" / "App" / "Info.plist",
        "archive_name": "THLRedLook.xcarchive",
        "export_subdir": "export",
        "output_dir": root / "dist" / "tvos",
        "checksum_file": "SHA256SUMS.txt",
        "update_short_version": True,
        "sync_flutter_version": True,
        "bundle_official_source": True,
    }


def main():
    parser = argparse.ArgumentParser(description="糖葫芦HawTF Apple tvOS 自动化构建与打包脚本")
    parser.add_argument("--edition", choices=["testflight"], default="testflight", help="选择构建版本：testflight (糖葫芦HawTF)")
    parser.add_argument("--clean", action="store_true", help="构建前清理构建产物")
    parser.add_argument("--release", action="store_true", help="构建 Release 配置")
    parser.add_argument("--device", action="store_true", help="构建真机版本 (默认构建真机版本)")
    parser.add_argument("--package", action="store_true", help="归档并打包输出到产物目录")
    parser.add_argument("--export-options", type=Path, help="使用指定的 ExportOptions.plist 导出签名 IPA")
    args = parser.parse_args()

    if platform.system() != "Darwin":
        print("tvOS 构建仅支持 macOS 系统。", file=sys.stderr)
        sys.exit(1)

    xcodebuild = shutil.which("xcodebuild")
    if not xcodebuild:
        print("未检测到 xcodebuild，请确保已安装 Xcode 命令行工具。", file=sys.stderr)
        sys.exit(1)

    workspace_path = root / "tvos" / "THLRedLook.xcworkspace"
    project_path = root / "tvos" / "THLRedLook.xcodeproj"
    if not workspace_path.exists() and not project_path.exists():
        print("未找到 Xcode 工程或 Workspace", file=sys.stderr)
        sys.exit(1)

    cfg = edition_config(args.edition)
    if cfg["bundle_official_source"]:
        verify_pinned(SOURCE.read_bytes())
    with prepared_native_signing('tvos', root=root):
        if cfg["sync_flutter_version"]:
            sync_project_version(root, cfg["version"])
        build(args, cfg, xcodebuild, workspace_path, project_path)


def verify_built_package(cfg: dict, bundle_path: Path = None, ipa_path: Path = None):
    manifest_script = str(root / ".github/ci/source_manifest.py")
    if cfg["bundle_official_source"]:
        target_args = ["--ipa", str(ipa_path)] if ipa_path else ["--bundle", str(bundle_path)]
        run([sys.executable, manifest_script, "verify", "--bundle-id", cfg["bundle_id"], *target_args])
    else:
        target_args = ["--ipa", str(ipa_path)] if ipa_path else ["--bundle", str(bundle_path)]
        run([sys.executable, manifest_script, "verify-clean", "--bundle-id", cfg["bundle_id"], *target_args])


def build(args, cfg, xcodebuild, workspace_path, project_path):
    configuration = "Release" if (args.release or args.package) else "Debug"
    destination = "generic/platform=tvOS"
    version = cfg["version"]
    scheme = cfg["scheme"]

    beijing_build = get_beijing_tvos_build_number()
    print(f"[INFO] [{cfg['edition']}] Scheme={scheme} Version={version} 动态注入北京时间编译号: {beijing_build}")
    os.environ["TZ"] = "Asia/Shanghai"
    os.environ["BUILD_NUMBER"] = beijing_build

    info_plist = cfg["info_plist"]
    if info_plist.exists():
        subprocess.run(["/usr/libexec/PlistBuddy", "-c", f"Set :CFBundleVersion {beijing_build}", str(info_plist)], capture_output=True)
        if cfg["update_short_version"]:
            subprocess.run(["/usr/libexec/PlistBuddy", "-c", f"Set :CFBundleShortVersionString {version}", str(info_plist)], capture_output=True)

    container_arg = ["-workspace", str(workspace_path)] if workspace_path.exists() else ["-project", str(project_path)]

    if args.package or args.release:
        archive_path = root / "build" / "tvos" / cfg["archive_name"]
        if archive_path.exists():
            shutil.rmtree(archive_path)
        archive_path.parent.mkdir(parents=True, exist_ok=True)

        cmd = [
            xcodebuild,
            "archive",
            *container_arg,
            "-scheme", scheme,
            "-configuration", configuration,
            "-destination", destination,
            "-archivePath", str(archive_path),
            f"MARKETING_VERSION={version}",
            f"CURRENT_PROJECT_VERSION={beijing_build}",
            f"BUILD_NUMBER={beijing_build}",
        ]
        if not args.export_options:
            cmd.extend([
                "CODE_SIGNING_ALLOWED=NO",
                "CODE_SIGNING_REQUIRED=NO",
                "CODE_SIGN_IDENTITY=",
            ])
        if args.clean:
            cmd.insert(cmd.index("archive") + 1, "clean")

        print(f"开始归档 tvOS 工程 [{scheme} / {configuration}] -> {archive_path}...")
        run(cmd)

        app_dir = archive_path / "Products" / "Applications" / cfg["app_name"]
        if not app_dir.exists():
            raise SystemExit(f"tvOS 归档产物不存在: {app_dir}")

        verify_built_package(cfg, bundle_path=app_dir)

        output_dir = cfg["output_dir"]
        output_dir.mkdir(parents=True, exist_ok=True)

        # 1. 导出未签名 zip 包
        app_zip = output_dir / f"{cfg['prefix']}-{version}-tvos-unsigned-app.zip"
        if app_zip.exists():
            app_zip.unlink()
        run(["ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", str(app_dir), str(app_zip)])
        print(f"已生成 tvOS App Zip: {app_zip}")

        # 2. 导出未签名 IPA 包 (Payload 结构)
        payload_dir = output_dir / "Payload"
        if payload_dir.exists():
            shutil.rmtree(payload_dir)
        payload_dir.mkdir(parents=True, exist_ok=True)
        shutil.copytree(app_dir, payload_dir / cfg["app_name"], symlinks=True)

        ipa_target = output_dir / f"{cfg['prefix']}-{version}-tvos-unsigned.ipa"
        if ipa_target.exists():
            ipa_target.unlink()
        run(["ditto", "-c", "-k", "--sequesterRsrc", str(payload_dir), str(ipa_target)])
        shutil.rmtree(payload_dir)
        print(f"已生成 tvOS 未签名 IPA: {ipa_target}")

        # 3. 若提供了 ExportOptions.plist，导出官方签名 IPA
        if args.export_options:
            export_plist = args.export_options.expanduser().resolve()
            if not export_plist.is_file():
                raise SystemExit(f"ExportOptions.plist 不存在: {export_plist}")
            export_dir = root / "build" / "tvos" / cfg["export_subdir"]
            if export_dir.exists():
                shutil.rmtree(export_dir)
            export_dir.mkdir(parents=True, exist_ok=True)
            export_cmd = [
                xcodebuild,
                "-exportArchive",
                "-archivePath", str(archive_path),
                "-exportPath", str(export_dir),
                "-exportOptionsPlist", str(export_plist),
                "-allowProvisioningUpdates",
            ]
            print(f"导出签名 tvOS IPA: {' '.join(export_cmd)}")
            run(export_cmd)
            for exported_ipa in export_dir.glob("*.ipa"):
                signed_target = output_dir / f"{cfg['prefix']}-{version}-tvos-signed.ipa"
                shutil.copy2(exported_ipa, signed_target)
                verify_built_package(cfg, ipa_path=signed_target)
                print(f"已生成 tvOS 签名发布 IPA: {signed_target}")

        # 4. 生成校验清单
        checksums = []
        for artifact in sorted(output_dir.glob(f"{cfg['prefix']}-{version}-tvos*")):
            digest = hashlib.sha256()
            with artifact.open('rb') as stream:
                for chunk in iter(lambda: stream.read(1024 * 1024), b''):
                    digest.update(chunk)
            checksums.append(f"{digest.hexdigest()}  {artifact.name}")
        (output_dir / cfg["checksum_file"]).write_text("\n".join(checksums) + "\n", encoding="ascii")
        print("tvOS 打包完成！")
    else:
        cmd = [
            xcodebuild,
            *container_arg,
            "-scheme", scheme,
            "-configuration", configuration,
            "-destination", destination,
            f"MARKETING_VERSION={version}",
            f"CURRENT_PROJECT_VERSION={beijing_build}",
            f"BUILD_NUMBER={beijing_build}",
            "CODE_SIGNING_ALLOWED=NO",
        ]
        if args.clean:
            cmd.append("clean")
        cmd.append("build")
        print(f"开始构建 tvOS 工程 [{scheme} / {configuration}] -> {destination}...")
        run(cmd)
        print("tvOS 构建成功！")


if __name__ == "__main__":
    main()
