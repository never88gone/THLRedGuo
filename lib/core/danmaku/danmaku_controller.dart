import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/models/danmaku/danmaku_models.dart';
import 'package:THLRedLook/models/catalog/models.dart';

class DanmakuController extends ChangeNotifier {
  DanmakuController(this.repository, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final AppRepository repository;
  final DateTime Function() _now;
  final _pages = <int, DanmakuPage>{};
  final _failures = <int, DateTime>{};
  final _failureCounts = <int, int>{};
  PlaybackPlan? _plan;
  int _generation = 0;
  int? _pendingStart;
  bool _closed = false;
  bool _enabled = true;
  bool _available = false;
  bool _foreground = true;
  bool _playing = false;
  bool _buffering = false;
  bool _seeking = false;
  int positionMs = 0;
  int screenMs = 0;
  int durationMs = 0;
  double rate = 1;
  int motionRevision = 0;
  int dataRevision = 0;
  int timelineRevision = 0;
  List<DanmakuItem> items = const [];
  bool _hasSyncedScreenClock = false;
  double _screenMsExact = 0;

  int get effectiveScreenMs => _hasSyncedScreenClock ? screenMs : positionMs;

  bool get supported =>
      _plan != null &&
      !_plan!.offline &&
      _plan!.session.isNotEmpty &&
      _plan!.danmakuId.isNotEmpty;
  bool get visible =>
      !_closed &&
      supported &&
      _enabled &&
      _available &&
      _foreground &&
      !_seeking &&
      durationMs > 0 &&
      positionMs < durationMs;
  bool get moving => visible && _playing && !_buffering;
  bool get loading => _pendingStart != null;
  bool get canRetry => visible && _failures.isNotEmpty;
  String get status {
    if (!_enabled) return '弹幕已关闭';
    if (_plan?.offline == true) return '本地播放不加载弹幕';
    if (_plan != null && !supported) return '本集暂不支持弹幕';
    if (canRetry) return '弹幕暂不可用，可重试';
    if (loading && _pages.isEmpty) return '正在加载弹幕';
    if (_pages.isNotEmpty) {
      return items.isEmpty ? '这段暂无弹幕' : '已载入 ${items.length} 条弹幕';
    }
    return '等待播放';
  }

  void setPlan(PlaybackPlan? plan) {
    if (_closed || identical(_plan, plan)) return;
    _cancel();
    _plan = plan;
    _pages.clear();
    _failures.clear();
    _failureCounts.clear();
    _rebuildItems();
    _seeking = false;
    _available = false;
    positionMs = durationMs = 0;
    _resetScreenClock(0, invalidateTimeline: true);
    _resetMotion();
    notifyListeners();
  }

  void setEnabled(bool enabled) {
    if (_closed || _enabled == enabled) return;
    _enabled = enabled;
    _cancel();
    if (enabled) {
      _failures.clear();
      _failureCounts.clear();
    }
    _resetScreenClock(positionMs, invalidateTimeline: true);
    _resetMotion();
    notifyListeners();
    _ensureWindow();
  }

  void update({
    required Duration position,
    required Duration duration,
    required double speed,
    required bool playing,
    required bool buffering,
    required bool foreground,
    required bool available,
    bool discontinuity = false,
  }) {
    if (_closed) return;
    final wasVisible = visible, wasMoving = moving, wasAvailable = _available;
    final previousRate = rate;
    final previousPositionMs = positionMs;
    final nextPosition = position.inMilliseconds.clamp(0, danmakuMaxDurationMs);
    final rawDuration = duration.inMilliseconds;
    final nextDuration = rawDuration > 0 && rawDuration <= danmakuMaxDurationMs
        ? rawDuration
        : 0;
    final durationDelta = nextDuration > 0 && durationMs > 0
        ? (nextDuration - durationMs).abs()
        : 0;
    final significantDurationChange =
        nextDuration > 0 && durationMs > 0 && durationDelta > 1500;
    final minorDurationAdjustment =
        nextDuration > 0 &&
        durationMs > 0 &&
        nextDuration != durationMs &&
        durationDelta <= 1500;
    final backwardJump = positionMs - nextPosition > 300;
    final jumped =
        !_seeking &&
        (discontinuity || backwardJump || nextPosition - positionMs > 2000);
    if (significantDurationChange) {
      _cancel();
      _pages.clear();
      _failures.clear();
      _failureCounts.clear();
      _rebuildItems();
    } else if (minorDurationAdjustment) {
      final previousDuration = durationMs;
      final removed = <int>[];
      _pages.removeWhere((key, page) {
        final invalid =
            page.nextMs > nextDuration ||
            (nextDuration > previousDuration &&
                page.nextMs == previousDuration &&
                page.nextMs - page.startMs < danmakuWindowMs);
        if (invalid) removed.add(key);
        return invalid;
      });
      if (removed.isNotEmpty) {
        if (_pendingStart != null && removed.contains(_pendingStart)) {
          _cancel();
        }
        _rebuildItems();
      }
    } else if (jumped) {
      _cancel();
    }
    if (!_seeking) {
      if (significantDurationChange || jumped || !_hasSyncedScreenClock) {
        positionMs = nextPosition;
        _resetScreenClock(nextPosition, invalidateTimeline: true);
      } else if (nextPosition > previousPositionMs) {
        positionMs = nextPosition;
        final advanceRate = previousRate > 0 ? previousRate : 1.0;
        _screenMsExact += (nextPosition - previousPositionMs) / advanceRate;
        screenMs = _screenMsExact.round();
      }
    }
    if (nextDuration > 0 || durationMs == 0) {
      durationMs = nextDuration;
    }
    rate = speed.isFinite && speed > 0 ? speed : 1;
    _playing = playing;
    _buffering = buffering;
    _foreground = foreground;
    _available = available;
    if (wasVisible && !visible) {
      _cancel();
      timelineRevision++;
    }
    if (jumped ||
        significantDurationChange ||
        wasVisible != visible ||
        wasMoving != moving) {
      _resetMotion();
    }
    if (wasVisible ||
        visible ||
        wasAvailable != available ||
        wasMoving != moving ||
        jumped ||
        significantDurationChange) {
      notifyListeners();
    }
    _ensureWindow();
  }

  void beginSeek() {
    if (_closed) return;
    final alreadySeeking = _seeking;
    _cancel();
    _seeking = true;
    if (!alreadySeeking) {
      timelineRevision++;
      _resetMotion();
      notifyListeners();
    }
  }

  void endSeek(Duration position) {
    if (_closed) return;
    _seeking = false;
    positionMs = position.inMilliseconds.clamp(0, danmakuMaxDurationMs);
    _resetScreenClock(positionMs, invalidateTimeline: true);
    _resetMotion();
    notifyListeners();
    _ensureWindow();
  }

  void retry() {
    if (_closed || !visible) return;
    _failures.clear();
    _failureCounts.clear();
    _ensureWindow();
    notifyListeners();
  }

  void _resetScreenClock(int baseMs, {bool invalidateTimeline = false}) {
    _hasSyncedScreenClock = true;
    _screenMsExact = baseMs.toDouble();
    screenMs = baseMs;
    if (invalidateTimeline) {
      timelineRevision++;
    }
  }

  void _resetMotion() {
    motionRevision++;
  }

  void _cancel() {
    _generation++;
    if (_pendingStart != null) {
      _pendingStart = null;
      unawaited(repository.cancelDanmaku().catchError((Object _) {}));
    }
  }

  DanmakuPage? _covering(int position) {
    DanmakuPage? found;
    for (final page in _pages.values) {
      if (page.startMs <= position &&
          position < page.nextMs &&
          (found == null || page.startMs > found.startMs)) {
        found = page;
      }
    }
    return found;
  }

  void _ensureWindow() {
    if (!visible || _buffering || _pendingStart != null) return;
    final page = _covering(positionMs);
    var start = positionMs ~/ danmakuWindowMs * danmakuWindowMs;
    if (page == null && _pages.containsKey(start)) start = positionMs;
    if (page != null) {
      final lookaheadMs = math.max(
        danmakuLifetimeMs,
        (danmakuLifetimeMs * (rate > 1 ? rate : 1))
            .round()
            .clamp(danmakuLifetimeMs, 15000),
      );
      if (!moving ||
          positionMs < page.nextMs - lookaheadMs ||
          page.nextMs >= durationMs ||
          _covering(page.nextMs) != null) {
        return;
      }
      start = page.nextMs;
    }
    final retryAt = _failures[start];
    if (retryAt != null && _now().isBefore(retryAt)) return;
    unawaited(_load(start));
  }

  Future<void> _load(int start) async {
    final ticket = _generation;
    final plan = _plan!;
    final duration = durationMs;
    _pendingStart = start;
    notifyListeners();
    try {
      final page = await repository.danmaku(
        plan,
        startMs: start,
        durationMs: duration,
      );
      if (_closed || ticket != _generation) return;
      if (page.episodeId != plan.danmakuId ||
          page.startMs != start ||
          page.nextMs <= start ||
          page.nextMs > duration ||
          page.items.length > 90 ||
          page.items.any(
            (item) => item.timeMs < start || item.timeMs >= page.nextMs,
          )) {
        throw const FormatException('弹幕时间范围无效');
      }
      _pages[start] = page;
      _failures.remove(start);
      _failureCounts.remove(start);
      final nearest = _pages.keys.toList()
        ..sort(
          (a, b) => (a - positionMs).abs().compareTo((b - positionMs).abs()),
        );
      for (final key in nearest.skip(6)) {
        _pages.remove(key);
      }
      _rebuildItems();
    } catch (_) {
      if (_closed || ticket != _generation) return;
      final failures = (_failureCounts[start] ?? 0) + 1;
      _failureCounts[start] = failures;
      final backoffSeconds = failures <= 1
          ? 3
          : failures == 2
          ? 8
          : 15;
      _failures[start] = _now().add(Duration(seconds: backoffSeconds));
      while (_failures.length > 8) {
        final oldest = _failures.keys.first;
        _failures.remove(oldest);
        _failureCounts.remove(oldest);
      }
    } finally {
      if (!_closed && ticket == _generation) {
        _pendingStart = null;
        notifyListeners();
        _ensureWindow();
      }
    }
  }

  void _rebuildItems() {
    final unique = <String, DanmakuItem>{};
    final pages = _pages.values.toList()
      ..sort((a, b) => a.startMs.compareTo(b.startMs));
    for (final page in pages) {
      for (final item in page.items) {
        unique.putIfAbsent(item.id, () => item);
      }
    }
    final sorted = unique.values.toList()
      ..sort((a, b) => a.timeMs.compareTo(b.timeMs));
    items = List.unmodifiable(sorted);
    dataRevision++;
  }

  @override
  void dispose() {
    _closed = true;
    _cancel();
    super.dispose();
  }
}
