import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import 'package:THLRedLook/core/window/desktop_window_persistence.dart';
import 'package:THLRedLook/utils/screen/app_layout.dart';

abstract class DesktopPipWindowAdapter {
  Future<bool> isFullScreen();
  Future<void> setFullScreen(bool isFullScreen);
  Future<bool> isMaximized();
  Future<void> maximize();
  Future<void> unmaximize();
  Future<Rect> getBounds();
  Future<void> setBounds(Rect bounds);
  Future<bool> isAlwaysOnTop();
  Future<void> setAlwaysOnTop(bool isAlwaysOnTop);
  Future<bool> isResizable();
  Future<void> setResizable(bool isResizable);
  Future<void> setMinimumSize(Size size);
  Future<void> setSize(Size size);
  Future<void> setAlignment(Alignment alignment);
  Future<void> setAsFrameless();
  Future<void> setHasShadow(bool hasShadow);
  Future<void> setTitleBarStyle(
    TitleBarStyle titleBarStyle, {
    bool windowButtonVisibility = true,
  });
  Future<void> startDragging();
  Future<void> startResizing(ResizeEdge resizeEdge);
  Future<bool> beginNativeResize(ResizeEdge edge, Size minSize) async => false;
  Future<void> updateNativeResize() async {}
  Future<void> endNativeResize() async {}
  Future<void> setNativePipMode(bool active) async {}
}

class _WindowManagerPipAdapter implements DesktopPipWindowAdapter {
  const _WindowManagerPipAdapter();

  @override
  Future<bool> isFullScreen() => windowManager.isFullScreen();

  @override
  Future<void> setFullScreen(bool isFullScreen) =>
      windowManager.setFullScreen(isFullScreen);

  @override
  Future<bool> isMaximized() => windowManager.isMaximized();

  @override
  Future<void> maximize() => windowManager.maximize();

  @override
  Future<void> unmaximize() => windowManager.unmaximize();

  @override
  Future<Rect> getBounds() => windowManager.getBounds();

  @override
  Future<void> setBounds(Rect bounds) => windowManager.setBounds(bounds);

  @override
  Future<bool> isAlwaysOnTop() => windowManager.isAlwaysOnTop();

  @override
  Future<void> setAlwaysOnTop(bool isAlwaysOnTop) =>
      windowManager.setAlwaysOnTop(isAlwaysOnTop);

  @override
  Future<bool> isResizable() => windowManager.isResizable();

  @override
  Future<void> setResizable(bool isResizable) =>
      windowManager.setResizable(isResizable);

  @override
  Future<void> setMinimumSize(Size size) => windowManager.setMinimumSize(size);

  @override
  Future<void> setSize(Size size) => windowManager.setSize(size);

  @override
  Future<void> setAlignment(Alignment alignment) =>
      windowManager.setAlignment(alignment);

  @override
  Future<void> setAsFrameless() => windowManager.setAsFrameless();

  @override
  Future<void> setHasShadow(bool hasShadow) =>
      windowManager.setHasShadow(hasShadow);

  @override
  Future<void> setTitleBarStyle(
    TitleBarStyle titleBarStyle, {
    bool windowButtonVisibility = true,
  }) => windowManager.setTitleBarStyle(
    titleBarStyle,
    windowButtonVisibility: windowButtonVisibility,
  );

  @override
  Future<void> startDragging() => windowManager.startDragging();

  @override
  Future<void> startResizing(ResizeEdge resizeEdge) =>
      windowManager.startResizing(resizeEdge);

  @override
  Future<bool> beginNativeResize(ResizeEdge edge, Size minSize) async {
    try {
      return await AppDevice.channel.invokeMethod<bool>('pipResizeBegin', {
            'edge': edge.name,
            'minWidth': minSize.width,
            'minHeight': minSize.height,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> updateNativeResize() async {
    try {
      await AppDevice.channel.invokeMethod<bool>('pipResizeUpdate');
    } catch (_) {}
  }

  @override
  Future<void> endNativeResize() async {
    try {
      await AppDevice.channel.invokeMethod<bool>('pipResizeEnd');
    } catch (_) {}
  }

  @override
  Future<void> setNativePipMode(bool active) async {
    try {
      await AppDevice.channel.invokeMethod<bool>('setPipMode', active);
    } catch (_) {}
  }
}

class DesktopPipController extends ChangeNotifier {
  DesktopPipController._();
  static final DesktopPipController instance = DesktopPipController._();

  static const Size minimumPipSize = Size(180, 180);

  DesktopPipWindowAdapter _adapter = const _WindowManagerPipAdapter();
  bool? _isSupportedOverride;
  bool? _isWindowsOverride;

  bool _active = false;
  bool _transitioning = false;
  Rect? _savedBounds;
  bool _savedAlwaysOnTop = false;
  bool _savedMaximized = false;
  bool _savedResizable = true;
  bool _appliedFrameless = false;
  ResizeEdge? _resizeEdge;
  Rect? _resizeStartBounds;
  Rect? _resizeCurrentBounds;
  Offset? _resizeAnchorScreen;
  Offset? _pendingResizeLocal;
  bool _resizeBusy = false;
  bool _resizeEnding = false;
  bool _nativeScreenResize = false;
  bool _pendingNativeResizeUpdate = false;
  int _resizeSession = 0;

  @visibleForTesting
  void configureForTesting({
    DesktopPipWindowAdapter? adapter,
    bool? isSupported,
    bool? isWindows,
  }) {
    _adapter = adapter ?? const _WindowManagerPipAdapter();
    _isSupportedOverride = isSupported;
    _isWindowsOverride = isWindows;
  }

  @visibleForTesting
  void resetForTesting() {
    _adapter = const _WindowManagerPipAdapter();
    _isSupportedOverride = null;
    _isWindowsOverride = null;
    _active = false;
    _transitioning = false;
    _savedBounds = null;
    _savedAlwaysOnTop = false;
    _savedMaximized = false;
    _savedResizable = true;
    _appliedFrameless = false;
    _clearInteractiveResize();
  }

  void _clearInteractiveResize() {
    _resizeSession++;
    _resizeEdge = null;
    _resizeStartBounds = null;
    _resizeCurrentBounds = null;
    _resizeAnchorScreen = null;
    _pendingResizeLocal = null;
    _resizeBusy = false;
    _resizeEnding = false;
    _nativeScreenResize = false;
    _pendingNativeResizeUpdate = false;
  }

  bool get isSupported =>
      _isSupportedOverride ??
      (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.macOS ||
              defaultTargetPlatform == TargetPlatform.windows ||
              defaultTargetPlatform == TargetPlatform.linux));

  bool get _isWindows =>
      _isWindowsOverride ??
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows);

  bool get isActive => _active;
  bool get isTransitioning => _transitioning;

  Size _restoredMinimumSize(Rect? savedBounds) {
    final base = DesktopWindowPersistence.minimumWindowSize;
    if (savedBounds == null ||
        savedBounds.width <= 0 ||
        savedBounds.height <= 0) {
      return base;
    }
    return Size(
      math.min(base.width, savedBounds.width),
      math.min(base.height, savedBounds.height),
    );
  }

  Future<bool> enterPip({double aspectRatio = 9 / 16}) async {
    if (!isSupported || _active) return false;
    _transitioning = true;
    try {
      final isFull = await _adapter.isFullScreen();
      if (isFull) {
        await _adapter.setFullScreen(false);
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
      _savedMaximized = await _adapter.isMaximized();
      if (_savedMaximized) {
        await _adapter.unmaximize();
        await Future<void>.delayed(const Duration(milliseconds: 80));
      }
      _savedBounds = await _adapter.getBounds();
      _savedAlwaysOnTop = await _adapter.isAlwaysOnTop();
      try {
        _savedResizable = await _adapter.isResizable();
      } catch (_) {
        _savedResizable = true;
      }

      double width = 360;
      double height = width / (aspectRatio > 0 ? aspectRatio : (9 / 16));
      if (aspectRatio > 1.2) {
        width = 480;
        height = width / aspectRatio;
      } else {
        if (height > 640) {
          height = 640;
          width = height * (aspectRatio > 0 ? aspectRatio : (9 / 16));
        }
      }

      await _adapter.setMinimumSize(minimumPipSize);
      await _adapter.setResizable(true);
      await _adapter.setNativePipMode(true);
      if (_isWindows) {
        await _adapter.setAsFrameless();
        _appliedFrameless = true;
        try {
          await _adapter.setHasShadow(true);
        } catch (_) {}
      }

      await _adapter.setSize(
        Size(width.roundToDouble(), height.roundToDouble()),
      );
      await _adapter.setAlignment(Alignment.bottomRight);
      await _adapter.setAlwaysOnTop(true);

      _active = true;
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('[DesktopPip] 进入画中画异常: $e');
      await _adapter.setNativePipMode(false);
      if (_appliedFrameless) {
        try {
          await _adapter.setTitleBarStyle(
            TitleBarStyle.hidden,
            windowButtonVisibility: !_isWindows,
          );
        } catch (_) {}
        _appliedFrameless = false;
      }
      try {
        await _adapter.setMinimumSize(_restoredMinimumSize(_savedBounds));
      } catch (_) {}
      _savedMaximized = false;
      _savedBounds = null;
      return false;
    } finally {
      _transitioning = false;
    }
  }

  Future<bool> restorePip() async {
    if (!isSupported || !_active) return false;
    _transitioning = true;
    try {
      if (_appliedFrameless) {
        await _adapter.setTitleBarStyle(
          TitleBarStyle.hidden,
          windowButtonVisibility: !_isWindows,
        );
        _appliedFrameless = false;
      }
      await _adapter.setNativePipMode(false);
      await _adapter.setMinimumSize(_restoredMinimumSize(_savedBounds));
      await _adapter.setResizable(_savedResizable);
      await _adapter.setAlwaysOnTop(_savedAlwaysOnTop);
      if (_savedBounds != null) {
        await _adapter.setBounds(_savedBounds!);
        _savedBounds = null;
      }
      if (_savedMaximized) {
        await _adapter.maximize();
        _savedMaximized = false;
      }
      _active = false;
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('[DesktopPip] 恢复画中画异常: $e');
      await _adapter.setNativePipMode(false);
      _active = false;
      notifyListeners();
      return false;
    } finally {
      _transitioning = false;
    }
  }

  Future<void> startDragging() async {
    if (!isSupported || !_active) return;
    await _adapter.startDragging();
  }

  Future<void> startResizing(ResizeEdge edge) async {
    if (!isSupported || !_active) return;
    await _adapter.startResizing(edge);
  }

  static Rect computeResizedBounds({
    required Rect startBounds,
    required ResizeEdge edge,
    required Offset delta,
    Size minSize = minimumPipSize,
  }) {
    var left = startBounds.left;
    var top = startBounds.top;
    var right = startBounds.right;
    var bottom = startBounds.bottom;

    final resizeLeft =
        edge == ResizeEdge.left ||
        edge == ResizeEdge.topLeft ||
        edge == ResizeEdge.bottomLeft;
    final resizeRight =
        edge == ResizeEdge.right ||
        edge == ResizeEdge.topRight ||
        edge == ResizeEdge.bottomRight;
    final resizeTop =
        edge == ResizeEdge.top ||
        edge == ResizeEdge.topLeft ||
        edge == ResizeEdge.topRight;
    final resizeBottom =
        edge == ResizeEdge.bottom ||
        edge == ResizeEdge.bottomLeft ||
        edge == ResizeEdge.bottomRight;

    if (resizeLeft) {
      left = math.min(startBounds.left + delta.dx, right - minSize.width);
    } else if (resizeRight) {
      right = math.max(startBounds.right + delta.dx, left + minSize.width);
    }

    if (resizeTop) {
      top = math.min(startBounds.top + delta.dy, bottom - minSize.height);
    } else if (resizeBottom) {
      bottom = math.max(startBounds.bottom + delta.dy, top + minSize.height);
    }

    return Rect.fromLTRB(
      left.roundToDouble(),
      top.roundToDouble(),
      right.roundToDouble(),
      bottom.roundToDouble(),
    );
  }

  Future<void> beginInteractiveResize(
    ResizeEdge edge,
    Offset localPosition,
  ) async {
    if (!isSupported || !_active) return;
    final session = ++_resizeSession;
    _resizeEdge = edge;
    _resizeStartBounds = null;
    _resizeCurrentBounds = null;
    _resizeAnchorScreen = null;
    _pendingResizeLocal = localPosition;
    _resizeBusy = false;
    _resizeEnding = false;
    _nativeScreenResize = false;
    _pendingNativeResizeUpdate = false;

    if (_isWindows && await _adapter.beginNativeResize(edge, minimumPipSize)) {
      if (session != _resizeSession || !_active) {
        await _adapter.endNativeResize();
        return;
      }
      _nativeScreenResize = true;
      if (_pendingNativeResizeUpdate) {
        await _flushInteractiveResize();
      } else if (_resizeEnding && session == _resizeSession) {
        await _finishNativeResize(session);
      }
      return;
    }
    if (session != _resizeSession || !_active) return;

    final bounds = await _adapter.getBounds();
    if (session != _resizeSession || !_active) return;
    _resizeStartBounds = bounds;
    _resizeCurrentBounds = bounds;
    _resizeAnchorScreen = bounds.topLeft + localPosition;
    final pending = _pendingResizeLocal;
    if (pending != null && pending != localPosition) {
      await _flushInteractiveResize();
    } else {
      _pendingResizeLocal = null;
      if (_resizeEnding && session == _resizeSession) {
        _clearInteractiveResize();
      }
    }
  }

  void updateInteractiveResize(Offset localPosition) {
    if (!isSupported || !_active || _resizeEdge == null || _resizeEnding) {
      return;
    }
    if (_nativeScreenResize) {
      _pendingNativeResizeUpdate = true;
      if (_resizeBusy) return;
      unawaited(_flushInteractiveResize());
      return;
    }
    if (_resizeStartBounds == null ||
        _resizeCurrentBounds == null ||
        _resizeAnchorScreen == null) {
      _pendingResizeLocal = localPosition;
      _pendingNativeResizeUpdate = true;
      return;
    }
    _pendingResizeLocal = localPosition;
    if (_resizeBusy) return;
    unawaited(_flushInteractiveResize());
  }

  Future<void> _finishNativeResize(int session) async {
    await _adapter.endNativeResize();
    if (session == _resizeSession) {
      _clearInteractiveResize();
    }
  }

  Future<void> _flushInteractiveResize() async {
    if (_resizeBusy) return;
    _resizeBusy = true;
    final session = _resizeSession;
    try {
      if (_nativeScreenResize) {
        while (_pendingNativeResizeUpdate &&
            session == _resizeSession &&
            _active) {
          _pendingNativeResizeUpdate = false;
          await _adapter.updateNativeResize();
        }
        return;
      }
      while (_pendingResizeLocal != null &&
          session == _resizeSession &&
          _active) {
        final local = _pendingResizeLocal!;
        _pendingResizeLocal = null;
        final edge = _resizeEdge;
        final startBounds = _resizeStartBounds;
        final currentBounds = _resizeCurrentBounds;
        final anchor = _resizeAnchorScreen;
        if (edge == null ||
            startBounds == null ||
            currentBounds == null ||
            anchor == null) {
          break;
        }
        final cursorScreen = currentBounds.topLeft + local;
        final nextBounds = computeResizedBounds(
          startBounds: startBounds,
          edge: edge,
          delta: cursorScreen - anchor,
        );
        if (nextBounds != currentBounds) {
          await _adapter.setBounds(nextBounds);
          if (session != _resizeSession || !_active) break;
          _resizeCurrentBounds = nextBounds;
        }
      }
    } finally {
      if (session == _resizeSession) {
        _resizeBusy = false;
        if (_resizeEnding) {
          if (_nativeScreenResize && !_pendingNativeResizeUpdate) {
            unawaited(_finishNativeResize(session));
          } else if (!_nativeScreenResize && _pendingResizeLocal == null) {
            _clearInteractiveResize();
          }
        }
      }
    }
  }

  void endInteractiveResize() {
    if (_resizeEdge == null) return;
    _resizeEnding = true;
    if (_nativeScreenResize && !_resizeBusy && !_pendingNativeResizeUpdate) {
      unawaited(_finishNativeResize(_resizeSession));
      return;
    }
    if (!_nativeScreenResize &&
        !_resizeBusy &&
        _resizeStartBounds != null &&
        _pendingResizeLocal == null) {
      _clearInteractiveResize();
    }
  }
}
