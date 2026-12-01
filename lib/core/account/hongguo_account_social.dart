import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../models/catalog/models.dart';
import 'hongguo_account_service.dart';
import 'hongguo_account_session.dart';
import 'hongguo_collection_models.dart';
import 'hongguo_social_models.dart';

class HongguoAccountSocial extends ChangeNotifier {
  HongguoAccountSocial({HongguoAccountService? service})
    : service = service ?? HongguoAccountService() {
    _revision = this.service.session.revision;
    this.service.session.addListener(_changed);
  }
  static final shared = HongguoAccountSocial();
  final HongguoAccountService service;
  late int _revision;
  final _snapshots = <String, HongguoSocialSnapshot>{};
  final _generations = <String, int>{};
  final _pending = <String>{};
  final _subscribedIds = <String>{};
  bool _subscribedLoaded = false;
  Future<void>? _subscribedSync;
  Future<void> _writes = Future.value();
  bool get active => service.session.loggedIn;
  HongguoSocialSnapshot? snapshot(Drama drama) =>
      _snapshots[drama.cleanSourceId];
  bool isSubscribed(Drama drama) {
    if (!active) return false;
    final id = drama.cleanSourceId;
    return (_snapshots[id]?.onlineSubscribed ?? false) ||
        _subscribedIds.contains(id);
  }
  bool busy(Drama drama) => _pending.contains(drama.cleanSourceId);
  void _changed() {
    if (_revision != service.session.revision) {
      _revision = service.session.revision;
      _snapshots.clear();
      _pending.clear();
      _generations.clear();
      _subscribedIds.clear();
      _subscribedLoaded = false;
      _subscribedSync = null;
      notifyListeners();
    }
  }

  void syncSubscribedItems(
    Iterable<HongguoSubscribeItem> items, {
    bool replace = false,
  }) {
    if (!active) return;
    if (replace) {
      _subscribedIds.clear();
      _subscribedLoaded = true;
    }
    for (final item in items) {
      if (!item.isOnline && item.subscribed && item.id.isNotEmpty) {
        _subscribedIds.add(item.id);
      }
    }
    for (final entry in _snapshots.entries.toList()) {
      final snap = entry.value;
      if (!snap.isOnline) {
        final nextSub =
            _subscribedIds.contains(entry.key) ||
            (!replace && snap.onlineSubscribed);
        if (snap.onlineSubscribed != nextSub) {
          _snapshots[entry.key] = HongguoSocialSnapshot(
            snap.episodes,
            snap.creators,
            creatorError: snap.creatorError,
            onlineSubscribed: nextSub,
            isOnline: snap.isOnline,
          );
        }
      }
    }
    notifyListeners();
  }

  void markUnsubscribedIds(Iterable<String> ids) {
    var changed = false;
    for (final raw in ids) {
      final id = raw.replaceFirst('hongguo:', '').trim();
      if (id.isEmpty) continue;
      if (_subscribedIds.remove(id)) changed = true;
      final prev = _snapshots[id];
      if (prev != null && prev.onlineSubscribed) {
        _generations[id] = (_generations[id] ?? 0) + 1;
        _snapshots[id] = HongguoSocialSnapshot(
          prev.episodes,
          prev.creators,
          creatorError: prev.creatorError,
          onlineSubscribed: false,
          isOnline: prev.isOnline,
        );
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }

  Future<void> ensureSubscribedIdsLoaded() {
    if (!active) return Future.value();
    if (_subscribedLoaded) return Future.value();
    if (_subscribedSync != null) return _subscribedSync!;
    final owner = _revision;
    final task = () async {
      var offset = 0;
      final collected = <String>{};
      for (var pageIndex = 0; pageIndex < 5; pageIndex++) {
        if (!active || owner != service.session.revision) return;
        try {
          final page = await service.subscribedDramas(
            offset: offset,
            isOnline: false,
          );
          if (!active || owner != service.session.revision) return;
          for (final item in page.items) {
            if (!item.isOnline && item.subscribed && item.id.isNotEmpty) {
              collected.add(item.id);
            }
          }
          final nextOffset = page.nextOffset ?? offset;
          if (!page.hasMore || nextOffset <= offset || pageIndex == 4) {
            _subscribedIds
              ..clear()
              ..addAll(collected);
            _subscribedLoaded = true;
            for (final id in collected) {
              final prev = _snapshots[id];
              if (prev != null && !prev.onlineSubscribed) {
                _snapshots[id] = HongguoSocialSnapshot(
                  prev.episodes,
                  prev.creators,
                  creatorError: prev.creatorError,
                  onlineSubscribed: true,
                  isOnline: prev.isOnline,
                );
              }
            }
            notifyListeners();
            return;
          }
          offset = nextOffset;
        } catch (_) {
          return;
        }
      }
    }().whenComplete(() {
      if (_revision == owner) {
        _subscribedSync = null;
      }
    });
    _subscribedSync = task;
    return task;
  }

  void _check(int revision) {
    if (!active || revision != service.session.revision) {
      throw const HongguoAccountFailure('账号已切换，请重新打开', 'CANCELLED');
    }
  }

  Future<void> load(Drama drama) async {
    final owner = _revision, id = drama.cleanSourceId;
    final generation = _generations[id] ?? 0;
    final isUpcoming =
        drama.releaseStatus == 'upcoming' || drama.onlineDate.isNotEmpty;
    _check(owner);
    final syncFuture = ensureSubscribedIdsLoaded();
    try {
      final result = await service.social(drama);
      if (isUpcoming) await syncFuture;
      _check(owner);
      if ((_generations[id] ?? 0) == generation) {
        if (result.onlineSubscribed) _subscribedIds.add(id);
        final combined =
            result.onlineSubscribed || _subscribedIds.contains(id);
        _snapshots[id] = HongguoSocialSnapshot(
          result.episodes,
          result.creators,
          creatorError: result.creatorError,
          onlineSubscribed: combined,
          isOnline: result.isOnline,
        );
        notifyListeners();
      }
      if (!isUpcoming) {
        unawaited(syncFuture);
      }
    } catch (error) {
      await syncFuture;
      _check(owner);
      if (isUpcoming || _subscribedLoaded || _subscribedIds.contains(id)) {
        if ((_generations[id] ?? 0) == generation) {
          final prev = _snapshots[id];
          _snapshots[id] = HongguoSocialSnapshot(
            prev?.episodes ?? const [],
            prev?.creators ?? const [],
            creatorError: prev?.creatorError,
            onlineSubscribed:
                _subscribedIds.contains(id) || (prev?.onlineSubscribed ?? false),
            isOnline: prev?.isOnline ?? !isUpcoming,
          );
          notifyListeners();
        }
        return;
      }
      rethrow;
    }
  }

  Future<void> _write(
    Drama drama,
    Future<HongguoSocialSnapshot> Function() run,
  ) async {
    final owner = _revision, id = drama.cleanSourceId;
    _check(owner);
    if (_pending.contains(id)) return;
    _pending.add(id);
    notifyListeners();
    final previous = _writes;
    final task = previous.catchError((Object _) {}).then((_) async {
      _check(owner);
      final result = await run();
      _check(owner);
      _generations[id] = (_generations[id] ?? 0) + 1;
      _snapshots[id] = result;
      notifyListeners();
    });
    _writes = task.catchError((Object _) {});
    try {
      await task;
    } finally {
      if (owner == _revision) {
        _pending.remove(id);
        notifyListeners();
      }
    }
  }

  Future<void> like(Drama drama, HongguoEpisodeLike episode, bool liked) =>
      _write(drama, () => service.setLiked(drama, episode, liked));
  Future<void> follow(Drama drama, HongguoCreator creator, bool followed) =>
      _write(drama, () async {
        final rows = await service.setCreatorFollowing(
          drama,
          creator,
          followed,
        );
        final prev = snapshot(drama);
        return HongguoSocialSnapshot(
          prev?.episodes ?? [],
          rows,
          creatorError: prev?.creatorError,
          onlineSubscribed: prev?.onlineSubscribed ?? false,
          isOnline: prev?.isOnline ?? (drama.releaseStatus != 'upcoming'),
        );
      });

  Future<void> subscribe(Drama drama, bool subscribed) => _write(drama, () async {
    await service.setDramaSubscribed(drama, subscribed);
    final id = drama.cleanSourceId;
    if (subscribed) {
      _subscribedIds.add(id);
    } else {
      _subscribedIds.remove(id);
    }
    final prev = snapshot(drama);
    return HongguoSocialSnapshot(
      prev?.episodes ?? const [],
      prev?.creators ?? const [],
      creatorError: prev?.creatorError,
      onlineSubscribed: subscribed,
      isOnline: prev?.isOnline ?? (drama.releaseStatus != 'upcoming'),
    );
  });
  @override
  void dispose() {
    service.session.removeListener(_changed);
    service.dispose();
    super.dispose();
  }
}
