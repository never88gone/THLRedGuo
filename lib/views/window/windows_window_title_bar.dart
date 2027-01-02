import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:window_manager/window_manager.dart';

import 'package:THLRedLook/core/player/desktop_pip_controller.dart';
import 'package:THLRedLook/utils/theme/app_colors.dart';

abstract class WindowsTitleBarAdapter {
  const WindowsTitleBarAdapter();

  Future<bool> isMaximized();
  Future<bool> isFullScreen();
  Future<void> startDragging();
  Future<void> minimize();
  Future<void> maximize();
  Future<void> unmaximize();
  Future<void> close();
  void addListener(WindowListener listener);
  void removeListener(WindowListener listener);
}

class _DefaultWindowsTitleBarAdapter extends WindowsTitleBarAdapter {
  const _DefaultWindowsTitleBarAdapter();

  @override
  Future<bool> isMaximized() => windowManager.isMaximized();

  @override
  Future<bool> isFullScreen() => windowManager.isFullScreen();

  @override
  Future<void> startDragging() => windowManager.startDragging();

  @override
  Future<void> minimize() => windowManager.minimize();

  @override
  Future<void> maximize() => windowManager.maximize();

  @override
  Future<void> unmaximize() => windowManager.unmaximize();

  @override
  Future<void> close() => windowManager.close();

  @override
  void addListener(WindowListener listener) =>
      windowManager.addListener(listener);

  @override
  void removeListener(WindowListener listener) =>
      windowManager.removeListener(listener);
}

class WindowsWindowTitleBar extends StatefulWidget {
  const WindowsWindowTitleBar({
    super.key,
    this.adapter,
    this.pipController,
    this.forceVisibleForTesting = false,
    this.child,
  });

  static const double height = 32;
  static const double captionButtonWidth = 36;
  static const double topInset = 10;
  static const double rightInset = 12;
  static const double reservedTopRightWidth = 124;

  static final ValueNotifier<int> _externalSyncTick = ValueNotifier<int>(0);

  static void syncWindowState() {
    _externalSyncTick.value++;
  }

  static double topRightInsetOf(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<_WindowsTitleBarScope>()
            ?.topRightInset ??
        0;
  }

  final WindowsTitleBarAdapter? adapter;
  final DesktopPipController? pipController;
  final bool forceVisibleForTesting;
  final Widget? child;

  @override
  State<WindowsWindowTitleBar> createState() => _WindowsWindowTitleBarState();
}

class _WindowsTitleBarScope extends InheritedWidget {
  const _WindowsTitleBarScope({
    required this.topRightInset,
    required super.child,
  });

  final double topRightInset;

  @override
  bool updateShouldNotify(_WindowsTitleBarScope oldWidget) =>
      topRightInset != oldWidget.topRightInset;
}

class _WindowsWindowTitleBarState extends State<WindowsWindowTitleBar>
    with WindowListener, WidgetsBindingObserver {
  late final WindowsTitleBarAdapter _adapter =
      widget.adapter ?? const _DefaultWindowsTitleBarAdapter();
  late final DesktopPipController _pip =
      widget.pipController ?? DesktopPipController.instance;

  bool _maximized = false;
  bool _fullScreen = false;
  bool _syncing = false;
  bool _syncQueued = false;
  Timer? _postEventSyncTimer;

  bool get _isWindows =>
      widget.forceVisibleForTesting ||
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows);

  bool get _isMacOS =>
      !widget.forceVisibleForTesting &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.macOS;

  bool get _isDesktopTitleBar => _isWindows || _isMacOS;

  @override
  void initState() {
    super.initState();
    _pip.addListener(_onPipChanged);
    WindowsWindowTitleBar._externalSyncTick.addListener(
      _onExternalSyncRequested,
    );
    if (_isDesktopTitleBar) {
      WidgetsBinding.instance.addObserver(this);
      _adapter.addListener(this);
      unawaited(_syncWindowState());
    }
  }

  @override
  void dispose() {
    _postEventSyncTimer?.cancel();
    WindowsWindowTitleBar._externalSyncTick.removeListener(
      _onExternalSyncRequested,
    );
    _pip.removeListener(_onPipChanged);
    if (_isDesktopTitleBar) {
      WidgetsBinding.instance.removeObserver(this);
      _adapter.removeListener(this);
    }
    super.dispose();
  }

  void _onExternalSyncRequested() {
    if (!mounted || !_isDesktopTitleBar) return;
    unawaited(_syncWindowState());
  }

  void _schedulePostEventSync() {
    if (widget.forceVisibleForTesting || !mounted) return;
    _postEventSyncTimer?.cancel();
    _postEventSyncTimer = Timer(const Duration(milliseconds: 220), () {
      if (mounted) {
        unawaited(_syncWindowState());
      }
    });
  }

  void _onPipChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void didChangeMetrics() {
    if (!mounted) return;
    unawaited(_syncWindowState());
    _schedulePostEventSync();
  }

  Future<void> _syncWindowState() async {
    if (_syncing) {
      _syncQueued = true;
      return;
    }
    _syncing = true;
    try {
      do {
        _syncQueued = false;
        final results = await Future.wait<bool>([
          _adapter.isMaximized().catchError((_) => false),
          _adapter.isFullScreen().catchError((_) => false),
        ]);
        if (!mounted) return;
        if (_maximized != results[0] || _fullScreen != results[1]) {
          setState(() {
            _maximized = results[0];
            _fullScreen = results[1];
          });
        }
      } while (_syncQueued && mounted);
    } catch (_) {
    } finally {
      _syncing = false;
    }
  }

  @override
  void onWindowMaximize() {
    if (!mounted || _maximized) return;
    setState(() => _maximized = true);
  }

  @override
  void onWindowUnmaximize() {
    if (!mounted || !_maximized) return;
    setState(() => _maximized = false);
  }

  @override
  void onWindowResize() {
    if (!mounted) return;
    unawaited(_syncWindowState());
    _schedulePostEventSync();
  }

  @override
  void onWindowRestore() {
    if (!mounted) return;
    unawaited(_syncWindowState());
    _schedulePostEventSync();
  }

  @override
  void onWindowMove() {
    if (!mounted || !_fullScreen) return;
    _schedulePostEventSync();
  }

  @override
  void onWindowEnterFullScreen() {
    if (!mounted || _fullScreen) return;
    setState(() => _fullScreen = true);
  }

  @override
  void onWindowLeaveFullScreen() {
    if (!mounted || !_fullScreen) return;
    setState(() => _fullScreen = false);
    unawaited(_syncWindowState());
  }

  Future<void> _toggleMaximize() async {
    final nextMaximized = !_maximized;
    try {
      if (_maximized) {
        await _adapter.unmaximize();
      } else {
        await _adapter.maximize();
      }
      if (mounted) {
        setState(() => _maximized = nextMaximized);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.child;
    if (!_isDesktopTitleBar || _fullScreen || _pip.isActive) {
      return _WindowsTitleBarScope(
        topRightInset: 0,
        child: child ?? const SizedBox.shrink(),
      );
    }

    final theme = Theme.of(context);
    if (_isMacOS) {
      final dragStrip = ExcludeFocus(
        child: GestureDetector(
          key: const ValueKey('macos-titlebar-drag-area'),
          behavior: HitTestBehavior.translucent,
          onPanStart: (_) => unawaited(_adapter.startDragging()),
          onDoubleTap: _toggleMaximize,
          child: Container(height: 28, color: theme.scaffoldBackgroundColor),
        ),
      );
      if (child == null) return dragStrip;
      return _WindowsTitleBarScope(
        topRightInset: 0,
        child: Column(
          children: [
            dragStrip,
            Expanded(child: child),
          ],
        ),
      );
    }

    final dark = theme.brightness == Brightness.dark;
    final foreground = dark
        ? AppColors.textPrimaryDark
        : AppColors.textPrimaryLight;
    final hoverColor = dark
        ? AppColors.whiteWithAlpha(0.10)
        : AppColors.blackWithAlpha(0.06);
    final pillBackground = dark
        ? AppColors.glassElevatedDarkTop
        : AppColors.glassElevatedLightTop;
    final pillBorder = dark
        ? AppColors.whiteWithAlpha(0.12)
        : AppColors.blackWithAlpha(0.08);
    final pillShadow = dark
        ? AppColors.glassShadowDark
        : AppColors.glassShadowLight;

    final controlsCapsule = ExcludeFocus(
      child: DecoratedBox(
        key: const ValueKey('windows-custom-title-bar'),
        decoration: BoxDecoration(
          color: pillBackground,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: pillBorder, width: 0.8),
          boxShadow: [
            BoxShadow(
              color: pillShadow,
              blurRadius: 10,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _CaptionButton(
                buttonKey: const ValueKey('win-titlebar-minimize'),
                label: '最小化',
                icon: Icons.remove_rounded,
                iconColor: foreground,
                hoverColor: hoverColor,
                onTap: () => unawaited(_adapter.minimize()),
              ),
              _CaptionButton(
                buttonKey: const ValueKey('win-titlebar-maximize'),
                label: _maximized ? '还原' : '最大化',
                icon: _maximized
                    ? Icons.filter_none_rounded
                    : Icons.crop_square_rounded,
                iconSize: _maximized ? 13 : 15,
                iconColor: foreground,
                hoverColor: hoverColor,
                onTap: () => unawaited(_toggleMaximize()),
              ),
              _CaptionButton(
                buttonKey: const ValueKey('win-titlebar-close'),
                label: '关闭',
                icon: Icons.close_rounded,
                iconSize: 16,
                iconColor: foreground,
                hoverIconColor: AppColors.white,
                hoverColor: AppColors.hongguoRedDark,
                onTap: () => unawaited(_adapter.close()),
              ),
            ],
          ),
        ),
      ),
    );

    if (child == null) {
      return controlsCapsule;
    }

    final themedChild = _WindowsTitleBarScope(
      topRightInset: WindowsWindowTitleBar.reservedTopRightWidth,
      child: Theme(
        data: theme.copyWith(
          appBarTheme: theme.appBarTheme.copyWith(
            actionsPadding: const EdgeInsets.only(
              right: WindowsWindowTitleBar.reservedTopRightWidth,
            ),
          ),
        ),
        child: child,
      ),
    );

    return Stack(
      children: [
        Positioned.fill(
          child: _TopWindowDragInterceptor(
            dragZoneHeight: 36,
            topRightExclusionWidth:
                WindowsWindowTitleBar.reservedTopRightWidth,
            onStartDragging: () => unawaited(_adapter.startDragging()),
            onDoubleTap: () => unawaited(_toggleMaximize()),
            child: themedChild,
          ),
        ),
        const Positioned(
          top: 0,
          left: 0,
          right: WindowsWindowTitleBar.reservedTopRightWidth,
          height: 36,
          child: MetaData(
            key: ValueKey('win-titlebar-drag-area'),
            behavior: HitTestBehavior.translucent,
            child: SizedBox.expand(),
          ),
        ),
        Positioned(
          top: WindowsWindowTitleBar.topInset,
          right: WindowsWindowTitleBar.rightInset,
          child: controlsCapsule,
        ),
      ],
    );
  }
}

class _TopWindowDragInterceptor extends SingleChildRenderObjectWidget {
  const _TopWindowDragInterceptor({
    required this.dragZoneHeight,
    required this.topRightExclusionWidth,
    required this.onStartDragging,
    required this.onDoubleTap,
    required super.child,
  });

  final double dragZoneHeight;
  final double topRightExclusionWidth;
  final VoidCallback onStartDragging;
  final VoidCallback onDoubleTap;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderTopWindowDragProxy(
      dragZoneHeight: dragZoneHeight,
      topRightExclusionWidth: topRightExclusionWidth,
      onStartDragging: onStartDragging,
      onDoubleTap: onDoubleTap,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderTopWindowDragProxy renderObject,
  ) {
    renderObject
      ..dragZoneHeight = dragZoneHeight
      ..topRightExclusionWidth = topRightExclusionWidth
      ..onStartDragging = onStartDragging
      ..onDoubleTap = onDoubleTap;
  }
}

class _RenderTopWindowDragProxy extends RenderProxyBox {
  _RenderTopWindowDragProxy({
    required this.dragZoneHeight,
    required this.topRightExclusionWidth,
    required this.onStartDragging,
    required this.onDoubleTap,
  });

  double dragZoneHeight;
  double topRightExclusionWidth;
  VoidCallback onStartDragging;
  VoidCallback onDoubleTap;

  int? _activePointer;
  Offset? _downPosition;
  bool _dragDispatched = false;
  DateTime? _lastTapTime;
  Offset? _lastTapPosition;

  bool _hasInteractiveTarget(BoxHitTestResult result, double localY) {
    final topEdgePriority = localY <= 20;
    for (final entry in result.path) {
      final target = entry.target;
      if (target is RenderEditable) {
        return true;
      }
      if (target is RenderSemanticsAnnotations) {
        final props = target.properties;
        final isControl =
            props.button == true ||
            props.textField == true ||
            props.slider == true ||
            props.link == true;
        if (isControl || (!topEdgePriority && props.onTap != null)) {
          return true;
        }
      }
      if (!topEdgePriority && target is RenderMouseRegion) {
        return true;
      }
    }
    return false;
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final childHit = super.hitTest(result, position: position);
    if (position.dy >= 0 &&
        position.dy <= dragZoneHeight &&
        position.dx >= 0 &&
        position.dx <= size.width - topRightExclusionWidth &&
        !_hasInteractiveTarget(result, position.dy)) {
      result.add(BoxHitTestEntry(this, position));
      return true;
    }
    return childHit;
  }

  @override
  void handleEvent(PointerEvent event, HitTestEntry entry) {
    if (event is PointerDownEvent && event.buttons == kPrimaryButton) {
      _activePointer = event.pointer;
      _downPosition = event.position;
      _dragDispatched = false;
    } else if (event is PointerMoveEvent &&
        event.pointer == _activePointer &&
        !_dragDispatched &&
        _downPosition != null) {
      if ((event.position - _downPosition!).distance > 3.0) {
        _activePointer = null;
        _downPosition = null;
        _dragDispatched = false;
        _lastTapTime = null;
        _lastTapPosition = null;
        onStartDragging();
      }
    } else if (event is PointerUpEvent && event.pointer == _activePointer) {
      if (!_dragDispatched) {
        final now = DateTime.now();
        final prevTime = _lastTapTime;
        final prevPos = _lastTapPosition;
        if (prevTime != null &&
            prevPos != null &&
            now.difference(prevTime) <= const Duration(milliseconds: 350) &&
            (event.position - prevPos).distance <= 18.0) {
          _lastTapTime = null;
          _lastTapPosition = null;
          onDoubleTap();
        } else {
          _lastTapTime = now;
          _lastTapPosition = event.position;
        }
      }
      _activePointer = null;
      _downPosition = null;
      _dragDispatched = false;
    } else if (event is PointerCancelEvent && event.pointer == _activePointer) {
      _activePointer = null;
      _downPosition = null;
      _dragDispatched = false;
    }
  }
}

class _CaptionButton extends StatefulWidget {
  const _CaptionButton({
    required this.buttonKey,
    required this.label,
    required this.icon,
    required this.iconColor,
    required this.hoverColor,
    required this.onTap,
    this.hoverIconColor,
    this.iconSize = 16,
  });

  final Key buttonKey;
  final String label;
  final IconData icon;
  final Color iconColor;
  final Color? hoverIconColor;
  final Color hoverColor;
  final double iconSize;
  final VoidCallback onTap;

  @override
  State<_CaptionButton> createState() => _CaptionButtonState();
}

class _CaptionButtonState extends State<_CaptionButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: widget.label,
      button: true,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          key: widget.buttonKey,
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Container(
            width: WindowsWindowTitleBar.captionButtonWidth,
            height: WindowsWindowTitleBar.height,
            color: _hovered ? widget.hoverColor : AppColors.transparent,
            alignment: Alignment.center,
            child: Icon(
              widget.icon,
              size: widget.iconSize,
              color: _hovered
                  ? (widget.hoverIconColor ?? widget.iconColor)
                  : widget.iconColor,
            ),
          ),
        ),
      ),
    );
  }
}
