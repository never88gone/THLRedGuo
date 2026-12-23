import 'dart:async';

import 'package:flutter/material.dart';

import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/sources/source_reset_coordinator.dart';
import 'package:THLRedLook/core/store/follow_state.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/pages/player/player_page.dart';
import 'package:THLRedLook/views/common/widgets.dart';
import 'package:THLRedLook/views/sources/source_reset_guide_action.dart';

Future<void> openPlaybackDirectly(
  BuildContext context, {
  required Drama drama,
  required AppRepository repository,
  required LocalStore store,
}) async {
  final profileEpoch = store.profileEpoch;
  try {
    final detail = await repository.detail(drama);
    if (!context.mounted || profileEpoch != store.profileEpoch) return;
    final mergedDrama = repository.catalogUpdates
        .current(drama)
        .merge(detail.drama);
    final merged = DramaDetail(
      mergedDrama,
      detail.episodes,
      warning: detail.warning,
    );
    repository.catalogUpdates.publish(mergedDrama, retryCover: true);
    await saveUserChange(context, () => store.refreshDrama(mergedDrama));
    if (!context.mounted || profileEpoch != store.profileEpoch) return;
    if (merged.episodes.isEmpty) {
      throw AppFailure('暂时没有可播放的集数');
    }
    final watched = store.watched(mergedDrama.id);
    final index = resumeEpisodeIndex(merged.episodes, watched);
    final episode = merged.episodes[index];
    final position =
        watched?.episode == episode.number && watched?.finished == false
        ? watched!.position
        : 0.0;
    if (!context.mounted || profileEpoch != store.profileEpoch) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerScreen(
          detail: merged,
          initialIndex: index,
          initialPosition: position,
          repository: repository,
          store: store,
        ),
      ),
    );
  } catch (error) {
    if (!context.mounted || profileEpoch != store.profileEpoch) return;
    repository.catalogUpdates.publish(
      repository.catalogUpdates.current(drama),
      retryCover: true,
    );
    final message = error is AppFailure ? error.message : '暂时无法播放，请重试';
    final errorCode = SourceResetCoordinator.extractErrorCode(error);
    if (SourceResetCoordinator.shouldAutoDialog(
      errorCode: errorCode,
      error: error,
      errorMessage: message,
      dramaSource: drama.source,
      dramaId: drama.id,
      supportsSourceManagement: repository.supportsSourceManagement,
    )) {
      await showSourceResetPromptDialog(
        context,
        repository: repository,
        store: store,
        errorCode: errorCode,
      );
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }
}

class PlaybackLaunchScreen extends StatefulWidget {
  const PlaybackLaunchScreen({
    super.key,
    required this.drama,
    required this.repository,
    required this.store,
  });

  final Drama drama;
  final AppRepository repository;
  final LocalStore store;

  @override
  State<PlaybackLaunchScreen> createState() => _PlaybackLaunchScreenState();
}

class _PlaybackLaunchScreenState extends State<PlaybackLaunchScreen> {
  late final int _profileEpoch;
  int _generation = 0;
  String? _error;
  String _errorCode = '';
  String _lastPromptedResetKey = '';

  @override
  void initState() {
    super.initState();
    _profileEpoch = widget.store.profileEpoch;
    unawaited(_load());
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _error = null;
      _errorCode = '';
    });
    try {
      final detail = await widget.repository.detail(widget.drama);
      if (!mounted ||
          generation != _generation ||
          _profileEpoch != widget.store.profileEpoch) {
        return;
      }
      final drama = widget.repository.catalogUpdates
          .current(widget.drama)
          .merge(detail.drama);
      final merged = DramaDetail(
        drama,
        detail.episodes,
        warning: detail.warning,
      );
      widget.repository.catalogUpdates.publish(drama, retryCover: true);
      await saveUserChange(context, () => widget.store.refreshDrama(drama));
      if (!mounted ||
          generation != _generation ||
          _profileEpoch != widget.store.profileEpoch) {
        return;
      }
      if (merged.episodes.isEmpty) {
        setState(() => _error = '暂时没有可播放的集数');
        return;
      }
      final watched = widget.store.watched(drama.id);
      final index = resumeEpisodeIndex(merged.episodes, watched);
      final episode = merged.episodes[index];
      final position =
          watched?.episode == episode.number && watched?.finished == false
          ? watched!.position
          : 0.0;
      if (!mounted ||
          generation != _generation ||
          _profileEpoch != widget.store.profileEpoch) {
        return;
      }
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => PlayerScreen(
            detail: merged,
            initialIndex: index,
            initialPosition: position,
            repository: widget.repository,
            store: widget.store,
          ),
        ),
      );
    } catch (error) {
      if (!mounted || generation != _generation) return;
      final code = SourceResetCoordinator.extractErrorCode(error);
      setState(() {
        _error = error.toString();
        _errorCode = code;
      });
      widget.repository.catalogUpdates.publish(
        widget.repository.catalogUpdates.current(widget.drama),
        retryCover: true,
      );
      _promptSourceResetIfNeeded();
    }
  }

  void _promptSourceResetIfNeeded() {
    if (!mounted ||
        _error == null ||
        !SourceResetCoordinator.shouldAutoDialog(
          errorCode: _errorCode,
          errorMessage: _error,
          dramaSource: widget.drama.source,
          dramaId: widget.drama.id,
          supportsSourceManagement: widget.repository.supportsSourceManagement,
        )) {
      return;
    }
    final key = '${widget.drama.id}:$_errorCode';
    if (_lastPromptedResetKey == key) return;
    _lastPromptedResetKey = key;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _error == null) return;
      unawaited(
        showSourceResetPromptDialog(
          context,
          repository: widget.repository,
          store: widget.store,
          errorCode: _errorCode,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.drama.title)),
    body: SafeArea(
      top: false,
      child: _error == null
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('正在进入播放'),
                ],
              ),
            )
          : StatusPanel(
              title: '暂时无法播放',
              message: _error!,
              onRetry: _load,
              action: '重试',
              secondaryAction:
                  SourceResetCoordinator.shouldOfferReset(
                    errorCode: _errorCode,
                    errorMessage: _error,
                    dramaSource: widget.drama.source,
                    dramaId: widget.drama.id,
                    supportsSourceManagement:
                        widget.repository.supportsSourceManagement,
                  )
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SourceResetHintBanner(),
                        SourceResetButton(
                          repository: widget.repository,
                          store: widget.store,
                          compact: true,
                        ),
                      ],
                    )
                  : null,
              icon: Icons.play_disabled_rounded,
            ),
    ),
  );
}
