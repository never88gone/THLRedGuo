import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:THLRedLook/core/sync/icloud_payload_codec.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/core/store/follow_state.dart';
import 'package:THLRedLook/core/player/playback_preferences.dart';

/// 跨苹果生态 (iOS / macOS / tvOS) 原生 iCloud 键值同步服务
class ICloudSyncService extends ChangeNotifier with WidgetsBindingObserver {
  ICloudSyncService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('duanju/icloud');
  static final ICloudSyncService instance = ICloudSyncService();

  final MethodChannel _channel;

  static const String keyHistory = 'thl_icloud_sync_v1_history';
  static const String keyFollows = 'thl_icloud_sync_v1_follows';
  static const String keySettings = 'thl_icloud_sync_v1_settings';
  static const String keyMeta = 'thl_icloud_sync_v1_meta';
  static const String prefSyncEnabled = 'thl_icloud_sync_enabled';
  static const String prefLastSyncDate = 'thl_icloud_last_sync_date';
  static const int maxHistoryCount = 40;

  bool _initialized = false;
  bool _isSyncing = false;
  bool _syncPending = false;
  int _syncGeneration = 0;
  DateTime? _lastSyncDate;
  String _lastStatusMessage = '未开启';
  String _syncMode = 'unknown';
  bool _canPickDriveFolder = false;
  bool _driveAuthorized = false;
  String? _drivePath;
  String? _unavailableReason;
  Timer? _debounceTimer;
  LocalStore? _store;

  bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  bool get isSyncing => _isSyncing;
  DateTime? get lastSyncDate => _lastSyncDate;
  String get lastStatusMessage => _lastStatusMessage;
  String get syncMode => _syncMode;
  bool get canPickDriveFolder => _canPickDriveFolder;
  bool get driveAuthorized => _driveAuthorized;
  String? get drivePath => _drivePath;
  String? get unavailableReason => _unavailableReason;
  bool get needsDriveFolder => _syncMode == 'needs_drive_folder';

  bool isSyncEnabled(SharedPreferences prefs) =>
      prefs.getBool(prefSyncEnabled) ?? false;

  void initialize(LocalStore store) {
    if (_initialized || !isSupported) return;
    _initialized = true;
    _store = store;
    WidgetsBinding.instance.addObserver(this);

    final timestamp = store.preferences.getInt(prefLastSyncDate);
    if (timestamp != null && timestamp > 0) {
      _lastSyncDate = DateTime.fromMillisecondsSinceEpoch(timestamp);
      _lastStatusMessage = '就绪';
    } else {
      _lastStatusMessage = isSyncEnabled(store.preferences) ? '就绪' : '未开启';
    }

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onICloudChanged') {
        if ((call.arguments as Map?)?['reason'] == 2) {
          _lastStatusMessage = 'iCloud 同步空间不足，本地记录已保留';
          notifyListeners();
          return;
        }
        if (isSyncEnabled(store.preferences)) {
          debugPrint('☁️ [iCloud] 收到原生外部数据变动通知，触发云端同步合并...');
          await syncWithCloud(store);
        }
      }
    });

    if (isSyncEnabled(store.preferences)) {
      Future.delayed(const Duration(milliseconds: 800), () {
        syncWithCloud(store);
      });
    } else {
      unawaited(refreshCapabilities());
    }
  }

  void _applyCapabilities(Map<String, dynamic>? caps) {
    if (caps == null) return;
    _syncMode = caps['mode'] as String? ?? 'unknown';
    _canPickDriveFolder = caps['canPickDriveFolder'] == true;
    _driveAuthorized = caps['driveAuthorized'] == true;
    _drivePath = caps['drivePath'] as String?;
    _unavailableReason = caps['reason'] as String?;
  }

  Future<void> refreshCapabilities({bool notify = true}) async {
    if (!isSupported) return;
    try {
      final caps = await _channel.invokeMapMethod<String, dynamic>(
        'getCapabilities',
      );
      _applyCapabilities(caps);
      if (notify) notifyListeners();
    } catch (_) {
      // 忽略不支持诊断查询的旧通道或测试桩
    }
  }

  Future<bool> pickDriveFolder(LocalStore store) async {
    if (!isSupported) return false;
    try {
      final caps = await _channel.invokeMapMethod<String, dynamic>(
        'pickICloudDriveFolder',
      );
      if (caps == null) return false;
      _applyCapabilities(caps);
      if (!isSyncEnabled(store.preferences)) {
        await store.preferences.setBool(prefSyncEnabled, true);
      }
      _lastStatusMessage = '已授权同步目录，正在同步...';
      notifyListeners();
      await syncWithCloud(store);
      return true;
    } catch (e) {
      debugPrint('选择 iCloud 云盘同步目录失败: $e');
      _lastStatusMessage = '选择 iCloud 云盘目录失败，请重试';
      notifyListeners();
      return false;
    }
  }

  Future<void> clearDriveFolder(LocalStore store) async {
    if (!isSupported) return;
    try {
      final caps = await _channel.invokeMapMethod<String, dynamic>(
        'clearICloudDriveFolder',
      );
      _applyCapabilities(caps);
      notifyListeners();
      if (isSyncEnabled(store.preferences)) {
        await syncWithCloud(store);
      }
    } catch (e) {
      debugPrint('清除 iCloud 云盘同步目录失败: $e');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final store = _store;
    if (state == AppLifecycleState.resumed && store != null) {
      unawaited(syncWithCloud(store));
    }
  }

  Future<void> setSyncEnabled(bool enabled, LocalStore store) async {
    _syncGeneration++;
    _debounceTimer?.cancel();
    _syncPending = false;
    await store.preferences.setBool(prefSyncEnabled, enabled);
    _lastStatusMessage = enabled ? '正在同步...' : '已停用';
    notifyListeners();
    if (enabled) {
      await refreshCapabilities(notify: false);
      if (_syncMode == 'needs_drive_folder') {
        final picked = await pickDriveFolder(store);
        if (!picked) {
          _lastStatusMessage = '同步失败：请先授权 iCloud 云盘同步目录';
          notifyListeners();
        }
        return;
      }
      await syncWithCloud(store);
    }
  }

  /// 执行双向数据同步：拉取云端、合并冲突并回写最新数据
  Future<void> syncWithCloud(LocalStore store) async {
    if (!isSupported || !isSyncEnabled(store.preferences)) return;
    if (_isSyncing) {
      _syncPending = true;
      return;
    }
    final generation = _syncGeneration;
    final profile = store.profile.id;
    bool current() =>
        generation == _syncGeneration &&
        isSyncEnabled(store.preferences) &&
        store.profile.id == profile &&
        !store.locked;
    if (!current()) return;
    _debounceTimer?.cancel();

    _isSyncing = true;
    _lastStatusMessage = '正在同步...';
    notifyListeners();

    try {
      await refreshCapabilities(notify: false);
      if (_syncMode == 'needs_drive_folder') {
        _lastStatusMessage = '同步失败：请先授权 iCloud 云盘同步目录';
        return;
      }
      final available = await _channel.invokeMethod<bool>('synchronize');
      if (available != true) {
        final reason = _unavailableReason;
        throw StateError(
          reason != null && reason.isNotEmpty ? reason : 'iCloud 暂不可用',
        );
      }

      // 1. 获取远端观看记录 (History)
      final historyRaw = await _channel.invokeMethod<String>('getString', {
        'key': keyHistory,
      });
      final decodedHistoryResult = ICloudPayloadCodec.decodeHistory(
        historyRaw,
        maxHistoryCount,
      );
      final remoteHistory = decodedHistoryResult.history;
      final historySkipped = decodedHistoryResult.skipped;

      // 2. 获取远端追剧信息 (Follows)
      final followsRaw = await _channel.invokeMethod<String>('getString', {
        'key': keyFollows,
      });
      final Map<String, FollowState> remoteFollows = {};
      final List<Drama> remoteDramas = [];
      final Map<String, int> remoteDeletedFollows = {};
      final Map<String, int> remoteDeletedHistory = {};
      final dramasSkipped = ICloudPayloadCodec.decodeFollows(
        followsRaw,
        outFollows: remoteFollows,
        outDramas: remoteDramas,
        outDeletedFollows: remoteDeletedFollows,
        outDeletedHistory: remoteDeletedHistory,
      );

      // 3. 获取远端配置项 (Settings)
      final settingsRaw = await _channel.invokeMethod<String>('getString', {
        'key': keySettings,
      });
      String? remoteSource;
      bool? remoteDanmaku;
      int remoteSettingsUpdatedAtMs = 0;
      final Map<String, dynamic> remoteSettings = {};
      if (settingsRaw != null && settingsRaw.isNotEmpty) {
        try {
          final sMap = jsonDecode(settingsRaw) as Map<String, dynamic>;
          remoteSettings.addAll(sMap);
          remoteSource = sMap['source'] as String?;
          remoteDanmaku = sMap['danmaku'] as bool?;
          final updatedRaw = sMap['updatedAt'];
          if (updatedRaw is String && updatedRaw.isNotEmpty) {
            remoteSettingsUpdatedAtMs =
                DateTime.tryParse(updatedRaw)?.toUtc().millisecondsSinceEpoch ??
                0;
          } else if (updatedRaw is num) {
            remoteSettingsUpdatedAtMs = updatedRaw.toInt();
          }
        } catch (e) {
          rethrow;
        }
      }

      // 4. 双向合并逻辑
      if (!current()) return;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      const ttlMs = 30 * 24 * 3600 * 1000;
      final cutoffMs = nowMs - ttlMs;

      // 4.1 合并删除墓碑 (Tombstones)
      final Map<String, int> mergedDeletedFollows = {};
      void addFollowTombstone(String id, int ts) {
        if (ts > cutoffMs) {
          final old = mergedDeletedFollows[id];
          if (old == null || ts > old) mergedDeletedFollows[id] = ts;
        }
      }

      store.deletedFollows.forEach(addFollowTombstone);
      remoteDeletedFollows.forEach(addFollowTombstone);

      final Map<String, int> mergedDeletedHistory = {};
      void addHistoryTombstone(String id, int ts) {
        if (ts > cutoffMs) {
          final old = mergedDeletedHistory[id];
          if (old == null || ts > old) mergedDeletedHistory[id] = ts;
        }
      }

      store.deletedHistory.forEach(addHistoryTombstone);
      remoteDeletedHistory.forEach(addHistoryTombstone);

      // 4.2 合并观看记录：同一剧集保留 updatedAt 较新者，并过滤删除墓碑
      final Map<String, WatchEntry> mergedHistory = {};
      for (final local in store.history) {
        final delTs = mergedDeletedHistory[local.drama.id];
        if (delTs != null) {
          if (local.updatedAt.millisecondsSinceEpoch <= delTs) {
            continue;
          } else {
            mergedDeletedHistory.remove(local.drama.id);
          }
        }
        mergedHistory[local.drama.id] = local;
      }
      for (final remote in remoteHistory) {
        final id = remote.drama.id;
        final delTs = mergedDeletedHistory[id];
        if (delTs != null) {
          if (remote.updatedAt.millisecondsSinceEpoch <= delTs) {
            continue;
          } else {
            mergedDeletedHistory.remove(id);
          }
        }
        final local = mergedHistory[id];
        if (local == null || remote.updatedAt.isAfter(local.updatedAt)) {
          mergedHistory[id] = remote;
        }
      }
      final sortedHistory = mergedHistory.values.toList()
        ..sort((a, b) {
          final order = b.updatedAt.compareTo(a.updatedAt);
          return order != 0 ? order : a.drama.id.compareTo(b.drama.id);
        });

      // 4.3 合并追剧列表：过滤已删除剧集
      final Map<String, Drama> mergedFavorites = {};
      for (final local in store.favorites) {
        if (mergedDeletedFollows.containsKey(local.id)) {
          continue;
        }
        mergedFavorites[local.id] = local;
      }
      for (final remote in remoteDramas) {
        if (mergedDeletedFollows.containsKey(remote.id)) {
          continue;
        }
        mergedFavorites[remote.id] = remote;
      }

      final Map<String, FollowState> mergedStates = {};
      for (final id in mergedFavorites.keys) {
        final localState = store.following(id);
        final remoteState = remoteFollows[id];
        if (localState != null && remoteState != null) {
          // 以较高级别的状态为准
          mergedStates[id] = localState.status.index >= remoteState.status.index
              ? localState
              : remoteState;
        } else {
          mergedStates[id] =
              localState ??
              remoteState ??
              FollowState.initial(mergedFavorites[id]!, store.localWatched(id));
        }
      }

      // 4.4 合并设置项（本地未同步变更优先，否则采用较新时间戳）
      final String? sourceToApply =
          !store.hasPendingSourceSync &&
              remoteSource != null &&
              remoteSource.isNotEmpty &&
              remoteSettingsUpdatedAtMs > store.sourceUpdatedAtMs &&
              remoteSource != store.source
          ? remoteSource
          : null;

      PlaybackPreferences? updatedPlayback;
      if (!store.hasPendingPlaybackSync &&
          remoteDanmaku != null &&
          remoteDanmaku != store.playbackPreferences.danmaku &&
          remoteSettingsUpdatedAtMs > store.playbackUpdatedAtMs) {
        updatedPlayback = store.playbackPreferences.copyWith(
          danmaku: remoteDanmaku,
        );
      }

      // 5. 应用合并结果到本地 LocalStore
      await store.applySyncedICloudData(
        history: sortedHistory,
        favorites: mergedFavorites,
        followStates: mergedStates,
        deletedFollows: mergedDeletedFollows,
        deletedHistory: mergedDeletedHistory,
        source: sourceToApply,
        playback: updatedPlayback,
        sourceUpdatedAtMs:
            sourceToApply != null ? remoteSettingsUpdatedAtMs : null,
        playbackUpdatedAtMs:
            updatedPlayback != null ? remoteSettingsUpdatedAtMs : null,
      );
      if (!current()) return;

      final syncedSourceAtMs = store.sourceUpdatedAtMs;
      final syncedPlaybackAtMs = store.playbackUpdatedAtMs;

      // 6. 回写云端（确保云端也是最新的合并结果）
      var wrote = false;
      String historyContent(Iterable<WatchEntry> entries) {
        final ordered = entries.toList()
          ..sort((a, b) => a.drama.id.compareTo(b.drama.id));
        return jsonEncode(ordered.map((e) => e.toJson()).toList());
      }

      Future<void> write(String key, Object value) async {
        if (!current()) return;
        await _channel.invokeMethod('setString', {
          'key': key,
          'value': jsonEncode(value),
        });
        wrote = true;
      }

      if (!historySkipped &&
          historyContent(remoteHistory) !=
              historyContent(sortedHistory.take(maxHistoryCount))) {
        await write(
          keyHistory,
          sortedHistory.take(maxHistoryCount).map((e) => e.toJson()).toList(),
        );
      }

      final followsPayload = <String, dynamic>{
        'follows': {
          for (final e in mergedStates.entries) e.key: e.value.status.name,
        },
        'dramas': mergedFavorites.values.map((d) => d.toJson()).toList(),
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      };
      if (mergedDeletedFollows.isNotEmpty) {
        followsPayload['deleted'] = mergedDeletedFollows;
        followsPayload['deletedFollows'] = mergedDeletedFollows;
      }
      if (mergedDeletedHistory.isNotEmpty) {
        followsPayload['deletedHistory'] = mergedDeletedHistory;
      }

      String followsContent(
        Map<String, FollowState> states,
        Iterable<Drama> dramas, [
        Map<String, int>? delFollows,
        Map<String, int>? delHistory,
      ]) {
        final ordered = dramas.toList()..sort((a, b) => a.id.compareTo(b.id));
        final keys = states.keys.toList()..sort();
        final map = <String, dynamic>{
          'follows': {for (final key in keys) key: states[key]!.status.name},
          'dramas': ordered.map((d) => d.toJson()).toList(),
        };
        if (delFollows != null && delFollows.isNotEmpty) {
          final delFKeys = delFollows.keys.toList()..sort();
          map['deletedFollows'] = {for (final k in delFKeys) k: delFollows[k]};
        }
        if (delHistory != null && delHistory.isNotEmpty) {
          final delHKeys = delHistory.keys.toList()..sort();
          map['deletedHistory'] = {for (final k in delHKeys) k: delHistory[k]};
        }
        return jsonEncode(map);
      }

      if (!dramasSkipped &&
          followsContent(
                remoteFollows,
                remoteDramas,
                remoteDeletedFollows,
                remoteDeletedHistory,
              ) !=
              followsContent(
                mergedStates,
                mergedFavorites.values,
                mergedDeletedFollows,
                mergedDeletedHistory,
              )) {
        await write(keyFollows, followsPayload);
      }

      final latestLocalSettingsMs =
          syncedSourceAtMs > syncedPlaybackAtMs
              ? syncedSourceAtMs
              : syncedPlaybackAtMs;
      final settingsTimestampMs =
          nowMs > latestLocalSettingsMs ? nowMs : latestLocalSettingsMs;
      final settingsPayload = {
        ...remoteSettings,
        'source': store.source,
        'danmaku': store.playbackPreferences.danmaku,
        'updatedAt': DateTime.fromMillisecondsSinceEpoch(
          settingsTimestampMs,
          isUtc: true,
        ).toIso8601String(),
      };
      if (settingsPayload.entries.any(
        (e) => e.key != 'updatedAt' && remoteSettings[e.key] != e.value,
      )) {
        await write(keySettings, settingsPayload);
      }

      final metaPayload = {
        'device': defaultTargetPlatform == TargetPlatform.iOS ? 'iOS' : 'macOS',
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      };
      if (wrote) {
        await write(keyMeta, metaPayload);
        if (!current()) return;
        if (await _channel.invokeMethod<bool>('synchronize') != true) {
          throw StateError('iCloud 上传失败');
        }
      }
      if (!current()) return;
      await store.markICloudSettingsSynced(
        syncedSourceAtMs: syncedSourceAtMs,
        syncedPlaybackAtMs: syncedPlaybackAtMs,
      );

      _lastSyncDate = DateTime.now();
      await store.preferences.setInt(
        prefLastSyncDate,
        _lastSyncDate!.millisecondsSinceEpoch,
      );
      final syncedHistoryCount = sortedHistory.length > maxHistoryCount
          ? maxHistoryCount
          : sortedHistory.length;
      _lastStatusMessage = historySkipped || dramasSkipped
          ? '部分记录格式不兼容，已保留云端原文'
          : '已合并 ($syncedHistoryCount条历史记录, ${mergedFavorites.length}部追剧)，等待 iCloud 分发';
    } catch (e) {
      debugPrint('iCloud 同步失败: $e');
      if (current()) {
        final reason = _unavailableReason;
        _lastStatusMessage = reason != null && reason.isNotEmpty
            ? 'iCloud 同步失败：$reason'
            : 'iCloud 同步失败，本地记录已保留，请重试';
      }
    } finally {
      _isSyncing = false;
      notifyListeners();
      if (_syncPending) {
        _syncPending = false;
        unawaited(syncWithCloud(store));
      }
    }
  }

  /// 本地数据变动时防抖上传
  void scheduleUpload(LocalStore store) {
    if (!isSupported || !isSyncEnabled(store.preferences)) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(seconds: 2), () {
      syncWithCloud(store);
    });
  }

  @override
  void dispose() {
    _syncGeneration++;
    _debounceTimer?.cancel();
    _channel.setMethodCallHandler(null);
    WidgetsBinding.instance.removeObserver(this);
    _store = null;
    super.dispose();
  }
}
