import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';

import 'package:THLRedLook/utils/screen/app_layout.dart';
import 'package:THLRedLook/views/common/widgets.dart';

enum SwipeAction { none, brightness, episode, seek, volume }

class GestureHudState {
  const GestureHudState({
    this.type = SwipeAction.none,
    this.value = 0.0,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.deltaSeconds = 0,
  });
  final SwipeAction type;
  final double value; // 0.0 ~ 1.0
  final Duration position;
  final Duration duration;
  final int deltaSeconds;
}

class PlayerInteractions extends ChangeNotifier {
  PlayerInteractions({
    required this.player,
    required this.available,
    required this.baseSpeed,
    required this.onTogglePlayback,
    required this.onFullscreen,
    required this.onEpisode,
    this.onSeek,
    this.onVolumeChanged,
  }) {
    if (player.state.volume > 0) {
      _unmutedVolume = player.state.volume;
    }
    _playing = player.stream.playing.listen((playing) {
      if (!playing) cancel();
    });
    AppDevice.getBrightness().then((val) {
      if (!_disposed) {
        _brightness = val;
        notifyListeners();
      }
    }).catchError((_) {});
  }

  final Player player;
  final bool Function() available;
  final double Function() baseSpeed;
  final VoidCallback onTogglePlayback;
  final VoidCallback onFullscreen;
  final String Function(int direction) onEpisode;
  final Future<void> Function(Duration)? onSeek;
  ValueChanged<double>? onVolumeChanged;
  late final StreamSubscription<bool> _playing;
  Timer? _holdTimer;
  Timer? _hintTimer;
  DateTime _lastScrollTime = DateTime(2000);
  double _accumulatedScrollDy = 0.0;
  Future<void> _rates = Future<void>.value();
  final Set<int> _pointers = {};
  int? _pointer;
  Offset? _origin;
  Duration _started = Duration.zero;
  double _swipeThreshold = 70;
  bool _swipeEnabled = false;
  bool _episodeSwipeEnabled = true;
  bool _horizontalSeekOnly = false;
  bool _moved = false;
  bool _held = false;
  bool _boosting = false;
  bool _keyboardHold = false;
  bool _cancelUntilRelease = false;
  bool _disposed = false;
  double _unmutedVolume = 100;
  String _feedback = '';
  bool _suppressNextTap = false;
  SwipeAction _swipeAction = SwipeAction.none;
  GestureHudState _hudState = const GestureHudState();
  double _brightness = 0.5;
  double _initialBrightness = 0.5;
  double _viewHeight = 0.0;
  double _viewWidth = 0.0;
  Duration _initialPosition = Duration.zero;
  Duration _targetPosition = Duration.zero;
  int _seekDeltaSeconds = 0;
  Timer? _hudTimer;

  GestureHudState get hudState => _hudState;
  double get brightness => _brightness;
  bool get isBrightnessActive => _hudState.type == SwipeAction.brightness;
  bool get isSeekActive => _hudState.type == SwipeAction.seek;

  void setBrightnessDirect(double value) {
    if (_disposed) return;
    _brightness = value.clamp(0.01, 1.0);
    AppDevice.setBrightness(_brightness);
    _showHud(SwipeAction.brightness, _brightness);
  }

  void dismissBrightnessHud() {
    _scheduleDismissHud();
  }
  String get feedback => _feedback;
  bool get boosting => _boosting;
  bool get suppressTap => _suppressNextTap || _cancelUntilRelease;
  Future<void> get pendingRates => _rates;

  void hint(String message, {bool persistent = false}) {
    if (_disposed) return;
    _hintTimer?.cancel();
    if (_feedback != message) {
      _feedback = message;
      notifyListeners();
    }
    if (!persistent && message.isNotEmpty) {
      _hintTimer = Timer(const Duration(milliseconds: 1200), () {
        hint(_boosting ? '3 倍速 · 松开恢复' : '', persistent: true);
      });
    }
  }

  Future<void> applySpeed() => _setRate(baseSpeed());

  Future<void> _setRate(double value) {
    _rates = _rates
        .catchError((Object _) {})
        .then((_) => player.setRate(value));
    unawaited(
      _rates.catchError((Object _) {
        hint('倍速调整失败，请重试');
      }),
    );
    return _rates;
  }

  void _beginHold({bool keyboard = false}) {
    if (!available() || _holdTimer != null || _boosting) return;
    _keyboardHold = keyboard;
    _holdTimer = Timer(const Duration(milliseconds: 350), () {
      _holdTimer = null;
      if (_disposed ||
          !available() ||
          !player.state.playing ||
          player.state.completed) {
        return;
      }
      _boosting = true;
      _held = true;
      _suppressNextTap = true;
      unawaited(_setRate(3));
      hint('3 倍速 · 松开恢复', persistent: true);
    });
  }

  void _endHold({bool tap = false, bool silent = false}) {
    final wasKeyboard = _keyboardHold;
    final boosted = _boosting;
    _holdTimer?.cancel();
    _holdTimer = null;
    _keyboardHold = false;
    _boosting = false;
    if (boosted) {
      unawaited(_setRate(baseSpeed()));
      if (!silent) hint('恢复 ${baseSpeed()} 倍速');
    } else if (tap && wasKeyboard) {
      seek(5);
    }
  }

  void cancel({bool clearHint = true}) {
    if (_disposed) return;
    if (_pointers.isNotEmpty) {
      _cancelUntilRelease = true;
      _suppressNextTap = true;
    }
    _pointer = null;
    _origin = null;
    _endHold(silent: true);
    if (clearHint) hint('');
  }

  void pointerDown(
    PointerDownEvent event, {
    required bool swipeEnabled,
    bool episodeSwipeEnabled = true,
    bool allowMouseSeek = false,
    double width = 0.0,
    required double height,
  }) {
    _pointers.add(event.pointer);
    if (_pointers.length != 1 || _cancelUntilRelease) {
      cancel();
      return;
    }
    if (!available() || event.buttons != kPrimaryButton) return;
    _pointer = event.pointer;
    _origin = event.localPosition;
    _started = event.timeStamp;
    _swipeEnabled = swipeEnabled && event.kind == PointerDeviceKind.touch;
    _episodeSwipeEnabled = episodeSwipeEnabled;
    _horizontalSeekOnly = !_swipeEnabled && allowMouseSeek;
    _swipeThreshold = math.max(28, math.min(64, height * .065));
    _viewHeight = height;
    _viewWidth = width;
    _moved = _held = false;
    _suppressNextTap = false;
    _swipeAction = SwipeAction.none;
    _initialPosition = player.state.position;
    _targetPosition = _initialPosition;
    _seekDeltaSeconds = 0;

    _beginHold();
  }

  void pointerMove(PointerMoveEvent event) {
    if (_pointer != event.pointer || _origin == null) return;
    final diff = event.localPosition - _origin!;
    if (diff.distance > 8) {
      _moved = true;
      _suppressNextTap = true;
      _endHold();
    }
    if ((!_swipeEnabled && !_horizontalSeekOnly) || !_moved || _viewHeight <= 0) {
      return;
    }

    final dx = event.localPosition.dx - _origin!.dx;
    final dy = _origin!.dy - event.localPosition.dy; // 向上滑动为正，向下滑动为负

    if (_swipeAction == SwipeAction.none && diff.distance > 12) {
      if (dx.abs() > dy.abs() * 1.1) {
        _swipeAction = SwipeAction.seek;
        _initialPosition = player.state.position;
      } else if (_swipeEnabled && dy.abs() > dx.abs() * 1.1) {
        if (_viewWidth > 0 && _origin!.dx < _viewWidth * 0.35) {
          _swipeAction = SwipeAction.brightness;
          AppDevice.getBrightness().then((val) {
            if (_pointer == event.pointer) {
              _initialBrightness = _brightness = val;
              _showHud(SwipeAction.brightness, _brightness);
            }
          });
        } else if (_episodeSwipeEnabled) {
          _swipeAction = SwipeAction.episode;
        }
      }
    }

    if (_swipeAction == SwipeAction.brightness) {
      final deltaRatio = dy / (_viewHeight * 0.6);
      _brightness = (_initialBrightness + deltaRatio).clamp(0.01, 1.0);
      AppDevice.setBrightness(_brightness);
      _showHud(SwipeAction.brightness, _brightness);
    } else if (_swipeAction == SwipeAction.seek) {
      final duration = player.state.duration;
      if (duration > Duration.zero && _viewWidth > 0) {
        final totalSeconds = duration.inSeconds;
        final span = math.max(60.0, math.min(300.0, totalSeconds.toDouble() * 0.6));
        final deltaSec = (dx / (_viewWidth * 0.65) * span).round();
        final targetMs = (_initialPosition.inMilliseconds + deltaSec * 1000)
            .clamp(0, duration.inMilliseconds);
        _targetPosition = Duration(milliseconds: targetMs);
        _seekDeltaSeconds = ((targetMs - _initialPosition.inMilliseconds) / 1000).round();
        _showSeekHud(
          position: _targetPosition,
          duration: duration,
          deltaSeconds: _seekDeltaSeconds,
        );
      }
    }
  }

  void pointerUp(PointerUpEvent event) {
    _pointers.remove(event.pointer);
    if (_cancelUntilRelease) {
      _suppressNextTap = true;
      if (_pointers.isEmpty) _cancelUntilRelease = false;
      return;
    }
    if (_pointer != event.pointer || _origin == null) return;
    final delta = event.localPosition - _origin!;
    if (!_moved && delta.distance > 8) {
      _moved = true;
      _endHold(silent: true);
    }
    final isVertical = delta.dy.abs() >= _swipeThreshold && delta.dy.abs() > delta.dx.abs() * 1.5;
    if (_swipeAction == SwipeAction.none &&
        _swipeEnabled &&
        _moved &&
        isVertical) {
      if (_viewWidth > 0 && _origin!.dx < _viewWidth * 0.35) {
        _swipeAction = SwipeAction.brightness;
      } else if (_episodeSwipeEnabled) {
        _swipeAction = SwipeAction.episode;
      }
    }

    if (_swipeAction == SwipeAction.seek) {
      if (_moved &&
          (_seekDeltaSeconds != 0 || _targetPosition != _initialPosition) &&
          available()) {
        unawaited((onSeek ?? player.seek)(_targetPosition));
      }
      _scheduleDismissHud();
    } else if (_swipeAction == SwipeAction.episode &&
        _swipeEnabled &&
        _episodeSwipeEnabled &&
        !_held &&
        _moved &&
        isVertical &&
        event.timeStamp - _started < const Duration(milliseconds: 1500)) {
      if (available()) hint(onEpisode(delta.dy < 0 ? 1 : -1));
    } else if (_swipeAction == SwipeAction.brightness) {
      _scheduleDismissHud();
    }

    if (_moved || _held || _swipeAction != SwipeAction.none || delta.distance > 8) {
      _suppressNextTap = true;
    }
    _pointer = null;
    _origin = null;
    _moved = false;
    _swipeAction = SwipeAction.none;
    _endHold();
  }

  void pointerCancel(PointerCancelEvent event) {
    _pointers.remove(event.pointer);
    cancel();
    _suppressNextTap = true;
    if (_pointers.isEmpty) _cancelUntilRelease = false;
  }

  void _showHud(SwipeAction action, double value) {
    if (_disposed) return;
    _hudTimer?.cancel();
    _hudState = GestureHudState(type: action, value: value);
    notifyListeners();
  }

  void _showSeekHud({
    required Duration position,
    required Duration duration,
    required int deltaSeconds,
  }) {
    if (_disposed) return;
    _hudTimer?.cancel();
    _hudState = GestureHudState(
      type: SwipeAction.seek,
      position: position,
      duration: duration,
      deltaSeconds: deltaSeconds,
    );
    notifyListeners();
  }

  void _scheduleDismissHud() {
    _hudTimer?.cancel();
    _hudTimer = Timer(const Duration(milliseconds: 1000), () {
      if (_disposed) return;
      _hudState = const GestureHudState();
      notifyListeners();
    });
  }

  void seek(int seconds) {
    if (!available() || player.state.duration <= Duration.zero) return;
    _endHold();
    final currentMs = player.state.position.inMilliseconds;
    final target = (currentMs + seconds * 1000)
        .clamp(0, player.state.duration.inMilliseconds);
    if (target == currentMs) return;
    unawaited((onSeek ?? player.seek)(Duration(milliseconds: target)));
    hint('${seconds > 0 ? '快进至' : '后退至'} ${formatPosition(target / 1000)}');
  }

  void changeVolume(double delta) {
    if (!available()) return;
    final volume = (player.state.volume + delta).clamp(0.0, 100.0);
    unawaited(player.setVolume(volume));
    if (volume > 0) _unmutedVolume = volume;
    onVolumeChanged?.call(volume);
    _showHud(SwipeAction.volume, volume / 100.0);
    _scheduleDismissHud();
  }

  void toggleMute() {
    if (!available()) return;
    final current = player.state.volume;
    if (current > 0) _unmutedVolume = current;
    final target = current > 0 ? 0.0 : _unmutedVolume;
    unawaited(player.setVolume(target));
    onVolumeChanged?.call(target);
    _showHud(SwipeAction.volume, target / 100.0);
    _scheduleDismissHud();
  }

  void setVolumeDirect(double volume) {
    if (!available()) return;
    final v = volume.clamp(0.0, 100.0);
    unawaited(player.setVolume(v));
    if (v > 0) _unmutedVolume = v;
    onVolumeChanged?.call(v);
    _showHud(SwipeAction.volume, v / 100.0);
    _scheduleDismissHud();
  }

  void handleScrollVolume(double dy) {
    if (!available()) return;
    _accumulatedScrollDy += dy;
    final now = DateTime.now();
    if (now.difference(_lastScrollTime).inMilliseconds < 40) {
      return;
    }
    if (_accumulatedScrollDy.abs() >= 8.0) {
      final step = _accumulatedScrollDy < 0 ? 5.0 : -5.0;
      changeVolume(step);
      _accumulatedScrollDy = 0.0;
      _lastScrollTime = now;
    }
  }

  KeyEventResult key(KeyEvent event) {
    final key = event.logicalKey;
    if (event is KeyUpEvent) {
      if (key == LogicalKeyboardKey.arrowRight && _keyboardHold) {
        _endHold(tap: available());
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    final hardware = HardwareKeyboard.instance;
    if (hardware.isAltPressed ||
        hardware.isMetaPressed ||
        hardware.isShiftPressed) {
      cancel();
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.f11 || key == LogicalKeyboardKey.keyF) {
      if (event is KeyDownEvent) {
        cancel();
        onFullscreen();
      }
      return KeyEventResult.handled;
    }
    if (hardware.isControlPressed || !available()) {
      return KeyEventResult.ignored;
    }
    if (key != LogicalKeyboardKey.arrowRight) _endHold();
    if (key == LogicalKeyboardKey.arrowRight) {
      if (event is KeyDownEvent) _beginHold(keyboard: true);
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      seek(-5);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      changeVolume(5);
    } else if (key == LogicalKeyboardKey.arrowDown) {
      changeVolume(-5);
    } else if (key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.mediaPlayPause) {
      if (event is KeyDownEvent) onTogglePlayback();
    } else if (key == LogicalKeyboardKey.keyM) {
      if (event is KeyDownEvent) toggleMute();
    } else if (key == LogicalKeyboardKey.mediaTrackNext ||
        key == LogicalKeyboardKey.mediaTrackPrevious) {
      if (event is KeyDownEvent) {
        hint(onEpisode(key == LogicalKeyboardKey.mediaTrackNext ? 1 : -1));
      }
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    _disposed = true;
    _holdTimer?.cancel();
    _hintTimer?.cancel();
    _hudTimer?.cancel();
    AppDevice.resetBrightness(); // 离开播放器时自动恢复手机/平板系统默认亮度
    if (_boosting) unawaited(_setRate(baseSpeed()));
    _boosting = false;
    _playing.cancel();
    _pointers.clear();
    super.dispose();
  }
}
