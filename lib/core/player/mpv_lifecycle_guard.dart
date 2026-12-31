import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

import 'package:THLRedLook/utils/screen/app_layout.dart';

abstract final class MpvLifecycleGuard {
  static final Set<Player> _tracked = <Player>{};
  static final Map<Player, int> _handles = <Player, int>{};
  static final Set<Player> _disposing = <Player>{};

  @visibleForTesting
  static int get trackedCount => _tracked.length;

  static String? resolveWindowsLibraryPath() {
    if (kIsWeb || !Platform.isWindows) return null;
    try {
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      final shim = File('$exeDir\\media_kit_libs_windows_video_plugin.dll');
      if (shim.existsSync()) {
        return shim.path;
      }
    } catch (_) {}
    return null;
  }

  static void ensureMediaKitInitialized() {
    MediaKit.ensureInitialized(libmpv: resolveWindowsLibraryPath());
  }

  static Player createPlayer({
    PlayerConfiguration configuration = const PlayerConfiguration(),
  }) {
    final player = Player(configuration: configuration);
    track(player);
    return player;
  }

  static void track(Player player) {
    if (_disposing.contains(player) || !_tracked.add(player)) {
      return;
    }
    if (!kIsWeb && Platform.isIOS) {
      unawaited(_registerIosHandle(player));
    }
  }

  static Future<void> _registerIosHandle(Player player) async {
    try {
      final handle = await player.handle;
      if (handle <= 0) return;
      if (!_tracked.contains(player) || _disposing.contains(player)) {
        await _invokeDevice('unregisterMpvHandle', handle);
        return;
      }
      _handles[player] = handle;
      await _invokeDevice('registerMpvHandle', handle);
    } catch (_) {}
  }

  static Future<void> untrack(Player player) async {
    _tracked.remove(player);
    _disposing.add(player);
    final handle = _handles.remove(player);
    if (!kIsWeb && Platform.isIOS) {
      var target = handle;
      if (target == null || target <= 0) {
        try {
          target = await player.handle.timeout(
            const Duration(milliseconds: 120),
            onTimeout: () => 0,
          );
        } catch (_) {
          target = 0;
        }
      }
      if (target > 0) {
        await _invokeDevice('unregisterMpvHandle', target);
      }
    }
  }

  static Future<void> disposePlayer(Player? player) async {
    if (player == null) return;
    await untrack(player);
    try {
      await player.dispose();
    } catch (_) {
    } finally {
      _disposing.remove(player);
    }
  }

  static Future<void> pauseAll() async {
    for (final player in _tracked.toList()) {
      try {
        if (player.state.playing) {
          await player.pause();
        }
      } catch (_) {}
    }
  }

  static Future<void> disposeAll() async {
    final snapshot = _tracked.toList();
    for (final player in snapshot) {
      await disposePlayer(player);
    }
  }

  static Future<void> _invokeDevice(String method, int handle) async {
    try {
      await AppDevice.channel.invokeMethod<dynamic>(method, {
        'handle': handle,
      });
    } catch (_) {}
  }
}
