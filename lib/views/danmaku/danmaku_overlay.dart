import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'package:THLRedLook/utils/theme/app_colors.dart';
import 'package:THLRedLook/utils/emoji/emoji_helper.dart';
import 'package:THLRedLook/core/danmaku/danmaku_controller.dart';
import 'package:THLRedLook/models/danmaku/danmaku_models.dart';

class DanmakuFlight {
  const DanmakuFlight(
    this.item,
    this.text,
    this.lane,
    this.width,
    this.durationMs,
  );
  final DanmakuItem item;
  final String text;
  final int lane;
  final double width;
  final int durationMs;
}

int calculateDanmakuLifetimeMs(DanmakuItem item) {
  final hash = item.id.hashCode.abs();
  final factor = (hash % 1000) / 1000.0;
  final offset = ((factor - 0.5) * 3000).round();
  return (8000 + offset).clamp(6500, 9800);
}

String _formatDanmakuText(String raw) {
  final emojified = EmojiHelper.emojify(raw);
  final runes = emojified.runes;
  return String.fromCharCodes(runes.take(100)) + (runes.length > 100 ? '…' : '');
}

List<DanmakuFlight> planDanmaku(
  List<DanmakuItem> items, {
  required double width,
  required int rows,
  required double Function(String) measure,
  double speed = 1.0,
}) {
  if (!width.isFinite || width <= 0 || rows < 1) return const [];
  final effectiveSpeed = speed.isFinite && speed > 0 ? speed : 1.0;
  final laneCount = rows.clamp(1, 8);
  final lanes = List<DanmakuFlight?>.filled(laneCount, null);
  final sorted = items.toList()..sort((a, b) => a.timeMs.compareTo(b.timeMs));
  final seen = <String>{};
  final flights = <DanmakuFlight>[];

  final maxConcurrent = width > 800 ? 18 : 30;
  for (final item in sorted) {
    if (item.id.isEmpty ||
        item.text.trim().isEmpty ||
        item.timeMs < 0 ||
        !seen.add(item.id)) {
      continue;
    }
    if (flights.reversed
            .takeWhile(
              (flight) =>
                  ((item.timeMs - flight.item.timeMs) / effectiveSpeed) <
                  flight.durationMs,
            )
            .length >=
        maxConcurrent) {
      continue;
    }
    final text = _formatDanmakuText(item.text);
    final size = measure(text).ceilToDouble() + 8;
    final durationMs = calculateDanmakuLifetimeMs(item);

    int bestLane = -1;
    double maxSafetyMargin = -1;

    for (int l = 0; l < laneCount; l++) {
      final prev = lanes[l];
      if (prev == null) {
        bestLane = l;
        break;
      }
      final gap = ((item.timeMs - prev.item.timeMs) / effectiveSpeed).round();
      if (gap >= prev.durationMs) {
        bestLane = l;
        break;
      }
      final margin = _laneSafetyMargin(
        width: width,
        prevWidth: prev.width,
        prevDurationMs: prev.durationMs,
        currWidth: size,
        currDurationMs: durationMs,
        gapMs: gap,
      );
      if (margin != null && margin > maxSafetyMargin) {
        maxSafetyMargin = margin;
        bestLane = l;
      }
    }

    if (bestLane < 0) continue;

    final flight = DanmakuFlight(item, text, bestLane, size, durationMs);
    lanes[bestLane] = flight;
    flights.add(flight);
  }
  return flights;
}

double? _laneSafetyMargin({
  required double width,
  required double prevWidth,
  required int prevDurationMs,
  required double currWidth,
  required int currDurationMs,
  required int gapMs,
}) {
  if (gapMs <= 0) return null;
  // 条件 1: 入场碰撞检查（后弹幕入场时，前弹幕尾部已完全进入且拉开至少 28px）
  final prevSpeed = (width + prevWidth) / prevDurationMs;
  final prevMovedAtEntry = prevSpeed * gapMs;
  final entryClearance = prevMovedAtEntry - prevWidth;
  if (entryClearance < 28) {
    return null;
  }

  // 条件 2: 出场追尾检查（在前弹幕出屏幕前，后弹幕不能追上前弹幕尾部）
  final currSpeed = (width + currWidth) / currDurationMs;
  final remainingTime = prevDurationMs - gapMs;
  final currMovedAtPrevExit = currSpeed * remainingTime;
  final exitClearance = width - currMovedAtPrevExit;
  if (exitClearance < 28) {
    return null;
  }

  return math.min(entryClearance, exitClearance);
}

class DanmakuOverlay extends StatefulWidget {
  const DanmakuOverlay({
    super.key,
    required this.controller,
    required this.aspectRatio,
    this.style = const DanmakuStyle(),
  });
  final DanmakuController controller;
  final double aspectRatio;
  final DanmakuStyle style;

  @override
  State<DanmakuOverlay> createState() => _DanmakuOverlayState();
}

class _ActiveFlight {
  const _ActiveFlight({
    required this.flight,
    required this.spawnDisplayMs,
    required this.initialElapsedMs,
  });

  final DanmakuFlight flight;
  final double spawnDisplayMs;
  final int initialElapsedMs;
}

class _DanmakuOverlayState extends State<DanmakuOverlay>
    with TickerProviderStateMixin {
  DanmakuController? _controller;
  int _timelineRevision = -1;
  double _lastWidth = -1;
  int _lastRows = -1;
  double _lastFontSize = -1;
  TextScaler? _lastScaler;
  double _displayClockMs = 0;
  Duration? _lastTickElapsed;
  late final Ticker _clockTicker;
  late final ValueNotifier<bool> _movingNotifier = ValueNotifier<bool>(false);
  final Map<String, _ActiveFlight> _active = {};
  final Set<String> _retiredIds = {};

  @override
  void initState() {
    super.initState();
    _clockTicker = createTicker(_handleClockTick);
    widget.controller.addListener(_syncClockTicker);
    _syncClockTicker();
  }

  @override
  void didUpdateWidget(DanmakuOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.removeListener(_syncClockTicker);
      widget.controller.addListener(_syncClockTicker);
    }
    _syncClockTicker();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncClockTicker);
    _clockTicker.dispose();
    _movingNotifier.dispose();
    super.dispose();
  }

  void _handleClockTick(Duration elapsed) {
    final prev = _lastTickElapsed;
    _lastTickElapsed = elapsed;
    if (prev == null || !widget.controller.moving || !widget.controller.visible) {
      return;
    }
    final deltaMs = (elapsed - prev).inMicroseconds / 1000.0;
    if (deltaMs > 0) {
      _displayClockMs += deltaMs;
    }
  }

  void _syncClockTicker() {
    final shouldRun = widget.controller.visible && widget.controller.moving;
    _movingNotifier.value = shouldRun;
    if (shouldRun && !_clockTicker.isActive) {
      _lastTickElapsed = Duration.zero;
      _clockTicker.start();
    } else if (!shouldRun && _clockTicker.isActive) {
      _clockTicker.stop();
      _lastTickElapsed = null;
    }
  }

  void _resetSchedule() {
    _active.clear();
    _retiredIds.clear();
  }

  double _measureText(String text, TextStyle style, TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final measured = painter.width;
    painter.dispose();
    return measured;
  }

  void _syncActiveFlights({
    required DanmakuController controller,
    required double width,
    required int rows,
    required double fontSize,
    required TextStyle style,
    required TextScaler scaler,
  }) {
    if (!identical(_controller, controller) ||
        _timelineRevision != controller.timelineRevision ||
        _lastWidth != width ||
        _lastRows != rows ||
        _lastFontSize != fontSize ||
        _lastScaler != scaler) {
      _controller = controller;
      _timelineRevision = controller.timelineRevision;
      _lastWidth = width;
      _lastRows = rows;
      _lastFontSize = fontSize;
      _lastScaler = scaler;
      _displayClockMs = controller.effectiveScreenMs.toDouble();
      _lastTickElapsed = _clockTicker.isActive ? Duration.zero : null;
      _resetSchedule();
    }

    final nowClockMs = _displayClockMs;
    _active.removeWhere((id, entry) {
      if (nowClockMs >= entry.spawnDisplayMs + entry.flight.durationMs) {
        _retiredIds.add(id);
        return true;
      }
      return false;
    });

    final validIds = controller.items.map((item) => item.id).toSet();
    _retiredIds.removeWhere((id) => !validIds.contains(id));

    final speed = controller.rate.isFinite && controller.rate > 0
        ? controller.rate
        : 1.0;
    final laneCount = rows.clamp(1, 8);
    final maxConcurrent = width > 800 ? 18 : 30;

    for (final item in controller.items) {
      if (item.id.isEmpty ||
          item.text.trim().isEmpty ||
          item.timeMs < 0 ||
          item.timeMs > controller.positionMs ||
          _active.containsKey(item.id) ||
          _retiredIds.contains(item.id)) {
        continue;
      }

      final elapsedOffsetMs = ((controller.positionMs - item.timeMs) / speed)
          .round();
      final durationMs = calculateDanmakuLifetimeMs(item);
      if (elapsedOffsetMs >= durationMs || _active.length >= maxConcurrent) {
        _retiredIds.add(item.id);
        continue;
      }

      final text = _formatDanmakuText(item.text);
      final size = _measureText(text, style, scaler).ceilToDouble() + 8;
      final spawnDisplayMs = nowClockMs - elapsedOffsetMs;

      final laneLatest = List<_ActiveFlight?>.filled(laneCount, null);
      for (final active in _active.values) {
        final lane = active.flight.lane;
        if (lane < 0 || lane >= laneCount) continue;
        final current = laneLatest[lane];
        if (current == null || active.spawnDisplayMs > current.spawnDisplayMs) {
          laneLatest[lane] = active;
        }
      }

      int bestLane = -1;
      double maxSafetyMargin = -1;
      for (int l = 0; l < laneCount; l++) {
        final prev = laneLatest[l];
        if (prev == null) {
          bestLane = l;
          break;
        }
        final gapMs = (spawnDisplayMs - prev.spawnDisplayMs).round();
        if (gapMs >= prev.flight.durationMs) {
          bestLane = l;
          break;
        }
        final margin = _laneSafetyMargin(
          width: width,
          prevWidth: prev.flight.width,
          prevDurationMs: prev.flight.durationMs,
          currWidth: size,
          currDurationMs: durationMs,
          gapMs: gapMs,
        );
        if (margin != null && margin > maxSafetyMargin) {
          maxSafetyMargin = margin;
          bestLane = l;
        }
      }

      if (bestLane < 0) {
        _retiredIds.add(item.id);
        continue;
      }

      _active[item.id] = _ActiveFlight(
        flight: DanmakuFlight(item, text, bestLane, size, durationMs),
        spawnDisplayMs: spawnDisplayMs,
        initialElapsedMs: elapsedOffsetMs.clamp(0, durationMs),
      );
    }
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (!constraints.hasBoundedWidth ||
              !constraints.hasBoundedHeight ||
              constraints.maxWidth <= 0 ||
              constraints.maxHeight <= 0) {
            _resetSchedule();
            return const SizedBox.shrink();
          }
          final aspect = widget.aspectRatio.isFinite && widget.aspectRatio > 0
              ? widget.aspectRatio
              : 16 / 9;
          final width = math.min(
            constraints.maxWidth,
            constraints.maxHeight * aspect,
          );
          final height = math.min(
            constraints.maxHeight,
            constraints.maxWidth / aspect,
          );
          final baseFontSize = width < 600 ? 16.0 : 20.0;
          final fontSize = baseFontSize * widget.style.fontSizeScale;
          final scaler = MediaQuery.textScalerOf(context);
          final rowHeight = scaler.scale(fontSize) * 1.5;
          final maxRows = width > 800 ? 5 : 8;
          final rows = ((height * widget.style.displayArea - 8) / rowHeight)
              .floor()
              .clamp(0, maxRows);
          final opacity = widget.style.opacity.clamp(0.1, 1.0);
          final style = EmojiHelper.withEmojiFont(
            TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w600,
              color: AppColors.white.withValues(alpha: opacity),
              height: 1.2,
              shadows: [
                Shadow(
                  color: AppColors.black.withValues(alpha: opacity * 0.85),
                  blurRadius: width > 800 ? 0 : 2,
                  offset: const Offset(1, 1),
                ),
              ],
            ),
          );
          return Center(
            child: SizedBox(
              width: width,
              height: height,
              child: ClipRect(
                child: AnimatedBuilder(
                  animation: widget.controller,
                  builder: (context, _) {
                    final controller = widget.controller;
                    if (!controller.visible || rows == 0) {
                      _resetSchedule();
                      return const SizedBox.shrink();
                    }
                    _syncActiveFlights(
                      controller: controller,
                      width: width,
                      rows: rows,
                      fontSize: fontSize,
                      style: style,
                      scaler: scaler,
                    );
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        for (final active in _active.values)
                          Positioned(
                            key: ValueKey('danmaku-item-${active.flight.item.id}'),
                            left: 0,
                            top: 8 + active.flight.lane * rowHeight,
                            width: active.flight.width,
                            height: rowHeight,
                            child: _DanmakuMotion(
                              flight: active.flight,
                              width: width,
                              initialElapsedMs: active.initialElapsedMs,
                              movingListenable: _movingNotifier,
                              timelineRevision: controller.timelineRevision,
                              style: style,
                              scaler: scaler,
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}

class _DanmakuMotion extends StatefulWidget {
  const _DanmakuMotion({
    required this.flight,
    required this.width,
    required this.initialElapsedMs,
    required this.movingListenable,
    required this.timelineRevision,
    required this.style,
    required this.scaler,
  });
  final DanmakuFlight flight;
  final double width;
  final int initialElapsedMs;
  final ValueNotifier<bool> movingListenable;
  final int timelineRevision;
  final TextStyle style;
  final TextScaler scaler;

  @override
  State<_DanmakuMotion> createState() => _DanmakuMotionState();
}

class _DanmakuMotionState extends State<_DanmakuMotion>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(vsync: this);

  @override
  void initState() {
    super.initState();
    widget.movingListenable.addListener(_handleMovingChanged);
    _initMotion();
  }

  @override
  void didUpdateWidget(_DanmakuMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.movingListenable, widget.movingListenable)) {
      oldWidget.movingListenable.removeListener(_handleMovingChanged);
      widget.movingListenable.addListener(_handleMovingChanged);
    }
    final geometryOrTimelineChanged =
        oldWidget.timelineRevision != widget.timelineRevision ||
        oldWidget.width != widget.width ||
        oldWidget.flight.width != widget.flight.width ||
        oldWidget.flight.item.id != widget.flight.item.id ||
        oldWidget.flight.item.timeMs != widget.flight.item.timeMs ||
        oldWidget.flight.durationMs != widget.flight.durationMs;
    if (geometryOrTimelineChanged) {
      _initMotion();
    } else {
      _handleMovingChanged();
    }
    if (oldWidget.style != widget.style || oldWidget.scaler != widget.scaler) {
      setState(() {});
    }
  }

  void _handleMovingChanged() {
    if (!widget.movingListenable.value) {
      _motion.stop();
    } else {
      _resumeMotion();
    }
  }

  void _initMotion() {
    _motion.stop();
    final lifetime = widget.flight.durationMs;
    final elapsed = widget.initialElapsedMs.clamp(0, lifetime);
    _motion.value = lifetime > 0 ? elapsed / lifetime : 1.0;
    if (widget.movingListenable.value) {
      _resumeMotion();
    }
  }

  void _resumeMotion() {
    if (_motion.isAnimating || _motion.value >= 1.0) return;
    final lifetime = widget.flight.durationMs;
    final remainingMs = ((1.0 - _motion.value) * lifetime).round().clamp(
      1,
      lifetime,
    );
    _motion.animateTo(
      1.0,
      duration: Duration(milliseconds: remainingMs),
      curve: Curves.linear,
    );
  }

  @override
  void dispose() {
    widget.movingListenable.removeListener(_handleMovingChanged);
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _motion,
    child: RepaintBoundary(
      child: Text(
        widget.flight.text,
        style: widget.style,
        textScaler: widget.scaler,
        textDirection: TextDirection.ltr,
        maxLines: 1,
        softWrap: false,
      ),
    ),
    builder: (context, child) => Transform.translate(
      key: ValueKey('danmaku-motion-${widget.flight.item.id}'),
      offset: Offset(
        widget.width - (widget.width + widget.flight.width) * _motion.value,
        0,
      ),
      child: child,
    ),
  );
}
