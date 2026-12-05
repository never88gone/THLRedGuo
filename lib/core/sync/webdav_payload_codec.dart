import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import 'package:THLRedLook/core/store/follow_state.dart';
import 'package:THLRedLook/core/sync/cloud_sync_merger.dart';
import 'package:THLRedLook/core/sync/icloud_payload_codec.dart';
import 'package:THLRedLook/models/catalog/models.dart';

class WebDavSyncFailure implements Exception {
  const WebDavSyncFailure(this.message, [this.code = 'WEBDAV_ERROR']);
  final String message;
  final String code;

  @override
  String toString() => message;
}

class WebDavPayloadCodec {
  const WebDavPayloadCodec._();

  static const String formatId = 'thl_webdav_sync';
  static const int currentVersion = 1;
  static const int defaultPbkdf2Iterations = 100000;
  static const int maxHistoryCount = 200;

  static final _aesGcm = AesGcm.with256bits();
  static final _random = Random.secure();

  static Future<SecretKey> _deriveKey(
    String passphrase,
    List<int> salt,
    int iterations,
  ) async {
    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: 256,
    );
    return pbkdf2.deriveKeyFromPassword(password: passphrase, nonce: salt);
  }

  static Future<String> encodePayload({
    required List<WatchEntry> history,
    required Map<String, Drama> favorites,
    required Map<String, FollowState> followStates,
    required Map<String, int> deletedFollows,
    required Map<String, int> deletedHistory,
    required String source,
    required bool danmaku,
    required int settingsUpdatedAtMs,
    String deviceName = '',
    String? passphrase,
    int pbkdf2Iterations = defaultPbkdf2Iterations,
  }) async {
    final trimmedHistory = history.take(maxHistoryCount).toList();
    final orderedDramas = favorites.values.toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    final followKeys = followStates.keys.toList()..sort();
    final delFKeys = deletedFollows.keys.toList()..sort();
    final delHKeys = deletedHistory.keys.toList()..sort();

    final body = <String, dynamic>{
      'format': formatId,
      'version': currentVersion,
      'encrypted': false,
      'history': trimmedHistory.map((e) => e.toJson()).toList(),
      'dramas': orderedDramas.map((d) => d.toJson()).toList(),
      'follows': {for (final k in followKeys) k: followStates[k]!.status.name},
      if (deletedFollows.isNotEmpty)
        'deletedFollows': {for (final k in delFKeys) k: deletedFollows[k]},
      if (deletedHistory.isNotEmpty)
        'deletedHistory': {for (final k in delHKeys) k: deletedHistory[k]},
      'settings': {
        'source': source,
        'danmaku': danmaku,
        'updatedAt': DateTime.fromMillisecondsSinceEpoch(
          settingsUpdatedAtMs,
          isUtc: true,
        ).toIso8601String(),
      },
      'meta': {
        if (deviceName.isNotEmpty) 'device': deviceName,
        'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
      },
    };

    final jsonText = jsonEncode(body);
    final secret = passphrase?.trim() ?? '';
    if (secret.isEmpty) return jsonText;

    final salt = List<int>.generate(16, (_) => _random.nextInt(256));
    final nonce = List<int>.generate(12, (_) => _random.nextInt(256));
    final key = await _deriveKey(secret, salt, pbkdf2Iterations);
    final secretBox = await _aesGcm.encrypt(
      utf8.encode(jsonText),
      secretKey: key,
      nonce: nonce,
    );
    final combined = <int>[...secretBox.cipherText, ...secretBox.mac.bytes];
    return jsonEncode({
      'format': formatId,
      'version': currentVersion,
      'encrypted': true,
      'kdf': 'pbkdf2-sha256',
      'iterations': pbkdf2Iterations,
      'cipher': 'aes-256-gcm',
      'salt': base64Encode(salt),
      'nonce': base64Encode(nonce),
      'ciphertext': base64Encode(combined),
    });
  }

  static Future<({CloudSyncRemoteState state, bool wasEncrypted})> decodePayload(
    String raw, {
    String? passphrase,
  }) async {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return (
        state: const CloudSyncRemoteState(
          history: [],
          follows: {},
          dramas: [],
          deletedFollows: {},
          deletedHistory: {},
        ),
        wasEncrypted: false,
      );
    }
    final dynamic decoded;
    try {
      decoded = jsonDecode(trimmed);
    } catch (_) {
      throw const WebDavSyncFailure('云端同步文件不是有效的 JSON 格式', 'INVALID_FORMAT');
    }
    if (decoded is! Map) {
      throw const WebDavSyncFailure('云端同步文件结构无效', 'INVALID_FORMAT');
    }
    var map = Map<String, dynamic>.from(decoded);
    var wasEncrypted = false;

    if (map['encrypted'] == true) {
      wasEncrypted = true;
      final secret = passphrase?.trim() ?? '';
      if (secret.isEmpty) {
        throw const WebDavSyncFailure(
          '云端备份已启用端到端加密，请输入同步密码后重试',
          'ENCRYPTION_PASSWORD_REQUIRED',
        );
      }
      if (map['cipher'] != 'aes-256-gcm' || map['kdf'] != 'pbkdf2-sha256') {
        throw const WebDavSyncFailure('不支持的云端加密算法格式', 'UNSUPPORTED_CIPHER');
      }
      final saltRaw = map['salt']?.toString() ?? '';
      final nonceRaw = map['nonce']?.toString() ?? '';
      final cipherRaw = map['ciphertext']?.toString() ?? '';
      final iterations = (map['iterations'] as num?)?.toInt() ?? 0;
      if (saltRaw.isEmpty ||
          nonceRaw.isEmpty ||
          cipherRaw.isEmpty ||
          iterations < 1000 ||
          iterations > 1000000) {
        throw const WebDavSyncFailure('云端加密头参数无效', 'INVALID_FORMAT');
      }
      final salt = base64Decode(saltRaw);
      final nonce = base64Decode(nonceRaw);
      final combined = base64Decode(cipherRaw);
      if (combined.length <= 16) {
        throw const WebDavSyncFailure('云端密文数据损坏', 'INVALID_FORMAT');
      }
      final cipherBytes = combined.sublist(0, combined.length - 16);
      final macBytes = combined.sublist(combined.length - 16);
      final key = await _deriveKey(secret, salt, iterations);
      try {
        final plainBytes = await _aesGcm.decrypt(
          SecretBox(cipherBytes, nonce: nonce, mac: Mac(macBytes)),
          secretKey: key,
        );
        final inner = jsonDecode(utf8.decode(plainBytes));
        if (inner is! Map) {
          throw const WebDavSyncFailure('解密后的同步内容无效', 'INVALID_FORMAT');
        }
        map = Map<String, dynamic>.from(inner);
      } on WebDavSyncFailure {
        rethrow;
      } catch (_) {
        throw const WebDavSyncFailure(
          '加密口令错误或云端数据已损坏，无法解密',
          'ENCRYPTION_WRONG_PASSWORD',
        );
      }
    }

    final historyRaw = map['history'] is List
        ? jsonEncode(map['history'])
        : null;
    final historyDecoded = ICloudPayloadCodec.decodeHistory(
      historyRaw,
      maxHistoryCount,
    );

    final followsObj = <String, dynamic>{
      if (map['follows'] is Map) 'follows': map['follows'],
      if (map['dramas'] is List) 'dramas': map['dramas'],
      if (map['deletedFollows'] != null)
        'deletedFollows': map['deletedFollows'],
      if (map['deletedHistory'] != null)
        'deletedHistory': map['deletedHistory'],
    };
    final outFollows = <String, FollowState>{};
    final outDramas = <Drama>[];
    final outDelFollows = <String, int>{};
    final outDelHistory = <String, int>{};
    final dramasSkipped = ICloudPayloadCodec.decodeFollows(
      jsonEncode(followsObj),
      outFollows: outFollows,
      outDramas: outDramas,
      outDeletedFollows: outDelFollows,
      outDeletedHistory: outDelHistory,
    );

    String? remoteSource;
    bool? remoteDanmaku;
    int remoteSettingsUpdatedAtMs = 0;
    final extraSettings = <String, dynamic>{};
    if (map['settings'] is Map) {
      final sMap = Map<String, dynamic>.from(map['settings'] as Map);
      extraSettings.addAll(sMap);
      remoteSource = sMap['source'] as String?;
      remoteDanmaku = sMap['danmaku'] as bool?;
      final updatedRaw = sMap['updatedAt'];
      if (updatedRaw is String && updatedRaw.isNotEmpty) {
        remoteSettingsUpdatedAtMs =
            DateTime.tryParse(updatedRaw)?.toUtc().millisecondsSinceEpoch ?? 0;
      } else if (updatedRaw is num) {
        remoteSettingsUpdatedAtMs = updatedRaw.toInt();
      }
    }

    return (
      state: CloudSyncRemoteState(
        history: historyDecoded.history,
        follows: outFollows,
        dramas: outDramas,
        deletedFollows: outDelFollows,
        deletedHistory: outDelHistory,
        source: remoteSource,
        danmaku: remoteDanmaku,
        settingsUpdatedAtMs: remoteSettingsUpdatedAtMs,
        extraSettings: extraSettings,
        historySkipped: historyDecoded.skipped,
        dramasSkipped: dramasSkipped,
      ),
      wasEncrypted: wasEncrypted,
    );
  }
}
