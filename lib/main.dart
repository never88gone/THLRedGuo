import 'dart:io';
import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/store/local_snapshot.dart';
import 'package:THLRedLook/utils/theme/app_colors.dart';
import 'package:THLRedLook/views/common/liquid_glass.dart';
import 'package:THLRedLook/utils/screen/app_layout.dart';
import 'package:THLRedLook/utils/screen/app_orientation.dart';
import 'package:THLRedLook/utils/theme/app_theme.dart';
import 'package:THLRedLook/pages/home/home_page.dart';
import 'package:THLRedLook/utils/navigation/app_route_observer.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/pages/profiles/profiles_page.dart';
import 'package:THLRedLook/core/media/media_library.dart';
import 'package:THLRedLook/utils/smoke/package_smoke.dart';
import 'package:THLRedLook/core/lan/lan_controller.dart';
import 'package:THLRedLook/pages/player/player_page.dart';
import 'package:THLRedLook/core/player/carplay_bridge_service.dart';
import 'package:THLRedLook/core/player/pip_manager.dart';
import 'package:THLRedLook/core/player/mpv_lifecycle_guard.dart';
import 'package:THLRedLook/core/enhancement/video_enhancement_assets.dart';
import 'package:THLRedLook/utils/diary/diary_service.dart';
import 'package:THLRedLook/utils/privacy/privacy_lock_controller.dart';
import 'package:THLRedLook/utils/privacy/privacy_vault_controller.dart';
import 'package:THLRedLook/utils/screen/screen_wake_controller.dart';
import 'package:THLRedLook/pages/privacy/privacy_lock_page.dart';
import 'package:THLRedLook/core/js/js_source_service.dart';
import 'package:THLRedLook/core/account/hongguo_account_session.dart';
import 'package:THLRedLook/core/js/catpaw_js_runtime.dart';
import 'package:THLRedLook/core/storage/windows_portable_storage.dart';
import 'package:THLRedLook/core/window/desktop_window_persistence.dart';
import 'package:THLRedLook/views/window/windows_window_title_bar.dart';

Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  await WindowsPortableStorage.instance.activate();
  CarPlayBridgeService.instance.bindChannelEarly();
  unawaited(CatPawJsRuntime.preloadDeviceSession());
  DiaryService.add(
    '[App] 应用启动，版本: $appVersion, 平台: ${Platform.operatingSystem}',
  );
  if (Platform.isAndroid || Platform.isIOS) {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(AppTheme.systemBars(Brightness.dark));
  }
  String? initialThemeMode;
  if (Platform.isWindows || Platform.isMacOS) {
    await windowManager.ensureInitialized();
    if (!Platform.isWindows || arguments.firstOrNull != '--package-smoke') {
      final prefs = await SharedPreferences.getInstance();
      try {
        initialThemeMode = LocalSnapshot(prefs).getString('themeMode');
      } catch (_) {}
      final savedWindow = DesktopWindowPersistence.loadSavedState(prefs);
      final persistence = DesktopWindowPersistence(preferences: prefs);
      DesktopWindowPersistence.instance = persistence;
      windowManager.addListener(persistence);

      if (Platform.isMacOS) {
        final windowOptions = WindowOptions(
          size: savedWindow.size,
          minimumSize: DesktopWindowPersistence.minimumWindowSize,
          center: savedWindow.position == null,
          titleBarStyle: TitleBarStyle.hidden,
          windowButtonVisibility: true,
        );
        persistence.setRestoring(true);
        windowManager.waitUntilReadyToShow(windowOptions, () async {
          await persistence.restoreBounds(savedWindow);
          await windowManager.show();
          await windowManager.focus();
          Future<void>.delayed(
            const Duration(milliseconds: 500),
            persistence.completeStartupRestore,
          );
        });
      } else if (Platform.isWindows) {
        await windowManager.setTitleBarStyle(
          TitleBarStyle.hidden,
          windowButtonVisibility: false,
        );
        final initialBrightness = switch (initialThemeMode) {
          'light' => Brightness.light,
          'dark' => Brightness.dark,
          _ => WidgetsBinding.instance.platformDispatcher.platformBrightness,
        };
        unawaited(
          _syncWindowsNativeTheme(
            initialBrightness,
            initialBrightness == Brightness.dark
                ? AppColors.glassAmbientBaseDark
                : AppColors.glassAmbientBaseLight,
          ),
        );
        persistence.setRestoring(true);
        unawaited(
          Future<void>(() async {
            if (savedWindow.hasSavedSize) {
              await windowManager.setMinimumSize(
                DesktopWindowPersistence.minimumWindowSize,
              );
              await persistence.restoreBounds(savedWindow);
            }
            Future<void>.delayed(
              const Duration(milliseconds: 500),
              persistence.completeStartupRestore,
            );
          }),
        );
      }
    }
  }
  MpvLifecycleGuard.ensureMediaKitInitialized();
  VideoEnhancementAssets.registerLicenses();
  if (Platform.isWindows && arguments.firstOrNull == '--package-smoke') {
    await runPackageSmoke(arguments);
    return;
  }
  final device = await AppDevice.detect();
  if (device.television) {
    PaintingBinding.instance.imageCache.maximumSize = 220;
    PaintingBinding.instance.imageCache.maximumSizeBytes = 48 << 20;
  } else if (Platform.isAndroid) {
    PaintingBinding.instance.imageCache.maximumSize = 350;
    PaintingBinding.instance.imageCache.maximumSizeBytes = 64 << 20;
  }
  runApp(AppBootstrap(device: device, initialThemeMode: initialThemeMode));
}

class AppBootstrap extends StatefulWidget {
  const AppBootstrap({
    super.key,
    this.device = const AppDevice(),
    this.initialThemeMode,
  });
  final AppDevice device;
  final String? initialThemeMode;
  @override
  State<AppBootstrap> createState() => _AppBootstrapState();
}

class _AppBootstrapState extends State<AppBootstrap>
    with WidgetsBindingObserver {
  final repository = NativeRepository();
  final navigator = GlobalKey<NavigatorState>();
  LocalStore? store;
  PrivacyLockController? privacyController;
  Object? error;
  late AppDevice device = widget.device;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    CarPlayBridgeService.instance.detach();
    privacyController?.dispose();
    LanController.current?.dispose();
    LanController.current = null;
    MediaLibrary.current?.dispose();
    MediaLibrary.current = null;
    store?.removeListener(_bindOfficialAccount);
    store?.dispose();
    unawaited(MpvLifecycleGuard.disposeAll());
    final windowPersistence = DesktopWindowPersistence.instance;
    if (windowPersistence != null) {
      windowPersistence.dispose();
      windowManager.removeListener(windowPersistence);
      DesktopWindowPersistence.instance = null;
    }
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initialize();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasLocked = privacyController?.isLocked ?? false;
    privacyController?.handleLifecycleChange(state);
    if (!wasLocked && (privacyController?.isLocked ?? false)) {
      store?.lockPrivateSources();
      if (store != null) {
        PrivacyVaultController(store!.preferences).lock();
      }
    }
    if (state == AppLifecycleState.resumed) {
      unawaited(
        ScreenWakeController.instance.handleAppResume(
          store?.keepScreenOn ?? false,
        ),
      );
      if (Platform.isAndroid) {
        unawaited(_refreshDevice());
      }
    }
    if (state == AppLifecycleState.detached) {
      DesktopWindowPersistence.instance?.dispose();
      unawaited(MpvLifecycleGuard.disposeAll());
    }
    if (!Platform.isIOS) return;
    final library = MediaLibrary.current;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      if (library != null) {
        library.suspended = true;
        unawaited(library.cancel());
      }
      unawaited(
        NativeRepository(
          background: true,
        ).controlDownloads('pauseAll').catchError((Object _) {}),
      );
    } else if (state == AppLifecycleState.resumed) {
      if (library != null) library.suspended = false;
    }
  }

  Future<void> _refreshDevice() async {
    final detected = await AppDevice.detect(fallback: device);
    if (!mounted ||
        (device.television == detected.television &&
            device.version == detected.version)) {
      return;
    }
    setState(() => device = detected);
  }

  void _bindOfficialAccount() {
    final profile = store?.profile.id;
    if (profile != null) {
      unawaited(HongguoAccountSession.shared.bindProfile(profile));
    }
  }

  Future<void> _initialize() async {
    setState(() {
      error = null;
    });
    try {
      final preferences = await SharedPreferences.getInstance();
      await _refreshDevice();
      final localStore = LocalStore(preferences);
      await HongguoAccountSession.shared.bindProfile(localStore.profile.id);
      await repository.initialize();
      final jsSourceService = JsSourceService(repository);
      await jsSourceService.initialize();
      if (mounted) {
        final privacy = PrivacyLockController(preferences);
        localStore.addListener(_bindOfficialAccount);
        if (localStore.source.isNotEmpty) {
          await jsSourceService.switchSource(localStore.source);
        }
        setState(() {
          privacyController = privacy;
          store = localStore;
          repository.access = store;
          PipManager.instance.initialize(
            navigatorKey: navigator,
            repository: repository,
            store: store,
          );
          CarPlayBridgeService.instance.attach(
            repository: repository,
            store: localStore,
            privacyController: privacy,
          );
          MediaLibrary.attach(repository, store!);
          LanController.current?.dispose();
          final link = LanController(
            repository,
            store!,
            kind: device.television
                ? 'tv'
                : Platform.isWindows
                ? 'computer'
                : 'phone',
          );
          LanController.current = link;
          link.openPlayback = (request) async {
            final epoch = request.profileEpoch;
            if (request.cancelled ||
                !mounted ||
                store!.locked ||
                !link.receiving ||
                store!.profileEpoch != epoch ||
                !store!.allowsSource(request.detail.drama.source)) {
              throw StateError('当前用户不能接收播放');
            }
            await link.playbackHost?.stop();
            if (request.cancelled ||
                !mounted ||
                store!.locked ||
                store!.profileEpoch != epoch ||
                !link.receiving) {
              throw StateError('播放接收已取消');
            }
            final navigation = navigator.currentState;
            if (navigation == null) throw StateError('接收设备界面尚未就绪');
            unawaited(
              navigation.pushAndRemoveUntil<void>(
                MaterialPageRoute<void>(
                  builder: (_) => PlayerScreen(
                    detail: request.detail,
                    initialIndex: request.index,
                    initialPosition: request.position,
                    repository: repository,
                    store: store!,
                    handoff: request,
                  ),
                ),
                (route) => route.isFirst,
              ),
            );
          };
        });
      }
    } catch (failure) {
      if (mounted) {
        setState(() {
          error = failure;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => DuanjuApp(
    repository: repository,
    store: store,
    initialThemeMode: widget.initialThemeMode,
    privacyController: privacyController,
    bootstrapError: error?.toString(),
    onRetry: _initialize,
    television: device.television,
    isPad: device.isPad,
    version: device.version,
    navigatorKey: navigator,
  );
}

class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
    PointerDeviceKind.unknown,
  };
}

class DuanjuApp extends StatelessWidget {
  const DuanjuApp({
    super.key,
    required this.repository,
    this.store,
    this.initialThemeMode,
    this.privacyController,
    this.bootstrapError,
    this.onRetry,
    this.television = false,
    this.isPad = false,
    this.version = appVersion,
    this.navigatorKey,
  });
  final AppRepository repository;
  final LocalStore? store;
  final String? initialThemeMode;
  final PrivacyLockController? privacyController;
  final String? bootstrapError;
  final VoidCallback? onRetry;
  final bool television;
  final bool isPad;
  final String version;
  final GlobalKey<NavigatorState>? navigatorKey;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([store, privacyController]),
    builder: (_, _) => _application(),
  );

  Widget _application() => MaterialApp(
    scrollBehavior: const AppScrollBehavior(),
    navigatorObservers: [appRouteObserver],
    navigatorKey: navigatorKey,
    title: appName,
    debugShowCheckedModeBanner: false,
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    themeMode: AppTheme.mode(store?.themeMode ?? initialThemeMode ?? 'system'),
    builder: (context, child) {
      final mode = store?.displayMode ?? 'auto';
      final tv = mode == 'television' || mode == 'auto' && television;
      final strategy = tv
          ? FocusHighlightStrategy.alwaysTraditional
          : FocusHighlightStrategy.automatic;
      if (FocusManager.instance.highlightStrategy != strategy) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (FocusManager.instance.highlightStrategy != strategy) {
            FocusManager.instance.highlightStrategy = strategy;
          }
        });
      }
      final theme = Theme.of(context);
      _scheduleWindowsNativeThemeSync(theme);
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: AppTheme.systemBars(theme.brightness),
        child: LiquidGlassAmbientBackdrop(
          child: AppOrientationScope(
            television: tv,
            child: AppLayout(
              television: tv,
              pad: isPad,
              version: version,
              child: Theme(
                data: tv ? televisionTheme(theme) : theme,
                child: Shortcuts(
                  shortcuts: const {
                    SingleActivator(
                      LogicalKeyboardKey.select,
                      includeRepeats: false,
                    ): ActivateIntent(),
                    SingleActivator(
                      LogicalKeyboardKey.gameButtonA,
                      includeRepeats: false,
                    ): ActivateIntent(),
                    SingleActivator(LogicalKeyboardKey.goBack): DismissIntent(),
                  },
                  child: WindowsWindowTitleBar(
                    child: Stack(
                      children: [
                        FocusTraversalGroup(child: child!),
                        if (privacyController?.isLocked == true)
                          Positioned.fill(
                            child: PrivacyLockPage(
                              controller: privacyController!,
                            ),
                          ),
                        if (privacyController?.isBlurred == true &&
                            privacyController?.isLocked != true)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: ClipRect(
                                child: BackdropFilter(
                                  filter: ImageFilter.blur(
                                    sigmaX: 25,
                                    sigmaY: 25,
                                  ),
                                  child: Container(
                                    color: AppColors
                                        .playerGestureHudBackground,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
    home: store != null
        ? store!.locked
              ? ProfilesScreen(store: store!, locked: true)
              : HomeScreen(
                  key: ValueKey(
                    'profile-${store!.profile.id}-${store!.profileEpoch}',
                  ),
                  repository: repository,
                  store: store!,
                  privacyController: privacyController,
                )
        : Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.play_circle_fill_rounded,
                      color: AppColors.hongguoRed,
                      size: 72,
                    ),
                    const SizedBox(height: 24),
                    Text(
                      bootstrapError ?? '正在打开$appName',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 18),
                    ),
                    const SizedBox(height: 24),
                    if (bootstrapError == null)
                      const CircularProgressIndicator()
                    else
                      FilledButton(
                        onPressed: onRetry,
                        child: const Text('重新打开'),
                      ),
                  ],
                ),
              ),
            ),
          ),
  );
}

Brightness? _lastSyncedWindowsBrightness;
int? _lastSyncedWindowsColor;

void _scheduleWindowsNativeThemeSync(ThemeData theme) {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) return;
  final brightness = theme.brightness;
  final color = theme.scaffoldBackgroundColor;
  final colorValue = color.toARGB32();
  if (_lastSyncedWindowsBrightness == brightness &&
      _lastSyncedWindowsColor == colorValue) {
    return;
  }
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(_syncWindowsNativeTheme(brightness, color));
  });
}

Future<void> _syncWindowsNativeTheme(
  Brightness brightness,
  Color backgroundColor,
) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) return;
  final colorValue = backgroundColor.toARGB32();
  if (_lastSyncedWindowsBrightness == brightness &&
      _lastSyncedWindowsColor == colorValue) {
    return;
  }
  _lastSyncedWindowsBrightness = brightness;
  _lastSyncedWindowsColor = colorValue;
  try {
    await AppDevice.channel.invokeMethod<bool>('syncWindowTheme', {
      'dark': brightness == Brightness.dark,
      'color': colorValue,
    });
  } catch (_) {}
}
