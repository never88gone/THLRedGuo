import 'dart:math';

import 'package:flutter/material.dart';

import 'package:THLRedLook/utils/theme/app_colors.dart';
import 'package:THLRedLook/utils/screen/app_layout.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/views/remote/remote_widgets.dart';
import 'package:THLRedLook/views/common/mouse_horizontal_scroll.dart';

class CatalogFilters extends StatefulWidget {
  const CatalogFilters({
    super.key,
    required this.categories,
    required this.category,
    required this.onCategory,
    required this.onRetry,
    this.error,
    this.leading,
    this.trailing,
  });

  final List<CatalogCategory> categories;
  final String category;
  final String? error;
  final ValueChanged<String> onCategory;
  final VoidCallback onRetry;
  final Widget? leading;
  final Widget? trailing;

  @override
  State<CatalogFilters> createState() => _CatalogFiltersState();
}

class _CatalogFiltersState extends State<CatalogFilters> {
  final _anchors = <String, GlobalKey>{};
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant CatalogFilters oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.category != widget.category) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final anchor = _anchors[widget.category]?.currentContext;
        if (mounted && anchor != null) {
          Scrollable.ensureVisible(
            anchor,
            alignment: .4,
            duration: const Duration(milliseconds: 180),
          );
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final television = AppLayout.isTelevision(context);
    return SizedBox(
      height: television
          ? 64
          : max(52, MediaQuery.textScalerOf(context).scale(14) + 28),
      child: Row(
        children: [
          Expanded(
            child: MouseHorizontalScroll(
              controller: _scrollController,
              child: SingleChildScrollView(
                key: const ValueKey('catalog-categories'),
                controller: _scrollController,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                  if (widget.leading != null) widget.leading!,
                  for (final entry in widget.categories)
                    Padding(
                      key: _anchors.putIfAbsent(entry.id, GlobalKey.new),
                      padding: const EdgeInsets.only(right: 6),
                      child: television
                          ? RemoteButton(
                              key: ValueKey('category-${entry.id}'),
                              label: entry.name,
                              selected: entry.id == widget.category,
                              onPressed: () => widget.onCategory(entry.id),
                              onFocus: () => widget.onCategory(entry.id),
                            )
                          : DecoratedBox(
                              decoration: entry.id == widget.category
                                  ? const BoxDecoration(
                                      borderRadius: BorderRadius.all(
                                        Radius.circular(999),
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: AppColors.shadowPillGlow,
                                          blurRadius: 12,
                                          offset: Offset(0, 3),
                                        ),
                                      ],
                                    )
                                  : const BoxDecoration(),
                              child: ChoiceChip(
                                key: ValueKey('category-${entry.id}'),
                                label: Text(entry.name),
                                selected: entry.id == widget.category,
                                showCheckmark: false,
                                onSelected: (_) => widget.onCategory(entry.id),
                                shape: const StadiumBorder(),
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                selectedColor: AppColors.hongguoRed,
                                backgroundColor: Theme.of(context).brightness == Brightness.dark
                                    ? AppColors.glassCapsuleDarkTop
                                    : AppColors.glassCapsuleLightTop,
                                labelStyle: TextStyle(
                                  fontWeight: entry.id == widget.category ? FontWeight.w700 : FontWeight.w500,
                                  fontSize: 13,
                                  color: entry.id == widget.category
                                      ? AppColors.white
                                      : Theme.of(context).colorScheme.onSurfaceVariant,
                                ),
                                side: BorderSide(
                                  color: entry.id == widget.category
                                      ? AppColors.glassRimAccentTop
                                      : (Theme.of(context).brightness == Brightness.dark
                                          ? AppColors.glassRimDarkTop
                                          : AppColors.glassRimLightBottom),
                                  width: 0.9,
                                ),
                                elevation: 0,
                                pressElevation: 0,
                                selectedShadowColor: AppColors.transparent,
                                shadowColor: AppColors.transparent,
                              ),
                            ),
                    ),
                ],
              ),
            ),
          ),
        ),
          if (widget.error != null)
            IconButton(
              tooltip: widget.error,
              onPressed: widget.onRetry,
              icon: Icon(
                Icons.refresh_rounded,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          if (widget.trailing != null) widget.trailing!,
        ],
      ),
    );
  }
}
