import 'package:flutter/material.dart';

import 'package:THLRedLook/utils/theme/app_colors.dart';
import 'package:THLRedLook/views/common/liquid_glass.dart';
import 'package:THLRedLook/views/remote/tv_focus_frame.dart';

class AppBottomNavigation extends StatelessWidget {
  const AppBottomNavigation({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.destinations,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<NavigationDestination> destinations;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      child: LiquidGlass(
        variant: LiquidGlassVariant.elevated,
        borderRadius: 32,
        blurSigma: 28,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: SizedBox(
          height: 58,
          child: Row(
            children: [
              for (final (index, destination) in destinations.indexed)
                Expanded(
                  child: Semantics(
                    container: true,
                    button: true,
                    selected: index == selectedIndex,
                    child: Tooltip(
                      message: destination.label,
                      excludeFromSemantics: true,
                      child: TvFocusHighlight(
                        borderRadius: 24,
                        child: InkWell(
                          key: ValueKey('bottom-nav-$index'),
                          onTap: () => onDestinationSelected(index),
                          borderRadius: BorderRadius.circular(24),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            curve: Curves.easeOutCubic,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(24),
                              gradient: index == selectedIndex
                                  ? LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: isDark
                                          ? const [
                                              AppColors.glassAccentTop,
                                              AppColors.glassAccentBottom,
                                            ]
                                          : const [
                                              AppColors.glassAccentLightTop,
                                              AppColors.glassAccentLightBottom,
                                            ],
                                    )
                                  : null,
                              border: index == selectedIndex
                                  ? Border.all(
                                      color: isDark
                                          ? AppColors.glassRimAccentTop
                                          : AppColors.accentBorder40,
                                      width: 0.9,
                                    )
                                  : null,
                            ),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconTheme(
                                    data: IconThemeData(
                                      size: index == selectedIndex ? 23 : 21,
                                      color: index == selectedIndex
                                          ? AppColors.hongguoRed
                                          : (isDark
                                                ? AppColors.textSecondaryDark
                                                : AppColors.textSecondaryLight),
                                    ),
                                    child: index == selectedIndex
                                        ? (destination.selectedIcon ??
                                              destination.icon)
                                        : destination.icon,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    destination.label,
                                    textAlign: TextAlign.center,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      height: 1.1,
                                      fontWeight: index == selectedIndex
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: index == selectedIndex
                                          ? AppColors.hongguoRed
                                          : (isDark
                                                ? AppColors.textSecondaryDark
                                                : AppColors.textSecondaryLight),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
