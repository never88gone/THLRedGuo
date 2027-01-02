import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:window_manager/window_manager.dart';

import 'package:THLRedLook/core/player/desktop_pip_controller.dart';
import 'package:THLRedLook/utils/theme/app_colors.dart';

class DesktopPipOverlay extends StatefulWidget {
  const DesktopPipOverlay({
    super.key,
    required this.player,
    required this.title,
    required this.onRestore,
    required this.onBack,
    required this.onTogglePlayback,
    this.controller,
  });

  final Player player;
  final String title;
  final Future<void> Function()? onRestore;
  final VoidCallback onBack;
  final VoidCallback onTogglePlayback;
  final DesktopPipController? controller;

  @override
  State<DesktopPipOverlay> createState() => _DesktopPipOverlayState();
}

class _DesktopPipOverlayState extends State<DesktopPipOverlay> {
  static const double _resizeEdgeThickness = 10;
  static const double _resizeCornerSize = 14;

  bool _hovered = false;
  Timer? _hideTimer;
  int? _activeResizePointer;

  DesktopPipController get _controller =>
      widget.controller ?? DesktopPipController.instance;

  void _onHover(bool hover) {
    _hideTimer?.cancel();
    if (hover) {
      if (!_hovered) {
        setState(() => _hovered = true);
      }
    } else {
      _hideTimer = Timer(const Duration(milliseconds: 1800), () {
        if (mounted) setState(() => _hovered = false);
      });
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  Widget _resizeHandle({
    required ResizeEdge edge,
    required MouseCursor cursor,
    double? top,
    double? bottom,
    double? left,
    double? right,
    double? width,
    double? height,
  }) {
    return Positioned(
      top: top,
      bottom: bottom,
      left: left,
      right: right,
      width: width,
      height: height,
      child: MouseRegion(
        cursor: cursor,
        opaque: true,
        child: Listener(
          key: ValueKey('desktop-pip-resize-${edge.name}'),
          behavior: HitTestBehavior.opaque,
          onPointerDown: (event) {
            if ((event.buttons & kPrimaryMouseButton) != 0 ||
                event.kind != PointerDeviceKind.mouse) {
              _activeResizePointer = event.pointer;
              unawaited(
                _controller.beginInteractiveResize(
                  edge,
                  event.position,
                ),
              );
            }
          },
          onPointerMove: (event) {
            if (_activeResizePointer == event.pointer) {
              _controller.updateInteractiveResize(
                event.position,
              );
            }
          },
          onPointerUp: (event) {
            if (_activeResizePointer == event.pointer) {
              _activeResizePointer = null;
              _controller.endInteractiveResize();
            }
          },
          onPointerCancel: (event) {
            if (_activeResizePointer == event.pointer) {
              _activeResizePointer = null;
              _controller.endInteractiveResize();
            }
          },
          child: const SizedBox.expand(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        MouseRegion(
          onEnter: (_) => _onHover(true),
          onExit: (_) => _onHover(false),
          onHover: (_) => _onHover(true),
          child: GestureDetector(
            key: const ValueKey('desktop-pip-surface'),
            behavior: HitTestBehavior.translucent,
            onTap: () {
              _onHover(true);
              widget.onTogglePlayback();
            },
            onPanStart: (_) {
              _onHover(true);
              unawaited(_controller.startDragging());
            },
            child: AnimatedOpacity(
              opacity: _hovered ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 200),
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      AppColors.blackWithAlpha(0.7),
                      Colors.transparent,
                      Colors.transparent,
                      AppColors.blackWithAlpha(0.7),
                    ],
                    stops: const [0.0, 0.25, 0.75, 1.0],
                  ),
                ),
                child: Stack(
                  children: [
                    Positioned(
                      top: 8,
                      left: 10,
                      right: 10,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              widget.title,
                              style: const TextStyle(
                                color: AppColors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 6),
                          if (widget.onRestore != null)
                            _iconButton(
                              key: const ValueKey('desktop-pip-restore-btn'),
                              icon: Icons.open_in_full_rounded,
                              tooltip: '还原大窗 (P)',
                              onTap: widget.onRestore!,
                            ),
                          const SizedBox(width: 4),
                          _iconButton(
                            key: const ValueKey('desktop-pip-close-btn'),
                            icon: Icons.close_rounded,
                            tooltip: '关闭',
                            onTap: widget.onBack,
                          ),
                        ],
                      ),
                    ),
                    Center(
                      child: StreamBuilder<bool>(
                        stream: widget.player.stream.playing,
                        initialData: widget.player.state.playing,
                        builder: (context, snapshot) {
                          final isPlaying = snapshot.data ?? true;
                          return Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppColors.blackWithAlpha(0.5),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: AppColors.white,
                              size: 28,
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(
                color: AppColors.whiteWithAlpha(0.14),
                width: 1,
              ),
            ),
          ),
        ),
        _resizeHandle(
          edge: ResizeEdge.top,
          cursor: SystemMouseCursors.resizeUp,
          top: 0,
          left: _resizeCornerSize,
          right: _resizeCornerSize,
          height: _resizeEdgeThickness,
        ),
        _resizeHandle(
          edge: ResizeEdge.bottom,
          cursor: SystemMouseCursors.resizeDown,
          bottom: 0,
          left: _resizeCornerSize,
          right: _resizeCornerSize,
          height: _resizeEdgeThickness,
        ),
        _resizeHandle(
          edge: ResizeEdge.left,
          cursor: SystemMouseCursors.resizeLeft,
          top: _resizeCornerSize,
          bottom: _resizeCornerSize,
          left: 0,
          width: _resizeEdgeThickness,
        ),
        _resizeHandle(
          edge: ResizeEdge.right,
          cursor: SystemMouseCursors.resizeRight,
          top: _resizeCornerSize,
          bottom: _resizeCornerSize,
          right: 0,
          width: _resizeEdgeThickness,
        ),
        _resizeHandle(
          edge: ResizeEdge.topLeft,
          cursor: SystemMouseCursors.resizeUpLeft,
          top: 0,
          left: 0,
          width: _resizeCornerSize,
          height: _resizeCornerSize,
        ),
        _resizeHandle(
          edge: ResizeEdge.topRight,
          cursor: SystemMouseCursors.resizeUpRight,
          top: 0,
          right: 0,
          width: _resizeCornerSize,
          height: _resizeCornerSize,
        ),
        _resizeHandle(
          edge: ResizeEdge.bottomLeft,
          cursor: SystemMouseCursors.resizeDownLeft,
          bottom: 0,
          left: 0,
          width: _resizeCornerSize,
          height: _resizeCornerSize,
        ),
        _resizeHandle(
          edge: ResizeEdge.bottomRight,
          cursor: SystemMouseCursors.resizeDownRight,
          bottom: 0,
          right: 0,
          width: _resizeCornerSize,
          height: _resizeCornerSize,
        ),
      ],
    );
  }

  Widget _iconButton({
    Key? key,
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: AppColors.blackWithAlpha(0.55),
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(6),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Icon(icon, color: AppColors.white, size: 16),
          ),
        ),
      ),
    );
  }
}
