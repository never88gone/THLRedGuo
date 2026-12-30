#!/usr/bin/env python3
"""
自动为 App Store Connect / TestFlight 最新构建设置“更新说明 (What to Test / Beta Build Localizations)”。
"""
import argparse
import base64
import json
import os
import plistlib
import re
import ssl
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path
from urllib.error import HTTPError, URLError
from zipfile import ZipFile

BASE = 'https://api.appstoreconnect.apple.com/v1'

root = Path(__file__).resolve().parents[2]

try:
    import certifi
    import jwt
except ImportError:
    import subprocess
    print("[INFO] 正在安装必要依赖 pyjwt, cryptography, certifi...", flush=True)
    subprocess.run([sys.executable, "-m", "pip", "install", "--quiet", "pyjwt", "cryptography", "certifi"], check=True)
    import certifi
    import jwt


def get_credentials():
    key_id = os.environ.get("APP_STORE_CONNECT_KEY_ID") or os.environ.get("KEY_ID")
    issuer_id = os.environ.get("APP_STORE_CONNECT_ISSUER_ID") or os.environ.get("ISSUER_ID")
    private_key_raw = (
        os.environ.get("APP_STORE_CONNECT_PRIVATE_KEY")
        or os.environ.get("PRIVATE_KEY_B64")
        or os.environ.get("API_KEY_P8")
    )

    fastlane_dir = root / "fastlane"
    if not key_id and (fastlane_dir / "APP_STORE_CONNECT_KEY_ID.txt").exists():
        key_id = (fastlane_dir / "APP_STORE_CONNECT_KEY_ID.txt").read_text().strip()

    if not issuer_id and (fastlane_dir / "APP_STORE_CONNECT_ISSUER_ID.txt").exists():
        issuer_id = (fastlane_dir / "APP_STORE_CONNECT_ISSUER_ID.txt").read_text().strip()

    if not private_key_raw:
        p8_path = fastlane_dir / "APP_STORE_CONNECT_PRIVATE_KEY.p8.txt"
        if p8_path.exists():
            private_key_raw = p8_path.read_text().strip()
        else:
            b64_path = fastlane_dir / "APP_STORE_CONNECT_PRIVATE_KEY_BASE64.txt"
            if b64_path.exists():
                private_key_raw = b64_path.read_text().strip()

    if not key_id or not issuer_id or not private_key_raw:
        print("[WARNING] 未找到完整的 App Store Connect API 凭据，跳过设置 TestFlight 更新说明。")
        return None, None, None

    # 处理私钥可能为 Base64 或原始 PEM
    private_key_str = private_key_raw.strip()
    if "BEGIN PRIVATE KEY" not in private_key_str:
        try:
            private_key_str = base64.b64decode(private_key_str).decode("utf-8")
        except Exception:
            pass

    return key_id.strip(), issuer_id.strip(), private_key_str


def make_jwt(key_id: str, issuer_id: str, private_key: str) -> str:
    now = int(time.time())
    payload = {
        "iss": issuer_id,
        "exp": now + 1200,
        "aud": "appstoreconnect-v1",
    }
    return jwt.encode(payload, private_key, algorithm="ES256", headers={"kid": key_id})


def api_request(url: str, token: str, method: str = "GET", data: dict = None) -> dict:
    ctx = ssl.create_default_context(cafile=certifi.where())
    headers = {
        "Authorization": f"Bearer {token}",
        "Content-Type": "application/json",
        "Accept": "application/json",
    }
    encoded_data = json.dumps(data).encode("utf-8") if data else None
    req = urllib.request.Request(url, data=encoded_data, headers=headers, method=method)
    with urllib.request.urlopen(req, context=ctx) as resp:
        body = resp.read().decode("utf-8")
        return json.loads(body) if body else {}


def request_with_retry(operation, path, method='GET', body=None, sleep=time.sleep):
    for attempt in range(4):
        try:
            return operation(path, method, body)
        except (HTTPError, URLError, TimeoutError, ConnectionError) as error:
            temporary = not isinstance(error, HTTPError) or error.code in [429, 500, 502, 503, 504]
            if method != 'GET' or not temporary or attempt == 3:
                raise
            sleep(2 ** (attempt + 1))


def extract_latest_release_notes(md_text: str) -> str:
    """
    从 Markdown 文本中提取最近一次更新（即第一个 ## 标题及其子条目）。
    """
    lines = md_text.strip().splitlines()
    in_section = False
    section_lines = []
    header = ""

    for line in lines:
        stripped = line.strip()
        if stripped.startswith("## "):
            if not in_section:
                in_section = True
                header = stripped[3:].strip()
            else:
                break
        elif in_section:
            if stripped.startswith("# "):
                break
            if stripped:
                section_lines.append(stripped)

    if not in_section or not section_lines:
        return ""

    formatted_items = []
    for item in section_lines:
        if item.startswith("- ") or item.startswith("* ") or item.startswith("• "):
            item_text = item[2:].strip()
        else:
            item_text = item
        formatted_items.append(f"• {item_text}")

    if header:
        return f"【{header} 更新内容】\n" + "\n".join(formatted_items)
    return "\n".join(formatted_items)


def resolve_notes(notes=None, notes_file=None):
    resolved = notes.strip() if isinstance(notes, str) and notes.strip() else ""
    if not resolved and notes_file:
        path = Path(notes_file)
        if path.is_file():
            file_content = path.read_text(encoding="utf-8").strip()
            resolved = extract_latest_release_notes(file_content) if path.suffix.lower() == ".md" else file_content

    if not resolved:
        root_release = root / "release.md"
        if root_release.is_file():
            resolved = extract_latest_release_notes(root_release.read_text(encoding="utf-8"))

    if not resolved:
        tvos_release = root / "tvos" / "release.md"
        if tvos_release.is_file():
            resolved = extract_latest_release_notes(tvos_release.read_text(encoding="utf-8"))

    if not resolved:
        default_file = root / "testflight_whatsnew.txt"
        if not default_file.is_file():
            default_file = root / "fastlane" / "testflight_notes.txt"
        if default_file.is_file():
            resolved = default_file.read_text(encoding="utf-8").strip()

    return resolved or "糖葫芦Haw版本更新：优化在线播放流畅度与稳定性，适配多端设备体验。"


def read_ipa_metadata(ipa_path: Path):
    platform_map = {"AppleTVOS": "TV_OS", "iPhoneOS": "IOS"}
    with ZipFile(ipa_path) as archive:
        infos = [n for n in archive.namelist() if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", n)]
        if len(infos) != 1:
            raise ValueError("IPA must contain exactly one app")
        info = plistlib.loads(archive.read(infos[0]))
    build_number = str(info.get("CFBundleVersion") or "").strip() or None
    bundle_id = str(info.get("CFBundleIdentifier") or "").strip() or None
    supported = info.get("CFBundleSupportedPlatforms") or []
    platform = platform_map.get(supported[0]) if len(supported) == 1 else None
    return build_number, platform, bundle_id


def main():
    parser = argparse.ArgumentParser(description="为 TestFlight 最新构建设置更新说明")
    parser.add_argument("--notes", type=str, help="更新说明文本")
    parser.add_argument("--notes-file", type=Path, help="包含更新说明的文件路径")
    parser.add_argument("--ipa", type=Path, help="自动从 IPA 提取构建号与平台")
    parser.add_argument("--build-number", type=str, help="指定的目标构建号")
    parser.add_argument("--platform", choices=["IOS", "TV_OS"], help="限定的目标平台")
    parser.add_argument("--bundle-id", type=str, default=None, help="App Bundle Identifier")
    parser.add_argument("--locale", type=str, default="zh-Hans", help="本地化语言代号")
    args = parser.parse_args()

    if args.ipa and args.ipa.is_file():
        ipa_build, ipa_platform, ipa_bundle_id = read_ipa_metadata(args.ipa)
        args.build_number = args.build_number or ipa_build
        args.platform = args.platform or ipa_platform
        args.bundle_id = args.bundle_id or ipa_bundle_id
    args.bundle_id = args.bundle_id or "com.never88gone.redlook"

    key_id, issuer_id, private_key = get_credentials()
    if not key_id:
        sys.exit(0)

    notes = resolve_notes(args.notes, args.notes_file)

    token = make_jwt(key_id, issuer_id, private_key)

    # 1. 查询 App ID
    app_url = f"https://api.appstoreconnect.apple.com/v1/apps?filter[bundleId]={args.bundle_id}"
    app_data = api_request(app_url, token)
    if not app_data.get("data"):
        print(f"[ERROR] 未找到 Bundle ID 为 {args.bundle_id} 的应用。")
        sys.exit(1)
    app_id = app_data["data"][0]["id"]
    print(f"[INFO] 成功连接 App Store Connect，App ID: {app_id}")

    # 2. 查询目标构建包
    # 刚上传的构建在后台可能需几秒到十几秒才能在 API 中索引到，做适当轮询
    target_build = None
    for attempt in range(6):
        query = f"filter[app]={app_id}&sort=-uploadedDate&limit=10"
        if args.build_number:
            query += f"&filter[version]={args.build_number}"
        if args.platform:
            query += "&include=preReleaseVersion"
        builds_url = f"https://api.appstoreconnect.apple.com/v1/builds?{query}"
        builds_data = api_request(builds_url, token)
        build_list = builds_data.get("data", [])
        included = {
            (row["type"], row["id"]): row
            for row in builds_data.get("included", [])
        }

        for b in build_list:
            if args.build_number and b["attributes"].get("version") != args.build_number:
                continue
            if args.platform:
                rel = b.get("relationships", {}).get("preReleaseVersion", {}).get("data") or {}
                pre = included.get((rel.get("type"), rel.get("id")), {}).get("attributes", {})
                if pre.get("platform") != args.platform:
                    continue
            target_build = b
            break

        if target_build:
            break

        print(f"[INFO] 正在等待最新构建包在 App Store Connect 中生成记录 (尝试 {attempt + 1}/6)...")
        time.sleep(5)

    if not target_build:
        print("[WARNING] 未找到对应的构建记录，无法同步 TestFlight 更新说明。")
        sys.exit(0)

    build_id = target_build["id"]
    build_version = target_build["attributes"].get("version", "未知")
    print(f"[INFO] 匹配到目标构建: ID={build_id}, 版本构建号={build_version}")

    # 3. 查询当前构建已有的 BetaBuildLocalizations
    loc_url = f"https://api.appstoreconnect.apple.com/v1/builds/{build_id}/betaBuildLocalizations"
    loc_data = api_request(loc_url, token)
    existing_loc = None
    for loc in loc_data.get("data", []):
        if loc["attributes"].get("locale") == args.locale:
            existing_loc = loc
            break

    # 4. 执行更新 (PATCH) 或创建 (POST)
    if existing_loc:
        patch_id = existing_loc["id"]
        patch_url = f"https://api.appstoreconnect.apple.com/v1/betaBuildLocalizations/{patch_id}"
        payload = {
            "data": {
                "type": "betaBuildLocalizations",
                "id": patch_id,
                "attributes": {
                    "whatsNew": notes
                }
            }
        }
        api_request(patch_url, token, method="PATCH", data=payload)
        print(f"✅ 成功更新 TestFlight [{args.locale}] 更新说明 (构建 {build_version})！")
    else:
        post_url = "https://api.appstoreconnect.apple.com/v1/betaBuildLocalizations"
        payload = {
            "data": {
                "type": "betaBuildLocalizations",
                "attributes": {
                    "locale": args.locale,
                    "whatsNew": notes
                },
                "relationships": {
                    "build": {
                        "data": {
                            "type": "builds",
                            "id": build_id
                        }
                    }
                }
            }
        }
        api_request(post_url, token, method="POST", data=payload)
        print(f"✅ 成功创建 TestFlight [{args.locale}] 更新说明 (构建 {build_version})！")

    print(f"更新说明内容:\n{notes}")

    from sync_review_contact import DEFAULT_BUNDLE_IDS, create_asc_request, sync_review_contact_for_app

    if args.bundle_id in DEFAULT_BUNDLE_IDS:
        try:
            sync_result = sync_review_contact_for_app(
                create_asc_request(key_id, issuer_id, private_key),
                app_id,
            )
            print("[INFO] 审核联系人同步结果:", json.dumps(sync_result, ensure_ascii=False))
        except Exception as exc:
            print(f"[WARNING] 同步审核联系人提示非阻断异常: {exc}")


if __name__ == "__main__":
    main()
