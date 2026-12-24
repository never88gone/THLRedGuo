import 'dart:async';

import 'package:flutter/material.dart';

import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/js/catpaw_js_runtime.dart';
import 'package:THLRedLook/core/js/js_source_service.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/pages/sources/sources_page.dart';

class SourceResetGuideRequest {
  const SourceResetGuideRequest({required this.id, required this.notice});

  final int id;
  final String notice;
}

class SourceResetCoordinator extends ChangeNotifier {
  SourceResetCoordinator._();

  static final SourceResetCoordinator instance = SourceResetCoordinator._();

  static const String defaultGuideNotice =
      '检测到视频或剧集接口请求失败，可能是旧会话或凭证已过期。请点击下方「重置数据源与凭证」重建官方连接后再返回重试。';

  static const Set<String> strongResetCodes = {
    'EMPTY_RESPONSE',
    'RESPONSE_NOT_UTF8',
    'INVALID_RESPONSE',
    'DETAIL_REJECTED',
    'DISCOVERY_REJECTED',
    'SEARCH_REJECTED',
    'SEARCH_TAB_MISSING',
    'INVALID_SEARCH_CURSOR',
    'GUEST_REGISTRATION_FAILED',
    'NO_STREAM',
    'NO_STREAM_URL',
    'MISSING_MODEL',
    'BUSINESS_REJECTED',
    'HTTP_401',
    'HTTP_403',
    'HTTP_429',
  };

  static const Set<String> _excludedCodes = {
    'cancelled',
    'CANCELLED',
    'local_media',
    'SOURCE_INIT_FAILED',
    'SOURCE_CONFIGURATION_MISSING',
    'LOCAL_PROFILE_REQUIRED',
    'LOCAL_PROFILE_INVALID',
    'LOCAL_PROFILE_UNAVAILABLE',
    'SECONDARY_VERIFICATION_REQUIRED',
    'CHALLENGE_REQUIRED',
  };

  static const List<String> _strongMessageHints = [
    '没有返回播放数据',
    '没有返回数据',
    '接口返回空正文',
    '访客会话初始化失败',
    '官方详情接口暂不可用',
    '官方发现接口暂不可用',
    '官方接口返回的播放数据无效',
    '官方播放接口拒绝当前请求',
    '站源暂未返回本集可播放地址',
  ];

  int _nextId = 1;
  SourceResetGuideRequest? _latestRequest;
  VoidCallback? _hostNavigator;
  bool Function()? _hostMounted;

  SourceResetGuideRequest? get latestRequest => _latestRequest;
  bool get hasHost => _hostNavigator != null && (_hostMounted?.call() ?? true);

  void registerHost(VoidCallback callback, {bool Function()? isMounted}) {
    _hostNavigator = callback;
    _hostMounted = isMounted;
  }

  void unregisterHost(VoidCallback callback) {
    if (_hostNavigator == callback || !(_hostMounted?.call() ?? true)) {
      _hostNavigator = null;
      _hostMounted = null;
    }
  }

  void openSourceReset({String? notice}) {
    final message = (notice != null && notice.trim().isNotEmpty)
        ? notice.trim()
        : defaultGuideNotice;
    _latestRequest = SourceResetGuideRequest(id: _nextId++, notice: message);
    notifyListeners();
  }

  void consumeRequest(int id) {
    if (_latestRequest?.id == id) {
      _latestRequest = null;
    }
  }

  void clearRequest() {
    _latestRequest = null;
  }

  static bool isOfficialHongguo({
    String dramaSource = '',
    String dramaId = '',
    String? activeSourceId,
  }) {
    final source = dramaSource.trim().toLowerCase();
    if (source.isNotEmpty) {
      return source == 'hongguo';
    }
    final trimmedId = dramaId.trim();
    if (trimmedId.contains(':')) {
      return trimmedId.split(':').first.trim().toLowerCase() == 'hongguo';
    }
    final active =
        (activeSourceId ?? JsSourceService.current?.activeSourceId ?? '')
            .trim()
            .toLowerCase();
    return active.isEmpty || active == 'hongguo';
  }

  static String extractErrorCode(Object? error, [String? explicitCode]) {
    final explicit = explicitCode?.trim() ?? '';
    if (explicit.isNotEmpty) return explicit;
    if (error is AppFailure) return error.code.trim();
    if (error is CatPawSourceFailure) return error.code.trim();
    return '';
  }

  static bool shouldAutoDialog({
    String? errorCode,
    Object? error,
    String? errorMessage,
    String dramaSource = '',
    String dramaId = '',
    String? activeSourceId,
    bool supportsSourceManagement = true,
  }) {
    if (!supportsSourceManagement) return false;
    if (!isOfficialHongguo(
      dramaSource: dramaSource,
      dramaId: dramaId,
      activeSourceId: activeSourceId,
    )) {
      return false;
    }
    final code = extractErrorCode(error, errorCode);
    if (_excludedCodes.contains(code)) return false;
    if (strongResetCodes.contains(code)) return true;
    final msg = (errorMessage ?? error?.toString() ?? '').trim();
    if (msg.isEmpty) return false;
    return _strongMessageHints.any(msg.contains);
  }

  static bool shouldOfferReset({
    String? errorCode,
    Object? error,
    String? errorMessage,
    String dramaSource = '',
    String dramaId = '',
    String? activeSourceId,
    bool supportsSourceManagement = true,
  }) {
    if (!supportsSourceManagement) return false;
    if (!isOfficialHongguo(
      dramaSource: dramaSource,
      dramaId: dramaId,
      activeSourceId: activeSourceId,
    )) {
      return false;
    }
    final code = extractErrorCode(error, errorCode);
    if (_excludedCodes.contains(code)) return false;
    if (code == 'DNS' || code == 'TLS') return false;
    if (strongResetCodes.contains(code) ||
        code == 'MISSING_EPISODE' ||
        code == 'CORE_ERROR' ||
        code == 'TIMEOUT' ||
        code == 'CONNECTION' ||
        code.startsWith('HTTP_')) {
      return true;
    }
    final msg = (errorMessage ?? error?.toString() ?? '').trim();
    if (_strongMessageHints.any(msg.contains)) return true;
    return code.isEmpty &&
        (msg.contains('官方') ||
            msg.contains('站源') ||
            msg.contains('数据源') ||
            msg.contains('接口') ||
            msg.contains('空正文'));
  }

  Future<void> navigateToSourceReset(
    BuildContext context, {
    required AppRepository repository,
    required LocalStore store,
    String? notice,
    Future<void> Function()? onBeforeNavigate,
  }) async {
    final effectiveNotice = (notice != null && notice.trim().isNotEmpty)
        ? notice.trim()
        : defaultGuideNotice;
    if (onBeforeNavigate != null) {
      await onBeforeNavigate();
    }
    if (!context.mounted) return;
    if (hasHost) {
      openSourceReset(notice: effectiveNotice);
      Navigator.of(
        context,
        rootNavigator: true,
      ).popUntil((route) => route.isFirst);
      _hostNavigator?.call();
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SourcesScreen(
          repository: repository,
          store: store,
          initialSource: 'hongguo',
          resetGuideNotice: effectiveNotice,
          autoFocusReset: true,
        ),
      ),
    );
  }
}
