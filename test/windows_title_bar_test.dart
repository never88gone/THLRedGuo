import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:window_manager/window_manager.dart';

import 'package:THLRedLook/core/player/desktop_pip_controller.dart';
import 'package:THLRedLook/utils/build/app_build.dart';
import 'package:THLRedLook/utils/theme/app_theme.dart';
import 'package:THLRedLook/views/player/player_top_bar_view.dart';
import 'package:THLRedLook/views/window/windows_window_title_bar.dart';

class _FakeTitleBarAdapter extends WindowsTitleBarAdapter {
  bool maximized = false;
  bool fullScreen = false;
  int dragCount = 0;
  int minimizeCount = 0;
  int maximizeCount = 0;
  int unmaximizeCount = 0;
  int closeCount = 0;
  final List<WindowListener> listeners = [];

  @override
  void addListener(WindowListener listener) => listeners.add(listener);

  @override
  void removeListener(WindowListener listener) => listeners.remove(listener);

  @override
  Future<bool> isMaximized() async => maximized;

  @override
  Future<bool> isFullScreen() async => fullScreen;

  @override
  Future<void> startDragging() async => dragCount++;

  @override
  Future<void> minimize() async => minimizeCount++;

  @override
  Future<void> maximize() async {
    maximized = true;
    maximizeCount++;
    for (final listener in List<WindowListener>.from(listeners)) {
      listener.onWindowMaximize();
    }
  }

  @override
  Future<void> unmaximize() async {
    maximized = false;
    unmaximizeCount++;
    for (final listener in List<WindowListener>.from(listeners)) {
      listener.onWindowUnmaximize();
    }
  }

  @override
  Future<void> close() async => closeCount++;

  void triggerFullScreen(bool value) {
    fullScreen = value;
    for (final listener in List<WindowListener>.from(listeners)) {
      if (value) {
        listener.onWindowEnterFullScreen();
      } else {
        listener.onWindowLeaveFullScreen();
      }
    }
  }
}

class _FakePipWindowAdapter extends DesktopPipWindowAdapter {
  Rect bounds = const Rect.fromLTWH(40, 60, 1280, 720);
  Size size = const Size(1280, 720);
  bool alwaysOnTop = false;
  bool maximized = false;
  bool fullScreen = false;
  bool resizable = true;

  @override
  Future<Rect> getBounds() async => bounds;

  @override
  Future<bool> isAlwaysOnTop() async => alwaysOnTop;

  @override
  Future<bool> isFullScreen() async => fullScreen;

  @override
  Future<bool> isMaximized() async => maximized;

  @override
  Future<bool> isResizable() async => resizable;

  @override
  Future<void> maximize() async => maximized = true;

  @override
  Future<void> unmaximize() async => maximized = false;

  @override
  Future<void> setAlignment(Alignment alignment) async {}

  @override
  Future<void> setAlwaysOnTop(bool isAlwaysOnTop) async =>
      alwaysOnTop = isAlwaysOnTop;

  @override
  Future<void> setAsFrameless() async {}

  @override
  Future<void> setBounds(Rect value) async => bounds = value;

  @override
  Future<void> setFullScreen(bool isFullScreen) async =>
      fullScreen = isFullScreen;

  @override
  Future<void> setHasShadow(bool hasShadow) async {}

  @override
  Future<void> setMinimumSize(Size size) async {}

  @override
  Future<void> setResizable(bool isResizable) async => resizable = isResizable;

  @override
  Future<void> setSize(Size value) async => size = value;

  @override
  Future<void> setTitleBarStyle(
    TitleBarStyle titleBarStyle, {
    bool windowButtonVisibility = true,
  }) async {}

  @override
  Future<void> startDragging() async {}

  @override
  Future<void> startResizing(ResizeEdge edge) async {}
}

void main() {
  testWidgets(
    'Windows 去掉顶部占位横条，内容从顶边铺满并保留右上角悬浮控制与顶部拖拽区',
    variant: const TargetPlatformVariant(<TargetPlatform>{
      TargetPlatform.windows,
    }),
    (tester) async {
    final adapter = _FakeTitleBarAdapter();
    final pip = DesktopPipController(adapter: _FakePipWindowAdapter());

    var actionTapCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: WindowsWindowTitleBar(
          adapter: adapter,
          pipController: pip,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('页面标题'),
              actions: [
                IconButton(
                  key: const ValueKey('sample-appbar-action'),
                  onPressed: () => actionTapCount++,
                  icon: const Icon(Icons.search_rounded),
                ),
              ],
            ),
            body: const SizedBox.expand(),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(
      find.byKey(const ValueKey('windows-custom-title-bar')),
      findsOneWidget,
    );
    expect(find.text(appName), findsNothing);

    final scaffoldRect = tester.getRect(find.byType(Scaffold));
    expect(scaffoldRect.top, 0);

    final controlsRect = tester.getRect(
      find.byKey(const ValueKey('windows-custom-title-bar')),
    );
    final actionRect = tester.getRect(
      find.byKey(const ValueKey('sample-appbar-action')),
    );
    expect(actionRect.right, lessThanOrEqualTo(controlsRect.left));

    await tester.tap(find.byKey(const ValueKey('sample-appbar-action')));
    await tester.pump();
    expect(actionTapCount, 1);

    await tester.drag(
      find.byKey(const ValueKey('win-titlebar-drag-area')),
      const Offset(40, 20),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(adapter.dragCount, 1);

    final dragCenter = tester.getCenter(
      find.byKey(const ValueKey('win-titlebar-drag-area')),
    );
    await tester.tapAt(dragCenter);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(dragCenter);
    await tester.pumpAndSettle();
    expect(adapter.maximizeCount, 1);
    expect(adapter.maximized, isTrue);

    await tester.tap(find.byKey(const ValueKey('win-titlebar-maximize')));
    await tester.pumpAndSettle();
    expect(adapter.unmaximizeCount, 1);
    expect(adapter.maximized, isFalse);

    await tester.tap(find.byKey(const ValueKey('win-titlebar-minimize')));
    await tester.pumpAndSettle();
    expect(adapter.minimizeCount, 1);

    await tester.tap(find.byKey(const ValueKey('win-titlebar-close')));
    await tester.pumpAndSettle();
    expect(adapter.closeCount, 1);

    adapter.triggerFullScreen(true);
    await tester.pump();
    expect(
      find.byKey(const ValueKey('windows-custom-title-bar')),
      findsNothing,
    );

    adapter.triggerFullScreen(false);
    await tester.pump();
    expect(
      find.byKey(const ValueKey('windows-custom-title-bar')),
      findsOneWidget,
    );

    await pip.enterPip(aspectRatio: 9 / 16);
    await tester.pump();
    expect(
      find.byKey(const ValueKey('windows-custom-title-bar')),
      findsNothing,
    );

    await pip.restorePip();
    await tester.pump();
    expect(
      find.byKey(const ValueKey('windows-custom-title-bar')),
      findsOneWidget,
    );

    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets(
    'PlayerTopBarView reserves top-right Windows caption inset and resets in fullscreen',
    variant: const TargetPlatformVariant(<TargetPlatform>{
      TargetPlatform.windows,
    }),
    (tester) async {
      final adapter = _FakeTitleBarAdapter();
      final pip = DesktopPipController(adapter: _FakePipWindowAdapter());
      addTearDown(pip.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          builder: (context, child) => WindowsWindowTitleBar(
            adapter: adapter,
            pipController: pip,
            child: child,
          ),
          home: Scaffold(
            body: PlayerTopBarView(
              title: '窗口顶部栏测试',
              fullscreen: false,
              compact: false,
              onBack: () {},
              onFullscreen: () {},
              onCast: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final castRight = tester
          .getTopRight(find.byKey(const ValueKey('player-cast-button')))
          .dx;
      final capsuleLeft = tester
          .getTopLeft(find.byKey(const ValueKey('windows-custom-title-bar')))
          .dx;
      expect(castRight, lessThanOrEqualTo(capsuleLeft));

      adapter.triggerFullScreen(true);
      await tester.pumpAndSettle();
      final fullscreenCastRight = tester
          .getTopRight(find.byKey(const ValueKey('player-cast-button')))
          .dx;
      expect(fullscreenCastRight, greaterThan(castRight));
      await tester.pump(const Duration(milliseconds: 400));
    },
  );
}
