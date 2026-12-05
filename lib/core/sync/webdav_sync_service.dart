import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:THLRedLook/core/store/follow_state.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/core/sync/cloud_sync_merger.dart';
import 'package:THLRedLook/core/sync/webdav_client.dart';
import 'package:THLRedLook/core/sync/webdav_payload_codec.dart';
import 'package:THLRedLook/models/catalog/models.dart';

enum WebDavSyncMode { merge, uploadOverwrite, downloadOverwrite }

class WebDavSyncService extends ChangeNotifier with WidgetsBindingObserver {
  WebDavSyncService({
    WebDavClient? client,
    FlutterSecureStorage? storage,
  }) : _client = client ?? WebDavClient(),
       _storage =
           storage ??
           const FlutterSecureStorage(
             iOptions: IOSOptions(
               accessibility: KeychainAccessibility.first_unlock_this_device,
             ),
             mOptions: MacOsOptions(
               accessibility: KeychainAccessibility.first_unlock_this_device,
               usesDataProtectionKeychain: false,
             ),
           );

  static final WebDavSyncService instance = WebDavSyncService();

  static const String prefSyncEnabled = 'thl_webdav_sync_enabled';
  static const String prefServerUrl = 'thl_webdav_server_url';
  static const String prefUsername = 'thl_webdav_username';
  static const String prefRemoteFolder = 'thl_webdav_remote_folder';
  static const String prefFileName = 'thl_webdav_file_name';
  static const String prefEncryptionEnabled = 'thl_webdav_encryption_enabled';
  static const String prefLastSyncDate = 'thl_webdav_last_sync_date';
  static const String _secKeyPassword = 'thl.webdav.password';
  static const String _secKeyEncryptionPassword = 'thl.webdav.encryption_pass';

  final WebDavClient _client;
  final FlutterSecureStorage _storage;

  bool _initialized = false;
  bool _isSyncing = false;
  bool _syncPending = false;
  int _syncGeneration = 0;
  DateTime? _lastSyncDate;
  String _lastStatusMessage = '未开启';
  Timer? _debounceTimer;
  LocalStore? _store;
  String? _cachedPassword;
  String? _cachedEncryptionPassword;

  bool get isSyncing => _isSyncing;
  DateTime? get lastSyncDate => _lastSyncDate;
  String get lastStatusMessage => _lastStatusMessage;
  SyncConflictNotice? get activeConflict => SyncCoordinator.instance.activeConflict;

  bool isSyncEnabled(SharedPreferences prefs) =>
      prefs.getBool(prefSyncEnabled) ?? false;

  String serverUrl(SharedPreferences prefs) =>
      prefs.getString(prefServerUrl) ?? '';

  String username(SharedPreferences prefs) =>
      prefs.getString(prefUsername) ?? '';

  String remoteFolder(SharedPreferences prefs) =>
      prefs.getString(prefRemoteFolder) ?? '/THLRedGuo';

  String fileName(SharedPreferences prefs) =>
      prefs.getString(prefFileName) ?? 'sync_v1.json';

  bool isEncryptionEnabled(SharedPreferences prefs) =>
      prefs.getBool(prefEncryptionEnabled) ?? false;

  Future<WebDavConfig> loadConfig(SharedPreferences prefs) async {
    String? pass = _cachedPassword;
    String? encPass = _cachedEncryptionPassword;
    try {
      pass ??= await _storage.read(key: _secKeyPassword) ?? '';
      encPass ??= await _storage.read(key: _secKeyEncryptionPassword) ?? '';
      _cachedPassword = pass;
      _cachedEncryptionPassword = encPass;
    } catch (_) {
      pass ??= '';
      encPass ??= '';
    }
    return WebDavConfig(
      serverUrl: serverUrl(prefs),
      username: username(prefs),
      password: pass,
      remoteFolder: remoteFolder(prefs),
      fileName: fileName(prefs),
      encryptionPassword: isEncryptionEnabled(prefs) ? encPass : '',
    );
  }

  Future<void> saveConfig(
    SharedPreferences prefs, {
    required String serverUrl,
    required String username,
    required String password,
    required String remoteFolder,
    required String fileName,
    required bool encryptionEnabled,
    required String encryptionPassword,
  }) async {
    final normalizedUrl = WebDavClient.validateAndNormalizeBaseUrl(serverUrl);
    WebDavClient.normalizeFolderSegments(remoteFolder);
    final normalizedFile = WebDavClient.validateFileName(fileName);
    if (username.trim().isEmpty || password.isEmpty) {
      throw const WebDavSyncFailure('请输入 WebDAV 用户名和密码 / 应用密码');
    }
    if (encryptionEnabled && encryptionPassword.trim().isEmpty) {
      throw const WebDavSyncFailure('已开启端到端加密，请输入加密口令');
    }
    await prefs.setString(prefServerUrl, normalizedUrl);
    await prefs.setString(prefUsername, username.trim());
    await prefs.setString(
      prefRemoteFolder,
      remoteFolder.trim().isEmpty ? '/THLRedGuo' : remoteFolder.trim(),
    );
    await prefs.setString(prefFileName, normalizedFile);
    await prefs.setBool(prefEncryptionEnabled, encryptionEnabled);
    _cachedPassword = password;
    _cachedEncryptionPassword = encryptionPassword.trim();
    await _storage.write(key: _secKeyPassword, value: password);
    if (encryptionPassword.trim().isEmpty) {
      await _storage.delete(key: _secKeyEncryptionPassword);
    } else {
      await _storage.write(
        key: _secKeyEncryptionPassword,
        value: encryptionPassword.trim(),
      );
    }
    notifyListeners();
  }

  Future<void> testConnection(WebDavConfig config) => _client.testConnection(config);

  void initialize(LocalStore store) {
    if (_initialized) return;
    _initialized = true;
    _store = store;
    WidgetsBinding.instance.addObserver(this);
    SyncCoordinator.instance.registerTrigger(
      SyncChannelKind.webdav,
      () => scheduleUpload(store, fromPeerChannel: true),
    );
    final timestamp = store.preferences.getInt(prefLastSyncDate);
    if (timestamp != null && timestamp > 0) {
      _lastSyncDate = DateTime.fromMillisecondsSinceEpoch(timestamp);
      _lastStatusMessage = '就绪';
    } else {
      _lastStatusMessage = isSyncEnabled(store.preferences) ? '就绪' : '未开启';
    }
    if (isSyncEnabled(store.preferences)) {
      Future.delayed(const Duration(milliseconds: 1100), () {
        if (_store != null && isSyncEnabled(_store!.preferences)) {
          unawaited(syncWithCloud(_store!));
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final store = _store;
    if (state == AppLifecycleState.resumed &&
        store != null &&
        isSyncEnabled(store.preferences)) {
      unawaited(syncWithCloud(store));
    }
  }

  Future<void> setSyncEnabled(bool enabled, LocalStore store) async {
    _syncGeneration++;
    _debounceTimer?.cancel();
    _syncPending = false;
    await store.preferences.setBool(prefSyncEnabled, enabled);
    if (!enabled) {
      _lastStatusMessage = '已停用';
      notifyListeners();
      return;
    }
    final config = await loadConfig(store.preferences);
    if (!config.isComplete) {
      await store.preferences.setBool(prefSyncEnabled, false);
      _lastStatusMessage = '请先配置并保存 WebDAV 服务器信息';
      notifyListeners();
      throw const WebDavSyncFailure('请先填写完整的 WebDAV 服务器地址、用户名和密码');
    }
    _lastStatusMessage = '正在同步...';
    notifyListeners();
    await syncWithCloud(store);
  }

  void scheduleUpload(LocalStore store, {bool fromPeerChannel = false}) {
    if (!isSyncEnabled(store.preferences)) return;
    if (fromPeerChannel && SyncCoordinator.instance.isCrossSyncPaused) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(seconds: 2), () {
      unawaited(syncWithCloud(store));
    });
  }

  Future<void> syncWithCloud(
    LocalStore store, {
    WebDavSyncMode mode = WebDavSyncMode.merge,
  }) async {
    if (mode == WebDavSyncMode.merge && !isSyncEnabled(store.preferences)) {
      return;
    }
    if (_isSyncing) {
      if (mode == WebDavSyncMode.merge) {
        _syncPending = true;
      }
      return;
    }
    final generation = _syncGeneration;
    final profile = store.profile.id;
    bool current() =>
        generation == _syncGeneration &&
        store.profile.id == profile &&
        !store.locked;
    if (!current()) return;

    _debounceTimer?.cancel();
    _isSyncing = true;
    _lastStatusMessage = mode == WebDavSyncMode.uploadOverwrite
        ? '正在上传覆盖云端...'
        : mode == WebDavSyncMode.downloadOverwrite
        ? '正在拉取云端覆盖本地...'
        : '正在同步...';
    notifyListeners();

    try {
      final config = await loadConfig(store.preferences);
      if (!config.isComplete) {
        throw const WebDavSyncFailure('WebDAV 连接参数不完整', 'CONFIG_INCOMPLETE');
      }
      final passphrase = config.encryptionPassword;

      if (mode == WebDavSyncMode.uploadOverwrite) {
        await _client.ensureDirectory(config);
        final payload = await _encodeFromStore(
          store,
          passphrase: passphrase,
          settingsUpdatedAtMs: DateTime.now().millisecondsSinceEpoch,
        );
        await _client.putFile(config, payload);
        await store.markICloudSettingsSynced(
          syncedSourceAtMs: store.sourceUpdatedAtMs,
          syncedPlaybackAtMs: store.playbackUpdatedAtMs,
        );
        SyncCoordinator.instance.clearConflict();
        await _recordSyncSuccess(
          store,
          '已以当前设备覆盖 WebDAV 云端 (${store.history.length}条历史, ${store.favorites.length}部追剧)',
        );
        return;
      }

      if (mode == WebDavSyncMode.downloadOverwrite) {
        final snapshot = await _client.getFile(config);
        if (!snapshot.exists) {
          throw const WebDavSyncFailure('WebDAV 云端尚未保存同步文件', 'NOT_FOUND');
        }
        final decoded = await WebDavPayloadCodec.decodePayload(
          snapshot.content,
          passphrase: passphrase,
        );
        final r = decoded.state;
        final mergedFavorites = <String, Drama>{
          for (final d in r.dramas) d.id: d,
        };
        final mergedStates = <String, FollowState>{
          for (final id in mergedFavorites.keys)
            id:
                r.follows[id] ??
                FollowState.initial(
                  mergedFavorites[id]!,
                  r.history.where((e) => e.drama.id == id).firstOrNull,
                ),
        };
        await store.applySyncedCloudData(
          history: r.history,
          favorites: mergedFavorites,
          followStates: mergedStates,
          deletedFollows: r.deletedFollows,
          deletedHistory: r.deletedHistory,
          source: r.source,
          playback: r.danmaku != null
              ? store.playbackPreferences.copyWith(danmaku: r.danmaku)
              : null,
          sourceUpdatedAtMs: r.source != null ? r.settingsUpdatedAtMs : null,
          playbackUpdatedAtMs:
              r.danmaku != null ? r.settingsUpdatedAtMs : null,
        );
        SyncCoordinator.instance.clearConflict();
        await _recordSyncSuccess(
          store,
          '已从 WebDAV 云端恢复覆盖本地 (${r.history.length}条历史, ${mergedFavorites.length}部追剧)',
        );
        return;
      }

      // 默认双向增量合并（若遇并发 412 冲突重拉合并 1 次）
      await _performBidirectionalMerge(store, config, current, retriesLeft: 1);
    } catch (e) {
      if (current()) {
        _lastStatusMessage = 'WebDAV 同步失败：$e';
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

  Future<void> _performBidirectionalMerge(
    LocalStore store,
    WebDavConfig config,
    bool Function() current, {
    required int retriesLeft,
  }) async {
    final beforeLocalDigest = _digestOfStore(store);
    final snapshot = await _client.getFile(config);
    if (!current()) return;

    if (!snapshot.exists) {
      await _client.ensureDirectory(config);
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final latestSettingsMs = [
        store.sourceUpdatedAtMs,
        store.playbackUpdatedAtMs,
        nowMs,
      ].reduce((a, b) => a > b ? a : b);
      final content = await _encodeFromStore(
        store,
        passphrase: config.encryptionPassword,
        settingsUpdatedAtMs: latestSettingsMs,
      );
      await _client.putFile(config, content);
      await store.markICloudSettingsSynced(
        syncedSourceAtMs: store.sourceUpdatedAtMs,
        syncedPlaybackAtMs: store.playbackUpdatedAtMs,
      );
      await _recordSyncSuccess(
        store,
        '已在 WebDAV 创建初始同步备份 (${store.history.length}条历史, ${store.favorites.length}部追剧)',
      );
      return;
    }

    final decoded = await WebDavPayloadCodec.decodePayload(
      snapshot.content,
      passphrase: config.encryptionPassword,
    );
    if (!current()) return;

    final remote = decoded.state;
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
      remote: remote,
      nowMs: nowMs,
    );

    await store.applySyncedCloudData(
      history: mergeResult.history,
      favorites: mergeResult.favorites,
      followStates: mergeResult.followStates,
      deletedFollows: mergeResult.deletedFollows,
      deletedHistory: mergeResult.deletedHistory,
      source: mergeResult.sourceToApply,
      playback: mergeResult.playbackToApply,
      sourceUpdatedAtMs:
          mergeResult.sourceToApply != null ? mergeResult.sourceUpdatedAtMs : null,
      playbackUpdatedAtMs: mergeResult.playbackToApply != null
          ? mergeResult.playbackUpdatedAtMs
          : null,
    );
    if (!current()) return;

    final remoteDigest = CloudSyncMerger.canonicalDigest(
      history: remote.history,
      favorites: {for (final d in remote.dramas) d.id: d},
      followStates: remote.follows,
      deletedFollows: remote.deletedFollows,
      deletedHistory: remote.deletedHistory,
      source: remote.source ?? store.source,
      danmaku: remote.danmaku ?? store.playbackPreferences.danmaku,
    );
    final mergedDigest = CloudSyncMerger.canonicalDigest(
      history: mergeResult.history.take(WebDavPayloadCodec.maxHistoryCount).toList(),
      favorites: mergeResult.favorites,
      followStates: mergeResult.followStates,
      deletedFollows: mergeResult.deletedFollows,
      deletedHistory: mergeResult.deletedHistory,
      source: store.source,
      danmaku: store.playbackPreferences.danmaku,
    );
    final wantsEncrypted = config.encryptionPassword.trim().isNotEmpty;
    final needUpload =
        mergedDigest != remoteDigest || decoded.wasEncrypted != wantsEncrypted;

    if (needUpload && !remote.historySkipped && !remote.dramasSkipped) {
      final latestLocalSettingsMs = store.sourceUpdatedAtMs > store.playbackUpdatedAtMs
          ? store.sourceUpdatedAtMs
          : store.playbackUpdatedAtMs;
      final settingsTs = nowMs > latestLocalSettingsMs ? nowMs : latestLocalSettingsMs;
      final encoded = await _encodeFromState(
        history: mergeResult.history,
        favorites: mergeResult.favorites,
        followStates: mergeResult.followStates,
        deletedFollows: mergeResult.deletedFollows,
        deletedHistory: mergeResult.deletedHistory,
        source: store.source,
        danmaku: store.playbackPreferences.danmaku,
        settingsUpdatedAtMs: settingsTs,
        passphrase: config.encryptionPassword,
      );
      try {
        await _client.ensureDirectory(config);
        await _client.putFile(config, encoded, ifMatchEtag: snapshot.etag);
      } on WebDavSyncFailure catch (e) {
        if (e.code == 'PRECONDITION_FAILED' && retriesLeft > 0 && current()) {
          await _performBidirectionalMerge(
            store,
            config,
            current,
            retriesLeft: retriesLeft - 1,
          );
          return;
        }
        rethrow;
      }
    }

    await store.markICloudSettingsSynced(
      syncedSourceAtMs: store.sourceUpdatedAtMs,
      syncedPlaybackAtMs: store.playbackUpdatedAtMs,
    );

    final afterLocalDigest = _digestOfStore(store);
    if (afterLocalDigest != beforeLocalDigest || mergeResult.conflictDetails.isNotEmpty) {
      SyncCoordinator.instance.notifyChannelAppliedChange(
        origin: SyncChannelKind.webdav,
        digest: afterLocalDigest,
        conflictDetails: mergeResult.conflictDetails,
      );
    }

    final count = mergeResult.history.length > WebDavPayloadCodec.maxHistoryCount
        ? WebDavPayloadCodec.maxHistoryCount
        : mergeResult.history.length;
    final statusMsg = mergeResult.conflictDetails.isNotEmpty
        ? '同步完成但检测到冲突（已保留本地设置，请确认处理）'
        : '已同步 ($count条历史记录, ${mergeResult.favorites.length}部追剧)';
    await _recordSyncSuccess(store, statusMsg);
  }

  Future<void> _recordSyncSuccess(LocalStore store, String statusMessage) async {
    _lastSyncDate = DateTime.now();
    await store.preferences.setInt(
      prefLastSyncDate,
      _lastSyncDate!.millisecondsSinceEpoch,
    );
    _lastStatusMessage = statusMessage;
  }

  String _digestOfStore(LocalStore store) => CloudSyncMerger.canonicalDigest(
    history: store.history.take(WebDavPayloadCodec.maxHistoryCount).toList(),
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

  Future<String> _encodeFromStore(
    LocalStore store, {
    required String passphrase,
    required int settingsUpdatedAtMs,
  }) => _encodeFromState(
    history: store.history,
    favorites: {for (final d in store.favorites) d.id: d},
    followStates: {
      for (final d in store.favorites)
        if (store.following(d.id) != null) d.id: store.following(d.id)!,
    },
    deletedFollows: store.deletedFollows,
    deletedHistory: store.deletedHistory,
    source: store.source,
    danmaku: store.playbackPreferences.danmaku,
    settingsUpdatedAtMs: settingsUpdatedAtMs,
    passphrase: passphrase,
  );

  Future<String> _encodeFromState({
    required List<WatchEntry> history,
    required Map<String, Drama> favorites,
    required Map<String, FollowState> followStates,
    required Map<String, int> deletedFollows,
    required Map<String, int> deletedHistory,
    required String source,
    required bool danmaku,
    required int settingsUpdatedAtMs,
    required String passphrase,
  }) => WebDavPayloadCodec.encodePayload(
    history: history,
    favorites: favorites,
    followStates: followStates,
    deletedFollows: deletedFollows,
    deletedHistory: deletedHistory,
    source: source,
    danmaku: danmaku,
    settingsUpdatedAtMs: settingsUpdatedAtMs,
    deviceName: defaultTargetPlatform.name,
    passphrase: passphrase,
  );

  @override
  void dispose() {
    _syncGeneration++;
    _debounceTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    SyncCoordinator.instance.unregisterTrigger(SyncChannelKind.webdav);
    _store = null;
    super.dispose();
  }
}
