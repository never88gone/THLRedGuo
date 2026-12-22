#!/usr/bin/env python3
"""
Upload a signed HarmonyOS .app package to Huawei AppGallery Connect (AGC)
and configure it strictly for internal / invite testing distribution.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

AGC_BASE = "https://connect-api.cloud.huawei.com"
TOKEN_URL = f"{AGC_BASE}/api/oauth2/v1/token"
UPLOAD_URL_OBS = f"{AGC_BASE}/api/publish/v2/upload-url/for-obs"
TEST_PKG_URL = f"{AGC_BASE}/api/publish/v2/test/version/pkg"
COMPILE_STATUS_URL = f"{AGC_BASE}/api/publish/v2/package/compile/status"
TEST_VERSION_URL = f"{AGC_BASE}/api/publish/v2/test/app/version"
TEST_SUBMIT_URL = f"{AGC_BASE}/api/publish/v2/test/app/version/submit"

# 6 = HarmonyOS test release (API >= 10), strictly for internal/test distribution
HARMONYOS_TEST_RELEASE_TYPE = 6
# 1 = Test Zone (测试专区), never AppGallery public shelf
DISTRIBUTE_MODE_TEST_ZONE = 1
# 3 = HarmonyOS Invite Testing (内部/邀请测试), 4 = HarmonyOS Open Testing
ALLOWED_TEST_TYPES = {3, 4}


def _http_json(
    method: str,
    url: str,
    headers: dict[str, str] | None = None,
    body: dict | None = None,
    timeout: int = 60,
) -> dict:
    req_headers = dict(headers or {})
    data = None
    if body is not None:
        req_headers.setdefault("Content-Type", "application/json; charset=utf-8")
        data = json.dumps(body, ensure_ascii=False).encode("utf-8")

    req = urllib.request.Request(url, data=data, headers=req_headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw = resp.read().decode("utf-8")
    except urllib.error.HTTPError as e:
        err_body = e.read().decode("utf-8", errors="replace")
        raise RuntimeError(f"HTTP {e.code} calling {url}: {err_body}") from e

    parsed = json.loads(raw) if raw.strip() else {}
    ret = parsed.get("ret")
    if isinstance(ret, dict) and int(ret.get("code", 0)) != 0:
        raise RuntimeError(f"AGC API error ({url}): code={ret.get('code')} msg={ret.get('msg')}")
    return parsed


def _obs_put_file(url: str, headers: dict[str, str], file_path: Path) -> None:
    payload = file_path.read_bytes()
    put_headers = {str(k): str(v) for k, v in (headers or {}).items()}
    put_headers.setdefault("Content-Type", "application/octet-stream")
    req = urllib.request.Request(url, data=payload, headers=put_headers, method="PUT")
    try:
        with urllib.request.urlopen(req, timeout=600) as resp:
            if resp.status < 200 or resp.status >= 300:
                raise RuntimeError(f"OBS PUT returned unexpected status {resp.status}")
    except urllib.error.HTTPError as e:
        err_body = e.read().decode("utf-8", errors="replace")
        raise RuntimeError(f"OBS PUT HTTP {e.code}: {err_body}") from e


def get_access_token(client_id: str, client_secret: str) -> str:
    resp = _http_json(
        "POST",
        TOKEN_URL,
        body={
            "grant_type": "client_credentials",
            "client_id": client_id,
            "client_secret": client_secret,
        },
        timeout=30,
    )
    token = str(resp.get("access_token", "")).strip()
    if not token:
        raise RuntimeError(f"Missing access_token in AGC token response: {resp}")
    return token


def _auth_headers(client_id: str, token: str) -> dict[str, str]:
    return {
        "client_id": client_id,
        "Authorization": f"Bearer {token}",
        "Content-Type": "application/json",
    }


def request_obs_upload_url(
    client_id: str,
    token: str,
    app_id: str,
    file_path: Path,
    sha256_hex: str,
    content_length: int,
) -> tuple[str, dict[str, str], str]:
    query = urllib.parse.urlencode(
        {
            "appId": app_id,
            "fileName": file_path.name,
            "contentLength": str(content_length),
            "sha256": sha256_hex,
            "releaseType": str(HARMONYOS_TEST_RELEASE_TYPE),
        }
    )
    resp = _http_json("GET", f"{UPLOAD_URL_OBS}?{query}", headers=_auth_headers(client_id, token), timeout=30)
    info = resp.get("urlInfo") or {}
    upload_url = str(info.get("url", "")).strip()
    object_id = str(info.get("objectId", "")).strip()
    headers = info.get("headers") or {}
    if not upload_url or not object_id:
        raise RuntimeError(f"Invalid upload-url/for-obs response: {resp}")
    return upload_url, headers, object_id


def register_test_package(
    client_id: str,
    token: str,
    app_id: str,
    file_name: str,
    object_id: str,
) -> str:
    query = urllib.parse.urlencode({"appId": app_id})
    resp = _http_json(
        "POST",
        f"{TEST_PKG_URL}?{query}",
        headers=_auth_headers(client_id, token),
        body={
            "distributeMode": DISTRIBUTE_MODE_TEST_ZONE,
            "file": {
                "fileName": file_name,
                "objectId": object_id,
            },
        },
        timeout=60,
    )
    pkg_id = (
        resp.get("pkgId")
        or resp.get("packageId")
        or (resp.get("pkgVersion") or [None])[0]
        or ""
    )
    pkg_id_str = str(pkg_id).strip()
    if not pkg_id_str:
        raise RuntimeError(f"Did not receive pkgId from test/version/pkg response: {resp}")
    return pkg_id_str


def wait_for_package_compile(
    client_id: str,
    token: str,
    app_id: str,
    pkg_id: str,
    max_wait_sec: int = 240,
) -> None:
    query = urllib.parse.urlencode({"appId": app_id, "pkgIds": pkg_id})
    deadline = time.time() + max_wait_sec
    while time.time() < deadline:
        resp = _http_json("GET", f"{COMPILE_STATUS_URL}?{query}", headers=_auth_headers(client_id, token), timeout=30)
        pkg_list = resp.get("pkgStateList") or resp.get("packageStates") or []
        if isinstance(pkg_list, list) and pkg_list:
            state = pkg_list[0]
            status = int(state.get("successStatus", -1))
            if status == 0:
                print(f"[INFO] 软件包 {pkg_id} 云端解析与编译完成", flush=True)
                return
            if status == 1 or status == -1:
                print(f"[INFO] 软件包 {pkg_id} 云端正在解析/编译中 (successStatus={status})...", flush=True)
            else:
                raise RuntimeError(f"AGC 软件包编译失败: {state}")
        time.sleep(10)
    print(f"[WARN] 等待软件包 {pkg_id} 编译超时，继续尝试绑定版本...", flush=True)


def create_and_bind_internal_version(
    client_id: str,
    token: str,
    app_id: str,
    pkg_id: str,
    test_type: int,
    test_desc: str,
    test_group_ids: list[str],
) -> str:
    query = urllib.parse.urlencode({"appId": app_id})
    desc = (test_desc or "内部测试自动分发构建").strip()[:50]
    create_resp = _http_json(
        "POST",
        f"{TEST_VERSION_URL}?{query}",
        headers=_auth_headers(client_id, token),
        body={
            "releaseType": HARMONYOS_TEST_RELEASE_TYPE,
            "testType": test_type,
            "testDesc": desc,
            "onshelfSelfDetect": 0,
        },
        timeout=60,
    )
    version_id = str(create_resp.get("versionId", "")).strip()
    if not version_id:
        raise RuntimeError(f"Failed to create internal test version: {create_resp}")
    print(f"[INFO] 已创建 AGC 测试版本: versionId={version_id}", flush=True)

    update_body: dict = {
        "versionId": version_id,
        "pkgId": pkg_id,
        "testType": test_type,
        "testDesc": desc,
    }
    if test_group_ids:
        update_body["testGroupIdList"] = test_group_ids

    _http_json(
        "PUT",
        f"{TEST_VERSION_URL}?{query}",
        headers=_auth_headers(client_id, token),
        body=update_body,
        timeout=60,
    )
    print(f"[INFO] 已关联软件包 {pkg_id} 至测试版本 {version_id}", flush=True)
    return version_id


def submit_internal_test_version(client_id: str, token: str, app_id: str, version_id: str) -> None:
    query = urllib.parse.urlencode({"appId": app_id})
    _http_json(
        "POST",
        f"{TEST_SUBMIT_URL}?{query}",
        headers=_auth_headers(client_id, token),
        body={"versionId": version_id},
        timeout=60,
    )
    print(f"[SUCCESS] 已提交 AGC 内部分发版本 (versionId={version_id})", flush=True)


def main() -> int:
    parser = argparse.ArgumentParser(description="Upload HarmonyOS .app to AGC for internal distribution only")
    parser.add_argument(
        "--app-file",
        default=os.environ.get("AGC_PACKAGE_PATH", "dist/harmonyos/THLRedLook-1.0.0-harmonyos-release.app"),
        help="Path to signed HarmonyOS release .app file",
    )
    parser.add_argument(
        "--test-type",
        type=int,
        default=int(os.environ.get("AGC_TEST_TYPE", "3") or "3"),
        help="3 = HarmonyOS 邀请/内部分发 (default), 4 = 公开测试",
    )
    parser.add_argument(
        "--test-desc",
        default=os.environ.get("AGC_TEST_DESC", ""),
        help="Test version release notes (max 50 chars)",
    )
    parser.add_argument(
        "--test-group-ids",
        default=os.environ.get("AGC_TEST_GROUP_IDS", ""),
        help="Optional comma-separated AGC tester group IDs",
    )
    parser.add_argument(
        "--submit",
        action="store_true",
        default=os.environ.get("AGC_SUBMIT_TEST", "true").lower() == "true",
        help="Submit the internal test version after binding package",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        default=os.environ.get("AGC_DRY_RUN", "false").lower() == "true",
        help="Validate inputs without calling AGC network APIs",
    )
    args = parser.parse_args()

    if args.test_type not in ALLOWED_TEST_TYPES:
        raise SystemExit(f"Safety check failed: test-type={args.test_type} is not an internal/test distribution mode")

    app_file = Path(args.app_file).resolve()
    if not app_file.is_file():
        raise SystemExit(f"Error: package file not found: {app_file}")
    if app_file.suffix.lower() != ".app":
        raise SystemExit(f"Error: AGC requires a signed .app package, got: {app_file.name}")

    raw_bytes = app_file.read_bytes()
    content_length = len(raw_bytes)
    sha256_hex = hashlib.sha256(raw_bytes).hexdigest()
    del raw_bytes

    client_id = os.environ.get("AGC_CLIENT_ID", "").strip()
    client_secret = os.environ.get("AGC_CLIENT_SECRET", "").strip()
    app_id = os.environ.get("AGC_APP_ID", "").strip()
    group_ids = [g.strip() for g in args.test_group_ids.split(",") if g.strip()]

    print(f"[INFO] 准备上传 AGC 内部分发包: {app_file.name} ({content_length} bytes, sha256={sha256_hex[:12]}...)", flush=True)
    if args.dry_run:
        print("[DRY-RUN] 参数校验通过，未执行网络上传", flush=True)
        return 0

    if not client_id or not client_secret or not app_id:
        raise SystemExit("Error: missing AGC_CLIENT_ID, AGC_CLIENT_SECRET, or AGC_APP_ID environment variables")

    token = get_access_token(client_id, client_secret)
    upload_url, obs_headers, object_id = request_obs_upload_url(
        client_id, token, app_id, app_file, sha256_hex, content_length
    )
    print(f"[INFO] 已获取 OBS 直传地址 (objectId={object_id})，正在上传 .app...", flush=True)
    _obs_put_file(upload_url, obs_headers, app_file)

    pkg_id = register_test_package(client_id, token, app_id, app_file.name, object_id)
    print(f"[INFO] 已登记测试软件包: pkgId={pkg_id}，等待云端解析...", flush=True)
    wait_for_package_compile(client_id, token, app_id, pkg_id)

    version_id = create_and_bind_internal_version(
        client_id, token, app_id, pkg_id, args.test_type, args.test_desc, group_ids
    )
    if args.submit:
        submit_internal_test_version(client_id, token, app_id, version_id)
    else:
        print(f"[INFO] 已保存至 AGC 内部测试草稿版本 (versionId={version_id})，未自动提交", flush=True)

    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print(f"[ERROR] {exc}", file=sys.stderr, flush=True)
        raise SystemExit(1)
