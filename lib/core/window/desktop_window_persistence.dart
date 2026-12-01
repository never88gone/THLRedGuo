import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import 'package:THLRedLook/core/player/desktop_pip_controller.dart';

class SavedWindowState {
  const SavedWindowState({
    required this.size,
    required this.hasSavedSize,
    this.position,
    this.maximized = false,
  });

  final Size size;
  final bool hasSavedSize;
  final Offset? position;
  final bool maximized;
}

abstract class DesktopWindowAdapter {
  Future<Rect> getBounds();
  Future<bool> isFullScreen();
  Future<bool> isMaximized();
  Future<void> setBounds(Rect bounds);
  Future<void> maximize();
}

class WindowManagerAdapter implements DesktopWindowAdapter {
  const WindowManagerAdapter();

  @override
  Future<Rect> getBounds() => windowManager.getBounds();

  @override
  Future<bool> isFullScreen() => windowManager.isFullScreen();

  @override
  Future<bool> isMaximized() => windowManager.isMaximized();

  @override
  Future<void> setBounds(Rect bounds) => windowManager.setBounds(bounds);

  @override
  Future<void> maximize() => windowManager.maximize();
}

/// 桌面端（macOS / Windows）主窗口尺寸与位置持久化管理器
class DesktopWindowPersistence with WindowListener {
  DesktopWindowPersistence({
    required this.preferences,
    DesktopWindowAdapter? adapter,
    this.suppressPersistence,
    this.debounceDuration = const Duration(milliseconds: 350),
  }) : _adapter = adapter ?? const WindowManagerAdapter();

  static DesktopWindowPersistence? instance;

  static const Size defaultWindowSize = Size(1280, 720);
  static const Size minimumWindowSize = Size(960, 540);
  static const double maxReasonableWidth = 7680;
  static const double maxReasonableHeight = 4320;

  static const String prefWidth = 'desktop_window_width';
  static const String prefHeight = 'desktop_window_height';
  static const String prefX = 'desktop_window_x';
  static const String prefY = 'desktop_window_y';
  static const String prefMaximized = 'desktop_window_maximized';

  final SharedPreferences preferences;
  final DesktopWindowAdapter _adapter;
  final bool Function()? suppressPersistence;
  final Duration debounceDuration;

  Timer? _saveTimer;
  bool _restoring = false;
  bool _inFullScreen = false;
  bool _disposed = false;

  bool get isRestoring => _restoring;
  bool get isInFullScreen => _inFullScreen;

  void setRestoring(bool value) {
    _restoring = value;
  }

  static SavedWindowState loadSavedState(SharedPreferences prefs) {
    final savedWidth = prefs.getDouble(prefWidth);
    final savedHeight = prefs.getDouble(prefHeight);
    final savedX = prefs.getDouble(prefX);
    final savedY = prefs.getDouble(prefY);
    final maximized = prefs.getBool(prefMaximized) ?? false;

    final hasValidSize =
        savedWidth != null &&
        savedHeight != null &&
        savedWidth.isFinite &&
        savedHeight.isFinite &&
        savedWidth >= minimumWindowSize.width &&
        savedHeight >= minimumWindowSize.height &&
        savedWidth <= maxReasonableWidth &&
        savedHeight <= maxReasonableHeight;

    final size = hasValidSize
        ? Size(savedWidth, savedHeight)
        : defaultWindowSize;

    Offset? position;
    if (savedX != null &&
        savedY != null &&
        savedX.isFinite &&
        savedY.isFinite &&
        savedX >= -maxReasonableWidth &&
        savedX <= maxReasonableWidth &&
        savedY >= -maxReasonableHeight &&
        savedY <= maxReasonableHeight) {
      position = Offset(savedX, savedY);
    }

    return SavedWindowState(
      size: size,
      hasSavedSize: hasValidSize,
      position: position,
      maximized: maximized,
    );
  }

  Future<void> restoreBounds(SavedWindowState state) async {
    _restoring = true;
    try {
      if (state.hasSavedSize && state.position != null) {
        await _adapter.setBounds(
          Rect.fromLTWH(
            state.position!.dx,
            state.position!.dy,
            state.size.width,
            state.size.height,
          ),
        );
      }
      if (state.maximized) {
        await _adapter.maximize();
      }
    } catch (_) {
      // 忽略特定平台恢复边界失败，保持窗口默认显示
    }
  }

  void completeStartupRestore() {
    _restoring = false;
  }

  bool get _shouldSkipSave {
    if (_disposed || _restoring || _inFullScreen) return true;
    if (suppressPersistence?.call() == true) return true;
    final pip = DesktopPipController.instance;
    if (pip.isActive || pip.isTransitioning) return true;
    return false;
  }

  void _scheduleSave() {
    if (_shouldSkipSave) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(debounceDuration, () {
      unawaited(saveCurrentState());
    });
  }

  Future<void> saveCurrentState() async {
    if (_shouldSkipSave) return;
    try {
      final isFull = await _adapter.isFullScreen();
      if (isFull) {
        _inFullScreen = true;
        return;
      }
      final maximized = await _adapter.isMaximized();
      await preferences.setBool(prefMaximized, maximized);
      if (maximized) return;

      final bounds = await _adapter.getBounds();
      if (!bounds.width.isFinite ||
          !bounds.height.isFinite ||
          bounds.width < minimumWindowSize.width ||
          bounds.height < minimumWindowSize.height ||
          bounds.width > maxReasonableWidth ||
          bounds.height > maxReasonableHeight) {
        return;
      }

      await preferences.setDouble(prefWidth, bounds.width);
      await preferences.setDouble(prefHeight, bounds.height);
      if (bounds.left.isFinite && bounds.top.isFinite) {
        await preferences.setDouble(prefX, bounds.left);
        await preferences.setDouble(prefY, bounds.top);
      }
    } catch (_) {
      // 忽略窗口关闭瞬间的原生句柄不可用异常
    }
  }

  @override
  void onWindowResize() {
    _scheduleSave();
  }

  @override
  void onWindowMove() {
    _scheduleSave();
  }

  @override
  void onWindowMaximize() {
    _scheduleSave();
  }

  @override
  void onWindowUnmaximize() {
    _scheduleSave();
  }

  @override
  void onWindowEnterFullScreen() {
    _inFullScreen = true;
    _saveTimer?.cancel();
  }

  @override
  void onWindowLeaveFullScreen() {
    _inFullScreen = false;
  }

  @override
  void onWindowClose() {
    _saveTimer?.cancel();
    unawaited(saveCurrentState());
  }

  void dispose() {
    _disposed = true;
    _saveTimer?.cancel();
  }
}
