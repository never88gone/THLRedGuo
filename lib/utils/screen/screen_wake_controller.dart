import 'package:flutter/foundation.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// 屏幕常亮与防息屏/锁屏控制器
/// 用于在离线下载、短剧播放或长效运行过程中保持屏幕常亮，防止系统休眠。
class ScreenWakeController extends ChangeNotifier {
  ScreenWakeController._();

  static final ScreenWakeController instance = ScreenWakeController._();

  bool _globalKeepScreenOn = false;
  final Set<Object> _playbackHolders = {};
  bool _isWakeLocked = false;
  bool get isWakeLocked => _isWakeLocked;

  bool get _shouldKeepAwake => _globalKeepScreenOn || _playbackHolders.isNotEmpty;

  Future<void> _applyWakeLock(bool active) async {
    try {
      if (active) {
        await WakelockPlus.enable();
        _isWakeLocked = true;
      } else {
        await WakelockPlus.disable();
        _isWakeLocked = false;
      }
      notifyListeners();
    } catch (_) {
      _isWakeLocked = active;
      notifyListeners();
    }
  }

  /// 根据配置同步屏幕锁状态
  Future<void> sync(bool keepScreenOn) async {
    _globalKeepScreenOn = keepScreenOn;
    await _applyWakeLock(_shouldKeepAwake);
  }

  void setPlaybackAwakeSync(Object holder, bool active) {
    if (active) {
      _playbackHolders.add(holder);
    } else {
      _playbackHolders.remove(holder);
    }
    _isWakeLocked = _shouldKeepAwake;
  }

  Future<void> setPlaybackAwake(Object holder, bool active) async {
    final changed = active
        ? _playbackHolders.add(holder)
        : _playbackHolders.remove(holder);
    final desired = _shouldKeepAwake;
    if (!changed && desired == _isWakeLocked) return;
    await _applyWakeLock(desired);
  }

  /// 当应用切回前台时，恢复屏幕常亮状态
  Future<void> handleAppResume(bool keepScreenOn) async {
    _globalKeepScreenOn = keepScreenOn;
    if (_shouldKeepAwake) {
      await _applyWakeLock(true);
    }
  }
}
