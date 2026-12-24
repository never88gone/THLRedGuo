import 'package:THLRedLook/models/catalog/models.dart';

enum PlaybackRecoveryAction { cache, alternative, refresh, stop }

class PlaybackRecovery {
  static const maxAttempts = 5;
  int _attempts = 0;
  int _attemptLimit = maxAttempts;
  bool _cacheAttempted = false;
  Duration _retryDelay = Duration.zero;
  Duration? _previousPosition;
  Duration _stableProgress = Duration.zero;
  int get attempts => _attempts;
  int get attemptLimit => _attemptLimit;
  bool get cacheAttempted => _cacheAttempted;
  Duration get retryDelay => _retryDelay;

  static int attemptLimitFor(String errorCode) {
    if (errorCode == 'SOURCE_INIT_FAILED' ||
        errorCode == 'SOURCE_CONFIGURATION_MISSING' ||
        errorCode.startsWith('LOCAL_PROFILE_')) {
      return 0;
    }
    return const {'EMPTY_RESPONSE', 'RESPONSE_NOT_UTF8'}.contains(errorCode)
        ? 2
        : maxAttempts;
  }

  static bool audioOutputFailed(String error) =>
      error.toLowerCase().contains('could not open/initialize audio device');

  static bool videoOutputFailed(String error) {
    final message = error.toLowerCase();
    return message.contains(
          'error opening/initializing the selected video_out (--vo) device',
        ) ||
        message.contains('error opening/initializing the vo window');
  }

  void reset() {
    interruptProgress();
    _attempts = 0;
    _attemptLimit = maxAttempts;
    _cacheAttempted = false;
    _retryDelay = Duration.zero;
  }

  void interruptProgress() {
    _previousPosition = null;
    _stableProgress = Duration.zero;
  }

  bool recordPosition(Duration position, {required bool playing}) {
    if (_attempts == 0) return false;
    if (!playing) {
      interruptProgress();
      return false;
    }
    final previous = _previousPosition;
    _previousPosition = position;
    if (previous == null) return false;
    final delta = position - previous;
    if (delta <= Duration.zero || delta >= const Duration(seconds: 2)) {
      _stableProgress = Duration.zero;
      return false;
    }
    _stableProgress += delta;
    if (_stableProgress < const Duration(seconds: 10)) return false;
    reset();
    return true;
  }

  PlaybackRecoveryAction next(
    PlaybackPlan? plan, {
    bool allowCache = false,
    bool decryptedStream = false,
    String errorCode = '',
  }) {
    interruptProgress();
    _attemptLimit = attemptLimitFor(errorCode);
    if (_attempts >= _attemptLimit) {
      return PlaybackRecoveryAction.stop;
    }
    _attempts++;
    _retryDelay = _attemptLimit == 2
        ? Duration(seconds: _attempts == 1 ? 1 : 3)
        : Duration(milliseconds: 300 * _attempts);
    if (allowCache &&
        !_cacheAttempted &&
        plan != null &&
        !plan.local &&
        (plan.decryptionKey.isNotEmpty || decryptedStream)) {
      _cacheAttempted = true;
      return PlaybackRecoveryAction.cache;
    }
    if (plan?.hasAlternative == true) {
      return PlaybackRecoveryAction.alternative;
    }
    return PlaybackRecoveryAction.refresh;
  }
}

class PlaybackHealth {
  static const stallTimeout = Duration(seconds: 20);
  Duration? _position;
  DateTime? _lastProgress;

  void reset() {
    _position = null;
    _lastProgress = null;
  }

  bool stalled({
    required Duration position,
    required bool playing,
    bool buffering = false,
    required bool foreground,
    required DateTime now,
  }) {
    if ((!playing && !buffering) || !foreground || position != _position) {
      _position = position;
      _lastProgress = now;
      return false;
    }
    _lastProgress ??= now;
    return now.difference(_lastProgress!) >= stallTimeout;
  }
}
