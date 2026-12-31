import argparse
import base64
from contextlib import contextmanager
import hashlib
import json
import os
import re
import secrets
import signal
import tempfile
import threading
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PIN_FILE = Path(__file__).with_name('official-source.sha256')
TARGETS = ('flutter', 'tvos', 'harmonyos', 'switch')

FLUTTER_RELATIVE = Path('lib/core/js/hongguo_signing_config.dart')
TVOS_RELATIVE = Path('tvos/THLRedLook/App/HongguoNativeSigningConfig.swift')
HARMONYOS_RELATIVE = Path('harmonyos/entry/src/main/ets/core/js/HongguoNativeSigningConfig.ets')
SWITCH_RELATIVE = Path('switch/include/core/js/HongguoNativeSigningConfig.hpp')

FLUTTER_TEMPLATE = """import 'dart:convert';

import 'package:flutter/foundation.dart';

class HongguoSigningConfig {
  const HongguoSigningConfig._();

  static const String pinnedSourceSha256 = '';
  static const List<int> _mask = <int>[];
  static const List<int> _maskedId = <int>[];
  static const List<int> _maskedMaterial = <int>[];

  static String? _testingOverrideId;
  static String? _testingOverrideMaterial;

  @visibleForTesting
  static void setOverrideForTesting({String? id, String? material}) {
    _testingOverrideId = id;
    _testingOverrideMaterial = material;
  }

  static ({String id, String material})? current() {
    final testId = _testingOverrideId;
    final testMaterial = _testingOverrideMaterial;
    if (testId != null &&
        testId.isNotEmpty &&
        testMaterial != null &&
        testMaterial.isNotEmpty) {
      return (id: testId, material: testMaterial);
    }
    if (_mask.isEmpty || _maskedId.isEmpty || _maskedMaterial.isEmpty) {
      return null;
    }
    return (
      id: base64Encode(_unmask(_maskedId, _mask)),
      material: base64Encode(_unmask(_maskedMaterial, _mask)),
    );
  }

  static Uint8List _unmask(List<int> encoded, List<int> mask) {
    final out = Uint8List(encoded.length);
    for (var i = 0; i < encoded.length; i++) {
      out[i] = encoded[i] ^ mask[i % mask.length];
    }
    return out;
  }
}
"""

TVOS_TEMPLATE = """import Foundation

enum HongguoNativeSigningConfig {
    static let trustedSourceSHA256s: Set<String> = []

    private static let mask: [UInt8] = []
    private static let maskedId: [UInt8] = []
    private static let maskedMaterial: [UInt8] = []

    static func current() -> (id: String, material: String)? {
        guard !mask.isEmpty, !maskedId.isEmpty, !maskedMaterial.isEmpty else {
            return nil
        }
        return (
            id: Data(unmask(maskedId)).base64EncodedString(),
            material: Data(unmask(maskedMaterial)).base64EncodedString()
        )
    }

    private static func unmask(_ encoded: [UInt8]) -> [UInt8] {
        encoded.enumerated().map { index, byte in
            byte ^ mask[index % mask.count]
        }
    }
}
"""

HARMONYOS_TEMPLATE = """export interface NativeHongguoSigningConfig {
  id: string;
  material: string;
}

const MASK: number[] = [];
const MASKED_ID: number[] = [];
const MASKED_MATERIAL: number[] = [];
const BASE64_CHARS: string = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

function unmask(encoded: number[], mask: number[]): number[] {
  const out: number[] = [];
  for (let i = 0; i < encoded.length; i++) {
    out.push((encoded[i] ^ mask[i % mask.length]) & 0xff);
  }
  return out;
}

function encodeBase64(bytes: number[]): string {
  let out = '';
  for (let i = 0; i < bytes.length; i += 3) {
    const b0 = bytes[i] & 0xff;
    const has1 = i + 1 < bytes.length;
    const has2 = i + 2 < bytes.length;
    const b1 = has1 ? (bytes[i + 1] & 0xff) : 0;
    const b2 = has2 ? (bytes[i + 2] & 0xff) : 0;
    const triple = (b0 << 16) | (b1 << 8) | b2;
    out += BASE64_CHARS.charAt((triple >> 18) & 63);
    out += BASE64_CHARS.charAt((triple >> 12) & 63);
    out += has1 ? BASE64_CHARS.charAt((triple >> 6) & 63) : '=';
    out += has2 ? BASE64_CHARS.charAt(triple & 63) : '=';
  }
  return out;
}

export function getNativeHongguoSigningConfig(): NativeHongguoSigningConfig | null {
  if (MASK.length === 0 || MASKED_ID.length === 0 || MASKED_MATERIAL.length === 0) {
    return null;
  }
  return {
    id: encodeBase64(unmask(MASKED_ID, MASK)),
    material: encodeBase64(unmask(MASKED_MATERIAL, MASK))
  };
}
"""

SWITCH_TEMPLATE = """#pragma once

#include <cstdint>
#include <optional>
#include <string>
#include <vector>

#include "core/crypto/AesCrypto.hpp"

namespace thl {

struct NativeHongguoSigningConfig {
    std::string id;
    std::string material;
};

namespace HongguoNativeSigningConfig {

inline const std::vector<std::string>& trustedSourceSHA256s() {
    static const std::vector<std::string> kHashes = {};
    return kHashes;
}

inline std::optional<NativeHongguoSigningConfig> current() {
    static const std::vector<uint8_t> kMask = {};
    static const std::vector<uint8_t> kMaskedId = {};
    static const std::vector<uint8_t> kMaskedMaterial = {};
    if (kMask.empty() || kMaskedId.empty() || kMaskedMaterial.empty()) {
        return std::nullopt;
    }
    std::vector<uint8_t> idBytes(kMaskedId.size());
    for (size_t i = 0; i < kMaskedId.size(); ++i) {
        idBytes[i] = static_cast<uint8_t>(kMaskedId[i] ^ kMask[i % kMask.size()]);
    }
    std::vector<uint8_t> matBytes(kMaskedMaterial.size());
    for (size_t i = 0; i < kMaskedMaterial.size(); ++i) {
        matBytes[i] = static_cast<uint8_t>(kMaskedMaterial[i] ^ kMask[i % kMask.size()]);
    }
    return NativeHongguoSigningConfig{
        AesCrypto::base64Encode(idBytes),
        AesCrypto::base64Encode(matBytes)
    };
}

}

}
"""


def target_path(target, root=ROOT):
    root = Path(root)
    if target == 'flutter':
        return root / FLUTTER_RELATIVE
    if target == 'tvos':
        return root / TVOS_RELATIVE
    if target == 'harmonyos':
        return root / HARMONYOS_RELATIVE
    if target == 'switch':
        return root / SWITCH_RELATIVE
    raise ValueError(f'Unknown target: {target}')


def clean_template(target):
    if target == 'flutter':
        return FLUTTER_TEMPLATE
    if target == 'tvos':
        return TVOS_TEMPLATE
    if target == 'harmonyos':
        return HARMONYOS_TEMPLATE
    if target == 'switch':
        return SWITCH_TEMPLATE
    raise ValueError(f'Unknown target: {target}')


def parse_configuration(raw):
    try:
        configuration = json.loads(raw.lstrip('\ufeff'))
        if not isinstance(configuration, dict) or set(configuration) != {'id', 'material'}:
            raise ValueError()
        decoded_fields = {}
        for field, expected in [('id', 9), ('material', 32)]:
            value = configuration[field]
            if not isinstance(value, str) or value.startswith('__THL_'):
                raise ValueError()
            decoded = base64.b64decode(value, validate=True)
            if len(decoded) != expected or base64.b64encode(decoded).decode() != value:
                raise ValueError()
            decoded_fields[field] = decoded
        return decoded_fields
    except (ValueError, TypeError):
        raise ValueError('Native signing configuration is invalid') from None


def is_ci():
    return any(os.environ.get(name, '').lower() in {'true', '1', 'yes'}
               for name in ['CI', 'GITHUB_ACTIONS'])


def requires_signing_in_env():
    if not is_ci():
        return False
    ref = os.environ.get('GITHUB_REF', '')
    event = os.environ.get('GITHUB_EVENT_NAME', '')
    return event == 'push' and (ref in {'refs/heads/main', 'refs/heads/master'} or ref.startswith('refs/tags/'))


def load_configuration(root=ROOT, config_path=None):
    raw = os.environ.get('HONGGUO_SIGNING_CONFIG', '').strip()
    if config_path is not None:
        raw = Path(config_path).read_text(encoding='utf-8').strip()
    elif not raw and not is_ci():
        path = Path(root).resolve().parent.parent / 'publicinfo' / 'THLRedGuo-signing.json'
        if path.is_file():
            raw = path.read_text(encoding='utf-8').strip()
    if not raw:
        return None
    return parse_configuration(raw)


def read_pinned_sha256(pin_file=PIN_FILE):
    checksum = Path(pin_file).read_text(encoding='ascii').strip()
    if not re.fullmatch(r'[0-9a-f]{64}', checksum):
        raise ValueError('Invalid pinned official-source.sha256')
    return checksum


def compute_local_source_sha256(root=ROOT):
    path = Path(root) / 'assets' / 'sources' / 'hongguo.js'
    if not path.is_file():
        raise ValueError(f'Missing local source file: {path}')
    data = path.read_bytes()
    if len(data) < 1000 or not re.search(rb'id\s*:\s*["\']hongguo["\']', data[:4000]):
        raise ValueError(f'Invalid local hongguo.js source file: {path}')
    return hashlib.sha256(data).hexdigest()


def _mask_bytes(raw_bytes, mask):
    return [raw_bytes[i] ^ mask[i % len(mask)] for i in range(len(raw_bytes))]


def _format_int_list(values):
    return ', '.join(str(v) for v in values)


def render_injected(target, decoded_fields, pinned_sha256, mask=None):
    mask_bytes = list(mask if mask is not None else secrets.token_bytes(32))
    if len(mask_bytes) < 16:
        raise ValueError('Invalid mask length')
    masked_id = _mask_bytes(decoded_fields['id'], mask_bytes)
    masked_material = _mask_bytes(decoded_fields['material'], mask_bytes)

    if target == 'flutter':
        result = FLUTTER_TEMPLATE
        result = result.replace(
            "static const String pinnedSourceSha256 = '';",
            f"static const String pinnedSourceSha256 = '{pinned_sha256}';",
            1,
        )
        result = result.replace(
            'static const List<int> _mask = <int>[];',
            f'static const List<int> _mask = <int>[{_format_int_list(mask_bytes)}];',
            1,
        )
        result = result.replace(
            'static const List<int> _maskedId = <int>[];',
            f'static const List<int> _maskedId = <int>[{_format_int_list(masked_id)}];',
            1,
        )
        result = result.replace(
            'static const List<int> _maskedMaterial = <int>[];',
            f'static const List<int> _maskedMaterial = <int>[{_format_int_list(masked_material)}];',
            1,
        )
        return result

    if target == 'tvos':
        result = TVOS_TEMPLATE
        result = result.replace(
            'static let trustedSourceSHA256s: Set<String> = []',
            f'static let trustedSourceSHA256s: Set<String> = [\n        "{pinned_sha256}",\n    ]',
            1,
        )
        result = result.replace(
            'private static let mask: [UInt8] = []',
            f'private static let mask: [UInt8] = [{_format_int_list(mask_bytes)}]',
            1,
        )
        result = result.replace(
            'private static let maskedId: [UInt8] = []',
            f'private static let maskedId: [UInt8] = [{_format_int_list(masked_id)}]',
            1,
        )
        result = result.replace(
            'private static let maskedMaterial: [UInt8] = []',
            f'private static let maskedMaterial: [UInt8] = [{_format_int_list(masked_material)}]',
            1,
        )
        return result

    if target == 'harmonyos':
        result = HARMONYOS_TEMPLATE
        result = result.replace(
            'const MASK: number[] = [];',
            f'const MASK: number[] = [{_format_int_list(mask_bytes)}];',
            1,
        )
        result = result.replace(
            'const MASKED_ID: number[] = [];',
            f'const MASKED_ID: number[] = [{_format_int_list(masked_id)}];',
            1,
        )
        result = result.replace(
            'const MASKED_MATERIAL: number[] = [];',
            f'const MASKED_MATERIAL: number[] = [{_format_int_list(masked_material)}];',
            1,
        )
        return result

    if target == 'switch':
        result = SWITCH_TEMPLATE
        result = result.replace(
            'static const std::vector<std::string> kHashes = {};',
            f'static const std::vector<std::string> kHashes = {{"{pinned_sha256}"}};',
            1,
        )
        result = result.replace(
            'static const std::vector<uint8_t> kMask = {};',
            f'static const std::vector<uint8_t> kMask = {{{_format_int_list(mask_bytes)}}};',
            1,
        )
        result = result.replace(
            'static const std::vector<uint8_t> kMaskedId = {};',
            f'static const std::vector<uint8_t> kMaskedId = {{{_format_int_list(masked_id)}}};',
            1,
        )
        result = result.replace(
            'static const std::vector<uint8_t> kMaskedMaterial = {};',
            f'static const std::vector<uint8_t> kMaskedMaterial = {{{_format_int_list(masked_material)}}};',
            1,
        )
        return result

    raise ValueError(f'Unknown target: {target}')


def _write_atomic(path, text):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    mode = path.stat().st_mode & 0o777 if path.exists() else 0o644
    temporary = None
    try:
        with tempfile.NamedTemporaryFile(
            mode='w', encoding='utf-8', dir=path.parent, prefix='.signing-', delete=False,
        ) as handle:
            temporary = Path(handle.name)
            handle.write(text)
        temporary.chmod(mode)
        temporary.replace(path)
    finally:
        if temporary is not None:
            temporary.unlink(missing_ok=True)


def _change_build_lock(lock, *, acquire):
    if os.name == 'nt':
        import msvcrt
        lock.seek(0)
        operation = msvcrt.LK_NBLCK if acquire else msvcrt.LK_UNLCK
        msvcrt.locking(lock.fileno(), operation, 1)
    else:
        import fcntl
        operation = fcntl.LOCK_EX | fcntl.LOCK_NB if acquire else fcntl.LOCK_UN
        fcntl.flock(lock.fileno(), operation)


@contextmanager
def exclusive_native_signing_build(root=ROOT):
    path = Path(root) / 'build' / 'native-signing-build.lock'
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open('a+b') as lock:
        if path.stat().st_size == 0:
            lock.write(b'0')
            lock.flush()
        try:
            _change_build_lock(lock, acquire=True)
        except OSError:
            raise RuntimeError(
                'Another build is configuring native signing; wait for it to finish'
            ) from None
        try:
            yield
        finally:
            _change_build_lock(lock, acquire=False)


def _resolve_targets(target):
    return TARGETS if target == 'all' else (target,)


def inject_targets(
    target, root=ROOT, config_path=None, pin_file=PIN_FILE, require=False, local_source=False
):
    if local_source and is_ci():
        raise ValueError('Local source override is forbidden in CI environments')
    decoded = load_configuration(root=root, config_path=config_path)
    if decoded is None:
        if require or requires_signing_in_env():
            raise ValueError('Missing HONGGUO_SIGNING_CONFIG or publicinfo/THLRedGuo-signing.json')
        print('[NOTE] 未提供 HONGGUO_SIGNING_CONFIG，保持原生未配置签名模板。', flush=True)
        return False
    if local_source:
        pinned = compute_local_source_sha256(root=root)
        print(f'[INFO] 本地调试模式：锁定当前本地脚本 SHA-256 ({pinned})', flush=True)
    else:
        pinned = read_pinned_sha256(pin_file)
    for item in _resolve_targets(target):
        path = target_path(item, root=root)
        _write_atomic(path, render_injected(item, decoded, pinned))
        print(f'[INFO] 已临时写入 {item} 原生签名配置', flush=True)
    return True


def restore_targets(target, root=ROOT):
    for item in _resolve_targets(target):
        path = target_path(item, root=root)
        _write_atomic(path, clean_template(item))


def verify_clean_targets(target, root=ROOT):
    for item in _resolve_targets(target):
        path = target_path(item, root=root)
        if not path.is_file():
            raise ValueError(f'Missing native signing file: {path}')
        if path.read_text(encoding='utf-8') != clean_template(item):
            raise ValueError(f'Native signing file is not restored to clean template: {item}')


def _interrupt_build(signum, frame):
    raise SystemExit(128 + signum)


@contextmanager
def prepared_native_signing(target, root=ROOT, pin_file=PIN_FILE, require=False):
    root = Path(root)
    with exclusive_native_signing_build(root):
        restore_targets(target, root=root)
        injected = False
        handlers = {}
        if threading.current_thread() is threading.main_thread():
            for name in ['SIGINT', 'SIGTERM']:
                signum = getattr(signal, name, None)
                if signum is not None:
                    handlers[signum] = signal.getsignal(signum)
                    signal.signal(signum, _interrupt_build)
        try:
            injected = inject_targets(target, root=root, pin_file=pin_file, require=require)
            yield injected
        finally:
            try:
                restore_targets(target, root=root)
            finally:
                for signum, handler in handlers.items():
                    signal.signal(signum, handler)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=['inject', 'restore', 'verify-clean'])
    parser.add_argument('--target', choices=[*TARGETS, 'all'], default='all')
    parser.add_argument('--config', type=Path)
    parser.add_argument('--require', action='store_true')
    parser.add_argument('--local-source', action='store_true')
    options = parser.parse_args()
    try:
        if options.local_source and options.action != 'inject':
            raise ValueError('--local-source is only supported with inject')
        if options.action == 'inject':
            inject_targets(
                options.target,
                config_path=options.config,
                require=options.require,
                local_source=options.local_source,
            )
        elif options.action == 'restore':
            restore_targets(options.target)
        else:
            verify_clean_targets(options.target)
    except (OSError, ValueError, RuntimeError) as error:
        raise SystemExit('Native signing configuration error: ' + str(error)) from None


if __name__ == '__main__':
    main()
