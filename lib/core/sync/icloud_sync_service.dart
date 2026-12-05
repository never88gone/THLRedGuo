import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:THLRedLook/core/sync/cloud_sync_merger.dart';
import 'package:THLRedLook/core/sync/icloud_payload_codec.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/core/store/follow_state.dart';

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
    SyncCoordinator.instance.registerTrigger(
      SyncChannelKind.icloud,
      () => scheduleUpload(store, fromPeerChannel: true),
    );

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
      final beforeLocalDigest = CloudSyncMerger.canonicalDigest(
        history: store.history.take(maxHistoryCount).toList(),
        favorites: {for (final d in store.favorites) d.id: d},
        followStates: {
          for (final d in store.favorites)
            if (store.following(d.id) != null) d.id: store.following(d.id)!,
        },
        deletedFollows: store.deletedFollows,
        deletedHistory: store.deletedHistory,
        source: store.source,
        danmaku: store.playbackPreferences.danmaku,
      );
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final mergeResult = CloudSyncMerger.merge(
        localHistory: store.history,
        localFavorites: store.favorites,
        localFollowing: store.following,
        localWatched: store.localWatched,
        localDeletedFollows: store.deletedFollows,
        localDeletedHistory: store.deletedHistory,
        localSource: store.source,
        localPlayback: store.playbackPreferences,
        hasPendingSourceSync: store.hasPendingSourceSync,
        sourceUpdatedAtMs: store.sourceUpdatedAtMs,
        hasPendingPlaybackSync: store.hasPendingPlaybackSync,
        playbackUpdatedAtMs: store.playbackUpdatedAtMs,
        allowsSource: store.allowsSource,
        remote: CloudSyncRemoteState(
          history: remoteHistory,
          follows: remoteFollows,
          dramas: remoteDramas,
          deletedFollows: remoteDeletedFollows,
          deletedHistory: remoteDeletedHistory,
          source: remoteSource,
          danmaku: remoteDanmaku,
          settingsUpdatedAtMs: remoteSettingsUpdatedAtMs,
          extraSettings: remoteSettings,
          historySkipped: historySkipped,
          dramasSkipped: dramasSkipped,
        ),
        nowMs: nowMs,
      );
      final sortedHistory = mergeResult.history;
      final mergedFavorites = mergeResult.favorites;
      final mergedStates = mergeResult.followStates;
      final mergedDeletedFollows = mergeResult.deletedFollows;
      final mergedDeletedHistory = mergeResult.deletedHistory;
      final sourceToApply = mergeResult.sourceToApply;
      final updatedPlayback = mergeResult.playbackToApply;

      // 5. 应用合并结果到本地 LocalStore
      await store.applySyncedCloudData(
        history: sortedHistory,
        favorites: mergedFavorites,
        followStates: mergedStates,
        deletedFollows: mergedDeletedFollows,
        deletedHistory: mergedDeletedHistory,
        source: sourceToApply,
        playback: updatedPlayback,
        sourceUpdatedAtMs:
            sourceToApply != null ? mergeResult.sourceUpdatedAtMs : null,
        playbackUpdatedAtMs:
            updatedPlayback != null ? mergeResult.playbackUpdatedAtMs : null,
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

      final afterLocalDigest = CloudSyncMerger.canonicalDigest(
        history: store.history.take(maxHistoryCount).toList(),
        favorites: {for (final d in store.favorites) d.id: d},
        followStates: {
          for (final d in store.favorites)
            if (store.following(d.id) != null) d.id: store.following(d.id)!,
        },
        deletedFollows: store.deletedFollows,
        deletedHistory: store.deletedHistory,
        source: store.source,
        danmaku: store.playbackPreferences.danmaku,
      );
      if (afterLocalDigest != beforeLocalDigest ||
          mergeResult.conflictDetails.isNotEmpty) {
        SyncCoordinator.instance.notifyChannelAppliedChange(
          origin: SyncChannelKind.icloud,
          digest: afterLocalDigest,
          conflictDetails: mergeResult.conflictDetails,
        );
      }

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
  void scheduleUpload(LocalStore store, {bool fromPeerChannel = false}) {
    if (!isSupported || !isSyncEnabled(store.preferences)) return;
    if (fromPeerChannel && SyncCoordinator.instance.isCrossSyncPaused) return;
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
    SyncCoordinator.instance.unregisterTrigger(SyncChannelKind.icloud);
    _store = null;
    super.dispose();
  }
}
