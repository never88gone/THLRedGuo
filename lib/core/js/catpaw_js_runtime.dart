import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_js/flutter_js.dart';
import 'package:http/http.dart' as http;
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'hongguo_guest_session.dart';
import '../account/hongguo_account_session.dart';
import 'hongguo_playback_profile.dart';
import 'hongguo_signing_config.dart';
import 'safe_jscore_runtime.dart';

import 'package:THLRedLook/core/diagnostics/source_diagnostics.dart';
import 'package:THLRedLook/utils/media/cover_decoder.dart';

final _aesCbcHost = AesCbc.with128bits(macAlgorithm: MacAlgorithm.empty);

Uint8List _unwrapAsciiCipherBytes(Uint8List raw) {
  if (raw.isEmpty) return raw;
  for (var i = 0; i < raw.length; i++) {
    if (raw[i] > 0x7F) return raw;
  }
  final text = ascii.decode(raw, allowInvalid: true).trim();
  if (text.isEmpty) return raw;
  if (text.length >= 32 &&
      text.length.isEven &&
      RegExp(r'^[0-9a-fA-F]+$').hasMatch(text)) {
    final out = Uint8List(text.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(text.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }
  final compact = text.replaceAll(RegExp(r'\s+'), '');
  if (compact.length > 20 &&
      RegExp(r'^[A-Za-z0-9+/\-_]+={0,2}$').hasMatch(compact)) {
    try {
      var normalized = compact.replaceAll('-', '+').replaceAll('_', '/');
      while (normalized.length % 4 != 0) {
        normalized += '=';
      }
      final decoded = base64.decode(normalized);
      if (decoded.isNotEmpty && decoded.length % 16 == 0) {
        return Uint8List.fromList(decoded);
      }
    } catch (_) {}
  }
  return raw;
}

String _mimeFromImageBytes(Uint8List bytes) =>
    switch (detectImageExtension(bytes)) {
      '.jpg' => 'image/jpeg',
      '.png' => 'image/png',
      '.gif' => 'image/gif',
      '.webp' => 'image/webp',
      _ => '',
    };

Future<({Uint8List bytes, String mimeType})> _decryptAesCbcPayload({
  required Uint8List raw,
  required Uint8List keyBytes,
  required Uint8List ivBytes,
  required bool passthroughPlainImage,
  required bool unwrapAsciiEncoding,
}) async {
  if (raw.isEmpty) {
    throw const FormatException('密文响应体为空');
  }
  if (passthroughPlainImage) {
    final plainMime = _mimeFromImageBytes(raw);
    if (plainMime.isNotEmpty) {
      return (bytes: raw, mimeType: plainMime);
    }
  }
  if (keyBytes.length != 16 || ivBytes.length != 16) {
    throw const FormatException('AES 密钥或 IV 长度必须为 16 字节');
  }
  final cipher = unwrapAsciiEncoding ? _unwrapAsciiCipherBytes(raw) : raw;
  if (cipher.isEmpty || cipher.length % 16 != 0) {
    throw const FormatException('AES 密文长度异常');
  }
  final plain = await _aesCbcHost.decrypt(
    SecretBox(cipher, nonce: ivBytes, mac: Mac.empty),
    secretKey: SecretKey(keyBytes),
  );
  final out = Uint8List.fromList(plain);
  final mimeType = _mimeFromImageBytes(out);
  if (mimeType.isEmpty) {
    throw const FormatException('解密结果非有效图像格式');
  }
  return (bytes: out, mimeType: mimeType);
}

class CatPawHomeResult {
  final List<Map<String, dynamic>> classes;
  final List<Map<String, dynamic>> filters;
  const CatPawHomeResult({required this.classes, required this.filters});
}

class CatPawCategoryResult {
  final int page;
  final int pageCount;
  final int limit;
  final int total;
  final List<Map<String, dynamic>> list;
  final bool hasMore;
  final String updatedText;

  const CatPawCategoryResult({
    required this.page,
    this.pageCount = 1,
    this.limit = 20,
    this.total = 0,
    required this.list,
    required this.hasMore,
    this.updatedText = '',
  });
}

typedef CatPawCatalogResult = CatPawCategoryResult;

class CatPawDetailResult {
  final Map<String, dynamic> vod;
  const CatPawDetailResult({required this.vod});
}

class CatPawPlayResult {
  final String url;
  final Map<String, String> header;
  final int parse;
  final int quality;
  final List<int> qualities;
  final String decryptionKey;
  final int mediaBytes;
  final int expiresAt;
  final String danmakuId;
  final String errorCode;
  const CatPawPlayResult({
    required this.url,
    required this.header,
    this.parse = 0,
    this.quality = 0,
    this.qualities = const [],
    this.decryptionKey = '',
    this.mediaBytes = 0,
    this.expiresAt = 0,
    this.danmakuId = '',
    this.errorCode = '',
  });
}

class CatPawSourceFailure implements Exception {
  const CatPawSourceFailure(this.message, {required this.code});
  final String message;
  final String code;
  factory CatPawSourceFailure.playback(String code) {
    final normalized = RegExp(r'^[A-Za-z0-9_.-]{1,64}$').hasMatch(code)
        ? code
        : 'NO_STREAM';
    final message = switch (normalized) {
      'cancelled' => '播放请求已取消',
      'MISSING_EPISODE' => '官方接口暂未返回本集编号',
      'BUSINESS_REJECTED' => '官方接口暂未允许读取本集',
      'SECURITY_BLOCKED' => '本集片源地址未通过校验',
      'MISSING_MODEL' => '官方接口暂未返回本集片源',
      'MEDIA_REJECTED' => '本集媒体地址暂不可用，请重试',
      'MEDIA_URL_EXPIRED' => '本集媒体地址已经过期，请重新获取',
      'MEDIA_HTTP_403' => '本集媒体节点拒绝了当前地址，请重新获取播放地址',
      'HTTP_403' => '官方播放接口拒绝当前请求，请导出诊断报告',
      'HTTP_429' => '官方播放接口请求过于频繁，请稍后再试',
      'INVALID_RESPONSE' => '官方接口返回的播放数据无效',
      'EMPTY_RESPONSE' => '官方播放接口连接成功，但没有返回播放数据',
      'RESPONSE_NOT_UTF8' => '官方播放接口返回了无法解码的数据',
      'GUEST_REGISTRATION_FAILED' => '官方访客会话初始化失败，请重试',
      'SOURCE_INIT_FAILED' => '数据源初始化失败，请导出诊断报告',
      'SOURCE_CONFIGURATION_MISSING' => '当前数据源缺少播放配置，请导出诊断报告',
      'LOCAL_PROFILE_REQUIRED' ||
      'LOCAL_PROFILE_INVALID' => '数据源签名配置不可用，请更新数据源后重试',
      'LOCAL_PROFILE_UNAVAILABLE' => '本机签名缓存暂不可访问，请稍后重试',
      _ => '站源暂未返回本集可播放地址，请重试',
    };
    return CatPawSourceFailure(message, code: normalized);
  }
  @override
  String toString() => message;
}

class CatPawSearchResult {
  final List<Map<String, dynamic>> list;
  final int page;
  final int pageCount;
  final bool hasMore;
  const CatPawSearchResult({
    required this.list,
    this.page = 1,
    this.pageCount = 1,
    this.hasMore = false,
  });
}

class CatPawJsRuntime {
  static Future<void> preloadDeviceSession() =>
      HongguoGuestSession.shared.preload();
  static String? get cachedDeviceSession => HongguoGuestSession.shared.value;
  static void resetDeviceSessionForTesting([String? session]) =>
      HongguoGuestSession.shared.resetForTesting(session);

  JavascriptRuntime? _runtime;
  JavascriptRuntime get _rt => _runtime!;
  final http.Client _httpClient;
  final bool _isOwnedClient;
  final SourceDiagnostics diagnostics;
  final String diagnosticContext;
  final bool persistentDeviceSession;
  final bool enableHongguoBindings;
  final bool trustOfficialScriptForTesting;
  SourceDiagnosticEntry? _lastSearchTrace;
  String? _injectedDeviceSession;
  DateTime? _injectedDeviceCreatedAt;
  bool _officialSource = false;
  bool _trustedAccountSource = false;
  String _sourceStatus = '';
  bool _accountActive = false;
  int _guestRevision = -1;
  int _activeAccountRevision = 0;
  int _successfulPlaybackResolves = 0;
  DateTime? _lastSuccessfulPlayback;
  int _evaluationSequence = 0;
  List<SourceDiagnosticEntry> _modelResponses = [];
  final HongguoGuestSession guestSessions;
  final Map<String, Uint8List> _blobs = {};
  int _blobSeq = 0;
  final Map<int, Completer<dynamic>> _concurrentTasks = {};
  bool _concurrentPumpRunning = false;
  Completer<void>? _pumpWakeup;
  Completer<void>? _evalWakeup;
  final List<({int cancellation, void Function() run})> _pendingJsCallbacks =
      [];
  bool _ready = false;
  bool _localProfileUnavailable = false;
  bool _supportsSigningCache = false;
  bool _isDisposed = false;
  bool _cleanedUp = false;
  final Set<Completer<void>> _requestAborts = {};
  int _activeRequests = 0;
  int _activeEvals = 0;
  int _cancellation = 0;
  Completer<void> _cancelSignal = Completer<void>();
  Completer<void>? _drainCompleter;
  Completer<void>? _evalDrainCompleter;

  CatPawJsRuntime([
    http.Client? client,
    SourceDiagnostics? recorder,
    String diagnosticContext = '日常使用',
    bool persistentDeviceSession = true,
  ]) : this.configured(
         client: client,
         recorder: recorder,
         diagnosticContext: diagnosticContext,
         persistentDeviceSession: persistentDeviceSession,
       );

  CatPawJsRuntime.configured({
    http.Client? client,
    SourceDiagnostics? recorder,
    this.diagnosticContext = '日常使用',
    this.persistentDeviceSession = true,
    this.enableHongguoBindings = true,
    @visibleForTesting this.trustOfficialScriptForTesting = false,
    HongguoGuestSession? guestSessions,
  }) : _httpClient = client ?? http.Client(),
       _isOwnedClient = client == null,
       diagnostics = recorder ?? SourceDiagnostics.shared,
       guestSessions = guestSessions ?? HongguoGuestSession.shared;

  bool get isReady => _ready;
  String get sourceStatus => _sourceStatus;
  bool get isDisposed => _isDisposed;
  bool get localProfileUnavailable => _localProfileUnavailable;
  bool get _usesPersistentGuest =>
      _trustedAccountSource &&
      persistentDeviceSession &&
      !HongguoAccountSession.shared.loggedIn;
  bool get hasPendingWork =>
      _activeRequests > 0 ||
      _activeEvals > 0 ||
      _concurrentTasks.isNotEmpty ||
      _concurrentPumpRunning;

  JsEvalResult _safeEvaluate(String code) {
    final runtime = _runtime;
    if (_isDisposed || runtime == null) {
      return JsEvalResult('ERROR: runtime disposed', null, isError: true);
    }
    return runtime.evaluate(code);
  }

  void _safeExecutePendingJob() {
    final runtime = _runtime;
    if (_isDisposed || runtime == null) return;
    runtime.executePendingJob();
  }

  void _dispatchResolvePayload(
    String payloadFn,
    String legacyFn,
    Object? id,
    Map<String, dynamic> resp,
  ) {
    final runtime = _runtime;
    if (_isDisposed || runtime == null) return;
    if (runtime is SafeJavascriptCoreRuntime) {
      final encoded = jsonEncode({'id': id, 'resp': resp});
      runtime.callGlobalWithJson(payloadFn, encoded);
      return;
    }
    final safeJson = jsonEncode(
      resp,
    ).replaceAll('\u2028', '\\u2028').replaceAll('\u2029', '\\u2029');
    runtime.evaluate('$legacyFn($id, $safeJson);');
  }

  void _enqueueJsCallback(int cancellation, void Function() action) {
    if (_isDisposed || cancellation != _cancellation) return;
    _pendingJsCallbacks.add((cancellation: cancellation, run: action));
    _notifyEvalWakeup();
    _notifyConcurrentPump();
  }

  void _flushPendingJsCallbacks(int cancellation) {
    if (_pendingJsCallbacks.isEmpty) return;
    final batch = List<({int cancellation, void Function() run})>.from(
      _pendingJsCallbacks,
    );
    _pendingJsCallbacks.clear();
    for (final entry in batch) {
      if (_isDisposed || _runtime == null) break;
      if (entry.cancellation != _cancellation ||
          entry.cancellation != cancellation) {
        continue;
      }
      entry.run();
    }
  }

  void _notifyEvalWakeup() {
    final wakeup = _evalWakeup;
    if (wakeup != null && !wakeup.isCompleted) {
      wakeup.complete();
    }
  }

  String _putBlob(Uint8List bytes) {
    final id = 'blob_${++_blobSeq}';
    _blobs[id] = bytes;
    while (_blobs.length > 128) {
      _blobs.remove(_blobs.keys.first);
    }
    return id;
  }

  Uint8List? takeBlob(String blobId) => _blobs.remove(blobId);

  Future<void> init(String script) async {
    if (_isDisposed) throw StateError('CatPawJsRuntime 已被释放');
    _localProfileUnavailable = false;
    _supportsSigningCache = false;
    _trustedAccountSource = false;
    _sourceStatus = '';
    if (enableHongguoBindings && persistentDeviceSession) {
      await guestSessions.preload();
      if (_isDisposed) throw StateError('CatPawJsRuntime 已被释放');
    }
    _runtime = (Platform.isIOS || Platform.isMacOS)
        ? SafeJavascriptCoreRuntime()
        : getJavascriptRuntime(xhr: false);
    _injectGlobals();
    final result = _rt.evaluate(script);
    if (result.isError) {
      throw Exception('JS 脚本加载失败: ${result.rawResult}');
    }
    final builtInSigning =
        _rt
            .evaluate('globalThis.__hongguoHasBuiltInSigning === true')
            .stringResult ==
        'true';
    if (enableHongguoBindings &&
        HongguoPlaybackProfile.supported &&
        !builtInSigning) {
      final bundled = await rootBundle.loadString('assets/sources/hongguo.js');
      if (_isDisposed) throw StateError('CatPawJsRuntime 已被释放');
      if (sha256.convert(utf8.encode(script)) ==
          sha256.convert(utf8.encode(bundled))) {
        _supportsSigningCache = true;
        await _refreshSigningCache();
        if (_isDisposed) throw StateError('CatPawJsRuntime 已被释放');
      }
    }
    _officialSource =
        enableHongguoBindings &&
        _rt
                .evaluate(
                  'typeof spider !== "undefined" && spider.meta ? String(spider.meta.id) : ""',
                )
                .stringResult ==
            'hongguo';
    if (_officialSource) {
      try {
        final bundled = await rootBundle.loadString(
          'assets/sources/hongguo.js',
        );
        if (_isDisposed) throw StateError('CatPawJsRuntime 已被释放');
        final scriptHash = sha256.convert(utf8.encode(script)).toString();
        final bundledHash = sha256.convert(utf8.encode(bundled)).toString();
        final pinned = HongguoSigningConfig.pinnedSourceSha256;
        _trustedAccountSource =
            scriptHash == bundledHash &&
            (pinned.isEmpty || scriptHash == pinned);
        final match = scriptHash != bundledHash
            ? '与内置脚本不同'
            : !_trustedAccountSource
            ? '与发布指纹不同'
            : '内置脚本一致';
        _sourceStatus = '运行脚本 ${scriptHash.substring(0, 12)}（$match）';
      } catch (_) {
        _trustedAccountSource = false;
        _sourceStatus = '内置脚本校验不可用';
      }
    }
    if (enableHongguoBindings &&
        (_trustedAccountSource || trustOfficialScriptForTesting)) {
      final signing = HongguoSigningConfig.current();
      if (signing != null) {
        _rt.evaluate(
          'Object.defineProperty(globalThis,"__native_hongguo_signing_config",{value:function(){return{id:${jsonEncode(signing.id)},material:${jsonEncode(signing.material)}};},writable:false,enumerable:false,configurable:false});',
        );
      }
    }
    if (_isDisposed) throw StateError('CatPawJsRuntime 已被释放');
    if (_trustedAccountSource) {
      final bridge = _rt.evaluate(
        'typeof globalThis.__native_hongguo_signing_config === "function"',
      );
      final state = bridge.isError
          ? '检查失败'
          : bridge.stringResult == 'true'
          ? '已注册'
          : '未注册';
      _sourceStatus += '；原生配置桥接$state';
    }
    _ready = true;
  }

  Future<Map<String, dynamic>> accountRequest(
    String action,
    Map<String, dynamic> payload,
  ) async {
    if (!_trustedAccountSource) {
      throw const HongguoAccountFailure('当前数据源不支持安全账号接入');
    }
    final value = await _evalAsync(
      'spider.accountRequest(${jsonEncode(action)}, ${jsonEncode(payload)})',
      operation: '账号请求准备',
    );
    if (value is! Map) throw const HongguoAccountFailure('账号请求格式无效');
    return Map<String, dynamic>.from(value);
  }

  Map<String, dynamic> accountParse(String action, String body) {
    _assertReady();
    if (!_trustedAccountSource) {
      throw const HongguoAccountFailure('当前数据源不支持安全账号接入');
    }
    final runtime = _rt;
    final expr =
        'spider.accountParse(${jsonEncode(action)}, ${jsonEncode(body)})';
    final value = runtime is SafeJavascriptCoreRuntime
        ? runtime.evaluateObjectAsJson(expr)
        : runtime.evaluate('JSON.stringify($expr)');
    if (value.isError) {
      if (value.stringResult.contains(
        'ACCOUNT_SECONDARY_VERIFICATION_REQUIRED',
      )) {
        throw const HongguoAccountFailure(
          '请在红果 App 完成账号安全验证后使用扫码登录',
          'SECONDARY_VERIFICATION_REQUIRED',
        );
      }
      if (value.stringResult.contains('ACCOUNT_CHALLENGE_REQUIRED')) {
        throw const HongguoAccountFailure(
          '红果要求额外安全验证，请使用红果 App 扫码登录',
          'CHALLENGE_REQUIRED',
        );
      }
      final code = RegExp(
        r'ACCOUNT_BUSINESS_(-?[0-9]{1,9})',
      ).firstMatch(value.stringResult)?.group(1);
      if (code != null) {
        if (action == 'creatorFollow' && code == '103012') {
          throw const HongguoAccountFailure(
            '红果安全校验未通过（103012），请稍后重试',
            'BUSINESS_103012',
          );
        }
        if (action == 'subscribeAction' && code == '101144') {
          throw const HongguoAccountFailure(
            '红果预约安全校验未通过（101144），请稍后重试',
            'BUSINESS_101144',
          );
        }
        throw HongguoAccountFailure('官方账号请求失败（错误码 $code）', 'BUSINESS_$code');
      }
      if (const {
        'socialDetail',
        'creatorList',
        'likeUpdate',
        'creatorFollow',
        'followingCreators',
        'creatorWorks',
        'likedVideos',
        'creatorProfile',
        'commentList',
        'commentReplyList',
        'subscribeList',
        'subscribeAction',
        'subscribeDelete',
      }.contains(action)) {
        throw const HongguoAccountFailure(
          '官方互动数据暂不可用，请刷新后重试',
          'INVALID_RESPONSE',
        );
      }
      throw const HongguoAccountFailure('账号校验失败，请重新扫码或稍后重试');
    }
    return Map<String, dynamic>.from(jsonDecode(value.stringResult) as Map);
  }

  Future<void> _refreshSigningCache() async {
    if (!_supportsSigningCache || _isDisposed) return;
    try {
      final profile = await HongguoPlaybackProfile.runtimeConfiguration();
      if (_isDisposed) return;
      _localProfileUnavailable = false;
      if (profile != null) {
        _rt.evaluate("""
try {
  globalThis.__hongguoUseLocalApkProfile(${jsonEncode(profile)});
} catch (_) { globalThis.__hongguoProfileErrorCode = 'LOCAL_PROFILE_INVALID'; }
""");
      }
    } catch (error) {
      if (_isDisposed) return;
      _localProfileUnavailable =
          error is! PlatformException || error.code != 'LOCAL_PROFILE_INVALID';
    }
  }

  void dispose() {
    if (_isDisposed) return;
    cancelPending();
    _isDisposed = true;
    _ready = false;
    _blobs.clear();

    if (_activeRequests == 0 && _activeEvals == 0) {
      _cleanup();
    } else {
      final futures = <Future<void>>[];
      if (_activeRequests > 0) {
        _drainCompleter ??= Completer<void>();
        futures.add(_drainCompleter!.future);
      }
      if (_activeEvals > 0) {
        _evalDrainCompleter ??= Completer<void>();
        futures.add(_evalDrainCompleter!.future);
      }
      Future.wait(futures).whenComplete(() {
        _cleanup();
      });
    }
  }

  void cancelPending() {
    if (_isDisposed || !_ready || _runtime == null) return;
    _cancellation++;
    _cancelSignal.complete();
    _cancelSignal = Completer<void>();
    _pendingJsCallbacks.clear();
    for (final completer in _concurrentTasks.values) {
      if (!completer.isCompleted) {
        completer.completeError(CatPawSourceFailure.playback('cancelled'));
      }
    }
    _concurrentTasks.clear();
    _blobs.clear();
    _safeEvaluate(r'''
globalThis.__hongguoCancelled = true;
Object.keys(globalThis.__fetchWaiters || {}).forEach(function(id) { __rejectFetch(id, 'CANCELLED'); });
globalThis.__fetchPendingQueue = [];
Object.keys(globalThis.__cryptoWaiters || {}).forEach(function(id) { __rejectCrypto(id, 'CANCELLED'); });
globalThis.__cryptoPendingQueue = [];
''');
    _safeExecutePendingJob();
    for (final abort in _requestAborts.toList()) {
      if (!abort.isCompleted) abort.complete();
    }
    _notifyEvalWakeup();
    _notifyConcurrentPump();
  }

  void _cleanup() {
    if (_cleanedUp) return;
    _cleanedUp = true;
    _pendingJsCallbacks.clear();
    final runtime = _runtime;
    _runtime = null;
    try {
      runtime?.dispose();
    } catch (_) {}
    if (_isOwnedClient) {
      _httpClient.close();
    }
  }

  void _injectGlobals() {
    final random = Random.secure();
    final entropy = List.generate(
      64,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    _rt.evaluate('globalThis.__hongguoEntropy = ${jsonEncode(entropy)};');
    _rt.evaluate(r'''
var JSON = JSON || {};
if (!JSON.stringify) JSON.stringify = function(o) { return "{}"; };
if (!JSON.parse) JSON.parse = function(s) { return {}; };
(function() {
  var nativeParse = JSON.parse;
  JSON.parse = function(text, reviver) {
    if (typeof text === 'string' && /\d{15,}/.test(text)) {
      var parts = [];
      var copied = 0;
      var quoted = false;
      var escaped = false;
      var numberCharacters = '0123456789.eE+-';
      for (var index = 0; index < text.length; index++) {
        var character = text[index];
        if (quoted) {
          if (escaped) escaped = false;
          else if (character === '\\') escaped = true;
          else if (character === '"') quoted = false;
          continue;
        }
        if (character === '"') {
          quoted = true;
          continue;
        }
        if (character !== '-' && (character < '0' || character > '9')) continue;
        var start = index;
        while (index < text.length && numberCharacters.indexOf(text[index]) >= 0) index++;
        var token = text.slice(start, index);
        if (/^-?[1-9]\d{14,}$/.test(token)) {
          parts.push(text.slice(copied, start), '"', token, '"');
          copied = index;
        }
        index--;
      }
      if (copied > 0) {
        parts.push(text.slice(copied));
        text = parts.join('');
      }
    }
    return nativeParse(text, reviver);
  };
})();
// 强制无条件覆盖 console，杜绝宿主注入有缺陷的 C 原生 sendMessage('ConsoleLog', ...) 回调
globalThis.console = {
  log: function() {},
  warn: function() {},
  error: function() {},
  info: function() {}
};
''');

    _rt.evaluate(_evalAsyncShim);
    _rt.evaluate(_fetchShim);
    _rt.evaluate(_cryptoShim);

    _rt.evaluate(r'''
globalThis.__pendingSavedDevice = null;
globalThis.__native_save_device = function(json) {
  if (json && typeof json === 'string') {
    globalThis.__pendingSavedDevice = json;
  }
};
''');
  }

  Future<Map<String, dynamic>> _executeFetch(
    Map<String, dynamic> params,
  ) async {
    if (_isDisposed) {
      return {'status': 0, 'headers': <String, String>{}, 'body': ''};
    }
    _activeRequests++;
    String url = '';
    bool? hasMedusa;
    int modelStatus = 0;
    Map<String, String> modelHeaders = const {};
    int? modelBodyBytes;
    final clock = Stopwatch()..start();
    var timedOut = false;
    try {
      url = params['url']?.toString() ?? '';
      final method = (params['method']?.toString() ?? 'GET').toUpperCase();
      final rawHeaders = params['headers'];
      final headers = <String, String>{};
      if (rawHeaders is Map) {
        rawHeaders.forEach((k, v) {
          if (k != null && v != null) headers[k.toString()] = v.toString();
        });
      }
      final body = params['body']?.toString();
      final bodyBase64 = params['bodyBase64']?.toString();

      final uri = Uri.parse(url);
      final account = enableHongguoBindings
          ? HongguoAccountSession.shared
          : null;
      final accountBusiness =
          enableHongguoBindings &&
          _officialSource &&
          HongguoAccountSession.businessUrl(uri);
      if (accountBusiness &&
          account != null &&
          _activeAccountRevision != account.revision) {
        throw const HongguoAccountFailure('账号已切换，请重试', 'CANCELLED');
      }
      if (accountBusiness && account != null && account.loggedIn) {
        if (!_trustedAccountSource) {
          throw const HongguoAccountFailure(
            '请更新官方数据源后使用账号',
            'ACCOUNT_SOURCE_UNTRUSTED',
          );
        }
        final cookie = account.headerFor(uri);
        if (cookie.isEmpty) {
          throw const HongguoAccountFailure(
            '账号登录态已过期，请重新扫码',
            'ACCOUNT_EXPIRED',
          );
        }
        headers['Cookie'] = cookie;
      }

      final officialMetadata =
          uri.scheme == 'https' &&
          (uri.host == 'reading.snssdk.com' ||
              uri.host.endsWith('.fqnovel.com')) &&
          {
            '/novel/player/video_detail/v1/',
            '/novel/player/multi_video_detail/v1/',
            '/reading/bookapi/directory/all_items/v',
            '/reading/bookapi/multi-detail/v1/',
            '/reading/bookapi/search/tab/v',
            '/reading/bookapi/bookmall/tab/v',
            '/reading/bookapi/bookmall/cell/change/v',
          }.contains(uri.path);
      final responseLimit = (officialMetadata ? 12 : 2) * 1024 * 1024;
      final abort = Completer<void>();
      _requestAborts.add(abort);
      final timeoutMs = ((params['timeoutMs'] as num?)?.toInt() ?? 20000).clamp(
        1,
        30000,
      );
      final timer = Timer(Duration(milliseconds: timeoutMs), () {
        timedOut = true;
        if (!abort.isCompleted) abort.complete();
      });
      late http.Response resp;
      try {
        final request =
            http.AbortableRequest(method, uri, abortTrigger: abort.future)
              ..headers.addAll(headers)
              ..followRedirects =
                  !(accountBusiness && (account?.loggedIn ?? false)) &&
                  params['redirect'] != 'manual';
        if (method != 'HEAD' && method != 'GET') {
          if (bodyBase64 != null && bodyBase64.isNotEmpty) {
            request.bodyBytes = base64Decode(bodyBase64);
          } else if (body != null) {
            request.body = body;
          }
        }
        if (enableHongguoBindings &&
            SourceDiagnostics.stageFor(uri) == '播放解析') {
          hasMedusa = request.headers['x-medusa']?.trim().isNotEmpty ?? false;
        }
        final response = await _httpClient
            .send(request)
            .timeout(Duration(milliseconds: timeoutMs));
        if (hasMedusa != null) {
          modelStatus = response.statusCode;
          modelHeaders = response.headers;
        }
        final bytes = BytesBuilder(copy: false);
        await for (final chunk in response.stream.timeout(
          Duration(milliseconds: timeoutMs),
        )) {
          if (hasMedusa != null) modelBodyBytes = bytes.length + chunk.length;
          if (bytes.length + chunk.length > responseLimit) {
            throw const FormatException('接口响应超过限制');
          }
          bytes.add(chunk);
        }
        if (hasMedusa != null) modelBodyBytes = bytes.length;
        resp = http.Response.bytes(
          bytes.takeBytes(),
          response.statusCode,
          headers: response.headers,
        );
      } finally {
        timer.cancel();
        _requestAborts.remove(abort);
        if (!abort.isCompleted) abort.complete();
      }

      if (accountBusiness &&
          account != null &&
          _activeAccountRevision != account.revision) {
        throw const HongguoAccountFailure('账号已切换，请重试', 'CANCELLED');
      }
      final responseType = params['responseType']?.toString() ?? '';
      final wantsBase64 = responseType == 'base64';
      final wantsBlob = responseType == 'blob';
      final isBinary = wantsBase64 || wantsBlob;
      final entry = enableHongguoBindings && (!_isDisposed || hasMedusa != null)
          ? diagnostics.record(
              url: url,
              context: diagnosticContext,
              elapsedMs: clock.elapsedMilliseconds,
              status: resp.statusCode,
              body: isBinary && hasMedusa != null
                  ? utf8.decode(resp.bodyBytes, allowMalformed: true)
                  : (isBinary ? '' : resp.body),
              headers: resp.headers,
              hasMedusa: hasMedusa,
              bodyBytes: modelBodyBytes,
              method: method,
              sessionStatus: _guestStatus,
            )
          : null;
      if (_isDisposed) {
        return {'status': 0, 'headers': <String, String>{}, 'body': ''};
      }
      _trackResponse(entry, params['evaluation']);
      if (wantsBlob) {
        return {
          'status': resp.statusCode,
          'headers': resp.headers,
          'body': '',
          'blobId': _putBlob(resp.bodyBytes),
        };
      }
      if (wantsBase64) {
        return {
          'status': resp.statusCode,
          'headers': resp.headers,
          'body': '',
          'bodyBase64': base64Encode(resp.bodyBytes),
        };
      }
      return {
        'status': resp.statusCode,
        'headers': resp.headers,
        'body': resp.body,
      };
    } catch (e) {
      final entry = diagnostics.record(
        url: url,
        context: diagnosticContext,
        elapsedMs: clock.elapsedMilliseconds,
        status: modelStatus,
        headers: modelHeaders,
        hasMedusa: hasMedusa,
        bodyBytes: modelBodyBytes,
        errorCode: SourceDiagnostics.networkCode(e, timedOut: timedOut),
        error: e,
        timedOut: timedOut,
        method: (params['method']?.toString() ?? 'GET').toUpperCase(),
      );
      _trackResponse(entry, params['evaluation']);
      // ignore: avoid_print
      print(
        '【FETCH ERROR】host=${Uri.tryParse(url)?.host}, type=${e.runtimeType}',
      );
      if (_isDisposed) {
        return {'status': 0, 'headers': <String, String>{}, 'body': ''};
      }
      return {
        'status': 0,
        'headers': <String, String>{},
        'body': '',
        'error': SourceDiagnostics.networkCode(e, timedOut: timedOut),
        'errorDetail': SourceDiagnostics.analyzeError(
          e,
          url: url,
          timedOut: timedOut,
        ).message,
        'category': switch (SourceDiagnostics.networkCode(
          e,
          timedOut: timedOut,
        )) {
          'DNS' => 'dns_error',
          'TIMEOUT' => 'network_timeout',
          'CONNECTION' => 'conn_refused',
          'TLS' => 'tls_error',
          'CANCELLED' => 'cancelled',
          _ => 'unknown',
        },
      };
    } finally {
      _activeRequests--;
      if (_isDisposed &&
          _activeRequests == 0 &&
          _drainCompleter != null &&
          !_drainCompleter!.isCompleted) {
        _drainCompleter!.complete();
      }
    }
  }

  Future<Map<String, dynamic>> getMeta() async {
    _assertReady();
    final res = await _evalAsync(
      'typeof spider !== "undefined" && spider.meta ? spider.meta : (typeof meta !== "undefined" ? meta : {})',
    );
    if (res is Map) {
      return Map<String, dynamic>.from(res);
    }
    return {};
  }

  Future<CatPawHomeResult> home({bool filter = false}) async {
    _assertReady();
    final res = await _evalAsync(
      'typeof spider !== "undefined" && typeof spider.home === "function" ? spider.home($filter) : { class: [], filters: {} }',
      timeout: const Duration(seconds: 40),
      operation: '首页分类',
    );
    final map = (res is Map) ? res : {};
    final classes = _toListOfMaps(map['class'] ?? map['classes'] ?? []);
    final filters = _parseFilters(map['filters'] ?? map['filter'] ?? []);
    return CatPawHomeResult(classes: classes, filters: filters);
  }

  Future<CatPawCategoryResult> category(
    String tid,
    int page, {
    bool filter = false,
    Map<String, dynamic>? extend,
  }) async {
    _assertReady();
    final extendJson = jsonEncode(extend ?? {});
    final res = await _evalAsync(
      'typeof spider !== "undefined" && typeof spider.category === "function" ? spider.category(${jsonEncode(tid)}, $page, $filter, $extendJson) : { list: [], page: $page, pagecount: 1 }',
      timeout: const Duration(seconds: 40),
    );
    final map = (res is Map) ? res : {};
    final list = _toListOfMaps(map['list'] ?? []);
    final pg = (map['page'] as num?)?.toInt() ?? page;
    final pageCount =
        (map['pagecount'] as num?)?.toInt() ??
        (map['pageCount'] as num?)?.toInt() ??
        1;
    final limit = (map['limit'] as num?)?.toInt() ?? 20;
    final total = (map['total'] as num?)?.toInt() ?? 0;
    return CatPawCategoryResult(
      page: pg,
      pageCount: pageCount,
      limit: limit,
      total: total,
      list: list,
      hasMore: (map['hasMore'] as bool?) ?? (pg < pageCount),
    );
  }

  Future<CatPawDetailResult> detail(
    String id, {
    int contentType = 0,
    int itemType = 0,
  }) async {
    _assertReady();
    final encodedId = jsonEncode(id);
    final shouldSeed =
        (contentType > 0 || itemType > 0) &&
        RegExp(r'^[1-9]\d{0,29}$').hasMatch(id.replaceFirst('hongguo:', ''));
    final jsExpr = shouldSeed
        ? '''
(() => {
  const key = $encodedId.replace(/^hongguo:/, '').trim();
  const map = (globalThis.__hongguoSeriesHints = globalThis.__hongguoSeriesHints || new Map());
  const prev = map.get(key) || {};
  const next = {
    contentType: ${contentType > 0 ? contentType : 'prev.contentType || 0'},
    itemType: ${itemType > 0 ? itemType : 'prev.itemType || 0'}
  };
  if (next.contentType || next.itemType) {
    if (map.has(key)) map.delete(key);
    map.set(key, next);
    while (map.size > 200) map.delete(map.keys().next().value);
  }
  return typeof spider !== "undefined" && typeof spider.detail === "function" ? spider.detail($encodedId) : { vod_id: $encodedId };
})()'''
        : 'typeof spider !== "undefined" && typeof spider.detail === "function" ? spider.detail($encodedId) : { vod_id: $encodedId }';
    final res = await _evalAsync(
      jsExpr,
      timeout: const Duration(seconds: 40),
      operation: '详情解析',
    );
    final map = (res is Map) ? res : {};
    dynamic vod = map['vod'];
    if (vod == null &&
        map['list'] is List &&
        (map['list'] as List).isNotEmpty) {
      vod = (map['list'] as List).first;
    }
    vod ??= map;
    return CatPawDetailResult(
      vod: Map<String, dynamic>.from(vod is Map ? vod : {'vod_id': id}),
    );
  }

  Future<Map<String, dynamic>?> resolveCover(String url) async {
    _assertReady();
    final res = await _evalConcurrent(
      'typeof spider !== "undefined" && typeof spider.cover === "function" ? spider.cover(${jsonEncode(url)}) : null',
      timeout: const Duration(seconds: 25),
    );
    if (res == null) return null;
    if (res is String) {
      final trimmed = res.trim();
      if (trimmed.isEmpty) return null;
      if (trimmed.startsWith('data:')) {
        final commaIdx = trimmed.indexOf(',');
        if (commaIdx <= 5) return null;
        final header = trimmed.substring(5, commaIdx);
        final mimeType = header.split(';').first.trim();
        return {'data': trimmed.substring(commaIdx + 1), 'mimeType': mimeType};
      }
      return {'url': trimmed};
    }
    if (res is Map) {
      return Map<String, dynamic>.from(res);
    }
    return null;
  }

  Future<Map<String, dynamic>> _discovery(
    String method,
    List<Object> arguments,
  ) async {
    _assertReady();
    final result = await _evalAsync(
      'typeof spider.$method === "function" ? spider.$method.apply(spider, ${jsonEncode(arguments)}) : Promise.reject(new Error("当前数据源暂不支持此功能"))',
      timeout: const Duration(seconds: 60),
    );
    if (result is! Map) throw const FormatException('官方列表数据无效');
    return Map<String, dynamic>.from(result);
  }

  Future<List<Map<String, dynamic>>> seriesSeasons(String id) async {
    final result = await _discovery('seriesSeasons', [id]);
    return _toListOfMaps(result['list']);
  }

  Future<CatPawCategoryResult> feed(int page, String session) async {
    final result = await _discovery('feed', [page, session]);
    return CatPawCategoryResult(
      list: _toListOfMaps(result['list']),
      page: page,
      hasMore: result['hasMore'] == true,
    );
  }

  Future<List<String>> suggestions(String query) async {
    final result = await _discovery('suggestions', [query]);
    return (result['items'] as List? ?? const [])
        .whereType<String>()
        .where((item) => item.trim().isNotEmpty)
        .toSet()
        .take(10)
        .toList();
  }

  Future<List<Map<String, dynamic>>> rankingBoards() async {
    final result = await _discovery('rankingBoards', []);
    return _toListOfMaps(result['items']);
  }

  Future<CatPawCategoryResult> discoveryPage(
    String method,
    String key,
    int page,
  ) async {
    if (!{'rankings', 'recommendations'}.contains(method)) {
      throw ArgumentError.value(method);
    }
    final result = await _discovery(method, [key, page]);
    final returnedPage = (result['page'] as num?)?.toInt() ?? page;
    final pageCount = (result['pagecount'] as num?)?.toInt() ?? returnedPage;
    return CatPawCategoryResult(
      list: _toListOfMaps(result['list']),
      page: returnedPage,
      pageCount: pageCount,
      hasMore: result['hasMore'] as bool? ?? returnedPage < pageCount,
      updatedText: result['updatedText']?.toString() ?? '',
    );
  }

  static String _playbackResultError(dynamic result) {
    if (result is! Map) return 'NO_STREAM_URL';
    final url = result['url'];
    if (url is String && url.trim().isNotEmpty) return '';
    final code = SourceDiagnostics.safeCode(result['error']);
    return code.isEmpty ? 'NO_STREAM_URL' : code;
  }

  Future<CatPawPlayResult> play(
    String flag,
    String id, {
    List<dynamic>? flags,
  }) async {
    _assertReady();
    final flagsJson = jsonEncode(flags ?? []);
    final dynamic res;
    try {
      res = await _evalAsync(
        'typeof spider !== "undefined" && typeof spider.play === "function" ? spider.play(${jsonEncode(flag)}, ${jsonEncode(id)}, $flagsJson) : { parse: 0, url: "" }',
        timeout: const Duration(seconds: 60),
        operation: '播放取流',
        recoverGuest: true,
      );
    } on CatPawSourceFailure {
      rethrow;
    }
    final map = (res is Map) ? res : {};
    final url = map['url'] is String ? (map['url'] as String).trim() : '';
    final parse = (map['parse'] as num?)?.toInt() ?? 0;
    final contentKey =
        map['decryptionKey']?.toString().trim().toLowerCase() ?? '';
    if (contentKey.isNotEmpty &&
        !RegExp(r'^[0-9a-f]{32}$').hasMatch(contentKey)) {
      throw const FormatException('站源内容密钥无效');
    }
    if (url.isNotEmpty) {
      _successfulPlaybackResolves++;
      _lastSuccessfulPlayback = guestSessions.now();
    }
    final header = <String, String>{};
    final rawHeader = map['header'] ?? map['headers'];
    if (rawHeader is Map) {
      rawHeader.forEach((k, v) {
        if (k != null && v != null) header[k.toString()] = v.toString();
      });
    }
    return CatPawPlayResult(
      url: url,
      header: header,
      parse: parse,
      decryptionKey: contentKey,
      mediaBytes: (map['mediaBytes'] as num?)?.toInt() ?? 0,
      expiresAt: (map['expiresAt'] as num?)?.toInt() ?? 0,
      danmakuId: map['danmakuId']?.toString() ?? '',
      errorCode: _playbackResultError(map),
      quality: (map['quality'] as num?)?.toInt() ?? 0,
      qualities:
          (map['qualities'] is List ? map['qualities'] as List : const [])
              .whereType<num>()
              .map((value) => value.toInt())
              .where((value) => value > 0)
              .toList(),
    );
  }

  Future<Map<String, dynamic>> danmaku(
    String id,
    int startMs,
    int durationMs,
  ) async {
    _assertReady();
    final result = await _evalAsync(
      'typeof spider.danmaku === "function" ? spider.danmaku(${jsonEncode(id)}, $startMs, $durationMs) : Promise.reject(new Error("本集暂不支持弹幕"))',
      timeout: const Duration(seconds: 20),
    );
    if (result is! Map) throw const FormatException('弹幕响应无效');
    return Map<String, dynamic>.from(result);
  }

  Future<CatPawSearchResult> search(
    String keyword, {
    bool quick = false,
    int page = 1,
  }) async {
    _assertReady();
    final dynamic res;
    _lastSearchTrace = null;
    try {
      res = await _evalAsync(
        'typeof spider !== "undefined" && typeof spider.search === "function" ? spider.search(${jsonEncode(keyword)}, $quick, $page) : []',
        timeout: const Duration(seconds: 60),
        operation: '搜索调用',
      );
    } catch (error) {
      final code = error is CatPawSourceFailure
          ? SourceDiagnostics.safeCode(error.code)
          : 'SEARCH_EXECUTION';
      final analysis = SourceDiagnostics.analyzeError(error);
      diagnostics.add(
        SourceDiagnosticEntry(
          at: DateTime.now().toUtc(),
          context: diagnosticContext,
          stage: '搜索执行',
          url: _lastSearchTrace?.url ?? '',
          host: _lastSearchTrace?.host ?? '',
          status: _lastSearchTrace?.status ?? 0,
          logId: _lastSearchTrace?.logId ?? '',
          businessCode: _lastSearchTrace?.businessCode ?? '',
          searchTabsSummary: _lastSearchTrace?.searchTabsSummary ?? '',
          sessionStatus: _lastSearchTrace?.sessionStatus ?? '',
          errorCode: code.isEmpty ? 'SEARCH_EXECUTION' : code,
          errorCategory: analysis.category,
          errorTitle: analysis.title,
          errorMessage: SourceDiagnostics.redact(analysis.message),
          advice: analysis.advice,
        ),
      );
      rethrow;
    }
    List<Map<String, dynamic>> list = [];
    if (res is List) {
      list = _toListOfMaps(res);
    } else if (res is Map) {
      list = _toListOfMaps(res['list'] ?? []);
    }
    final resultPage = res is Map
        ? (res['page'] as num?)?.toInt() ?? page
        : page;
    final pageCount = res is Map
        ? (res['pagecount'] as num?)?.toInt() ??
              (res['pageCount'] as num?)?.toInt() ??
              resultPage
        : resultPage;
    return CatPawSearchResult(
      list: list,
      page: resultPage,
      pageCount: pageCount,
      hasMore:
          (res is Map ? res['hasMore'] as bool? : null) ??
          (resultPage < pageCount),
    );
  }

  Future<void> _evalQueue = Future.value();

  Future<dynamic> _evalAsync(
    String jsCode, {
    Duration timeout = const Duration(seconds: 30),
    String operation = '',
    bool recoverGuest = false,
  }) async {
    _assertReady();
    final cancellation = _cancellation;
    final cancelled = _cancelSignal.future;
    final stopwatch = Stopwatch()..start();
    var queueMs = 0;
    Object? failure;
    dynamic result;
    Completer<void>? initializationOwner;
    final prevQueue = _evalQueue;
    final queueCompleter = Completer<void>();
    _evalQueue = queueCompleter.future;
    _activeEvals++;
    try {
      try {
        await prevQueue;
      } catch (_) {}
      queueMs = stopwatch.elapsedMilliseconds;
      if (cancellation != _cancellation || _isDisposed) {
        throw CatPawSourceFailure.playback('cancelled');
      }
      if (_usesPersistentGuest) {
        if (await guestSessions.refresh()) {
          diagnostics.add(
            SourceDiagnosticEntry(
              at: DateTime.now().toUtc(),
              context: diagnosticContext,
              stage: '游客会话同步',
              sessionStatus: '请求前载入其他运行环境更新的游客会话，保留搜索和详情缓存',
            ),
          );
        }
        if (cancellation != _cancellation || _isDisposed) {
          throw CatPawSourceFailure.playback('cancelled');
        }
      }
      while (_usesPersistentGuest &&
          guestSessions.value == null &&
          guestSessions.initialization != null) {
        await Future.any([guestSessions.initialization!, cancelled]);
        if (cancellation != _cancellation || _isDisposed) {
          throw CatPawSourceFailure.playback('cancelled');
        }
      }
      if (_usesPersistentGuest && guestSessions.value == null) {
        initializationOwner = guestSessions.beginInitialization();
      }
      result = await _runEval(jsCode, timeout, stopwatch, cancellation);
      if (_officialSource &&
          _activeAccountRevision != HongguoAccountSession.shared.revision) {
        throw const HongguoAccountFailure('账号已切换，请重试', 'CANCELLED');
      }
      if (!recoverGuest || !_usesPersistentGuest) {
        return result;
      }
      if (!_emptyModelFailure(result)) return result;
      final session = _injectedDeviceSession;
      await guestSessions.refresh();
      if (cancellation != _cancellation ||
          _isDisposed ||
          _activeAccountRevision != HongguoAccountSession.shared.revision) {
        throw CatPawSourceFailure.playback('cancelled');
      }
      if (guestSessions.value == null || guestSessions.value == session) {
        return result;
      }
      diagnostics.add(
        SourceDiagnosticEntry(
          at: DateTime.now().toUtc(),
          context: diagnosticContext,
          stage: '游客会话同步',
          sessionStatus: '载入其他请求已更新的游客会话，保留本地资料和搜索游标',
        ),
      );
      result = await _runEval(jsCode, timeout, stopwatch, cancellation);
      if (_activeAccountRevision != HongguoAccountSession.shared.revision) {
        throw const HongguoAccountFailure('账号已切换，请重试', 'CANCELLED');
      }
      return result;
    } catch (error) {
      failure = error;
      rethrow;
    } finally {
      if (initializationOwner != null) {
        guestSessions.completeInitialization(initializationOwner);
      }
      if (operation.isNotEmpty) {
        final reportedCode = switch (failure) {
          CatPawSourceFailure error => SourceDiagnostics.safeCode(error.code),
          HongguoAccountFailure error => SourceDiagnostics.safeCode(error.code),
          null => operation == '播放取流' ? _playbackResultError(result) : '',
          _ => SourceDiagnostics.networkCode(failure),
        };
        final code = failure != null && reportedCode.isEmpty
            ? 'JS_EXECUTION'
            : reportedCode;
        diagnostics.add(
          SourceDiagnosticEntry(
            at: DateTime.now().toUtc(),
            context: diagnosticContext,
            stage: '$operation（排队 ${queueMs}ms）',
            sessionStatus: switch (operation) {
              '播放取流' || '详情解析' || '搜索调用' => [
                _sourceStatus,
                _guestStatus,
              ].where((s) => s.isNotEmpty).join('；'),
              _ => '',
            },
            elapsedMs: stopwatch.elapsedMilliseconds,
            errorCode: code,
            advice: code.isEmpty ? '' : SourceDiagnostics.adviceForCode(code),
          ),
        );
      }
      queueCompleter.complete();
      _activeEvals--;
      if (_isDisposed &&
          _activeEvals == 0 &&
          _evalDrainCompleter != null &&
          !_evalDrainCompleter!.isCompleted) {
        _evalDrainCompleter!.complete();
      }
    }
  }

  Future<dynamic> _runEval(
    String jsCode,
    Duration timeout,
    Stopwatch stopwatch,
    int cancellation,
  ) async {
    _assertReady();
    if (cancellation != _cancellation) {
      throw CatPawSourceFailure.playback('cancelled');
    }
    _activeAccountRevision = HongguoAccountSession.shared.revision;
    _accountActive =
        _trustedAccountSource && HongguoAccountSession.shared.loggedIn;
    _guestRevision = guestSessions.revision;
    _rt.evaluate('globalThis.__hongguoAccountActive = $_accountActive;');
    final evaluation = ++_evaluationSequence;
    _modelResponses = [];
    _syncDeviceSession();
    _rt.evaluate('globalThis.__hongguoCancelled = false;');
    final evalStart = _rt.evaluate(
      '__startEval(function() { return ($jsCode); })',
    );
    if (evalStart.isError) {
      throw Exception('JS 表达式启动失败: ${evalStart.rawResult}');
    }

    final taskId = int.tryParse(evalStart.stringResult) ?? 0;
    if (taskId == 0) {
      throw Exception('JS 任务初始化失败: ${evalStart.rawResult}');
    }

    dynamic rawResult;

    while (true) {
      if (_isDisposed || cancellation != _cancellation) {
        throw CatPawSourceFailure.playback('cancelled');
      }
      if (stopwatch.elapsed > timeout) {
        cancelPending();
        throw TimeoutException('数据请求超时，请检查网络或稍后重试', timeout);
      }

      _flushPendingJsCallbacks(cancellation);

      // 1. 处理待发起的网络请求
      final drainResult = _safeEvaluate('__drainFetches()');
      final drainStr = drainResult.stringResult;
      if (drainStr.isNotEmpty && drainStr != '[]' && drainStr != 'null') {
        try {
          final dynamic list = jsonDecode(drainStr);
          if (list is List) {
            for (final item in list) {
              if (item is Map) {
                final req = Map<String, dynamic>.from(item)
                  ..['evaluation'] = evaluation;
                final id = req['id'];
                unawaited(
                  _executeFetch(req)
                      .then((resp) {
                        _enqueueJsCallback(cancellation, () {
                          _dispatchResolvePayload(
                            '__resolveFetchPayload',
                            '__resolveFetch',
                            id,
                            resp,
                          );
                        });
                      })
                      .catchError((err) {
                        _enqueueJsCallback(cancellation, () {
                          _safeEvaluate(
                            '__rejectFetch($id, ${jsonEncode(err.toString())});',
                          );
                        });
                      }),
                );
              }
            }
          }
        } catch (_) {}
      }

      // 2. 检查主异步任务是否完成
      final pollResult = _safeEvaluate('__pollEval($taskId)');
      final pollStr = pollResult.stringResult;
      if (pollStr.isNotEmpty && pollStr != 'null') {
        try {
          final dynamic pollJson = jsonDecode(pollStr);
          if (pollJson is Map && pollJson['done'] == true) {
            rawResult = pollJson['result'];
            break;
          }
        } catch (_) {}
      }

      _syncSavedDevice();
      _safeExecutePendingJob();
      final wakeup = Completer<void>();
      _evalWakeup = wakeup;
      await Future.any([
        wakeup.future,
        Future.delayed(const Duration(milliseconds: 10)),
      ]);
      if (identical(_evalWakeup, wakeup)) _evalWakeup = null;
      if (_isDisposed || cancellation != _cancellation) {
        throw CatPawSourceFailure.playback('cancelled');
      }
    }

    _syncSavedDevice();

    final raw = rawResult?.toString() ?? '';
    if (raw.isEmpty || raw == 'null' || raw == 'undefined') {
      return null;
    }
    dynamic data;
    try {
      data = jsonDecode(raw);
      if (data is String) {
        try {
          data = jsonDecode(data);
        } catch (_) {}
      }
    } catch (e) {
      data = raw;
    }

    if (data is Map && data['__error'] == true) {
      final code = data['code']?.toString() ?? '';
      throw CatPawSourceFailure(
        '站源执行失败：${data['message']}',
        code: RegExp(r'^[A-Za-z0-9_.-]{1,64}$').hasMatch(code)
            ? code
            : 'JS_EXECUTION',
      );
    }
    return data;
  }

  dynamic _decodeTaskResult(dynamic rawResult) {
    final raw = rawResult?.toString() ?? '';
    if (raw.isEmpty || raw == 'null' || raw == 'undefined') {
      return null;
    }
    dynamic data;
    try {
      data = jsonDecode(raw);
      if (data is String) {
        try {
          data = jsonDecode(data);
        } catch (_) {}
      }
    } catch (_) {
      data = raw;
    }
    if (data is Map && data['__error'] == true) {
      final code = data['code']?.toString() ?? '';
      throw CatPawSourceFailure(
        '站源执行失败：${data['message']}',
        code: RegExp(r'^[A-Za-z0-9_.-]{1,64}$').hasMatch(code)
            ? code
            : 'JS_EXECUTION',
      );
    }
    return data;
  }

  void _notifyConcurrentPump() {
    final wakeup = _pumpWakeup;
    if (wakeup != null && !wakeup.isCompleted) {
      wakeup.complete();
    }
  }

  Uint8List _decodeKeyParam(String value, String encoding) {
    if (encoding == 'hex') {
      final hex = value.trim();
      final out = Uint8List(hex.length ~/ 2);
      for (var i = 0; i < out.length; i++) {
        out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
      }
      return out;
    }
    if (encoding == 'base64') {
      return Uint8List.fromList(base64.decode(value.trim()));
    }
    return Uint8List.fromList(utf8.encode(value));
  }

  Future<Map<String, dynamic>> _executeCrypto(
    Map<String, dynamic> params,
  ) async {
    if (_isDisposed) {
      throw CatPawSourceFailure.playback('cancelled');
    }
    _activeRequests++;
    try {
      final input = params['input']?.toString() ?? '';
      final keyStr = params['key']?.toString() ?? '';
      final ivStr = params['iv']?.toString() ?? '';
      final keyEnc = params['keyEncoding']?.toString() ?? 'utf8';
      final ivEnc = params['ivEncoding']?.toString() ?? 'utf8';
      final passthrough = params['passthroughPlainImage'] != false;
      final unwrapAscii = params['unwrapAsciiEncoding'] != false;
      final outputMode = params['output']?.toString() ?? 'blob';

      final raw =
          takeBlob(input) ??
          Uint8List.fromList(
            base64.decode(input.replaceAll(RegExp(r'\s+'), '')),
          );
      final keyBytes = _decodeKeyParam(keyStr, keyEnc);
      final ivBytes = _decodeKeyParam(ivStr, ivEnc);

      final decoded = enableHongguoBindings
          ? await Isolate.run(
              () => _decryptAesCbcPayload(
                raw: raw,
                keyBytes: keyBytes,
                ivBytes: ivBytes,
                passthroughPlainImage: passthrough,
                unwrapAsciiEncoding: unwrapAscii,
              ),
            )
          : await _decryptAesCbcPayload(
              raw: raw,
              keyBytes: keyBytes,
              ivBytes: ivBytes,
              passthroughPlainImage: passthrough,
              unwrapAsciiEncoding: unwrapAscii,
            );

      if (_isDisposed) {
        throw CatPawSourceFailure.playback('cancelled');
      }
      if (outputMode == 'base64') {
        return {
          'data': base64Encode(decoded.bytes),
          'mimeType': decoded.mimeType,
        };
      }
      return {'blobId': _putBlob(decoded.bytes), 'mimeType': decoded.mimeType};
    } finally {
      _activeRequests--;
      if (_isDisposed &&
          _activeRequests == 0 &&
          _drainCompleter != null &&
          !_drainCompleter!.isCompleted) {
        _drainCompleter!.complete();
      }
    }
  }

  Future<dynamic> _evalConcurrent(
    String jsCode, {
    Duration timeout = const Duration(seconds: 25),
  }) async {
    _assertReady();
    final cancellation = _cancellation;
    final evalStart = _rt.evaluate(
      '__startEval(function() { return ($jsCode); })',
    );
    if (evalStart.isError) {
      throw Exception('JS 表达式启动失败: ${evalStart.rawResult}');
    }
    final taskId = int.tryParse(evalStart.stringResult) ?? 0;
    if (taskId == 0) {
      throw Exception('JS 任务初始化失败: ${evalStart.rawResult}');
    }

    final completer = Completer<dynamic>();
    _concurrentTasks[taskId] = completer;
    _ensureConcurrentPump(cancellation);

    try {
      return await completer.future.timeout(timeout);
    } on TimeoutException {
      _concurrentTasks.remove(taskId);
      rethrow;
    } finally {
      _concurrentTasks.remove(taskId);
    }
  }

  void _ensureConcurrentPump(int cancellation) {
    if (_concurrentPumpRunning) {
      _notifyConcurrentPump();
      return;
    }
    _concurrentPumpRunning = true;
    unawaited(_runConcurrentPump(cancellation));
  }

  void _drainPendingAsyncChannels(int cancellation) {
    _flushPendingJsCallbacks(cancellation);

    final drainResult = _safeEvaluate('__drainFetches()');
    final drainStr = drainResult.stringResult;
    if (drainStr.isNotEmpty && drainStr != '[]' && drainStr != 'null') {
      try {
        final dynamic list = jsonDecode(drainStr);
        if (list is List) {
          for (final item in list) {
            if (item is Map) {
              final req = Map<String, dynamic>.from(item);
              final id = req['id'];
              unawaited(
                _executeFetch(req)
                    .then((resp) {
                      _enqueueJsCallback(cancellation, () {
                        _dispatchResolvePayload(
                          '__resolveFetchPayload',
                          '__resolveFetch',
                          id,
                          resp,
                        );
                      });
                    })
                    .catchError((err) {
                      _enqueueJsCallback(cancellation, () {
                        _safeEvaluate(
                          '__rejectFetch($id, ${jsonEncode(err.toString())});',
                        );
                      });
                    }),
              );
            }
          }
        }
      } catch (_) {}
    }

    final cryptoDrain = _safeEvaluate('__drainCryptos()');
    final cryptoStr = cryptoDrain.stringResult;
    if (cryptoStr.isNotEmpty && cryptoStr != '[]' && cryptoStr != 'null') {
      try {
        final dynamic list = jsonDecode(cryptoStr);
        if (list is List) {
          for (final item in list) {
            if (item is Map) {
              final req = Map<String, dynamic>.from(item);
              final id = req['id'];
              unawaited(
                _executeCrypto(req)
                    .then((resp) {
                      _enqueueJsCallback(cancellation, () {
                        _dispatchResolvePayload(
                          '__resolveCryptoPayload',
                          '__resolveCrypto',
                          id,
                          resp,
                        );
                      });
                    })
                    .catchError((err) {
                      _enqueueJsCallback(cancellation, () {
                        _safeEvaluate(
                          '__rejectCrypto($id, ${jsonEncode(err.toString())});',
                        );
                      });
                    }),
              );
            }
          }
        }
      } catch (_) {}
    }
  }

  Future<void> _runConcurrentPump(int initialCancellation) async {
    _activeEvals++;
    try {
      while (!_isDisposed &&
          _concurrentTasks.isNotEmpty &&
          initialCancellation == _cancellation) {
        _drainPendingAsyncChannels(initialCancellation);

        final ids = _concurrentTasks.keys.toList();
        if (ids.isNotEmpty) {
          final pollResult = _safeEvaluate(
            '__pollEvalBatch(${jsonEncode(ids)})',
          );
          final pollStr = pollResult.stringResult;
          if (pollStr.isNotEmpty && pollStr != '{}' && pollStr != 'null') {
            try {
              final dynamic pollMap = jsonDecode(pollStr);
              if (pollMap is Map) {
                pollMap.forEach((key, value) {
                  final taskId = int.tryParse(key.toString());
                  if (taskId == null) return;
                  final completer = _concurrentTasks.remove(taskId);
                  if (completer == null || completer.isCompleted) return;
                  try {
                    completer.complete(_decodeTaskResult(value));
                  } catch (err) {
                    completer.completeError(err);
                  }
                });
              }
            } catch (_) {}
          }
        }

        if (_concurrentTasks.isEmpty) break;
        _safeExecutePendingJob();
        final wakeup = Completer<void>();
        _pumpWakeup = wakeup;
        await Future.any([
          wakeup.future,
          Future.delayed(const Duration(milliseconds: 12)),
        ]);
        if (identical(_pumpWakeup, wakeup)) _pumpWakeup = null;
      }
    } finally {
      _concurrentPumpRunning = false;
      _pumpWakeup = null;
      _activeEvals--;
      if (_isDisposed &&
          _activeEvals == 0 &&
          _evalDrainCompleter != null &&
          !_evalDrainCompleter!.isCompleted) {
        _evalDrainCompleter!.complete();
      }
      if (_concurrentTasks.isNotEmpty && !_isDisposed) {
        _ensureConcurrentPump(_cancellation);
      }
    }
  }

  String get _guestStatus {
    if (_accountActive) return '账号会话';
    if (!persistentDeviceSession) return '独立游客会话';
    if (_injectedDeviceSession == null) return '未载入游客会话';
    final now = guestSessions.now();
    final created = _injectedDeviceCreatedAt;
    final age = created == null
        ? '未记录'
        : '${max(0, now.difference(created).inSeconds)}秒';
    final last = _lastSuccessfulPlayback;
    final success = last == null
        ? '本次尚未成功'
        : '${max(0, now.difference(last).inSeconds)}秒前';
    return '游客会话创建距今：$age；本环境成功取流：$_successfulPlaybackResolves次；最近成功：$success';
  }

  void _trackResponse(SourceDiagnosticEntry? entry, Object? evaluation) {
    if (entry == null) return;
    if (entry.stage == '搜索') _lastSearchTrace = entry;
    if (entry.stage == '播放解析' && evaluation == _evaluationSequence) {
      _modelResponses.add(entry);
    }
  }

  bool _emptyModelFailure(dynamic data) =>
      data is Map &&
      data['error'] == 'EMPTY_RESPONSE' &&
      _modelResponses.isNotEmpty &&
      _modelResponses.every(
        (entry) => entry.status == 200 && entry.errorCode == 'EMPTY_RESPONSE',
      );

  void _syncDeviceSession() {
    if (!_trustedAccountSource) return;
    final account = HongguoAccountSession.shared;
    final guest = persistentDeviceSession ? guestSessions.value : null;
    final session = _accountActive ? account.deviceSession ?? guest : guest;
    if (_injectedDeviceSession == session) {
      _injectedDeviceCreatedAt = guestSessions.createdAt;
      return;
    }
    _successfulPlaybackResolves = 0;
    _lastSuccessfulPlayback = null;
    _rt.evaluate(
      'if (typeof HongguoApp !== "undefined" && typeof HongguoApp.resetGuestSession === "function") HongguoApp.resetGuestSession();',
    );
    if (session == null) {
      _rt.evaluate('delete globalThis.__hongguoCachedDevice;');
    } else {
      _rt.evaluate(
        'globalThis.__hongguoCachedDevice = JSON.parse(${jsonEncode(session)});',
      );
    }
    _injectedDeviceSession = session;
    _injectedDeviceCreatedAt = guestSessions.createdAt;
  }

  String? snapshotDetail(String id) {
    if (!_ready || _isDisposed || !RegExp(r'^\d{10,30}$').hasMatch(id)) {
      return null;
    }
    final result = _rt.evaluate(
      'JSON.stringify(globalThis.__hongguoDetailCache && globalThis.__hongguoDetailCache.get(${jsonEncode(id)}) || globalThis.__hongguoFeedDetails && globalThis.__hongguoFeedDetails.get(${jsonEncode(id)}) || null)',
    );
    final value = result.stringResult;
    return result.isError || value.isEmpty || value == 'null' ? null : value;
  }

  void restoreDetail(String id, String snapshot) {
    if (!_ready || _isDisposed || !RegExp(r'^\d{10,30}$').hasMatch(id)) return;
    _rt.evaluate('''
(function() {
  const entry = JSON.parse(${jsonEncode(snapshot)});
  if (!entry || !entry.data || !Number.isFinite(entry.updated) || Date.now() - entry.updated > 300000) return;
  const cache = globalThis.__hongguoDetailCache || (globalThis.__hongguoDetailCache = new Map());
  if (!(cache instanceof Map)) return;
  const previous = cache.get(${jsonEncode(id)});
  if (previous && previous.updated >= entry.updated) return;
  cache.set(${jsonEncode(id)}, entry);
  while (cache.size > 16) cache.delete(cache.keys().next().value);
})();
''');
  }

  void clearTransientCaches() {
    if (!_ready || _isDisposed) return;
    _rt.evaluate('''
(function() {
  if (globalThis.__hongguoDetailCache && typeof globalThis.__hongguoDetailCache.clear === 'function') {
    globalThis.__hongguoDetailCache.clear();
  }
  if (globalThis.__hongguoFeedDetails && typeof globalThis.__hongguoFeedDetails.clear === 'function') {
    globalThis.__hongguoFeedDetails.clear();
  }
})();
''');
  }

  void _syncSavedDevice() {
    try {
      final check = _rt.evaluate('globalThis.__pendingSavedDevice');
      final val = check.stringResult;
      if (val.isNotEmpty && val != 'null' && val != 'undefined') {
        _rt.evaluate('globalThis.__pendingSavedDevice = null;');
        if (!_usesPersistentGuest ||
            _accountActive ||
            _activeAccountRevision != HongguoAccountSession.shared.revision ||
            _guestRevision != guestSessions.revision ||
            !HongguoGuestSession.valid(val)) {
          return;
        }
        if (val == guestSessions.value) return;
        guestSessions.accept(val);
        _guestRevision = guestSessions.revision;
        if (_injectedDeviceSession != val) {
          _successfulPlaybackResolves = 0;
          _lastSuccessfulPlayback = null;
        }
        _injectedDeviceSession = val;
        _injectedDeviceCreatedAt = guestSessions.createdAt;
      }
    } catch (_) {}
  }

  List<Map<String, dynamic>> _toListOfMaps(dynamic raw) {
    if (raw is! List) return [];
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  List<Map<String, dynamic>> _parseFilters(dynamic raw) {
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } else if (raw is Map) {
      return raw.entries
          .map(
            (e) => <String, dynamic>{'key': e.key.toString(), 'value': e.value},
          )
          .toList();
    }
    return [];
  }

  void _assertReady() {
    if (_isDisposed) throw StateError('CatPawJsRuntime 已经被销毁');
    if (!_ready) throw StateError('CatPawJsRuntime 尚未初始化，请先调用 init()');
  }

  static const _evalAsyncShim = r'''
globalThis.__evalTaskCounter = 0;
globalThis.__evalTasks = {};

globalThis.__startEval = function(fn) {
  var id = ++globalThis.__evalTaskCounter;
  globalThis.__evalTasks[id] = { done: false, result: null };
  (async function() {
    try {
      var res = await fn();
      globalThis.__evalTasks[id].result = JSON.stringify(res);
      globalThis.__evalTasks[id].done = true;
    } catch (e) {
      globalThis.__evalTasks[id].result = JSON.stringify({
        __error: true,
        code: e && e.code ? String(e.code) : "JS_EXECUTION",
        message: e ? (e.message || String(e)) : "Unknown JS error"
      });
      globalThis.__evalTasks[id].done = true;
    }
  })();
  return id;
};

globalThis.__pollEval = function(id) {
  var task = globalThis.__evalTasks[id];
  if (!task) return '{"done":true,"result":null}';
  if (task.done) {
    var res = task.result;
    delete globalThis.__evalTasks[id];
    return JSON.stringify({ done: true, result: res });
  }
  return '{"done":false}';
};

globalThis.__pollEvalBatch = function(ids) {
  var done = {};
  var count = 0;
  for (var i = 0; i < ids.length; i++) {
    var id = ids[i];
    var task = globalThis.__evalTasks[id];
    if (!task) {
      done[id] = null;
      count++;
    } else if (task.done) {
      done[id] = task.result;
      delete globalThis.__evalTasks[id];
      count++;
    }
  }
  return count === 0 ? '{}' : JSON.stringify(done);
};
''';

  static const _fetchShim = r'''
globalThis.__fetchReqId = 0;
globalThis.__fetchPendingQueue = [];
globalThis.__fetchWaiters = {};

globalThis.fetch = function(url, opts) {
  opts = opts || {};
  var method = (opts.method || 'GET').toUpperCase();
  var headers = opts.headers || {};
  var body = opts.body || '';
  var bodyBase64 = opts.bodyBase64 ? String(opts.bodyBase64) : '';
  if (bodyBase64) {
    body = '';
  } else if (typeof body === 'object') {
    try { body = JSON.stringify(body); } catch (_) {}
  }
  var id = ++globalThis.__fetchReqId;
  return new Promise(function(resolve, reject) {
    globalThis.__fetchWaiters[id] = { resolve: resolve, reject: reject };
    globalThis.__fetchPendingQueue.push({
      id: id,
      url: String(url),
      method: method,
      headers: headers,
      body: String(body),
      bodyBase64: bodyBase64,
      timeoutMs: opts.timeoutMs || 12000,
      redirect: opts.redirect || 'follow',
      responseType: opts.responseType ? String(opts.responseType) : ''
    });
  });
};

globalThis.__drainFetches = function() {
  if (globalThis.__fetchPendingQueue.length === 0) return '[]';
  var list = globalThis.__fetchPendingQueue;
  globalThis.__fetchPendingQueue = [];
  return JSON.stringify(list);
};

globalThis.__resolveFetch = function(id, respObj) {
  var waiter = globalThis.__fetchWaiters[id];
  if (waiter) {
    delete globalThis.__fetchWaiters[id];
    var status = (respObj && typeof respObj.status === 'number') ? respObj.status : 200;
    var respBody = (respObj && respObj.body != null) ? String(respObj.body) : '';
    var respBodyBase64 = (respObj && respObj.bodyBase64 != null) ? String(respObj.bodyBase64) : '';
    var respBlobId = (respObj && respObj.blobId != null) ? String(respObj.blobId) : '';
    var respHeaders = (respObj && respObj.headers) ? respObj.headers : {};
    if (status === 0 && respObj && respObj.error) {
      var failure = new Error(respObj.errorDetail || '网络请求失败');
      failure.code = respObj.error;
      failure.category = respObj.category || 'unknown';
      waiter.reject(failure);
      return;
    }
    waiter.resolve({
      status: status,
      ok: status >= 200 && status < 300,
      headers: respHeaders,
      body: respBody,
      bodyBase64: respBodyBase64,
      blobId: respBlobId,
      base64: async function() { return respBodyBase64; },
      text: async function() { return respBody; },
      json: async function() {
        try {
          if (typeof respBody === 'object' && respBody !== null) return respBody;
          return JSON.parse(respBody);
        } catch (e) {
          return {};
        }
      }
    });
  }
};

globalThis.__resolveFetchPayload = function(payload) {
  if (!payload) return;
  __resolveFetch(payload.id, payload.resp);
};

globalThis.__rejectFetch = function(id, errMsg) {
  var waiter = globalThis.__fetchWaiters[id];
  if (waiter) {
    delete globalThis.__fetchWaiters[id];
    var failure = new Error(errMsg || 'Network request failed');
    failure.code = errMsg === 'CANCELLED' ? 'CANCELLED' : 'HTTP_0';
    waiter.reject(failure);
  }
};
''';

  static const _cryptoShim = r'''
globalThis.__cryptoReqId = 0;
globalThis.__cryptoPendingQueue = [];
globalThis.__cryptoWaiters = {};

globalThis.cryptoHost = {
  decryptAesCbc: function(input, opts) {
    opts = opts || {};
    var id = ++globalThis.__cryptoReqId;
    return new Promise(function(resolve, reject) {
      globalThis.__cryptoWaiters[id] = { resolve: resolve, reject: reject };
      globalThis.__cryptoPendingQueue.push({
        id: id,
        input: input == null ? '' : String(input),
        key: opts.key == null ? '' : String(opts.key),
        iv: opts.iv == null ? '' : String(opts.iv),
        keyEncoding: opts.keyEncoding ? String(opts.keyEncoding) : 'utf8',
        ivEncoding: opts.ivEncoding ? String(opts.ivEncoding) : 'utf8',
        passthroughPlainImage: opts.passthroughPlainImage !== false,
        unwrapAsciiEncoding: opts.unwrapAsciiEncoding !== false,
        output: opts.output ? String(opts.output) : 'blob'
      });
    });
  }
};

globalThis.__drainCryptos = function() {
  if (globalThis.__cryptoPendingQueue.length === 0) return '[]';
  var list = globalThis.__cryptoPendingQueue;
  globalThis.__cryptoPendingQueue = [];
  return JSON.stringify(list);
};

globalThis.__resolveCrypto = function(id, respObj) {
  var waiter = globalThis.__cryptoWaiters[id];
  if (waiter) {
    delete globalThis.__cryptoWaiters[id];
    waiter.resolve(respObj || {});
  }
};

globalThis.__resolveCryptoPayload = function(payload) {
  if (!payload) return;
  __resolveCrypto(payload.id, payload.resp);
};

globalThis.__rejectCrypto = function(id, errMsg) {
  var waiter = globalThis.__cryptoWaiters[id];
  if (waiter) {
    delete globalThis.__cryptoWaiters[id];
    var failure = new Error(errMsg || 'Crypto operation failed');
    failure.code = errMsg === 'CANCELLED' ? 'CANCELLED' : 'CRYPTO_ERROR';
    waiter.reject(failure);
  }
};
''';
}

class CatPawRuntimePool {
  final http.Client _httpClient;
  final bool _ownsClient;
  final bool trustOfficialScriptForTesting;
  final Map<String, CatPawJsRuntime> _pool = {};
  final Map<String, String> _scripts = {};
  final Map<String, Future<CatPawJsRuntime>> _pending = {};
  final Map<String, int> _generations = {};
  bool _isDisposed = false;
  int _accountRevision = -1;

  CatPawRuntimePool([http.Client? httpClient])
    : this.configured(httpClient: httpClient);

  CatPawRuntimePool.configured({
    http.Client? httpClient,
    @visibleForTesting this.trustOfficialScriptForTesting = false,
  }) : _httpClient = httpClient ?? http.Client(),
       _ownsClient = httpClient == null;

  bool get isDisposed => _isDisposed;

  Future<CatPawJsRuntime> get(
    String sourceId,
    String script, {
    String scope = 'catalog',
  }) async {
    if (_isDisposed) throw StateError('CatPawRuntimePool 已经销毁');
    final revision = HongguoAccountSession.shared.revision;
    if (_accountRevision != revision) {
      clear();
      _accountRevision = revision;
    }
    final key = '$sourceId\u0000$scope';
    if (_scripts[key] == script) {
      final pending = _pending[key];
      if (pending != null) return pending;
      final runtime = _pool[key];
      if (runtime != null) {
        if (runtime.localProfileUnavailable) {
          await runtime._refreshSigningCache();
          if (_isDisposed || !identical(_pool[key], runtime)) {
            throw CatPawSourceFailure.playback('cancelled');
          }
        }
        return runtime;
      }
    }
    _removeKey(key);
    final generation = _generations[key]!;
    _scripts[key] = script;
    final runtime = CatPawJsRuntime.configured(
      client: _httpClient,
      diagnosticContext: switch (scope) {
        'search' => '短剧搜索',
        'detail' => '剧集详情',
        'playback' => '正式播放',
        'preload' => '预加载',
        _ => '日常使用',
      },
      trustOfficialScriptForTesting: trustOfficialScriptForTesting,
    );
    final future = () async {
      try {
        await runtime.init(script);
        if (_isDisposed || _generations[key] != generation) {
          throw CatPawSourceFailure.playback('cancelled');
        }
        _pool[key] = runtime;
        return runtime;
      } catch (error) {
        runtime.dispose();
        if (_isDisposed || _generations[key] != generation) {
          throw CatPawSourceFailure.playback('cancelled');
        }
        if (sourceId != 'hongguo' || error is CatPawSourceFailure) rethrow;
        final failure = CatPawSourceFailure.playback('SOURCE_INIT_FAILED');
        runtime.diagnostics.add(
          SourceDiagnosticEntry(
            at: DateTime.now().toUtc(),
            context: runtime.diagnosticContext,
            stage: '数据源初始化',
            errorCode: failure.code,
            advice: SourceDiagnostics.adviceForCode(failure.code),
          ),
        );
        throw failure;
      }
    }();
    _pending[key] = future;
    try {
      return await future;
    } finally {
      if (identical(_pending[key], future)) _pending.remove(key);
    }
  }

  void _removeKey(String key) {
    _generations[key] = (_generations[key] ?? 0) + 1;
    _pending.remove(key);
    _scripts.remove(key);
    _pool.remove(key)?.dispose();
  }

  void cancelPending({String? sourceId, String? scope}) {
    for (final key in _scripts.keys.toList()) {
      final parts = key.split('\u0000');
      if (sourceId != null && parts.first != sourceId) continue;
      if (scope != null && parts.last != scope) continue;
      if (_pending.containsKey(key) || _pool[key]?.hasPendingWork == true) {
        _removeKey(key);
      }
    }
  }

  void shareDetail(String sourceId, String id, CatPawJsRuntime target) {
    if (sourceId != 'hongguo') return;
    for (final entry in _pool.entries) {
      if (!entry.key.startsWith('$sourceId\u0000') ||
          identical(entry.value, target)) {
        continue;
      }
      final snapshot = entry.value.snapshotDetail(id);
      if (snapshot != null) target.restoreDetail(id, snapshot);
    }
  }

  void remove(String sourceId) {
    for (final key
        in _scripts.keys
            .where((key) => key.startsWith('$sourceId\u0000'))
            .toList()) {
      _removeKey(key);
    }
  }

  void clearTransientCaches() {
    for (final runtime in _pool.values) {
      runtime.clearTransientCaches();
    }
  }

  void clear() {
    for (final key in _scripts.keys.toList()) {
      _removeKey(key);
    }
  }

  void disposeAll() {
    if (_isDisposed) return;
    _isDisposed = true;
    clear();
    if (_ownsClient) _httpClient.close();
  }
}
