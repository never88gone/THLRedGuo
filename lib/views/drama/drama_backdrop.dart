import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/utils/screen/app_layout.dart';
import 'package:THLRedLook/utils/theme/app_colors.dart';
import 'package:THLRedLook/views/drama/cached_cover_image.dart';
import 'package:THLRedLook/views/drama/drama_cover_view.dart';

class DramaBackdrop extends StatelessWidget {
  const DramaBackdrop({
    super.key,
    required this.drama,
    required this.repository,
    this.sigma = 28.0,
    this.dimColor,
    this.gradient,
    this.fadeBottom = false,
    this.child,
  });

  final Drama drama;
  final AppRepository repository;
  final double sigma;
  final Color? dimColor;
  final Gradient? gradient;
  final bool fadeBottom;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final television = AppLayout.isTelevision(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final fallbackColor = isDark
        ? AppColors.darkBackground
        : AppColors.lightSurfaceHigh;

    final cover = !DramaCover.imagesDisabled && drama.cover.isNotEmpty
        ? CachedCoverImage(
            key: ValueKey(
              'backdrop-${drama.cleanSourceId.isNotEmpty ? drama.cleanSourceId : drama.id}',
            ),
            drama: drama,
            repository: repository,
            cacheWidth: television ? 160 : 280,
            animateFade: !television,
            placeholder: ColoredBox(color: fallbackColor),
          )
        : null;

    Widget content = Stack(
      fit: StackFit.expand,
      children: [
        if (cover != null)
          ClipRect(
            child: television
                ? Transform.scale(scale: 1.08, child: cover)
                : ImageFiltered(
                    imageFilter: ImageFilter.blur(
                      sigmaX: sigma,
                      sigmaY: sigma,
                      tileMode: TileMode.mirror,
                    ),
                    child: Transform.scale(scale: 1.18, child: cover),
                  ),
          )
        else
          ColoredBox(color: fallbackColor),
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color:
                  dimColor ??
                  (isDark
                      ? AppColors.black.withValues(
                          alpha: television ? 0.68 : 0.45,
                        )
                      : AppColors.white.withValues(
                          alpha: television ? 0.78 : 0.60,
                        )),
              gradient: gradient,
            ),
          ),
        ),
        if (child != null) Positioned.fill(child: child!),
      ],
    );

    if (fadeBottom && !television) {
      content = ShaderMask(
        shaderCallback: (bounds) {
          return const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              AppColors.black,
              AppColors.black,
              AppColors.black80,
              AppColors.black30,
              AppColors.transparent,
            ],
            stops: [0.0, 0.40, 0.68, 0.88, 1.0],
          ).createShader(bounds);
        },
        blendMode: BlendMode.dstIn,
        child: content,
      );
    }

    return RepaintBoundary(child: content);
  }
}
