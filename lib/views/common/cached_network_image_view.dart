import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'package:THLRedLook/core/media/network_image_cache.dart';
import 'package:THLRedLook/utils/screen/app_layout.dart';
import 'package:THLRedLook/views/drama/cached_cover_image.dart';

class CachedNetworkImageView extends StatefulWidget {
  const CachedNetworkImageView({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.borderRadius,
    this.cacheWidth,
    this.cacheHeight,
    this.headers,
    this.placeholder,
    this.errorWidget,
    this.animateFade,
  });

  factory CachedNetworkImageView.avatar({
    Key? key,
    required String url,
    required double size,
    Color? backgroundColor,
    required Widget fallback,
    Map<String, String>? headers,
  }) => CachedNetworkImageView(
    key: key,
    url: url,
    width: size,
    height: size,
    fit: BoxFit.cover,
    borderRadius: BorderRadius.circular(size / 2),
    cacheWidth: (size * 2.5).round().clamp(48, 256),
    headers: headers,
    placeholder: ColoredBox(
      color: backgroundColor ?? const Color(0x00000000),
      child: fallback,
    ),
    errorWidget: ColoredBox(
      color: backgroundColor ?? const Color(0x00000000),
      child: fallback,
    ),
  );

  final String url;
  final double? width;
  final double? height;
  final BoxFit fit;
  final AlignmentGeometry alignment;
  final BorderRadiusGeometry? borderRadius;
  final int? cacheWidth;
  final int? cacheHeight;
  final Map<String, String>? headers;
  final Widget? placeholder;
  final Widget? errorWidget;
  final bool? animateFade;

  static const bool _imagesDisabled = bool.fromEnvironment(
    'DISABLE_REMOTE_IMAGES',
  );

  @override
  State<CachedNetworkImageView> createState() => _CachedNetworkImageViewState();
}

class _CachedNetworkImageViewState extends State<CachedNetworkImageView> {
  String? _filePath;
  bool _failed = false;
  bool _retriedAfterDecodeError = false;
  int _cacheEpoch = 0;
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    _cacheEpoch = CoverCacheEpoch.version.value;
    CoverCacheEpoch.version.addListener(_onCacheEpochChanged);
    _startLoad();
  }

  @override
  void didUpdateWidget(covariant CachedNetworkImageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _retriedAfterDecodeError = false;
      _startLoad();
    }
  }

  @override
  void dispose() {
    CoverCacheEpoch.version.removeListener(_onCacheEpochChanged);
    super.dispose();
  }

  void _onCacheEpochChanged() {
    final latest = CoverCacheEpoch.version.value;
    if (latest == _cacheEpoch || !mounted) return;
    _cacheEpoch = latest;
    _retriedAfterDecodeError = false;
    setState(() {
      _filePath = null;
      _failed = false;
    });
    _startLoad();
  }

  void _startLoad({bool force = false}) {
    final requestId = ++_requestId;
    final url = widget.url.trim();
    if (CachedNetworkImageView._imagesDisabled ||
        !NetworkImageCache.instance.isRemoteUrl(
          NetworkImageCache.instance.normalizeUrl(url),
        )) {
      _filePath = null;
      _failed = false;
      return;
    }
    if (!force) {
      final syncPath = NetworkImageCache.instance.cachedPathSync(url);
      if (syncPath != null) {
        _filePath = syncPath;
        _failed = false;
        return;
      }
    }
    _filePath = null;
    _failed = false;
    unawaited(
      NetworkImageCache.instance
          .resolve(url, headers: widget.headers, force: force)
          .then((path) {
            if (!mounted || requestId != _requestId) return;
            setState(() {
              _filePath = path;
              _failed = path == null || path.isEmpty;
            });
          }),
    );
  }

  void _handleDecodeError() {
    if (_retriedAfterDecodeError) {
      if (mounted && !_failed) setState(() => _failed = true);
      return;
    }
    _retriedAfterDecodeError = true;
    unawaited(
      NetworkImageCache.instance.evict(widget.url).then((_) {
        if (mounted) _startLoad(force: true);
      }),
    );
  }

  Widget _wrapSize(Widget child) {
    Widget result = child;
    if (widget.width != null || widget.height != null) {
      result = SizedBox(
        width: widget.width,
        height: widget.height,
        child: result,
      );
    }
    if (widget.borderRadius != null) {
      result = ClipRRect(borderRadius: widget.borderRadius!, child: result);
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final fallback =
        widget.errorWidget ?? widget.placeholder ?? const SizedBox.shrink();
    final loading = widget.placeholder ?? const SizedBox.shrink();
    final normalized = NetworkImageCache.instance.normalizeUrl(widget.url);
    if (CachedNetworkImageView._imagesDisabled ||
        !NetworkImageCache.instance.isRemoteUrl(normalized)) {
      return _wrapSize(fallback);
    }
    if (_failed) {
      return _wrapSize(fallback);
    }
    final path = _filePath;
    if (path == null || path.isEmpty) {
      return _wrapSize(loading);
    }
    final television = AppLayout.isTelevision(context);
    final animateFade = widget.animateFade ?? !television;
    final image = Image.file(
      File(path),
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      alignment: widget.alignment,
      cacheWidth: widget.cacheWidth,
      cacheHeight: widget.cacheHeight,
      gaplessPlayback: true,
      excludeFromSemantics: true,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (!animateFade || wasSynchronouslyLoaded || frame != null) {
          return child;
        }
        return AnimatedOpacity(
          opacity: frame == null ? 0 : 1,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          child: child,
        );
      },
      errorBuilder: (_, _, _) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _handleDecodeError();
        });
        return fallback;
      },
    );
    return _wrapSize(image);
  }
}
