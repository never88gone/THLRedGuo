import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/player/dual_player_controller.dart';
import 'package:THLRedLook/core/player/player_interactions.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/utils/theme/app_colors.dart';

class PlayerSwipeStageView extends StatefulWidget {
  const PlayerSwipeStageView({
    super.key,
    required this.interactions,
    required this.drama,
    required this.episodes,
    required this.currentIndex,
    required this.switchingEpisode,
    required this.loading,
    this.error,
    required this.repository,
    this.videoCaptureKey,
    this.videoFit = BoxFit.contain,
    this.videoAlignment = Alignment.center,
    this.disabled = false,
    this.dualPool,
    this.slotBuilder,
    this.activeOverlay,
    required this.child,
  });

  final PlayerInteractions interactions;
  final Drama drama;
  final List<Episode> episodes;
  final int currentIndex;
  final bool switchingEpisode;
  final bool loading;
  final String? error;
  final AppRepository repository;
  final GlobalKey? videoCaptureKey;
  final BoxFit videoFit;
  final Alignment videoAlignment;
  final bool disabled;
  final DualPlayerPool? dualPool;
  final Widget Function(BuildContext context, PlayerSlot slot, bool isActive)?
  slotBuilder;
  final Widget? activeOverlay;
  final Widget child;

  @override
  State<PlayerSwipeStageView> createState() => _PlayerSwipeStageViewState();
}

enum _StagePhase {
  idle,
  dragging,
  rebounding,
  sliding,
  settling,
  dualAnimating,
}

class _PlayerSwipeStageViewState extends State<PlayerSwipeStageView>
    with TickerProviderStateMixin {
  late final AnimationController _slideController;
  late final AnimationController _fadeController;
  late final AnimationController _dualSlideController;

  _StagePhase _phase = _StagePhase.idle;
  int _lastCommitId = 0;
  int _lastReboundId = 0;
  int _lastDualTransitionId = 0;
  DualPlayerTransition? _activeDualTransition;
  double _fromOffset = 0.0;
  int _direction = 1;
  int _outgoingIndex = 0;
  int _incomingIndex = 0;
  ui.Image? _outgoingSnapshot;
  Timer? _safetySettleTimer;

  bool get _hasDualRenderer =>
      widget.dualPool != null && widget.slotBuilder != null;

  @override
  void initState() {
    super.initState();
    _slideController =
        AnimationController(
            vsync: this,
            duration: const Duration(milliseconds: 220),
          )
          ..addListener(_onAnimationTick)
          ..addStatusListener(_onSlideStatus);
    _fadeController =
        AnimationController(
            vsync: this,
            duration: const Duration(milliseconds: 140),
          )
          ..addListener(_onAnimationTick)
          ..addStatusListener(_onFadeStatus);
    _dualSlideController =
        AnimationController(
            vsync: this,
            duration: const Duration(milliseconds: 280),
          )
          ..addListener(_onAnimationTick)
          ..addStatusListener(_onDualSlideStatus);
    _lastCommitId = widget.interactions.episodeSwipeNotifier.value.commitId;
    _lastReboundId = widget.interactions.episodeSwipeNotifier.value.reboundId;
    widget.interactions.episodeSwipeNotifier.addListener(_onSwipeStateChanged);
    widget.dualPool?.addListener(_onDualPoolChanged);
    _syncDualTransition();
  }

  @override
  void didUpdateWidget(covariant PlayerSwipeStageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.interactions, widget.interactions)) {
      oldWidget.interactions.episodeSwipeNotifier.removeListener(
        _onSwipeStateChanged,
      );
      _lastCommitId = widget.interactions.episodeSwipeNotifier.value.commitId;
      _lastReboundId = widget.interactions.episodeSwipeNotifier.value.reboundId;
      widget.interactions.episodeSwipeNotifier.addListener(
        _onSwipeStateChanged,
      );
    }
    if (!identical(oldWidget.dualPool, widget.dualPool)) {
      oldWidget.dualPool?.removeListener(_onDualPoolChanged);
      widget.dualPool?.addListener(_onDualPoolChanged);
      _lastDualTransitionId = 0;
      _activeDualTransition = null;
      _syncDualTransition();
    }
    if (widget.error != null && _phase != _StagePhase.idle) {
      _resetToIdle();
      return;
    }
    if (_phase == _StagePhase.settling &&
        !widget.switchingEpisode &&
        !widget.loading) {
      _startSettleFade();
    }
  }

  @override
  void dispose() {
    widget.interactions.episodeSwipeNotifier.removeListener(
      _onSwipeStateChanged,
    );
    widget.dualPool?.removeListener(_onDualPoolChanged);
    _safetySettleTimer?.cancel();
    _slideController.dispose();
    _fadeController.dispose();
    _dualSlideController.dispose();
    _disposeSnapshot();
    super.dispose();
  }

  void _disposeSnapshot() {
    _outgoingSnapshot?.dispose();
    _outgoingSnapshot = null;
  }

  void _onAnimationTick() {
    if (mounted) setState(() {});
  }

  void _onDualPoolChanged() {
    if (!mounted) return;
    _syncDualTransition();
    setState(() {});
  }

  void _syncDualTransition() {
    final pool = widget.dualPool;
    if (pool == null) return;
    final transition = pool.transition;
    if (transition == null) {
      if (_phase == _StagePhase.dualAnimating) {
        _dualSlideController.stop();
        _activeDualTransition = null;
        _phase = _StagePhase.idle;
      }
      return;
    }
    if (transition.id == _lastDualTransitionId) return;
    _lastDualTransitionId = transition.id;
    if (widget.disabled || !transition.animate) {
      pool.completeTransition(transition.id);
      return;
    }
    _safetySettleTimer?.cancel();
    _slideController.stop();
    _fadeController.stop();
    _disposeSnapshot();
    _activeDualTransition = transition;
    _direction = transition.direction;
    _fromOffset = transition.fromOffsetY;
    _phase = _StagePhase.dualAnimating;
    _dualSlideController.forward(from: 0.0);
  }

  void _onDualSlideStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || !mounted) return;
    final completed = _activeDualTransition;
    _activeDualTransition = null;
    setState(() => _phase = _StagePhase.idle);
    if (completed != null) {
      widget.dualPool?.completeTransition(completed.id);
    }
  }

  void _onSlideStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || !mounted) return;
    if (_phase == _StagePhase.rebounding) {
      _resetToIdle();
    } else if (_phase == _StagePhase.sliding) {
      _disposeSnapshot();
      if (!widget.switchingEpisode && !widget.loading) {
        _startSettleFade();
      } else {
        setState(() => _phase = _StagePhase.settling);
        _safetySettleTimer?.cancel();
        _safetySettleTimer = Timer(const Duration(milliseconds: 2200), () {
          if (mounted && _phase == _StagePhase.settling) {
            _startSettleFade();
          }
        });
      }
    }
  }

  void _onFadeStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted) {
      _resetToIdle();
    }
  }

  void _startSettleFade() {
    if (_fadeController.isAnimating) return;
    _safetySettleTimer?.cancel();
    _fadeController.forward(from: 0.0);
  }

  void _resetToIdle() {
    _safetySettleTimer?.cancel();
    _slideController.stop();
    _fadeController.stop();
    _dualSlideController.stop();
    final pendingDual = _activeDualTransition;
    _activeDualTransition = null;
    _disposeSnapshot();
    if (mounted) {
      setState(() => _phase = _StagePhase.idle);
    } else {
      _phase = _StagePhase.idle;
    }
    if (pendingDual != null) {
      widget.dualPool?.completeTransition(pendingDual.id);
    }
  }

  Future<void> _captureOutgoingSnapshot(int commitId) async {
    final key = widget.videoCaptureKey;
    if (key == null) return;
    try {
      final boundary =
          key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null || !boundary.hasSize) return;
      final image = await boundary
          .toImage(pixelRatio: 1.0)
          .timeout(const Duration(milliseconds: 50));
      if (!mounted ||
          _lastCommitId != commitId ||
          _phase != _StagePhase.sliding) {
        image.dispose();
        return;
      }
      _disposeSnapshot();
      setState(() => _outgoingSnapshot = image);
    } catch (_) {}
  }

  void _onSwipeStateChanged() {
    if (!mounted || widget.disabled) return;
    final state = widget.interactions.episodeSwipeNotifier.value;
    if (state.commitId != _lastCommitId) {
      _lastCommitId = state.commitId;
      _lastReboundId = state.reboundId;
      final dir = state.committedDirection >= 0 ? 1 : -1;
      final maxIdx = widget.episodes.isEmpty ? 0 : widget.episodes.length - 1;
      final targetIdx = (widget.currentIndex + dir).clamp(0, maxIdx);
      final pool = widget.dualPool;
      if (_hasDualRenderer &&
          pool != null &&
          pool.enabled &&
          pool.hasReadyStandbyFor(targetIdx)) {
        return;
      }
      _safetySettleTimer?.cancel();
      _slideController.stop();
      _fadeController.stop();
      _disposeSnapshot();
      _outgoingIndex = widget.currentIndex.clamp(0, maxIdx);
      _incomingIndex = targetIdx;
      _direction = dir;
      _fromOffset = state.commitFromOffset;
      _phase = _StagePhase.sliding;
      unawaited(_captureOutgoingSnapshot(state.commitId));
      _slideController.forward(from: 0.0);
      setState(() {});
      return;
    }

    if (state.reboundId != _lastReboundId) {
      _lastReboundId = state.reboundId;
      if (_phase != _StagePhase.dragging && state.reboundFromOffset == 0.0) {
        return;
      }
      _safetySettleTimer?.cancel();
      _fadeController.stop();
      _disposeSnapshot();
      _fromOffset = state.reboundFromOffset;
      _phase = _StagePhase.rebounding;
      _slideController.forward(from: 0.0);
      setState(() {});
      return;
    }

    if (state.dragging) {
      if (_phase != _StagePhase.dragging) {
        _safetySettleTimer?.cancel();
        _slideController.stop();
        _fadeController.stop();
        _dualSlideController.stop();
        final pendingDual = _activeDualTransition;
        _activeDualTransition = null;
        if (pendingDual != null) {
          widget.dualPool?.completeTransition(pendingDual.id);
        }
        _disposeSnapshot();
      }
      setState(() => _phase = _StagePhase.dragging);
    }
  }

  Widget _buildNeighborCard({
    Key? cardKey = const ValueKey('player-swipe-neighbor-card'),
    required int episodeIndex,
    required bool isBoundary,
    required int direction,
    required bool readyToCommit,
  }) {
    final validEpisode =
        episodeIndex >= 0 && episodeIndex < widget.episodes.length
        ? widget.episodes[episodeIndex]
        : null;
    final episodeLabel = validEpisode != null
        ? '第 ${validEpisode.number} 集'
        : '';
    final hintText = isBoundary
        ? (direction < 0 ? '已经是第一集' : '已经是最后一集')
        : readyToCommit
        ? (direction > 0 ? '下一集 · $episodeLabel' : '上一集 · $episodeLabel')
        : (direction > 0 ? '继续上滑切换下一集' : '继续下滑切换上一集');

    return IgnorePointer(
      child: DecoratedBox(
        key: cardKey,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [AppColors.black, AppColors.darkSurface, AppColors.black],
          ),
        ),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!isBoundary && validEpisode != null) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.whiteWithAlpha(0.10),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppColors.whiteWithAlpha(0.16)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          direction > 0
                              ? Icons.keyboard_arrow_up_rounded
                              : Icons.keyboard_arrow_down_rounded,
                          color: AppColors.hongguoRed,
                          size: 18,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          episodeLabel,
                          style: const TextStyle(
                            color: AppColors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    widget.drama.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.white70,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 6),
                ],
                Text(
                  hintText,
                  style: TextStyle(
                    color: isBoundary ? AppColors.white70 : AppColors.white54,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOutgoingCover(double height) {
    final snapshot = _outgoingSnapshot;
    if (snapshot != null) {
      return IgnorePointer(
        child: ColoredBox(
          color: AppColors.black,
          child: RawImage(
            image: snapshot,
            fit: widget.videoFit,
            alignment: widget.videoAlignment,
            width: double.infinity,
            height: height,
          ),
        ),
      );
    }
    return _buildNeighborCard(
      cardKey: const ValueKey('player-swipe-outgoing-card'),
      episodeIndex: _outgoingIndex,
      isBoundary: false,
      direction: -_direction,
      readyToCommit: true,
    );
  }

  Widget _buildDualSurface(
    BuildContext context, {
    required double height,
    required double dragOffsetY,
    required bool isDraggingOrRebounding,
  }) {
    final pool = widget.dualPool!;
    final builder = widget.slotBuilder!;
    final mounted = pool.mountedSlots;
    final dualTransition = _activeDualTransition;
    final isDualAnimating =
        _phase == _StagePhase.dualAnimating && dualTransition != null;
    final dualProgress = isDualAnimating
        ? Curves.easeOutCubic.transform(_dualSlideController.value)
        : 0.0;
    final dragTargetIndex = dragOffsetY < 0
        ? widget.currentIndex + 1
        : widget.currentIndex - 1;

    return Stack(
      key: const ValueKey('dual-player-stage-stack'),
      fit: StackFit.expand,
      children: [
        for (final slot in mounted)
          Builder(
            key: ValueKey('dual-player-slot-${slot.id}'),
            builder: (context) {
              final isActive = slot.id == pool.activeSlot.id;
              final isStandby = slot.id == pool.standbySlot?.id;
              double offsetY;

              if (isDualAnimating) {
                final dir = dualTransition.direction;
                final outY =
                    ui.lerpDouble(
                      dualTransition.fromOffsetY,
                      -dir * height,
                      dualProgress,
                    ) ??
                    0.0;
                final inY = outY + dir * height;
                if (slot.id == dualTransition.outgoingSlotId) {
                  offsetY = outY;
                } else if (slot.id == dualTransition.incomingSlotId) {
                  offsetY = inY;
                } else {
                  offsetY = height;
                }
              } else if (isDraggingOrRebounding) {
                if (isActive) {
                  offsetY = dragOffsetY;
                } else if (isStandby &&
                    dragOffsetY < 0 &&
                    slot.ready &&
                    slot.episodeIndex == dragTargetIndex) {
                  offsetY = dragOffsetY + height;
                } else {
                  offsetY = height;
                }
              } else {
                if (isActive) {
                  offsetY = 0.0;
                } else if (isStandby) {
                  offsetY = height;
                } else {
                  offsetY = -height;
                }
              }

              Widget surface = builder(context, slot, isActive);
              if (!isActive) {
                surface = IgnorePointer(child: surface);
              }
              return Transform.translate(
                key: ValueKey('dual-player-slot-transform-${slot.id}'),
                offset: Offset(0, offsetY),
                child: surface,
              );
            },
          ),
        if (widget.activeOverlay != null)
          Transform.translate(
            key: const ValueKey('dual-player-active-overlay'),
            offset: Offset(
              0,
              isDraggingOrRebounding
                  ? dragOffsetY
                  : isDualAnimating
                  ? ((ui.lerpDouble(
                              dualTransition.fromOffsetY,
                              -dualTransition.direction * height,
                              dualProgress,
                            ) ??
                            0.0) +
                        dualTransition.direction * height)
                  : 0.0,
            ),
            child: widget.activeOverlay!,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight > 0 ? constraints.maxHeight : 1.0;
        final active = !widget.disabled && _phase != _StagePhase.idle;
        final swipeState = widget.interactions.episodeSwipeNotifier.value;
        var childOffsetY = 0.0;
        var showBackdrop = false;
        final overlays = <Widget>[];
        final isDraggingOrRebounding =
            active &&
            (_phase == _StagePhase.dragging ||
                _phase == _StagePhase.rebounding);

        if (isDraggingOrRebounding) {
          showBackdrop = true;
          final curveValue = _phase == _StagePhase.rebounding
              ? Curves.easeOutCubic.transform(_slideController.value)
              : 0.0;
          final currentOffset = _phase == _StagePhase.dragging
              ? swipeState.offsetY
              : ui.lerpDouble(_fromOffset, 0.0, curveValue) ?? 0.0;
          childOffsetY = currentOffset;
          if (currentOffset != 0.0) {
            final direction = currentOffset < 0 ? 1 : -1;
            final targetIndex = widget.currentIndex + direction;
            final isBoundary =
                targetIndex < 0 || targetIndex >= widget.episodes.length;
            final hasLiveStandbyPreview =
                _hasDualRenderer &&
                direction > 0 &&
                !isBoundary &&
                (widget.dualPool?.hasReadyStandbyFor(targetIndex) ?? false);
            if (!hasLiveStandbyPreview) {
              final neighborOffset =
                  currentOffset + (currentOffset < 0 ? height : -height);
              final readyThreshold = height > 0
                  ? (height * 0.16).clamp(32.0, 120.0)
                  : 48.0;
              overlays.add(
                Transform.translate(
                  offset: Offset(0, neighborOffset),
                  child: _buildNeighborCard(
                    episodeIndex: targetIndex,
                    isBoundary: isBoundary,
                    direction: direction,
                    readyToCommit: currentOffset.abs() >= readyThreshold,
                  ),
                ),
              );
            }
          }
        } else if (active && _phase == _StagePhase.dualAnimating) {
          showBackdrop = true;
        } else if (active) {
          final slideCurve = Curves.easeOutCubic.transform(
            _slideController.value,
          );
          final outOffset = _phase == _StagePhase.sliding
              ? (ui.lerpDouble(_fromOffset, -_direction * height, slideCurve) ??
                    0.0)
              : -_direction * height;
          final inOffset = outOffset + _direction * height;
          final fadeOpacity =
              _fadeController.isAnimating || _fadeController.isCompleted
              ? 1.0 - Curves.easeOut.transform(_fadeController.value)
              : 1.0;

          if (_phase == _StagePhase.sliding) {
            overlays.add(
              Transform.translate(
                offset: Offset(0, outOffset),
                child: _buildOutgoingCover(height),
              ),
            );
          }
          if (fadeOpacity > 0.0) {
            overlays.add(
              Opacity(
                opacity: fadeOpacity.clamp(0.0, 1.0),
                child: Transform.translate(
                  offset: Offset(0, inOffset),
                  child: _buildNeighborCard(
                    episodeIndex: _incomingIndex,
                    isBoundary: false,
                    direction: _direction,
                    readyToCommit: true,
                  ),
                ),
              ),
            );
          }
        }

        final Widget stageChild = _hasDualRenderer
            ? _buildDualSurface(
                context,
                height: height,
                dragOffsetY: childOffsetY,
                isDraggingOrRebounding: isDraggingOrRebounding,
              )
            : Transform.translate(
                key: const ValueKey('player-swipe-stage-child'),
                offset: Offset(0, childOffsetY),
                child: widget.child,
              );

        return ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(
                key: const ValueKey('player-swipe-stage-backdrop'),
                color: showBackdrop ? AppColors.black : AppColors.transparent,
              ),
              stageChild,
              ...overlays,
            ],
          ),
        );
      },
    );
  }
}
