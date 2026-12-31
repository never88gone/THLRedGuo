import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import 'package:THLRedLook/core/player/desktop_pip_controller.dart';
import 'package:THLRedLook/utils/build/app_build.dart';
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
  });

  static const double height = 34;

  static final ValueNotifier<int> _externalSyncTick = ValueNotifier<int>(0);

  static void syncWindowState() {
    _externalSyncTick.value++;
  }

  final WindowsTitleBarAdapter? adapter;
  final DesktopPipController? pipController;
  final bool forceVisibleForTesting;

  @override
  State<WindowsWindowTitleBar> createState() => _WindowsWindowTitleBarState();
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
    if (!_isDesktopTitleBar || _fullScreen || _pip.isActive) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    if (_isMacOS) {
      return ExcludeFocus(
        child: GestureDetector(
          key: const ValueKey('macos-titlebar-drag-area'),
          behavior: HitTestBehavior.translucent,
          onPanStart: (_) => unawaited(_adapter.startDragging()),
          onDoubleTap: _toggleMaximize,
          child: Container(height: 28, color: theme.scaffoldBackgroundColor),
        ),
      );
    }
    final dark = theme.brightness == Brightness.dark;
    final foreground = dark
        ? AppColors.textPrimaryDark
        : AppColors.textPrimaryLight;
    final muted = dark
        ? AppColors.textSecondaryDark
        : AppColors.textSecondaryLight;
    final hoverColor = dark
        ? AppColors.whiteWithAlpha(0.10)
        : AppColors.blackWithAlpha(0.06);

    return ExcludeFocus(
      child: Container(
        key: const ValueKey('windows-custom-title-bar'),
        height: WindowsWindowTitleBar.height,
        color: theme.scaffoldBackgroundColor,
        child: Row(
          children: [
            Expanded(
              child: GestureDetector(
                key: const ValueKey('win-titlebar-drag-area'),
                behavior: HitTestBehavior.translucent,
                onPanStart: (_) => unawaited(_adapter.startDragging()),
                onDoubleTap: () => unawaited(_toggleMaximize()),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.play_circle_fill_rounded,
                        size: 16,
                        color: AppColors.hongguoRed,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        appName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: muted,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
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
    );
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
            width: 46,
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
