import 'dart:io';

import 'package:flutter/material.dart';

import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/js/js_source_service.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/utils/media/cover_decoder.dart';
import 'package:THLRedLook/utils/screen/app_layout.dart';

class CoverCacheEpoch {
  CoverCacheEpoch._();
  static final ValueNotifier<int> version = ValueNotifier<int>(0);
  static void bump() {
    version.value++;
  }
}

class CachedCoverImage extends StatefulWidget {
  const CachedCoverImage({
    super.key,
    required this.drama,
    required this.repository,
    required this.placeholder,
    this.cacheWidth = 440,
    this.animateFade,
  });

  final Drama drama;
  final AppRepository repository;
  final Widget placeholder;
  final int cacheWidth;
  final bool? animateFade;

  @override
  State<CachedCoverImage> createState() => _CachedCoverImageState();
}

class _CachedCoverImageState extends State<CachedCoverImage> {
  late Future<String> _file;
  int _coverRevision = 0;
  bool _coverFailed = false;
  bool _retryOnFailure = false;
  bool _retryQueued = false;
  String? _failedPath;
  String? _resolvedPath;
  int _cacheVersion = 0;

  bool get _usesProxyCover {
    final jsSources = JsSourceService.current?.sources;
    if (jsSources == null) return false;
    for (final meta in jsSources) {
      if (meta.id == widget.drama.source) return meta.proxyCover;
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    _coverRevision = widget.repository.catalogUpdates.coverRevision(
      widget.drama.id,
    );
    _cacheVersion = CoverCacheEpoch.version.value;
    CoverCacheEpoch.version.addListener(_onCacheEpochChanged);
    widget.repository.catalogUpdates.addListener(_metadataChanged);
    _loadFile(widget.drama);
  }

  void _loadFile(Drama drama, {bool force = false}) {
    final future = widget.repository.cover(drama, force: force);
    _file = future;
    future
        .then((path) {
          if (!mounted || _file != future) return;
          if (path.isNotEmpty && _resolvedPath != path) {
            setState(() {
              _resolvedPath = path;
              _coverFailed = false;
            });
          }
        })
        .catchError((_) {
          if (!mounted || _file != future) return;
          if (_resolvedPath == null) {
            setState(() => _coverFailed = true);
          }
        });
  }

  @override
  void didUpdateWidget(covariant CachedCoverImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) {
      oldWidget.repository.catalogUpdates.removeListener(_metadataChanged);
      widget.repository.catalogUpdates.addListener(_metadataChanged);
    }
    if (oldWidget.repository != widget.repository ||
        oldWidget.drama.id != widget.drama.id ||
        oldWidget.drama.cover != widget.drama.cover ||
        oldWidget.drama.source != widget.drama.source) {
      _coverFailed = _retryOnFailure = false;
      _failedPath = null;
      _coverRevision = widget.repository.catalogUpdates.coverRevision(
        widget.drama.id,
      );
      _loadFile(widget.drama);
    }
  }

  void _metadataChanged() {
    final revision = widget.repository.catalogUpdates.coverRevision(
      widget.drama.id,
    );
    if (revision == _coverRevision) return;
    _coverRevision = revision;
    _retryOnFailure = true;
    if (_coverFailed) _queueRetry();
  }

  void _queueRetry() {
    if (_retryQueued || !_retryOnFailure) return;
    _retryQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _retryQueued = false;
      if (!mounted || !_retryOnFailure) return;
      _retryOnFailure = false;
      _retry(_failedPath);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _onCacheEpochChanged() {
    final latest = CoverCacheEpoch.version.value;
    if (latest == _cacheVersion || !mounted) return;
    _cacheVersion = latest;
    final previousPath = _resolvedPath;
    if (previousPath != null &&
        previousPath.isNotEmpty &&
        !previousPath.startsWith('http://') &&
        !previousPath.startsWith('https://')) {
      ResizeImage.resizeIfNeeded(
        440,
        null,
        FileImage(File(previousPath)),
      ).evict();
    }
    setState(() {
      _resolvedPath = null;
      _coverFailed = false;
      _failedPath = null;
    });
    _loadFile(widget.drama);
  }

  @override
  void dispose() {
    CoverCacheEpoch.version.removeListener(_onCacheEpochChanged);
    widget.repository.catalogUpdates.removeListener(_metadataChanged);
    super.dispose();
  }

  Future<void> _retry(String? path) async {
    if (path != null) {
      await ResizeImage.resizeIfNeeded(
        440,
        null,
        FileImage(File(path)),
      ).evict();
    }
    if (mounted) {
      setState(() {
        _coverFailed = _retryOnFailure = false;
        _failedPath = null;
      });
      _loadFile(
        widget.repository.catalogUpdates.current(widget.drama),
        force: true,
      );
    }
  }

  Widget _failed(String? path) {
    _coverFailed = true;
    _failedPath = path;
    if (_retryOnFailure) _queueRetry();
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.placeholder,
        Center(
          child: IconButton(
            tooltip: '重试海报',
            onPressed: () => _retry(path),
            icon: Icon(
              Icons.refresh_rounded,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  Widget _frameBuilder(
    BuildContext context,
    Widget child,
    int? frame,
    bool wasSynchronouslyLoaded,
    bool animateFade,
  ) {
    if (!animateFade || wasSynchronouslyLoaded || frame != null) return child;
    return AnimatedOpacity(
      opacity: frame == null ? 0 : 1,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      child: child,
    );
  }

  Widget _buildNetworkImage(
    String url, {
    required int cacheWidth,
    required bool animateFade,
    required Widget Function(BuildContext, Object, StackTrace?) errorBuilder,
  }) {
    return Image.network(
      url,
      fit: BoxFit.cover,
      cacheWidth: cacheWidth,
      gaplessPlayback: true,
      excludeFromSemantics: true,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) =>
          _frameBuilder(
            context,
            child,
            frame,
            wasSynchronouslyLoaded,
            animateFade,
          ),
      loadingBuilder: (_, child, progress) =>
          progress == null ? child : widget.placeholder,
      errorBuilder: errorBuilder,
    );
  }

  Widget _networkFallback(int cacheWidth, bool animateFade) {
    final coverUrl = normalizeCoverUrl(widget.drama.cover.trim());
    if (coverUrl.startsWith('http://') || coverUrl.startsWith('https://')) {
      return _buildNetworkImage(
        coverUrl,
        cacheWidth: cacheWidth,
        animateFade: animateFade,
        errorBuilder: (_, _, _) => _failed(null),
      );
    }
    return _coverFailed ? _failed(null) : widget.placeholder;
  }

  Widget _buildImage(String path, int cacheWidth, bool animateFade) {
    final resolved = normalizeCoverUrl(path.trim());
    if (resolved.isEmpty || resolved.startsWith('assets/')) {
      return widget.placeholder;
    }
    if (resolved.startsWith('http://') || resolved.startsWith('https://')) {
      return _buildNetworkImage(
        resolved,
        cacheWidth: cacheWidth,
        animateFade: animateFade,
        errorBuilder: (_, _, _) => _failed(null),
      );
    }
    return Image.file(
      File(resolved),
      fit: BoxFit.cover,
      cacheWidth: cacheWidth,
      gaplessPlayback: true,
      excludeFromSemantics: true,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) =>
          _frameBuilder(
            context,
            child,
            frame,
            wasSynchronouslyLoaded,
            animateFade,
          ),
      errorBuilder: (_, error, stack) => _usesProxyCover
          ? _failed(resolved)
          : _networkFallback(cacheWidth, animateFade),
    );
  }

  @override
  Widget build(BuildContext context) {
    final television = AppLayout.isTelevision(context);
    final animateFade = widget.animateFade ?? !television;
    final targetCacheWidth = television && widget.cacheWidth > 320
        ? 320
        : widget.cacheWidth;

    return FutureBuilder<String>(
      future: _file,
      initialData: _resolvedPath,
      builder: (context, snapshot) {
        final path =
            (snapshot.hasData &&
                snapshot.data != null &&
                snapshot.data!.isNotEmpty)
            ? snapshot.data!
            : _resolvedPath;

        if (path != null && path.isNotEmpty && !_coverFailed) {
          return _buildImage(path, targetCacheWidth, animateFade);
        }

        if (snapshot.connectionState != ConnectionState.done && !_coverFailed) {
          if (_usesProxyCover) {
            return widget.placeholder;
          }
          final coverUrl = normalizeCoverUrl(widget.drama.cover.trim());
          if (coverUrl.startsWith('http://') ||
              coverUrl.startsWith('https://')) {
            return _buildNetworkImage(
              coverUrl,
              cacheWidth: targetCacheWidth,
              animateFade: animateFade,
              errorBuilder: (_, _, _) => widget.placeholder,
            );
          }
          return widget.placeholder;
        }

        if (snapshot.connectionState == ConnectionState.done &&
            snapshot.hasError) {
          if (_usesProxyCover) {
            return _failed(null);
          }
          return _networkFallback(targetCacheWidth, animateFade);
        }

        return _usesProxyCover
            ? widget.placeholder
            : _networkFallback(targetCacheWidth, animateFade);
      },
    );
  }
}
