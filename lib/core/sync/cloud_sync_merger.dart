import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import 'package:THLRedLook/core/player/playback_preferences.dart';
import 'package:THLRedLook/core/store/follow_state.dart';
import 'package:THLRedLook/models/catalog/models.dart';

enum SyncChannelKind { icloud, webdav }

class SyncConflictNotice {
  const SyncConflictNotice({
    required this.code,
    required this.title,
    required this.message,
    required this.detectedAt,
    this.details = const [],
  });

  final String code;
  final String title;
  final String message;
  final DateTime detectedAt;
  final List<String> details;
}

class CloudSyncRemoteState {
  const CloudSyncRemoteState({
    required this.history,
    required this.follows,
    required this.dramas,
    required this.deletedFollows,
    required this.deletedHistory,
    this.source,
    this.danmaku,
    this.settingsUpdatedAtMs = 0,
    this.extraSettings = const {},
    this.historySkipped = false,
    this.dramasSkipped = false,
  });

  final List<WatchEntry> history;
  final Map<String, FollowState> follows;
  final List<Drama> dramas;
  final Map<String, int> deletedFollows;
  final Map<String, int> deletedHistory;
  final String? source;
  final bool? danmaku;
  final int settingsUpdatedAtMs;
  final Map<String, dynamic> extraSettings;
  final bool historySkipped;
  final bool dramasSkipped;
}

class CloudSyncMergeResult {
  const CloudSyncMergeResult({
    required this.history,
    required this.favorites,
    required this.followStates,
    required this.deletedFollows,
    required this.deletedHistory,
    required this.sourceToApply,
    required this.playbackToApply,
    required this.sourceUpdatedAtMs,
    required this.playbackUpdatedAtMs,
    required this.conflictDetails,
  });

  final List<WatchEntry> history;
  final Map<String, Drama> favorites;
  final Map<String, FollowState> followStates;
  final Map<String, int> deletedFollows;
  final Map<String, int> deletedHistory;
  final String? sourceToApply;
  final PlaybackPreferences? playbackToApply;
  final int sourceUpdatedAtMs;
  final int playbackUpdatedAtMs;
  final List<String> conflictDetails;
}

class CloudSyncMerger {
  const CloudSyncMerger._();

  static const int tombstoneTtlMs = 30 * 24 * 3600 * 1000;

  static CloudSyncMergeResult merge({
    required List<WatchEntry> localHistory,
    required List<Drama> localFavorites,
    required FollowState? Function(String id) localFollowing,
    required WatchEntry? Function(String id) localWatched,
    required Map<String, int> localDeletedFollows,
    required Map<String, int> localDeletedHistory,
    required String localSource,
    required PlaybackPreferences localPlayback,
    required bool hasPendingSourceSync,
    required int sourceUpdatedAtMs,
    required bool hasPendingPlaybackSync,
    required int playbackUpdatedAtMs,
    required bool Function(String source) allowsSource,
    required CloudSyncRemoteState remote,
    int? nowMs,
  }) {
    final currentMs = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final cutoffMs = currentMs - tombstoneTtlMs;
    final conflictDetails = <String>[];

    final mergedDeletedFollows = <String, int>{};
    void addFollowTombstone(String id, int ts) {
      if (ts > cutoffMs) {
        final old = mergedDeletedFollows[id];
        if (old == null || ts > old) mergedDeletedFollows[id] = ts;
      }
    }

    localDeletedFollows.forEach(addFollowTombstone);
    remote.deletedFollows.forEach(addFollowTombstone);

    final mergedDeletedHistory = <String, int>{};
    void addHistoryTombstone(String id, int ts) {
      if (ts > cutoffMs) {
        final old = mergedDeletedHistory[id];
        if (old == null || ts > old) mergedDeletedHistory[id] = ts;
      }
    }

    localDeletedHistory.forEach(addHistoryTombstone);
    remote.deletedHistory.forEach(addHistoryTombstone);

    final mergedHistory = <String, WatchEntry>{};
    for (final local in localHistory) {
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

    for (final r in remote.history) {
      final id = r.drama.id;
      final delTs = mergedDeletedHistory[id];
      if (delTs != null) {
        if (r.updatedAt.millisecondsSinceEpoch <= delTs) {
          continue;
        } else {
          mergedDeletedHistory.remove(id);
        }
      }
      final local = mergedHistory[id];
      if (local == null || r.updatedAt.isAfter(local.updatedAt)) {
        mergedHistory[id] = r;
      }
    }

    final sortedHistory = mergedHistory.values.toList()
      ..sort((a, b) {
        final order = b.updatedAt.compareTo(a.updatedAt);
        return order != 0 ? order : a.drama.id.compareTo(b.drama.id);
      });

    final mergedFavorites = <String, Drama>{};
    for (final local in localFavorites) {
      if (mergedDeletedFollows.containsKey(local.id)) continue;
      mergedFavorites[local.id] = local;
    }
    for (final r in remote.dramas) {
      if (mergedDeletedFollows.containsKey(r.id)) continue;
      mergedFavorites[r.id] = r;
    }

    final mergedStates = <String, FollowState>{};
    for (final id in mergedFavorites.keys) {
      final localState = localFollowing(id);
      final remoteState = remote.follows[id];
      if (localState != null && remoteState != null) {
        mergedStates[id] = localState.status.index >= remoteState.status.index
            ? localState
            : remoteState;
      } else {
        mergedStates[id] =
            localState ??
            remoteState ??
            FollowState.initial(mergedFavorites[id]!, localWatched(id));
      }
    }

    final remoteSource = remote.source;
    String? sourceToApply;
    if (remoteSource != null &&
        remoteSource.isNotEmpty &&
        remoteSource != localSource &&
        allowsSource(remoteSource)) {
      if (!hasPendingSourceSync && remote.settingsUpdatedAtMs > sourceUpdatedAtMs) {
        sourceToApply = remoteSource;
      } else if (hasPendingSourceSync &&
          remote.settingsUpdatedAtMs > sourceUpdatedAtMs) {
        conflictDetails.add(
          '当前源不一致（本地: $localSource / 云端: $remoteSource），保留本地待同步修改',
        );
      }
    }

    PlaybackPreferences? playbackToApply;
    final remoteDanmaku = remote.danmaku;
    if (remoteDanmaku != null && remoteDanmaku != localPlayback.danmaku) {
      if (!hasPendingPlaybackSync &&
          remote.settingsUpdatedAtMs > playbackUpdatedAtMs) {
        playbackToApply = localPlayback.copyWith(danmaku: remoteDanmaku);
      } else if (hasPendingPlaybackSync &&
          remote.settingsUpdatedAtMs > playbackUpdatedAtMs) {
        conflictDetails.add(
          '弹幕偏好不一致（本地: ${localPlayback.danmaku ? "开启" : "关闭"} / 云端: ${remoteDanmaku ? "开启" : "关闭"}），保留本地修改',
        );
      }
    }

    return CloudSyncMergeResult(
      history: sortedHistory,
      favorites: mergedFavorites,
      followStates: mergedStates,
      deletedFollows: mergedDeletedFollows,
      deletedHistory: mergedDeletedHistory,
      sourceToApply: sourceToApply,
      playbackToApply: playbackToApply,
      sourceUpdatedAtMs: sourceToApply != null
          ? remote.settingsUpdatedAtMs
          : sourceUpdatedAtMs,
      playbackUpdatedAtMs: playbackToApply != null
          ? remote.settingsUpdatedAtMs
          : playbackUpdatedAtMs,
      conflictDetails: conflictDetails,
    );
  }

  static String canonicalDigest({
    required List<WatchEntry> history,
    required Map<String, Drama> favorites,
    required Map<String, FollowState> followStates,
    required Map<String, int> deletedFollows,
    required Map<String, int> deletedHistory,
    required String source,
    required bool danmaku,
  }) {
    final orderedHistory = [...history]
      ..sort((a, b) => a.drama.id.compareTo(b.drama.id));
    final orderedDramas = favorites.values.toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    final followKeys = followStates.keys.toList()..sort();
    final delFollowKeys = deletedFollows.keys.toList()..sort();
    final delHistKeys = deletedHistory.keys.toList()..sort();
    final payload = {
      'history': orderedHistory
          .map(
            (e) => {
              'id': e.drama.id,
              'ep': e.episode,
              'pos': e.position.round(),
              'dur': e.duration.round(),
              'ts': e.updatedAt.millisecondsSinceEpoch,
            },
          )
          .toList(),
      'dramas': orderedDramas.map((d) => d.id).toList(),
      'follows': {for (final k in followKeys) k: followStates[k]!.status.name},
      'deletedFollows': {for (final k in delFollowKeys) k: deletedFollows[k]},
      'deletedHistory': {for (final k in delHistKeys) k: deletedHistory[k]},
      'source': source,
      'danmaku': danmaku,
    };
    return sha256.convert(utf8.encode(jsonEncode(payload))).toString();
  }
}

class SyncCoordinator extends ChangeNotifier {
  SyncCoordinator._();
  static final SyncCoordinator instance = SyncCoordinator._();

  final Map<SyncChannelKind, void Function()> _triggers = {};
  final List<({SyncChannelKind channel, String digest, DateTime at})>
  _recentDigests = [];
  SyncConflictNotice? _activeConflict;
  DateTime? _crossSyncMutedUntil;

  SyncConflictNotice? get activeConflict => _activeConflict;
  bool get isCrossSyncPaused =>
      _crossSyncMutedUntil != null &&
      DateTime.now().isBefore(_crossSyncMutedUntil!);

  void registerTrigger(
    SyncChannelKind channel,
    void Function() scheduleUpload,
  ) {
    _triggers[channel] = scheduleUpload;
  }

  void unregisterTrigger(SyncChannelKind channel) {
    _triggers.remove(channel);
  }

  void reportConflict(SyncConflictNotice conflict) {
    _activeConflict = conflict;
    notifyListeners();
  }

  void clearConflict({bool resumeCrossSync = true}) {
    final hadState = _activeConflict != null || _crossSyncMutedUntil != null;
    _activeConflict = null;
    if (resumeCrossSync) {
      _crossSyncMutedUntil = null;
      _recentDigests.clear();
    }
    if (hadState) notifyListeners();
  }

  void notifyChannelAppliedChange({
    required SyncChannelKind origin,
    required String digest,
    required List<String> conflictDetails,
  }) {
    final now = DateTime.now();
    _recentDigests.removeWhere(
      (entry) => now.difference(entry.at) > const Duration(seconds: 45),
    );
    _recentDigests.add((channel: origin, digest: digest, at: now));

    if (conflictDetails.isNotEmpty) {
      _crossSyncMutedUntil = now.add(const Duration(minutes: 5));
      _activeConflict = SyncConflictNotice(
        code: 'SETTINGS_CONFLICT',
        title: '检测到双端同步冲突，已暂停自动联动',
        message: 'iCloud 与 WebDAV 或本地未同步设置存在冲突，为避免互相覆盖反复同步，已保留本地配置。',
        detectedAt: now,
        details: conflictDetails,
      );
      notifyListeners();
      return;
    }

    final distinctDigests = _recentDigests.map((e) => e.digest).toSet();
    final distinctChannels = _recentDigests.map((e) => e.channel).toSet();
    final sameDigestRevisited =
        _recentDigests.where((e) => e.digest == digest).length >= 2 &&
        distinctDigests.length >= 2 &&
        distinctChannels.length >= 2;
    if (sameDigestRevisited || _recentDigests.length >= 4 && distinctChannels.length >= 2) {
      _crossSyncMutedUntil = now.add(const Duration(minutes: 5));
      _activeConflict = SyncConflictNotice(
        code: 'PING_PONG_LOOP',
        title: '检测到双端来回同步冲突，已自动熔断保护',
        message: 'iCloud 与 WebDAV 短时间内反复产生不同版本变更，已暂停联动同步 5 分钟。请检查并选择以哪一端为准。',
        detectedAt: now,
        details: [
          '45 秒内出现 ${_recentDigests.length} 次跨通道版本切换（${distinctDigests.length} 个状态版本）',
        ],
      );
      notifyListeners();
      return;
    }

    if (isCrossSyncPaused) return;
    for (final entry in _triggers.entries) {
      if (entry.key != origin) {
        entry.value();
      }
    }
  }
}
