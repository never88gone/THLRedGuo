import 'dart:async';
import 'dart:convert';
import '../account/hongguo_account_library.dart';
import '../account/hongguo_account_session.dart';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:THLRedLook/core/store/local_profiles.dart';
import 'package:THLRedLook/core/store/local_snapshot.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/core/player/playback_preferences.dart';
import 'package:THLRedLook/core/download/download_preferences.dart';
import 'package:THLRedLook/core/catalog/catalog_sort.dart';
import 'package:THLRedLook/core/store/follow_state.dart';
import 'package:THLRedLook/core/series/hongguo_series.dart';
import 'package:THLRedLook/models/lan/lan_sync_models.dart';
import 'package:THLRedLook/utils/screen/screen_wake_controller.dart';
import 'package:THLRedLook/core/js/js_source_service.dart';
import 'package:THLRedLook/core/sync/icloud_sync_service.dart';
import 'package:THLRedLook/core/sync/webdav_sync_service.dart';

part 'local_store_sync.dart';

class LocalStore extends ChangeNotifier {
  /// [pinHasher] 可注入，便于测试替换掉默认的 isolate 哈希实现。
  LocalStore(
    this.preferences, {
    Future<String> Function(String, String)? pinHasher,
    HongguoAccountLibrary? accountLibrary,
  }) : _pinHasher = pinHasher ?? hashProfilePin,
       _accountLibrary = accountLibrary ?? HongguoAccountLibrary.shared {
    _initialize();
    _accountLibrary.addListener(_notify);
  }

  final SharedPreferences preferences;
  final HongguoAccountLibrary _accountLibrary;
  final Future<String> Function(String pin, String salt) _pinHasher;
  LocalSnapshot? _snapshot;
  LanDocument? _lanDocumentCache;
  int _lanRevision = 0;
  int _lanUrgentRevision = 0;
  int get lanRevision => _lanRevision;
  int get lanUrgentRevision => _lanUrgentRevision;
  final Map<String, WatchEntry> _history = {};
  final Map<String, Drama> _favorites = {};
  final Map<String, Drama> _likedDramas = {};
  final Map<String, Anchor> _followedAnchors = {};
  bool isLiked(String dramaId) => _likedDramas.containsKey(dramaId);
  List<Drama> get likedDramas => _likedDramas.values.toList();
  bool isAnchorFollowed(String anchorId) =>
      _followedAnchors.containsKey(anchorId);
  List<Anchor> get followedAnchors => _followedAnchors.values.toList();

  Future<void> toggleLike(Drama drama) async {
    if (_likedDramas.containsKey(drama.id)) {
      _likedDramas.remove(drama.id);
    } else {
      _likedDramas[drama.id] = drama;
    }
    notifyListeners();
  }

  Future<void> toggleFollowAnchor(Anchor anchor) async {
    if (_followedAnchors.containsKey(anchor.id)) {
      _followedAnchors.remove(anchor.id);
    } else {
      _followedAnchors[anchor.id] = anchor.copyWith(isFollowed: true);
    }
    notifyListeners();
  }

  Future<void> setAnchorFollowed(Anchor anchor, bool follow) async {
    if (follow) {
      _followedAnchors[anchor.id] = anchor.copyWith(isFollowed: true);
    } else {
      _followedAnchors.remove(anchor.id);
    }
    notifyListeners();
  }

  final Map<String, FollowState> _followStates = {};
  final Map<String, int> _deletedFollows = {};
  final Map<String, int> _deletedHistory = {};
  Map<String, int> get deletedFollows => Map.unmodifiable(_deletedFollows);
  Map<String, int> get deletedHistory => Map.unmodifiable(_deletedHistory);
  final Map<String, Drama> _seriesCandidates = {};
  final List<String> _feedSeenIds = [];
  final Set<String> _feedSeenSet = {};
  int _feedOffset = 0;
  Future<void> _writes = Future<void>.value();
  List<LocalProfile> _profiles = [];
  String _current = 'default';
  bool _locked = false;
  bool _disposed = false;
  String? _configurationError;
  int _epoch = 0;
  int _failures = 0;
  bool _sourcesUnlocked = false;
  bool _gateEnabled = false;
  bool _gateOff = false;
  String _gateSalt = '';
  String _gateHash = '';
  DateTime _retryAfter = DateTime(2000);
  static const _keyPrivateSources = 'private_sources_set';
  final Set<String> _privateSources = {};
  final Set<String> _unlockedPrivateSources = {};

  void _initialize() {
    try {
      _snapshot = LocalSnapshot(preferences);
      final raw = _snapshot!.getString('profiles');
      if (raw == null &&
          (_snapshot!.getString('activeProfile') != null ||
              _snapshot!.values.keys.any(
                (key) => key.startsWith('profile.'),
              ))) {
        throw const FormatException('已有用户配置缺失');
      }
      _profiles = raw == null
          ? [const LocalProfile(id: 'default', name: '管理员', admin: true)]
          : _readProfiles(jsonDecode(raw));
      _current = _snapshot!.getString('activeProfile') ?? 'default';
      if (!_profiles.any((profile) => profile.id == _current)) {
        _current = _profiles.firstWhere((profile) => profile.admin).id;
      }
      _configurationError = null;
      _locked = forceLogin && profile.protected;
      _loadSourceGate();
      _loadLibrary();
      _loadPrivateSources();
      if (keepScreenOn) {
        ScreenWakeController.instance.sync(true);
      }
      ICloudSyncService.instance.initialize(this);
      WebDavSyncService.instance.initialize(this);
    } catch (_) {
      _block('本地用户配置损坏，已锁定访问。原始记录已保留，请重新读取或从备份恢复。');
    }
  }

  static List<LocalProfile> _readProfiles(dynamic records) {
    final profiles = (records as List)
        .map(
          (row) => LocalProfile.fromJson(Map<String, dynamic>.from(row as Map)),
        )
        .toList();
    if (profiles.isEmpty ||
        profiles.length > 20 ||
        profiles.map((profile) => profile.id).toSet().length !=
            profiles.length ||
        profiles.where((profile) => profile.admin).length != 1 ||
        (profiles.length > 1 &&
            !profiles.firstWhere((profile) => profile.admin).protected)) {
      throw const FormatException('用户配置无效');
    }
    return profiles;
  }

  void _block(String message) {
    _configurationError = message;
    _locked = true;
    _sourcesUnlocked = false;
    _profiles = [
      const LocalProfile(id: 'default', name: '配置待恢复', download: false),
    ];
    _current = 'default';
    _history.clear();
    _favorites.clear();
    _followStates.clear();
    _deletedFollows.clear();
    _deletedHistory.clear();
    _seriesCandidates.clear();
    _feedSeenIds.clear();
    _feedSeenSet.clear();
    _feedOffset = 0;
    _epoch++;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  String _cloudSettingsKey(String name) => 'thl_icloud_${_current}_$name';
  int get sourceUpdatedAtMs =>
      preferences.getInt(_cloudSettingsKey('source_updated_at')) ?? 0;
  bool get hasPendingSourceSync =>
      preferences.getBool(_cloudSettingsKey('source_dirty')) ?? false;
  int get playbackUpdatedAtMs =>
      preferences.getInt(_cloudSettingsKey('playback_updated_at')) ?? 0;
  bool get hasPendingPlaybackSync =>
      preferences.getBool(_cloudSettingsKey('playback_dirty')) ?? false;

  Future<void> markICloudSettingsSynced({
    int? syncedSourceAtMs,
    int? syncedPlaybackAtMs,
  }) async {
    if (syncedSourceAtMs != null && sourceUpdatedAtMs == syncedSourceAtMs) {
      await preferences.setBool(_cloudSettingsKey('source_dirty'), false);
    }
    if (syncedPlaybackAtMs != null &&
        playbackUpdatedAtMs == syncedPlaybackAtMs) {
      await preferences.setBool(_cloudSettingsKey('playback_dirty'), false);
    }
  }

  Future<void> _recordLocalSettingMutation(
    String field, {
    bool dirty = true,
    int? atMs,
  }) async {
    final tsKey = _cloudSettingsKey('${field}_updated_at');
    final dirtyKey = _cloudSettingsKey('${field}_dirty');
    final prev = preferences.getInt(tsKey) ?? 0;
    final candidate = atMs ?? DateTime.now().millisecondsSinceEpoch;
    final nextTs = atMs != null
        ? candidate
        : (candidate > prev ? candidate : prev + 1);
    await preferences.setInt(tsKey, nextTs);
    await preferences.setBool(dirtyKey, dirty);
  }

  String? _string(String key) => _snapshot?.getString(key);
  bool? _bool(String key) => _snapshot?.getBool(key);
  String _key(String key, [String? id]) =>
      (id ?? _current) == 'default' ? key : 'profile.${id ?? _current}.$key';
  String? get configurationError => _configurationError;
  List<LocalProfile> get profiles => List.unmodifiable(_profiles);
  LocalProfile get profile =>
      _profiles.firstWhere((profile) => profile.id == _current);
  bool get locked => _locked || _configurationError != null;
  int get profileEpoch => _epoch;
  bool get forceLogin {
    if (_configurationError != null) return true;
    final admin = _profiles.firstWhere((profile) => profile.admin);
    return _bool('forceLogin') ?? admin.protected;
  }

  bool get canDownload => !locked && (profile.admin || profile.download);
  bool allowsSource(String source) {
    if (locked) return false;
    final jsSources = JsSourceService.current?.sources;
    if (jsSources != null && jsSources.any((s) => s.id == source)) {
      return true;
    }
    return SourceSite.isAvailable(source) &&
        profile.allows(source) &&
        (isZhenguojianActivated ||
            _gateOff ||
            _sourcesUnlocked ||
            SourceSite.isPrimary(source));
  }

  List<SourceSite> get sources => SourceSite.visibleValues(
    unlocked: isZhenguojianActivated || _gateOff || _sourcesUnlocked,
  ).where((site) => allowsSource(site.id)).toList();

  /// 默认隐藏的站源是否已解锁。解锁状态只在本次运行内有效，重启后恢复隐藏。
  bool get sourcesUnlocked =>
      isZhenguojianActivated || _gateOff || _sourcesUnlocked;

  /// 是否已启用站源密码锁。
  bool get sourceGateEnabled => _gateEnabled;

  bool get sourceGateConfigured => _gateSalt.isNotEmpty && _gateHash.isNotEmpty;

  /// 当前是否处于「不使用密码、显示全部站源」状态。
  bool get sourceGateOff => _gateOff;

  /// 是否已激活全功能模式。
  bool get isZhenguojianActivated => SourceSite.isZhenguojianActivated;

  void _loadSourceGate() {
    final zhenguojian = _bool('zhenguojianActivated') ?? false;
    if (zhenguojian) {
      SourceSite.activateAllSources();
    }
    final enabled = _bool('sourceGateEnabled') ?? false;
    final off = _bool('sourceGateOff') ?? (zhenguojian ? true : false);
    final salt = _string('sourceGateSalt') ?? '';
    final hash = _string('sourceGateHash') ?? '';
    final valid =
        enabled &&
        RegExp(r'^[a-f0-9]{32}$').hasMatch(salt) &&
        RegExp(r'^[a-f0-9]{64}$').hasMatch(hash);
    _gateEnabled = valid;
    _gateOff = !valid && off;
    _gateSalt = valid ? salt : '';
    _gateHash = valid ? hash : '';
    _sourcesUnlocked = zhenguojian;
  }

  void _loadPrivateSources() {
    _privateSources.clear();
    final list = preferences.getStringList(_keyPrivateSources);
    if (list != null) {
      _privateSources.addAll(list);
    }
  }

  /// 所有被标记为隐私模式的数据源 ID 集合。
  Set<String> get privateSources => Set.unmodifiable(_privateSources);

  /// 检查某数据源是否处于隐私模式。
  bool isPrivateSource(String sourceId) => _privateSources.contains(sourceId);

  /// 检查某数据源在当前运行会话是否已解锁隐私校验。
  bool isPrivateSourceUnlocked(String sourceId) =>
      !_privateSources.contains(sourceId) ||
      _unlockedPrivateSources.contains(sourceId);

  /// 标记指定隐私数据源在本次运行会话已通过密码校验。
  void markPrivateSourceUnlocked(String sourceId) {
    if (_privateSources.contains(sourceId) &&
        _unlockedPrivateSources.add(sourceId)) {
      _notify();
    }
  }

  /// 重新锁定全部隐私数据源，需重新输入密码才可切入。
  void lockPrivateSources() {
    if (_unlockedPrivateSources.isNotEmpty) {
      _unlockedPrivateSources.clear();
      _notify();
    }
  }

  /// 设置或取消某个数据源的隐私模式。
  Future<void> setSourcePrivate(String sourceId, bool isPrivate) =>
      _queue(() async {
        if (isPrivate) {
          _privateSources.add(sourceId);
          _unlockedPrivateSources.add(sourceId);
        } else {
          _privateSources.remove(sourceId);
          _unlockedPrivateSources.remove(sourceId);
        }
        await preferences.setStringList(
          _keyPrivateSources,
          _privateSources.toList(),
        );
        _notify();
      });

  /// 激活全功能模式：解锁全部站源，并使全部站源默认可见。
  Future<void> activateZhenguojian() => _queue(() async {
    SourceSite.activateAllSources();
    await _commit({'zhenguojianActivated': true, 'sourceGateOff': true});
    _gateOff = true;
    _sourcesUnlocked = true;
    _notify();
  });

  Future<void> _checkSourcePin(String pin) async {
    if (DateTime.now().isBefore(_retryAfter)) {
      throw StateError('密码输入过于频繁，请稍后再试');
    }
    final actual = await _pinHasher(pin, _gateSalt);
    var difference = actual.length ^ _gateHash.length;
    for (var i = 0; i < actual.length && i < _gateHash.length; i++) {
      difference |= actual.codeUnitAt(i) ^ _gateHash.codeUnitAt(i);
    }
    if (difference != 0) {
      _failures++;
      if (_failures >= 3) {
        _retryAfter = DateTime.now().add(
          Duration(seconds: (_failures * 2).clamp(0, 30)),
        );
      }
      throw StateError('密码不正确');
    }
    _failures = 0;
  }

  /// 校验密码并解锁默认隐藏的站源（仅本次运行有效）。
  Future<void> unlockSources(String pin) => _queue(() async {
    if (_configurationError != null) throw StateError('本地用户配置损坏，请先恢复');
    if (!_gateEnabled) throw StateError('尚未启用站源密码锁');
    await _checkSourcePin(pin);
    if (!_sourcesUnlocked) {
      _sourcesUnlocked = true;
      _notify();
    }
  });

  /// 重新隐藏默认隐藏的站源，无需重启。
  void lockSources() {
    if (!_gateEnabled || !_sourcesUnlocked) return;
    _sourcesUnlocked = false;
    _notify();
  }

  /// 设置或更换密码锁，并立即解锁。
  Future<void> enableSourceGate(String pin) => _queue(() async {
    _requireAdmin();
    final value = pin.trim();
    if (!RegExp(r'^\d{3,12}$').hasMatch(value)) {
      throw StateError('密码需要 3 至 12 位数字');
    }
    final salt = randomProfileToken();
    final hash = await _pinHasher(value, salt);
    await _commit({
      'sourceGateEnabled': true,
      'sourceGateOff': false,
      'sourceGateSalt': salt,
      'sourceGateHash': hash,
    });
    _gateEnabled = true;
    _gateOff = false;
    _gateSalt = salt;
    _gateHash = hash;
    _sourcesUnlocked = true;
    _notify();
  });

  /// 关闭密码功能，恢复全部站源可见。
  Future<void> disableSourceGate() => _queue(() async {
    _requireAdmin();
    await _commit({
      'sourceGateEnabled': false,
      'sourceGateOff': true,
      'sourceGateSalt': '',
      'sourceGateHash': '',
    });
    _gateEnabled = false;
    _gateOff = true;
    _gateSalt = '';
    _gateHash = '';
    _sourcesUnlocked = false;
    _notify();
  });

  void _loadLibrary() {
    _lanDocumentCache = null;
    _history.clear();
    _favorites.clear();
    _followStates.clear();
    _deletedFollows.clear();
    _deletedHistory.clear();
    _seriesCandidates.clear();
    _feedSeenIds.clear();
    _feedSeenSet.clear();
    if (_configurationError != null) return;
    for (final row in readJsonList(_string(_key('history')))) {
      try {
        final entry = WatchEntry.fromJson(row);
        _history[entry.drama.id] = entry;
      } catch (_) {}
    }
    for (final row in readJsonList(_string(_key('favorites')))) {
      try {
        final drama = Drama.fromJson(row);
        _favorites[drama.id] = drama;
      } catch (_) {}
    }
    Map<String, dynamic> states = {};
    try {
      states = Map<String, dynamic>.from(
        jsonDecode(_string(_key('followStates')) ?? '{}') as Map,
      );
    } catch (_) {}
    for (final drama in _favorites.values) {
      try {
        _followStates[drama.id] = FollowState.fromJson(
          Map<String, dynamic>.from(states[drama.id] as Map),
        );
      } catch (_) {
        _followStates[drama.id] = FollowState.initial(
          drama,
          _history[drama.id],
        );
      }
    }
    for (final row in readJsonList(_string(_key('seriesCandidates')))) {
      try {
        final drama = Drama.fromJson(row);
        if (drama.source == SourceSite.hongguo.id) {
          _seriesCandidates[drama.id] = drama;
        }
      } catch (_) {}
    }
    final tombstoneCutoff =
        DateTime.now().millisecondsSinceEpoch - 30 * 24 * 3600 * 1000;
    try {
      final dfMap = jsonDecode(_string(_key('deletedFollows')) ?? '{}') as Map;
      for (final e in dfMap.entries) {
        final ts = e.value is int
            ? e.value as int
            : int.tryParse(e.value.toString()) ?? 0;
        if (ts > tombstoneCutoff) _deletedFollows[e.key.toString()] = ts;
      }
    } catch (_) {}
    try {
      final dhMap = jsonDecode(_string(_key('deletedHistory')) ?? '{}') as Map;
      for (final e in dhMap.entries) {
        final ts = e.value is int
            ? e.value as int
            : int.tryParse(e.value.toString()) ?? 0;
        if (ts > tombstoneCutoff) _deletedHistory[e.key.toString()] = ts;
      }
    } catch (_) {}
    try {
      final raw = _string(_key('feedSeenDramas'));
      if (raw != null) {
        final list = (jsonDecode(raw) as List).whereType<String>();
        _feedSeenIds.addAll(list);
        _feedSeenSet.addAll(list);
      }
    } catch (_) {}
    _feedOffset = int.tryParse(_string(_key('feedOffset')) ?? '0') ?? 0;
  }

  String _dramaSource(Drama drama) {
    if (drama.source.isNotEmpty) return drama.source;
    if (drama.id.contains(':')) return drama.id.split(':').first;
    return '';
  }

  /// 获取指定数据源下的观看历史（严格隔离数据源）
  List<WatchEntry> historyForSource(String sourceId) {
    if (sourceId.isEmpty) return const [];
    return _history.values
        .where(
          (entry) =>
              _dramaSource(entry.drama) == sourceId &&
              allowsSource(entry.drama.source) &&
              !_privateSources.contains(entry.drama.source),
        )
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  /// 获取指定数据源下的追剧列表（严格隔离数据源）
  List<Drama> favoritesForSource(String sourceId) {
    if (sourceId.isEmpty) return const [];
    return _favorites.values
        .where(
          (drama) =>
              _dramaSource(drama) == sourceId && allowsSource(drama.source),
        )
        .toList()
        .reversed
        .toList();
  }

  /// 当前激活数据源的观看历史
  List<WatchEntry> get currentHistory => historyForSource(source);

  /// 当前激活数据源的追剧列表
  List<Drama> get currentFavorites => favoritesForSource(source);

  List<WatchEntry> get history =>
      _history.values
          .where(
            (entry) =>
                allowsSource(entry.drama.source) &&
                !_privateSources.contains(entry.drama.source),
          )
          .toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  List<Drama> get favorites => _favorites.values
      .where((drama) => allowsSource(drama.source))
      .toList()
      .reversed
      .toList();
  bool usesAccountLibrary(String id) => _accountLibrary.handles(id);

  Future<void> prepareAccountDrama(Drama drama) =>
      _accountLibrary.handles(drama.id) && allowsSource(drama.source)
      ? _accountLibrary.prepare(drama)
      : Future.value();

  WatchEntry? watched(String id) {
    final local = localWatched(id);
    if (_accountLibrary.handles(id)) {
      if (!allowsSource('hongguo')) return null;
      final cloud = _accountLibrary.watched(id);
      if (cloud == null) return local;
      if (local != null &&
          (local.updatedAt.isAfter(cloud.updatedAt) ||
              (cloud.episode <= 0 && local.episode > 0))) {
        return local;
      }
      return cloud;
    }
    return local;
  }

  WatchEntry? localWatched(String id) {
    WatchEntry? entry = _history[id];
    if (entry == null && !id.contains(':')) {
      entry = _history.values
          .where((e) => e.drama.id.endsWith(':$id'))
          .firstOrNull;
    }
    if (entry == null && localIsFavorite(id)) {
      try {
        entry = lanDocument.records[id]?.watch;
      } catch (_) {}
    }
    return entry != null &&
            allowsSource(entry.drama.source) &&
            !_privateSources.contains(entry.drama.source)
        ? entry
        : null;
  }

  bool isFavorite(String id) {
    if (_accountLibrary.handles(id)) {
      return allowsSource('hongguo') && _accountLibrary.following(id);
    }
    return localIsFavorite(id);
  }

  bool localIsFavorite(String id) {
    var drama = _favorites[id];
    if (drama == null && !id.contains(':')) {
      drama = _favorites.values.where((d) => d.id.endsWith(':$id')).firstOrNull;
    }
    return drama != null && allowsSource(drama.source);
  }

  FollowState? following(String id) {
    final library = _accountLibrary;
    if (library.handles(id)) {
      if (!allowsSource('hongguo')) return null;
      final drama = library.favorite(id);
      return drama == null
          ? null
          : FollowState.initial(drama, library.watched(id));
    }
    if (!isFavorite(id)) return null;
    var state = _followStates[id];
    if (state == null && !id.contains(':')) {
      state = _followStates.entries
          .where((e) => e.key.endsWith(':$id'))
          .map((e) => e.value)
          .firstOrNull;
    }
    return state;
  }

  List<Drama> seriesDramasFor(Drama anchor) {
    if (!allowsSource(anchor.source)) {
      return const [];
    }
    final items = <String, Drama>{};
    for (final drama in _seriesCandidates.values) {
      if (drama.source == anchor.source && allowsSource(drama.source)) {
        items[drama.id] = drama;
      }
    }
    for (final drama in _favorites.values) {
      if (drama.source == anchor.source && allowsSource(drama.source)) {
        items[drama.id] = drama;
      }
    }
    for (final entry in _history.values) {
      if (entry.drama.source == anchor.source &&
          allowsSource(entry.drama.source)) {
        items[entry.drama.id] = entry.drama;
      }
    }
    final notices = <SeriesSeasonNotice>[
      ...?_followStates[anchor.id]?.seriesSeasons.values,
      for (final state in _followStates.values)
        if (state.seriesSeasons.containsKey(anchor.id))
          state.seriesSeasons[anchor.id]!,
    ];
    for (final notice in notices) {
      final cleanId = notice.id.contains(':')
          ? notice.id.split(':').last
          : (notice.id.startsWith('${anchor.source}_')
                ? notice.id.substring(anchor.source.length + 1)
                : notice.id);
      items.putIfAbsent(
        notice.id,
        () => Drama(
          id: notice.id,
          source: anchor.source,
          sourceId: cleanId,
          title: notice.title,
        ),
      );
    }
    final current = items.remove(anchor.id) ?? anchor;
    final rest = items.values.toList()
      ..sort((a, b) => naturalTitleCompare(a.title, b.title));
    return [current, ...rest];
  }

  bool get hideVip =>
      _configurationError == null ? _bool(_key('hideVip')) ?? true : true;
  String get displayMode {
    final value = _configurationError == null ? _string('displayMode') : null;
    return {'auto', 'television', 'standard'}.contains(value) ? value! : 'auto';
  }

  String get themeMode {
    final value = _configurationError == null ? _string('themeMode') : null;
    return {'light', 'dark', 'system'}.contains(value) ? value! : 'system';
  }

  bool get keepScreenOn =>
      _configurationError == null ? (_bool('keepScreenOn') ?? false) : false;
  bool get autoCheckUpdate =>
      _configurationError == null ? (_bool('autoCheckUpdate') ?? true) : true;
  int get lastUpdateCheckAtMs => _configurationError == null
      ? (int.tryParse(_string('lastUpdateCheckAtMs') ?? '') ?? 0)
      : 0;
  String get ignoredUpdateKey =>
      _configurationError == null ? (_string('ignoredUpdateKey') ?? '') : '';

  bool get autoExport => !locked && (_bool('autoExport') ?? false);
  bool get exportPosters => !locked && (_bool('exportPosters') ?? false);
  String get source {
    if (locked) return '';
    final visible = sources;
    if (visible.isEmpty) return '';
    final value = _string(_key('source')) ?? '';
    if (value.isNotEmpty &&
        visible.any((site) => site.id == value) &&
        isPrivateSourceUnlocked(value)) {
      return value;
    }
    final jsActive = JsSourceService.current?.activeSourceId;
    if (jsActive != null &&
        jsActive.isNotEmpty &&
        visible.any((site) => site.id == jsActive) &&
        isPrivateSourceUnlocked(jsActive)) {
      return jsActive;
    }
    final nonPrivate = visible
        .where((site) => !isPrivateSource(site.id))
        .firstOrNull;
    return nonPrivate?.id ?? visible.first.id;
  }

  DownloadPreferences get downloadPreferences {
    if (locked) return const DownloadPreferences();
    try {
      return DownloadPreferences.fromJson(
        jsonDecode(_string(_key('downloadPreferences')) ?? '{}')
            as Map<String, dynamic>,
      );
    } catch (_) {
      return const DownloadPreferences();
    }
  }

  PlaybackPreferences get playbackPreferences {
    if (locked) return const PlaybackPreferences();
    try {
      return PlaybackPreferences.fromJson(
        jsonDecode(_string(_key('playback')) ?? '{}') as Map<String, dynamic>,
      );
    } catch (_) {
      return const PlaybackPreferences();
    }
  }

  CatalogView get catalogView {
    if (locked) return const CatalogView();
    try {
      return CatalogView.fromJson(
        Map<String, dynamic>.from(
          jsonDecode(_string(_key('catalogView')) ?? '{}') as Map,
        ),
      );
    } catch (_) {
      return const CatalogView();
    }
  }

  List<String> get recentSearches {
    if (locked) return const [];
    try {
      return (jsonDecode(_string(_key('recentSearches')) ?? '[]') as List)
          .whereType<String>()
          .take(20)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> setCatalogView(CatalogView value) =>
      _setting(_key('catalogView'), jsonEncode(value.toJson()));

  Future<void> setCatalogSource(String source, {required bool allSources}) {
    final epoch = _epoch;
    return _queue(() async {
      if (!allowsSource(source) || epoch != _epoch) {
        throw StateError('当前用户没有此站源权限');
      }
      await _commit({
        _key('source'): source,
        _key('catalogView'): jsonEncode(
          catalogView.copyWith(allSources: allSources).toJson(),
        ),
      });
      _notify();
    });
  }

  Future<void> rememberSearch(String text) {
    final query = text.trim();
    if (query.isEmpty || query.runes.length > 80) return Future.value();
    final epoch = _epoch;
    return _queue(() async {
      if (locked || epoch != _epoch) return;
      final entries = [
        query,
        ...recentSearches.where(
          (entry) => normalizedSearchText(entry) != normalizedSearchText(query),
        ),
      ].take(20).toList();
      await _commit({_key('recentSearches'): jsonEncode(entries)});
      _notify();
    });
  }

  Future<void> clearRecentSearches() => _setting(_key('recentSearches'), '[]');

  List<String> get feedSeenIds => List.unmodifiable(_feedSeenIds);
  bool isFeedSeen(String dramaId) => _feedSeenSet.contains(dramaId);
  int get feedOffset => _feedOffset;

  Future<void> markFeedSeen(String dramaId) {
    if (dramaId.isEmpty) return Future.value();
    final epoch = _epoch;
    return _queue(() async {
      if (locked || epoch != _epoch) return;
      if (_feedSeenSet.contains(dramaId)) return;
      _feedSeenIds.add(dramaId);
      _feedSeenSet.add(dramaId);
      while (_feedSeenIds.length > 300) {
        final removed = _feedSeenIds.removeAt(0);
        _feedSeenSet.remove(removed);
      }
      await _commit({
        _key('feedSeenDramas'): jsonEncode(_feedSeenIds),
      }, trackSync: false);
    });
  }

  int stepFeedOffset([int step = 6]) {
    _feedOffset = (_feedOffset + step) % 60;
    unawaited(
      _commit({_key('feedOffset'): _feedOffset.toString()}, trackSync: false),
    );
    return _feedOffset;
  }

  Future<void> clearFeedSeen() {
    final epoch = _epoch;
    return _queue(() async {
      if (locked || epoch != _epoch) return;
      _feedSeenIds.clear();
      _feedSeenSet.clear();
      await _commit({_key('feedSeenDramas'): jsonEncode([])}, trackSync: false);
    });
  }

  Future<void> _commit(
    Map<String, Object> changes, {
    Iterable<String> remove = const [],
    bool replace = false,
    bool trackSync = true,
    bool syncUrgent = true,
    Set<String> clearSyncProgress = const {},
  }) async {
    final snapshot = _snapshot;
    if (snapshot == null) throw StateError('请先恢复本地配置');
    final values = replace ? <String, Object>{} : snapshot.values;
    for (final key in remove) {
      values.remove(key);
    }
    values.addAll(changes);
    if (trackSync && !replace) {
      _trackLanChanges(
        values,
        keys: {...changes.keys, ...remove},
        clearProgress: clearSyncProgress,
      );
    }
    values.putIfAbsent(
      'profiles',
      () => jsonEncode(_profiles.map((profile) => profile.toJson()).toList()),
    );
    values.putIfAbsent('activeProfile', () => _current);
    try {
      await snapshot.commit(values);
      final mutatedKeys = {...changes.keys, ...remove};
      if (trackSync || replace) {
        if (mutatedKeys.contains(_key('source'))) {
          await _recordLocalSettingMutation('source');
        }
        if (mutatedKeys.contains(_key('playback'))) {
          await _recordLocalSettingMutation('playback');
        }
      }
      if (trackSync &&
          !replace &&
          mutatedKeys.any(
            (key) =>
                key == _key('favorites') ||
                key == _key('history') ||
                key == _key('followStates') ||
                key == _key('playback') ||
                key == _key('source') ||
                key == _key('deletedFollows') ||
                key == _key('deletedHistory'),
          )) {
        _lanRevision++;
        if (syncUrgent) _lanUrgentRevision++;
        ICloudSyncService.instance.scheduleUpload(this);
        WebDavSyncService.instance.scheduleUpload(this);
      }
    } on SnapshotRecoveryRequired catch (error) {
      _block(error.toString());
      _notify();
      rethrow;
    }
  }

  Future<void> _setting(String key, Object value, {bool admin = false}) {
    final epoch = _epoch;
    return _queue(() async {
      if (admin) _requireAdmin();
      if (locked || epoch != _epoch) throw StateError('当前用户已变更，请重试');
      await _commit({key: value});
      _notify();
    });
  }

  Future<void> setExportPosters(bool value) =>
      _setting('exportPosters', value, admin: true);
  Future<void> setAutoExport(bool value) =>
      _setting('autoExport', value, admin: true);
  Future<void> setForceLogin(bool value) =>
      _setting('forceLogin', value, admin: true);
  Future<void> setHideVip(bool value) => _setting(_key('hideVip'), value);
  Future<void> setSource(String value) {
    if (!allowsSource(value)) return Future.error(StateError('当前用户没有此站源权限'));
    return _setting(_key('source'), value);
  }

  Future<void> setDisplayMode(String value) =>
      {'auto', 'television', 'standard'}.contains(value)
      ? _setting('displayMode', value)
      : Future.value();
  Future<void> setThemeMode(String value) =>
      {'light', 'dark', 'system'}.contains(value)
      ? _setting('themeMode', value)
      : Future.value();
  Future<void> setKeepScreenOn(bool value) async {
    await _setting('keepScreenOn', value);
    await ScreenWakeController.instance.sync(value);
  }

  Future<void> setAutoCheckUpdate(bool value) =>
      _setting('autoCheckUpdate', value);

  Future<void> setLastUpdateCheckAtMs(int value) =>
      _setting('lastUpdateCheckAtMs', value.toString());

  Future<void> setIgnoredUpdateKey(String value) =>
      _setting('ignoredUpdateKey', value);

  Future<void> setPlaybackPreferences(PlaybackPreferences value) {
    PlaybackPreferences.fromJson(value.toJson());
    return _setting(_key('playback'), jsonEncode(value.toJson()));
  }

  Future<void> setDownloadPreferences(DownloadPreferences value) {
    DownloadPreferences.fromJson(value.toJson());
    return _setting(_key('downloadPreferences'), jsonEncode(value.toJson()));
  }

  Future<void> setFavorite(Drama drama, bool follow) {
    if (_accountLibrary.handles(drama.id) && allowsSource(drama.source)) {
      return _accountLibrary.setFollowing(drama, follow);
    }
    return isFavorite(drama.id) == follow
        ? Future.value()
        : toggleFavorite(drama);
  }

  Future<void> toggleFavorite(Drama drama) {
    if (_accountLibrary.handles(drama.id) && allowsSource(drama.source)) {
      return _accountLibrary.setFollowing(
        drama,
        !_accountLibrary.following(drama.id),
      );
    }
    final epoch = _epoch;
    return _queue(() async {
      if (!allowsSource(drama.source) || epoch != _epoch) return;
      final entries = Map.of(_favorites);
      final states = Map.of(_followStates);
      final deleted = Map.of(_deletedFollows);
      if (entries.containsKey(drama.id)) {
        entries.remove(drama.id);
        states.remove(drama.id);
        deleted[drama.id] = DateTime.now().millisecondsSinceEpoch;
      } else {
        if (entries.length >= 20000) throw StateError('追剧数量已达上限，请先整理追剧');
        entries[drama.id] = drama;
        states[drama.id] = FollowState.initial(drama, _history[drama.id]);
        deleted.remove(drama.id);
      }
      await _commit({
        _key('favorites'): jsonEncode(
          entries.values.map((entry) => entry.toJson()).toList(),
        ),
        _key('followStates'): _encodeFollowStates(states),
        _key('deletedFollows'): jsonEncode(deleted),
      });
      _loadLibrary();
      _notify();
    });
  }

  String _encodeFollowStates(Map<String, FollowState> states) => jsonEncode({
    for (final entry in states.entries) entry.key: entry.value.toJson(),
  });

  Future<void> setFollowStatus(Drama drama, FollowStatus status) {
    if (_accountLibrary.handles(drama.id) && allowsSource(drama.source)) {
      if (status != FollowStatus.planned) {
        return Future.error(const HongguoAccountFailure('账号观看状态由实际播放进度决定'));
      }
      return _accountLibrary.setFollowing(drama, true);
    }
    final epoch = _epoch;
    return _queue(() async {
      if (!allowsSource(drama.source) || epoch != _epoch) return;
      if (!_favorites.containsKey(drama.id) && _favorites.length >= 20000) {
        throw StateError('追剧数量已达上限，请先整理追剧');
      }
      final current = _favorites[drama.id]?.merge(drama) ?? drama;
      final entries = Map.of(_favorites)..[drama.id] = current;
      final state =
          (_followStates[drama.id] ??
                  FollowState.initial(current, _history[drama.id]))
              .observe(current)
              .withStatus(status);
      final states = Map.of(_followStates)..[drama.id] = state;
      final deleted = Map.of(_deletedFollows);
      final hadDeleted = deleted.remove(drama.id) != null;
      await _commit({
        _key('favorites'): jsonEncode(
          entries.values.map((entry) => entry.toJson()).toList(),
        ),
        _key('followStates'): _encodeFollowStates(states),
        if (hadDeleted) _key('deletedFollows'): jsonEncode(deleted),
      });
      _loadLibrary();
      _notify();
    });
  }

  Future<void> markUpdatesRead(String id) {
    if (_accountLibrary.handles(id)) return Future.value();
    final epoch = _epoch;
    return _queue(() async {
      if (!isFavorite(id) || epoch != _epoch) return;
      final states = Map.of(_followStates)
        ..[id] = _followStates[id]!.markRead();
      await _commit({_key('followStates'): _encodeFollowStates(states)});
      _loadLibrary();
      _notify();
    });
  }

  Future<void> markSeriesSeasonRead(String id, String seasonId) {
    final epoch = _epoch;
    return _queue(() async {
      if (!isFavorite(id) || epoch != _epoch) return;
      final current = _followStates[id]!;
      final updated = current.markSeriesSeasonRead(seasonId);
      if (identical(current, updated)) return;
      final states = Map.of(_followStates)..[id] = updated;
      await _commit({_key('followStates'): _encodeFollowStates(states)});
      _loadLibrary();
      _notify();
    });
  }

  bool _validWatch(WatchEntry entry) =>
      entry.drama.id.trim().isNotEmpty &&
      entry.episode > 0 &&
      entry.position.isFinite &&
      entry.duration.isFinite &&
      entry.position >= 0 &&
      entry.duration > 0;

  Future<void> saveWatch(
    WatchEntry entry, {
    String itemId = '',
    bool force = false,
  }) {
    if (_accountLibrary.handles(entry.drama.id) &&
        allowsSource(entry.drama.source)) {
      if (!_validWatch(entry)) return Future.value();
      return _accountLibrary.report(entry, itemId: itemId, force: force);
    }
    if (!_validWatch(entry)) return Future.value();
    final epoch = _epoch;
    return _queue(() async {
      if (!allowsSource(entry.drama.source) || epoch != _epoch) return;
      final previous =
          _history[entry.drama.id]?.drama ?? _favorites[entry.drama.id];
      final current = WatchEntry(
        drama: previous?.merge(entry.drama) ?? entry.drama,
        episode: entry.episode,
        position: entry.position.clamp(0, entry.duration).toDouble(),
        duration: entry.duration,
        updatedAt: entry.updatedAt,
      );
      final entries = Map.of(_history)..[entry.drama.id] = current;
      final sorted = entries.values.toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      final following = _followStates[entry.drama.id];
      final states = Map.of(_followStates);
      final favorites = Map.of(_favorites);
      if (following != null) {
        states[entry.drama.id] = following.afterPlayback(current);
        favorites[entry.drama.id] = favorites[entry.drama.id]!.merge(
          current.drama,
        );
      }
      final deleted = Map.of(_deletedHistory);
      final hadDeleted = deleted.remove(entry.drama.id) != null;
      await _commit({
        _key('history'): jsonEncode(
          sorted.take(300).map((entry) => entry.toJson()).toList(),
        ),
        if (hadDeleted) _key('deletedHistory'): jsonEncode(deleted),
        if (following != null) ...{
          _key('followStates'): _encodeFollowStates(states),
          _key('favorites'): jsonEncode(
            favorites.values.map((entry) => entry.toJson()).toList(),
          ),
        },
      }, syncUrgent: false);
      _loadLibrary();
      _notify();
    });
  }

  WatchEntry? mediaWatched(String id) {
    if (!canDownload) return null;
    try {
      final data = jsonDecode(_string(_key('mediaHistory')) ?? '{}') as Map;
      final entry = data[id] == null
          ? null
          : WatchEntry.fromJson(Map<String, dynamic>.from(data[id] as Map));
      return entry != null && allowsSource(entry.drama.source) ? entry : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveMediaWatch(String id, WatchEntry entry) {
    if (id.isEmpty || !_validWatch(entry)) return Future.value();
    final epoch = _epoch;
    return _queue(() async {
      if (!canDownload ||
          !allowsSource(entry.drama.source) ||
          epoch != _epoch) {
        return;
      }
      final data = jsonDecode(_string(_key('mediaHistory')) ?? '{}') as Map;
      data.remove(id);
      data[id] = WatchEntry(
        drama: entry.drama,
        episode: entry.episode,
        position: entry.position.clamp(0, entry.duration).toDouble(),
        duration: entry.duration,
        updatedAt: entry.updatedAt,
      ).toJson();
      while (data.length > 300) {
        data.remove(data.keys.first);
      }
      await _commit({_key('mediaHistory'): jsonEncode(data)});
    });
  }

  bool isHistoryHidden(String id, {DateTime? watchedAt}) {
    final deletedAt = _deletedHistory[id];
    if (deletedAt == null) return false;
    if (watchedAt != null &&
        watchedAt.millisecondsSinceEpoch > deletedAt + 1000) {
      return false;
    }
    return true;
  }

  Future<void> clearHistory({
    String? targetSource,
    Iterable<String> extraDeletedIds = const [],
  }) {
    final epoch = _epoch;
    return _queue(() async {
      if (locked || epoch != _epoch) return;
      final currentSource = targetSource ?? source;
      final entries = Map.of(_history);
      final removedIds = <String>{...extraDeletedIds};
      final deleted = Map.of(_deletedHistory);
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final id in extraDeletedIds) {
        if (id.isNotEmpty) deleted[id] = now;
      }
      if (currentSource.isNotEmpty) {
        entries.removeWhere((id, entry) {
          if (_dramaSource(entry.drama) == currentSource) {
            removedIds.add(id);
            deleted[id] = now;
            return true;
          }
          return false;
        });
        await _commit(
          {
            _key('history'): jsonEncode(
              entries.values.map((entry) => entry.toJson()).toList(),
            ),
            _key('deletedHistory'): jsonEncode(deleted),
          },
          clearSyncProgress: {...removedIds, ...lanDocument.records.keys},
        );
      } else {
        for (final id in _history.keys) {
          deleted[id] = now;
        }
        await _commit(
          {_key('deletedHistory'): jsonEncode(deleted)},
          remove: [_key('history')],
          clearSyncProgress: {
            ..._history.keys,
            ...extraDeletedIds,
            ...lanDocument.records.keys,
          },
        );
      }
      _loadLibrary();
      _notify();
    });
  }

  Future<void> removeHistory(String id) => removeHistoryBatch([id]);

  Future<void> removeHistoryBatch(Iterable<String> ids) {
    final targetIds = ids.where((id) => id.isNotEmpty).toSet();
    if (targetIds.isEmpty) return Future.value();
    final epoch = _epoch;
    return _queue(() async {
      if (locked || epoch != _epoch) return;
      final entries = Map.of(_history);
      final deleted = Map.of(_deletedHistory);
      final now = DateTime.now().millisecondsSinceEpoch;
      var changed = false;
      for (final id in targetIds) {
        if (entries.remove(id) != null) changed = true;
        if (deleted[id] != now) {
          deleted[id] = now;
          changed = true;
        }
      }
      if (!changed) return;
      await _commit({
        _key('history'): jsonEncode(
          entries.values.map((entry) => entry.toJson()).toList(),
        ),
        _key('deletedHistory'): jsonEncode(deleted),
      }, clearSyncProgress: targetIds);
      _loadLibrary();
      _notify();
    });
  }

  Future<void> refreshDrama(Drama drama) =>
      _refreshDramas([drama], cacheSeriesCandidates: false);

  Future<void> refreshDramas(Iterable<Drama> dramas) =>
      _refreshDramas(dramas, cacheSeriesCandidates: true);

  FollowState _mergeSeriesFollowState(
    FollowState previous,
    FollowState? current,
  ) {
    if (current == null) return previous;
    final manual = previous.manuallyWatched || current.manuallyWatched;
    final known = previous.knownEpisodes > current.knownEpisodes
        ? previous.knownEpisodes
        : current.knownEpisodes;
    final read = [
      previous.readEpisodes,
      current.readEpisodes,
    ].whereType<int>().toList()..sort();
    final notices = Map.of(previous.seriesSeasons);
    for (final notice in current.seriesSeasons.values) {
      notices[notice.id] = notices[notice.id]?.read == true
          ? notice.markRead()
          : notice;
    }
    return FollowState(
      status: manual ? FollowStatus.watched : current.status,
      manuallyWatched: manual,
      knownEpisodes: known,
      readEpisodes: read.isEmpty ? null : read.last,
      seriesSeasons: notices,
    );
  }

  void _replaceSeriesNotices(
    Map<String, FollowState> states,
    Map<String, Drama> replacements,
  ) {
    for (final row in states.entries.toList()) {
      final notices = <String, SeriesSeasonNotice>{};
      for (final notice in row.value.seriesSeasons.values) {
        final drama = replacements[notice.id];
        var next = drama == null
            ? notice
            : SeriesSeasonNotice(
                id: drama.id,
                title: drama.title,
                season: notice.season,
                unit: notice.unit,
                read: notice.read,
              );
        if (notices[next.id]?.read == true) next = next.markRead();
        notices[next.id] = next;
      }
      states[row.key] = row.value.copyWith(seriesSeasons: notices);
    }
  }

  Future<void> _refreshDramas(
    Iterable<Drama> dramas, {
    required bool cacheSeriesCandidates,
  }) {
    final epoch = _epoch;
    final updates = dramas.toList();
    return _queue(() async {
      if (locked || epoch != _epoch) return;
      _accountLibrary.updateDramas(
        updates.where((drama) => allowsSource(drama.source)),
      );
      final changes = <String, Object>{};
      final favorites = Map.of(_favorites);
      final history = Map.of(_history);
      final states = Map.of(_followStates);
      final seriesCandidates = Map.of(_seriesCandidates);
      final replacements = hongguoSeriesIdReplacements([
        ...seriesCandidates.values,
        ...favorites.values,
        ...history.values.map((entry) => entry.drama),
        for (final state in states.values)
          for (final notice in state.seriesSeasons.values)
            Drama(
              id: notice.id,
              source: SourceSite.hongguo.id,
              title: notice.title,
            ),
      ], updates.where((drama) => allowsSource(drama.source)));
      for (final row in replacements.entries) {
        final fresh = row.value;
        final candidate = seriesCandidates.remove(row.key);
        if (candidate != null) {
          seriesCandidates[fresh.id] = mergeHongguoSeriesIdentity(
            candidate,
            fresh,
          );
        }
        final favorite = favorites.remove(row.key);
        if (favorite != null) {
          final corrected = mergeHongguoSeriesIdentity(favorite, fresh);
          favorites[fresh.id] = corrected.merge(
            favorites[fresh.id] ?? corrected,
          );
          final state = states.remove(row.key);
          if (state != null) {
            states[fresh.id] = _mergeSeriesFollowState(state, states[fresh.id]);
          }
        }
        final previous = history.remove(row.key);
        if (previous != null) {
          final current = history[fresh.id];
          final chosen =
              current == null || previous.updatedAt.isAfter(current.updatedAt)
              ? previous
              : current;
          history[fresh.id] = WatchEntry(
            drama: mergeHongguoSeriesIdentity(chosen.drama, fresh),
            episode: chosen.episode,
            position: chosen.position,
            duration: chosen.duration,
            updatedAt: chosen.updatedAt,
          );
        }
      }
      if (replacements.isNotEmpty) _replaceSeriesNotices(states, replacements);
      for (final drama in updates) {
        if (!allowsSource(drama.source)) continue;
        if (cacheSeriesCandidates && allowsSource(drama.source)) {
          seriesCandidates[drama.id] = (seriesCandidates[drama.id] ?? drama)
              .merge(drama);
        }
        final favorite = favorites[drama.id];
        if (favorite != null) {
          favorites[drama.id] = favorite.merge(drama);
          states[drama.id] = states[drama.id]!.observe(favorites[drama.id]!);
        }
        final watched = history[drama.id];
        if (watched != null) {
          history[drama.id] = WatchEntry(
            drama: watched.drama.merge(drama),
            episode: watched.episode,
            position: watched.position,
            duration: watched.duration,
            updatedAt: watched.updatedAt,
          );
        }
      }
      final candidates = <String, Drama>{
        for (final entry in history.values) entry.drama.id: entry.drama,
        ...favorites,
        for (final drama in updates)
          if (allowsSource(drama.source)) drama.id: drama,
      };
      for (final state in states.values) {
        for (final notice in state.seriesSeasons.values) {
          final cleanId = notice.id.contains(':')
              ? notice.id.split(':').last
              : (notice.id.startsWith('${SourceSite.hongguo.id}_')
                    ? notice.id.substring(SourceSite.hongguo.id.length + 1)
                    : notice.id);
          candidates.putIfAbsent(
            notice.id,
            () => Drama(
              id: notice.id,
              source: SourceSite.hongguo.id,
              sourceId: cleanId,
              title: notice.title,
            ),
          );
        }
      }
      final favoriteIds = favorites.keys.toSet();
      for (final favorite in favorites.values) {
        if (favorite.source != SourceSite.hongguo.id ||
            states[favorite.id] == null) {
          continue;
        }
        states[favorite.id] = observeHongguoSeriesSeasons(
          anchor: favorite,
          state: states[favorite.id]!,
          candidates: candidates.values,
          favoriteIds: favoriteIds,
        );
      }
      final favoriteJson = jsonEncode(
        favorites.values.map((entry) => entry.toJson()).toList(),
      );
      final historyJson = jsonEncode(
        history.values.map((entry) => entry.toJson()).toList(),
      );
      final statesJson = _encodeFollowStates(states);
      final seriesCandidateJson =
          cacheSeriesCandidates || replacements.isNotEmpty
          ? jsonEncode(
              (seriesCandidates.values.toList()
                    ..sort((a, b) => a.id.compareTo(b.id)))
                  .take(2000)
                  .map((entry) => entry.toJson())
                  .toList(),
            )
          : null;
      if (favoriteJson !=
          jsonEncode(
            _favorites.values.map((entry) => entry.toJson()).toList(),
          )) {
        changes[_key('favorites')] = favoriteJson;
      }
      if (historyJson !=
          jsonEncode(_history.values.map((entry) => entry.toJson()).toList())) {
        changes[_key('history')] = historyJson;
      }
      if (statesJson != _encodeFollowStates(_followStates)) {
        changes[_key('followStates')] = statesJson;
      }
      if (seriesCandidateJson != null &&
          seriesCandidateJson !=
              jsonEncode(
                (_seriesCandidates.values.toList()
                      ..sort((a, b) => a.id.compareTo(b.id)))
                    .take(2000)
                    .map((entry) => entry.toJson())
                    .toList(),
              )) {
        changes[_key('seriesCandidates')] = seriesCandidateJson;
      }
      if (changes.isEmpty) return;
      await _commit(changes);
      _loadLibrary();
      _notify();
    });
  }

  void _requireAdmin() {
    if (locked || !profile.admin) throw StateError('仅管理员可以修改此设置');
  }

  Future<void> _checkPin(LocalProfile target, String pin) async {
    if (DateTime.now().isBefore(_retryAfter)) {
      throw StateError('密码输入过于频繁，请稍后再试');
    }
    if (!await checkProfilePin(target, pin)) {
      _failures++;
      if (_failures >= 3) {
        _retryAfter = DateTime.now().add(
          Duration(seconds: (_failures * 2).clamp(0, 30)),
        );
      }
      throw StateError('密码不正确');
    }
    _failures = 0;
  }

  Future<void> switchProfile(String id, {String pin = ''}) => _queue(() async {
    if (_configurationError != null) throw StateError('本地用户配置损坏，请先恢复');
    final target = _profiles.firstWhere((profile) => profile.id == id);
    await _checkPin(target, pin);
    await _commit({'activeProfile': id});
    _current = id;
    _locked = false;
    _loadLibrary();
    _epoch++;
    _notify();
  });
  void lock() {
    if (!profile.protected) return;
    _locked = true;
    _epoch++;
    _notify();
  }

  Future<void> saveProfile({
    String? id,
    required String name,
    required List<String> sources,
    required bool download,
    String? pin,
  }) => _queue(() async {
    _requireAdmin();
    final old = _profiles.where((profile) => profile.id == id).firstOrNull;
    final targetId = old?.id ?? randomProfileToken();
    final cleanName = name.trim();
    if (cleanName.isEmpty || cleanName.length > 40) {
      throw StateError('用户名需要 1 至 40 个字符');
    }
    if (sources.any((source) => !SourceSite.isKnown(source))) {
      throw StateError('站源无效');
    }
    if (targetId != 'default' &&
        !_profiles.firstWhere((profile) => profile.admin).protected) {
      throw StateError('请先为管理员设置密码，再创建或修改其他用户');
    }
    if (old == null && _profiles.length >= 20) {
      throw StateError('最多支持 20 个本地用户');
    }
    var salt = old?.salt ?? '', hash = old?.pinHash ?? '';
    if (pin != null) {
      if (pin.isEmpty) {
        if (targetId == 'default' && _profiles.length > 1) {
          throw StateError('存在其他用户时不能取消管理员密码');
        }
        salt = '';
        hash = '';
      } else {
        if (pin.length < 6 || pin.length > 128) {
          throw StateError('密码需要 6 至 128 个字符');
        }
        salt = randomProfileToken();
        hash = await _pinHasher(pin, salt);
      }
    }
    _requireAdmin();
    final updated = LocalProfile(
      id: targetId,
      name: cleanName,
      admin: targetId == 'default',
      sources: sources.toSet().toList(),
      download: download,
      salt: salt,
      pinHash: hash,
    );
    final profiles =
        [
          for (final profile in _profiles)
            if (profile.id != targetId) profile,
          updated,
        ]..sort(
          (a, b) => a.admin
              ? -1
              : b.admin
              ? 1
              : a.name.compareTo(b.name),
        );
    await _commit({
      'profiles': jsonEncode(
        profiles.map((profile) => profile.toJson()).toList(),
      ),
    });
    _profiles = profiles;
    _notify();
  });
  Future<void> deleteProfile(String id) => _queue(() async {
    _requireAdmin();
    if (id == 'default') throw StateError('不能删除管理员');
    final profiles = _profiles.where((profile) => profile.id != id).toList();
    await _commit({
      'profiles': jsonEncode(
        profiles.map((profile) => profile.toJson()).toList(),
      ),
    }, remove: LocalSnapshot.libraryKeys.map((key) => _key(key, id)));
    _profiles = profiles;
    _notify();
  });

  Future<String> exportBackup() async {
    await _writes.catchError((Object _) {});
    _requireAdmin();
    final content = jsonEncode({
      'schema': 1,
      'app': 'zhenguojian',
      'profiles': _profiles.map((profile) => profile.toJson()).toList(),
      'displayMode': displayMode,
      'themeMode': themeMode,
      'keepScreenOn': keepScreenOn,
      'autoExport': autoExport,
      'exportPosters': exportPosters,
      'forceLogin': forceLogin,
      'libraries': {
        for (final profile in _profiles)
          profile.id: {
            ..._backupFollowSync(profile.id),
            'history': readJsonList(_string(_key('history', profile.id))),
            'favorites': readJsonList(_string(_key('favorites', profile.id))),
            'followStates': jsonDecode(
              _string(_key('followStates', profile.id)) ?? '{}',
            ),
            'seriesCandidates': readJsonList(
              _string(_key('seriesCandidates', profile.id)),
            ),
            'mediaHistory': jsonDecode(
              _string(_key('mediaHistory', profile.id)) ?? '{}',
            ),
            'source': _string(_key('source', profile.id)) ?? '',
            'hideVip': _bool(_key('hideVip', profile.id)) ?? true,
            'playback': jsonDecode(
              _string(_key('playback', profile.id)) ?? '{}',
            ),
            'downloadPreferences': jsonDecode(
              _string(_key('downloadPreferences', profile.id)) ?? '{}',
            ),
            'catalogView': jsonDecode(
              _string(_key('catalogView', profile.id)) ?? '{}',
            ),
            'recentSearches': jsonDecode(
              _string(_key('recentSearches', profile.id)) ?? '[]',
            ),
          },
      },
    });
    if (utf8.encode(content).length > 8 * 1024 * 1024) {
      throw StateError('备份超过 8 MiB 保存上限，请先整理记录；尚未写出备份文件');
    }
    validateBackup(content);
    return content;
  }

  Map<String, dynamic> validateBackup(String content) {
    if (utf8.encode(content).length > 8 * 1024 * 1024) {
      throw const FormatException('备份文件过大');
    }
    final raw = jsonDecode(content) as Map<String, dynamic>;
    final data = raw['format'] == 'thl_redlook_backup' && raw['version'] == 1
        ? _normalizeHarmonyBackup(raw)
        : raw;
    if (data['schema'] != 1 || data['app'] != 'zhenguojian') {
      throw const FormatException('不支持的备份格式');
    }
    final profiles = _readProfiles(data['profiles']);
    if (data.containsKey('themeMode') &&
        !{'light', 'dark', 'system'}.contains(data['themeMode'])) {
      throw const FormatException('备份主题设置无效');
    }
    if (data.containsKey('forceLogin') && data['forceLogin'] is! bool) {
      throw const FormatException('备份登录设置无效');
    }
    final libraries = data['libraries'] as Map;
    for (final profile in profiles) {
      final library = libraries[profile.id] as Map;
      final history = library['history'] as List,
          favorites = library['favorites'] as List;
      final media = library['mediaHistory'] as Map? ?? {};
      if (media.length > 300 ||
          history.length > 300 ||
          favorites.length > 20000) {
        throw const FormatException('备份记录过多');
      }
      for (final row in [...history, ...media.values]) {
        WatchEntry.fromJson(Map<String, dynamic>.from(row as Map));
      }
      for (final row in favorites) {
        Drama.fromJson(Map<String, dynamic>.from(row as Map));
      }
      final states = library['followStates'] as Map? ?? {};
      final seriesCandidates = library['seriesCandidates'] as List? ?? [];
      final favoriteIds = favorites.map((row) => (row as Map)['id']).toSet();
      _readBackupFollowSync(library);
      if (states.length > 20000 ||
          states.keys.any((id) => id is! String || !favoriteIds.contains(id))) {
        throw const FormatException('备份追剧状态无效');
      }
      for (final row in states.values) {
        FollowState.fromJson(Map<String, dynamic>.from(row as Map));
      }
      if (seriesCandidates.length > 2000) {
        throw const FormatException('备份系列候选过多');
      }
      for (final row in seriesCandidates) {
        Drama.fromJson(Map<String, dynamic>.from(row as Map));
      }
      if (library['hideVip'] is! bool || library['source'] is! String) {
        throw const FormatException('备份设置无效');
      }
      PlaybackPreferences.fromJson(
        Map<String, dynamic>.from(library['playback'] as Map? ?? {}),
      );
      DownloadPreferences.fromJson(
        Map<String, dynamic>.from(library['downloadPreferences'] as Map? ?? {}),
      );
      CatalogView.fromJson(
        Map<String, dynamic>.from(library['catalogView'] as Map? ?? {}),
      );
      final searches = library['recentSearches'] as List? ?? [];
      if (searches.length > 20 ||
          searches.any(
            (value) => value is! String || value.runes.length > 80,
          )) {
        throw const FormatException('备份搜索记录无效');
      }
    }
    return data;
  }

  Map<String, dynamic> _normalizeHarmonyBackup(Map<String, dynamic> raw) {
    Map<String, dynamic> mapHarmonyDrama(Map<String, dynamic> item) {
      final rawId = (item['id'] ?? '').toString().trim();
      final rawSource = (item['source'] ?? 'hongguo').toString().trim();
      final source = rawSource.isEmpty ? 'hongguo' : rawSource;
      final cleanId = rawId.contains(':') ? rawId.split(':').last : rawId;
      final id = rawId.contains(':') ? rawId : '$source:$cleanId';
      return {
        'metadataSchema': 1,
        'id': id,
        'source': source,
        'sourceId': cleanId,
        'title': (item['title'] ?? '短剧').toString(),
        'description': (item['intro'] ?? item['description'] ?? '').toString(),
        'cover': (item['coverUrl'] ?? item['cover'] ?? '').toString(),
        'episodes': intValue(item['episodeCount'] ?? item['episodes']),
        'category': (item['category'] ?? '').toString(),
        'vip': null,
        'heat': (item['heat'] ?? '').toString(),
        'views': '',
        'onlineDate': (item['onlineDate'] ?? '').toString(),
        'tags': (item['tags'] is List)
            ? (item['tags'] as List).whereType<String>().toList()
            : const <String>[],
        'releaseStatus': (item['releaseStatus'] ?? '').toString(),
        if (item['contentType'] != null)
          'contentType': intValue(item['contentType']),
        if (item['itemType'] != null) 'itemType': intValue(item['itemType']),
      };
    }

    final rawHistory = raw['history'] is List
        ? raw['history'] as List
        : const [];
    final history = <Map<String, dynamic>>[];
    for (final row in rawHistory.take(300)) {
      if (row is! Map) continue;
      final item = Map<String, dynamic>.from(row);
      final dramaId = (item['dramaId'] ?? item['id'] ?? '').toString().trim();
      if (dramaId.isEmpty) continue;
      final updatedAtMs = intValue(item['updatedAt']);
      final updatedAt = updatedAtMs > 0
          ? DateTime.fromMillisecondsSinceEpoch(
              updatedAtMs,
              isUtc: true,
            ).toIso8601String()
          : DateTime(2000).toUtc().toIso8601String();
      final rawSource = dramaId.contains(':')
          ? dramaId.split(':').first
          : 'hongguo';
      final posMs = (item['positionMs'] as num?)?.toDouble() ?? 0;
      final durMs = (item['durationMs'] as num?)?.toDouble() ?? 0;
      history.add({
        'drama': mapHarmonyDrama({
          'id': dramaId,
          'source': rawSource,
          'title': item['dramaTitle'] ?? item['title'] ?? '短剧',
          'coverUrl': item['coverUrl'] ?? item['cover'] ?? '',
        }),
        'episode': intValue(item['episodeIndex'] ?? item['episode']),
        'position': posMs / 1000.0,
        'duration': durMs / 1000.0,
        'updatedAt': updatedAt,
      });
    }

    final rawFavorites = raw['favorites'] is List
        ? raw['favorites'] as List
        : const [];
    final favorites = <Map<String, dynamic>>[];
    final seenFav = <String>{};
    for (final row in rawFavorites.take(20000)) {
      if (row is! Map) continue;
      final item = Map<String, dynamic>.from(row);
      final mapped = mapHarmonyDrama(item);
      final id = mapped['id'] as String;
      if (id.isEmpty || id.endsWith(':') || !seenFav.add(id)) continue;
      favorites.add(mapped);
    }

    final rawSearches = raw['recentSearches'] is List
        ? raw['recentSearches'] as List
        : const [];
    final searches = rawSearches
        .whereType<String>()
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty && s.runes.length <= 80)
        .take(20)
        .toList();

    final settings = raw['settings'] is Map
        ? Map<String, dynamic>.from(raw['settings'] as Map)
        : const <String, dynamic>{};
    final rawTheme = (settings['themeMode'] ?? '').toString();
    final mappedTheme = switch (rawTheme) {
      'light' || '浅色模式' => 'light',
      'dark' || '深色模式' => 'dark',
      'system' || '跟随系统' || '跟随系统深浅色' => 'system',
      _ => themeMode,
    };
    final rawSpeed = (settings['speed'] as num?)?.toDouble() ?? 1.0;
    final safeSpeed = playbackSpeeds.contains(rawSpeed) ? rawSpeed : 1.0;
    final rawQuality = intValue(settings['quality']);
    final safeQuality = rawQuality >= 0 && rawQuality <= 4320 ? rawQuality : 0;
    final rawFill = (settings['fillStyle'] ?? 'black').toString();
    final safeFill = {'black', 'theme', 'cover'}.contains(rawFill)
        ? rawFill
        : 'black';
    final playback = <String, dynamic>{
      'speed': safeSpeed,
      'quality': safeQuality,
      if (settings['autoAdvance'] is bool)
        'autoAdvance': settings['autoAdvance'],
      if (settings['pictureInPicture'] is bool)
        'pictureInPicture': settings['pictureInPicture'],
      if (settings['danmaku'] is bool) 'danmaku': settings['danmaku'],
      if (settings['backgroundAudio'] is bool)
        'backgroundAudio': settings['backgroundAudio'],
      if (settings['episodeTransition'] is bool)
        'episodeTransition': settings['episodeTransition'],
      if (settings['quietEpisodeAdvance'] is bool)
        'quietEpisodeAdvance': settings['quietEpisodeAdvance'],
      if (settings['verticalEpisodeSwipe'] is bool)
        'verticalEpisodeSwipe': settings['verticalEpisodeSwipe'],
      'fillStyle': safeFill,
    };

    final effectiveProfiles = _profiles.isEmpty
        ? const [LocalProfile(id: 'default', name: '管理员', admin: true)]
        : _profiles;

    return {
      'schema': 1,
      'app': 'zhenguojian',
      'sourcePlatform': 'harmonyos',
      'profiles': effectiveProfiles.map((p) => p.toJson()).toList(),
      'displayMode': displayMode,
      'themeMode': mappedTheme,
      'keepScreenOn': keepScreenOn,
      'autoExport': autoExport,
      'exportPosters': exportPosters,
      'forceLogin': forceLogin,
      'libraries': {
        for (final profile in effectiveProfiles)
          profile.id: profile.admin
              ? {
                  'history': history,
                  'favorites': favorites,
                  'followStates': <String, dynamic>{},
                  'seriesCandidates': <dynamic>[],
                  'mediaHistory': <String, dynamic>{},
                  'source': _string(_key('source', profile.id)) ?? '',
                  'hideVip': _bool(_key('hideVip', profile.id)) ?? true,
                  'playback': playback,
                  'downloadPreferences': jsonDecode(
                    _string(_key('downloadPreferences', profile.id)) ?? '{}',
                  ),
                  'catalogView': jsonDecode(
                    _string(_key('catalogView', profile.id)) ?? '{}',
                  ),
                  'recentSearches': searches,
                }
              : {
                  'history': readJsonList(_string(_key('history', profile.id))),
                  'favorites': readJsonList(
                    _string(_key('favorites', profile.id)),
                  ),
                  'followStates': jsonDecode(
                    _string(_key('followStates', profile.id)) ?? '{}',
                  ),
                  'seriesCandidates': readJsonList(
                    _string(_key('seriesCandidates', profile.id)),
                  ),
                  'mediaHistory': jsonDecode(
                    _string(_key('mediaHistory', profile.id)) ?? '{}',
                  ),
                  'source': _string(_key('source', profile.id)) ?? '',
                  'hideVip': _bool(_key('hideVip', profile.id)) ?? true,
                  'playback': jsonDecode(
                    _string(_key('playback', profile.id)) ?? '{}',
                  ),
                  'downloadPreferences': jsonDecode(
                    _string(_key('downloadPreferences', profile.id)) ?? '{}',
                  ),
                  'catalogView': jsonDecode(
                    _string(_key('catalogView', profile.id)) ?? '{}',
                  ),
                  'recentSearches': jsonDecode(
                    _string(_key('recentSearches', profile.id)) ?? '[]',
                  ),
                },
      },
    };
  }

  Future<void> _installBackup(Map<String, dynamic> data) async {
    final profiles = _readProfiles(data['profiles']);
    final values = <String, Object>{
      'profiles': jsonEncode(
        profiles.map((profile) => profile.toJson()).toList(),
      ),
      'activeProfile': profiles.firstWhere((profile) => profile.admin).id,
      'displayMode':
          {'auto', 'television', 'standard'}.contains(data['displayMode'])
          ? data['displayMode'] as String
          : 'auto',
      'themeMode': data['themeMode'] as String? ?? themeMode,
      'keepScreenOn': data['keepScreenOn'] == true,
      'autoExport': data['autoExport'] == true,
      'exportPosters': data['exportPosters'] == true,
      'forceLogin': data['forceLogin'] is bool
          ? data['forceLogin'] as bool
          : profiles.firstWhere((profile) => profile.admin).protected,
    };
    final libraries = data['libraries'] as Map;
    for (final profile in profiles) {
      final library = libraries[profile.id] as Map;
      final syncRecords = _readBackupFollowSync(library);
      values.addAll({
        if (syncRecords != null)
          _key('lanRecords', profile.id): jsonEncode(
            LanDocument(replica: lanID(), records: syncRecords).toJson(),
          ),
        _key('history', profile.id): jsonEncode(library['history']),
        _key('favorites', profile.id): jsonEncode(library['favorites']),
        _key('followStates', profile.id): jsonEncode(
          library['followStates'] ?? {},
        ),
        _key('seriesCandidates', profile.id): jsonEncode(
          library['seriesCandidates'] ?? [],
        ),
        _key('mediaHistory', profile.id): jsonEncode(
          library['mediaHistory'] ?? {},
        ),
        _key('source', profile.id): library['source'] as String,
        _key('hideVip', profile.id): library['hideVip'] as bool,
        _key('playback', profile.id): jsonEncode(library['playback'] ?? {}),
        _key('downloadPreferences', profile.id): jsonEncode(
          library['downloadPreferences'] ?? {},
        ),
        _key('catalogView', profile.id): jsonEncode(
          library['catalogView'] ?? {},
        ),
        _key('recentSearches', profile.id): jsonEncode(
          library['recentSearches'] ?? [],
        ),
      });
    }
    await _commit(values, replace: true);
    _profiles = profiles;
    _current = profiles.firstWhere((profile) => profile.admin).id;
    _configurationError = null;
    _locked = forceLogin && profile.protected;
    _loadSourceGate();
    _loadLibrary();
    _epoch++;
    _notify();
  }

  Future<void> importBackup(String content) => _queue(() async {
    _requireAdmin();
    await _installBackup(validateBackup(content));
  });

  Future<void> recoverBackup(String content, {required String pin}) =>
      _queue(() async {
        if (_configurationError == null) throw StateError('请从设置中恢复备份');
        final data = validateBackup(content);
        LocalProfile? originalAdmin;
        try {
          final raw = preferences.getString(LocalSnapshot.storageKey);
          final values = raw == null
              ? null
              : (jsonDecode(raw) as Map)['values'] as Map;
          final records =
              jsonDecode(
                    (values?['profiles'] as String?) ??
                        preferences.getString('profiles') ??
                        '[]',
                  )
                  as List;
          for (final row in records) {
            if (row is Map && row['admin'] == true) {
              originalAdmin = LocalProfile.fromJson(
                Map<String, dynamic>.from(row),
              );
            }
          }
        } catch (_) {}
        final backupAdmin = _readProfiles(
          data['profiles'],
        ).firstWhere((profile) => profile.admin);
        final verifier = originalAdmin?.protected == true
            ? originalAdmin!
            : backupAdmin;
        if (!verifier.protected) throw StateError('无法验证管理员身份，请使用包含管理员密码的备份恢复');
        await _checkPin(verifier, pin);
        _snapshot ??= LocalSnapshot.empty(preferences);
        await _installBackup(data);
      });

  String exportRecoveryData() {
    if (_configurationError == null) throw StateError('请从设置中导出备份');
    return jsonEncode({
      'app': 'zhenguojian',
      'recovery': true,
      'values': {
        for (final key in preferences.getKeys())
          if (LocalSnapshot.owns(key) || key == LocalSnapshot.storageKey)
            key: preferences.get(key),
      },
    });
  }

  Future<void> reload() => _queue(() async {
    final previousProfiles = _configurationError == null
        ? _string('profiles')
        : null;
    final previousId = _current;
    final previousLocked = locked;
    await preferences.reload();
    _initialize();
    if (_configurationError == null &&
        previousProfiles == _string('profiles') &&
        previousId == _current) {
      _locked = previousLocked;
    } else {
      _epoch++;
    }
    _notify();
  });

  Future<void> _queue(Future<void> Function() action) {
    _writes = _writes.catchError((Object _) {}).then((_) => action());
    return _writes;
  }

  Future<void> applySyncedICloudData({
    required List<WatchEntry> history,
    required Map<String, Drama> favorites,
    required Map<String, FollowState> followStates,
    Map<String, int>? deletedFollows,
    Map<String, int>? deletedHistory,
    String? source,
    PlaybackPreferences? playback,
    int? sourceUpdatedAtMs,
    int? playbackUpdatedAtMs,
  }) => applySyncedCloudData(
    history: history,
    favorites: favorites,
    followStates: followStates,
    deletedFollows: deletedFollows,
    deletedHistory: deletedHistory,
    source: source,
    playback: playback,
    sourceUpdatedAtMs: sourceUpdatedAtMs,
    playbackUpdatedAtMs: playbackUpdatedAtMs,
  );

  Future<void> applySyncedCloudData({
    required List<WatchEntry> history,
    required Map<String, Drama> favorites,
    required Map<String, FollowState> followStates,
    Map<String, int>? deletedFollows,
    Map<String, int>? deletedHistory,
    String? source,
    PlaybackPreferences? playback,
    int? sourceUpdatedAtMs,
    int? playbackUpdatedAtMs,
  }) {
    final epoch = _epoch;
    return _queue(() async {
      if (locked || epoch != _epoch) return;
      final changes = <String, Object>{
        _key('history'): jsonEncode(
          history.take(300).map((entry) => entry.toJson()).toList(),
        ),
        _key('favorites'): jsonEncode(
          favorites.values.map((entry) => entry.toJson()).toList(),
        ),
        _key('followStates'): _encodeFollowStates(followStates),
      };
      if (deletedFollows != null) {
        changes[_key('deletedFollows')] = jsonEncode(deletedFollows);
      }
      if (deletedHistory != null) {
        changes[_key('deletedHistory')] = jsonEncode(deletedHistory);
      }
      final applySource =
          source != null && source.isNotEmpty && allowsSource(source);
      if (applySource) {
        changes[_key('source')] = source;
      }
      if (playback != null) {
        changes[_key('playback')] = jsonEncode(playback.toJson());
      }
      await _commit(changes, trackSync: false);
      if (applySource && sourceUpdatedAtMs != null) {
        await _recordLocalSettingMutation(
          'source',
          dirty: false,
          atMs: sourceUpdatedAtMs,
        );
      }
      if (playback != null && playbackUpdatedAtMs != null) {
        await _recordLocalSettingMutation(
          'playback',
          dirty: false,
          atMs: playbackUpdatedAtMs,
        );
      }
      _loadLibrary();
      _notify();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _accountLibrary.removeListener(_notify);
    super.dispose();
  }
}
