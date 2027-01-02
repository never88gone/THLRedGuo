import 'dart:async';

import 'package:flutter/material.dart';

import 'package:THLRedLook/utils/theme/app_colors.dart';
import 'package:THLRedLook/utils/screen/app_layout.dart';
import 'package:THLRedLook/core/catalog/catalog_sort.dart';
import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/views/drama/drama_actions.dart';
import 'package:THLRedLook/core/store/follow_state.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/pages/privacy/privacy_vault_page.dart';
import 'package:THLRedLook/views/remote/remote_widgets.dart';
import 'package:THLRedLook/utils/privacy/privacy_vault_controller.dart';
import 'package:THLRedLook/views/privacy/vault_password_dialog.dart';
import 'package:THLRedLook/views/privacy/vault_password_setup_dialog.dart';
import 'package:THLRedLook/views/common/widgets.dart';

class SavedLibrary extends StatefulWidget {
  const SavedLibrary({
    super.key,
    required this.repository,
    required this.store,
    required this.history,
    required this.onOpen,
    required this.onContinue,
    this.onDownload,
  });

  final AppRepository repository;
  final LocalStore store;
  final bool history;
  final ValueChanged<Drama> onOpen;
  final ValueChanged<Drama> onContinue;
  final ValueChanged<Drama>? onDownload;

  @override
  State<SavedLibrary> createState() => _SavedLibraryState();
}

class _SavedLibraryState extends State<SavedLibrary> {
  final _search = TextEditingController();
  late final PrivacyVaultController _vaultController = PrivacyVaultController(
    widget.store.preferences,
  );
  String _filter = '';
  bool _managingHistory = false;
  final Set<String> _selectedHistoryIds = {};

  @override
  void dispose() {
    _search.dispose();
    _vaultController.dispose();
    super.dispose();
  }

  Future<void> _removeSingleHistory(Drama drama) async {
    final epoch = widget.store.profileEpoch;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除这条观看记录？'),
        content: Text('确定要从历史记录中移除《${drama.title}》吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted && epoch == widget.store.profileEpoch) {
      await saveUserChange(
        context,
        () => widget.store.removeHistory(drama.id),
      );
      if (mounted) {
        setState(() => _selectedHistoryIds.remove(drama.id));
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('已删除《${drama.title}》观看记录'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _removeSelectedHistory() async {
    final ids = _selectedHistoryIds.toList();
    if (ids.isEmpty) return;
    final epoch = widget.store.profileEpoch;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('删除选中的 ${ids.length} 条记录？'),
        content: const Text('删除后对应观看进度将从当前历史列表中移除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted && epoch == widget.store.profileEpoch) {
      await saveUserChange(
        context,
        () => widget.store.removeHistoryBatch(ids),
      );
      if (mounted) {
        setState(() {
          _selectedHistoryIds.clear();
          _managingHistory = false;
        });
      }
    }
  }

  Future<void> _clearHistory() async {
    final epoch = widget.store.profileEpoch;
    final source = widget.store.source;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空观看记录？'),
        content: const Text('这会删除当前站源的观看进度，其他站源与追剧状态会保留。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (accepted == true && mounted && epoch == widget.store.profileEpoch) {
      await saveUserChange(
        context,
        () => widget.store.clearHistory(targetSource: source),
      );
    }
  }

  Future<void> _openPrivacyVault() async {
    final vaultController = PrivacyVaultController(widget.store.preferences);
    if (!vaultController.hasPassword) {
      final setup = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('尚未设置隐私库密码'),
          content: const Text('隐私短剧库受安全加密保护，首次进入请先设置访问密码。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('暂不设置'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.hongguoRed,
              ),
              child: const Text('立即设置'),
            ),
          ],
        ),
      );
      if (setup == true && mounted) {
        final ok = await VaultPasswordSetupDialog.show(
          context,
          controller: vaultController,
        );
        if (!ok || !mounted) return;
      } else {
        return;
      }
    } else if (!vaultController.isUnlocked) {
      final verified = await VaultPasswordDialog.show(
        context,
        controller: vaultController,
      );
      if (!verified || !mounted) return;
    }

    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => PrivacyVaultPage(
          controller: vaultController,
          repository: widget.repository,
          store: widget.store,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  void _actions(Drama drama) => showDramaActions(
    context,
    drama: drama,
    store: widget.store,
    history: widget.history,
    onContinue: () => widget.onContinue(drama),
    onDownload: widget.onDownload == null
        ? null
        : () => widget.onDownload!(drama),
  );

  Widget _tile(
    Drama drama, {
    WatchEntry? historyEntry,
    FocusNode? focusNode,
    VoidCallback? onFocus,
    bool compact = false,
  }) {
    final storeWatched = widget.store.watched(drama.id);
    final watched = switch ((storeWatched, historyEntry)) {
      (final w?, final h?) =>
        h.updatedAt.isAfter(w.updatedAt) || (w.episode <= 0 && h.episode > 0)
            ? h
            : w,
      (final w?, null) => w,
      (null, final h?) => h,
      (null, null) => null,
    };
    final state = widget.store.following(drama.id);
    final badge = widget.history
        ? (state != null && state.hasUpdates ? state.updateLabel : null)
        : (state == null
              ? null
              : '${state.label}${state.hasUpdates ? ' · ${state.updateLabel}' : ''}');
    final progressBadge = watched != null && (widget.history || watched.episode > 0)
        ? formatWatchProgressBadge(watched, drama: drama)
        : null;
    final selecting = widget.history && _managingHistory;
    final selected = _selectedHistoryIds.contains(drama.id);
    return DramaTile(
      key: ValueKey('saved-${drama.id}'),
      drama: drama,
      repository: widget.repository,
      focusNode: focusNode,
      onFocus: onFocus,
      compact: compact,
      selected: selecting ? selected : null,
      onTap: selecting
          ? () => setState(() {
              if (selected) {
                _selectedHistoryIds.remove(drama.id);
              } else {
                _selectedHistoryIds.add(drama.id);
              }
            })
          : () => widget.onOpen(drama),
      onLongPress: widget.history && !selecting
          ? () => setState(() {
              _managingHistory = true;
              _selectedHistoryIds.add(drama.id);
            })
          : null,
      onMore: selecting ? null : () => _actions(drama),
      actions: selecting
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.history)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: IconButton.filledTonal(
                      key: ValueKey('history-delete-${drama.id}'),
                      tooltip: '删除观看记录',
                      onPressed: () => unawaited(_removeSingleHistory(drama)),
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      style: IconButton.styleFrom(
                        backgroundColor: AppColors.blackWithAlpha(0.64),
                        foregroundColor: AppColors.white,
                        minimumSize: const Size(36, 36),
                        padding: const EdgeInsets.all(6),
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ),
                DramaActionButton(
                  drama: drama,
                  onPressed: () => _actions(drama),
                ),
              ],
            ),
      badge: badge,
      progressBadge: progressBadge,
      subtitle: watched == null
          ? SourceSite.byId(drama.source).name
          : formatWatchSubtitle(watched, drama: drama),
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([widget.store, _vaultController]),
    builder: (context, _) {
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;
      final isDark = theme.brightness == Brightness.dark;
      final currentSource = widget.store.source;
      final history = widget.store.historyForSource(currentSource);
      final historyMap = <String, WatchEntry>{
        for (final entry in history) entry.drama.id: entry,
      };
      final all = widget.history
          ? history.map((entry) => entry.drama).toList()
          : widget.store.favoritesForSource(currentSource);
      final items = all.where((drama) {
        if (_vaultController.isInVault(drama.id)) {
          return false;
        }
        if (!matchesDramaQuery(drama, _search.text)) return false;
        final state = widget.store.following(drama.id);
        return widget.history ||
            _filter.isEmpty ||
            (_filter == 'updates'
                ? state?.hasUpdates == true
                : state?.status.name == _filter);
      }).toList();
      final ids = items.map((drama) => drama.id).toSet();
      final resume = history
          .where(
            (entry) =>
                ids.contains(entry.drama.id) &&
                (!entry.finished ||
                    entry.drama.episodes <= 0 ||
                    entry.episode < entry.drama.episodes),
          )
          .firstOrNull;
      final header = [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${widget.history ? '最近观看' : '我的追剧'} · ${items.length}',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              if (!widget.history)
                IconButton(
                  tooltip: '隐私短剧库',
                  icon: const Icon(
                    Icons.shield_outlined,
                    color: AppColors.hongguoRed,
                    size: 20,
                  ),
                  onPressed: _openPrivacyVault,
                ),
              if (widget.history && all.isNotEmpty) ...[
                TextButton(
                  key: const ValueKey('history-manage-toggle'),
                  onPressed: () => setState(() {
                    _managingHistory = !_managingHistory;
                    if (!_managingHistory) _selectedHistoryIds.clear();
                  }),
                  child: Text(_managingHistory ? '完成' : '管理'),
                ),
                IconButton(
                  key: const ValueKey('history-clear-all'),
                  tooltip: '清空观看记录',
                  onPressed: _clearHistory,
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 20,
                    color: isDark ? AppColors.white70 : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (widget.history && _managingHistory && items.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                TextButton(
                  onPressed: () => setState(() {
                    if (_selectedHistoryIds.length == items.length) {
                      _selectedHistoryIds.clear();
                    } else {
                      _selectedHistoryIds
                        ..clear()
                        ..addAll(items.map((item) => item.id));
                    }
                  }),
                  child: Text(
                    _selectedHistoryIds.length == items.length ? '取消全选' : '全选',
                  ),
                ),
                const Spacer(),
                FilledButton.tonalIcon(
                  key: const ValueKey('history-delete-selected'),
                  onPressed: _selectedHistoryIds.isEmpty
                      ? null
                      : _removeSelectedHistory,
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: Text('删除选中 (${_selectedHistoryIds.length})'),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: TextField(
            key: ValueKey(
              widget.history ? 'history-search' : 'favorites-search',
            ),
            controller: _search,
            onChanged: (_) => setState(() {}),
            textInputAction: TextInputAction.search,
            style: TextStyle(fontSize: 14, color: scheme.onSurface),
            decoration: InputDecoration(
              hintText: widget.history ? '搜索观看记录' : '搜索追剧',
              hintStyle: TextStyle(
                fontSize: 14,
                color: isDark ? AppColors.white40 : scheme.onSurfaceVariant,
              ),
              prefixIcon: Icon(
                Icons.search_rounded,
                size: 20,
                color: isDark ? AppColors.white50 : scheme.onSurfaceVariant,
              ),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: '清空搜索',
                      onPressed: () => setState(_search.clear),
                      icon: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: isDark
                            ? AppColors.white50
                            : scheme.onSurfaceVariant,
                      ),
                    ),
              filled: true,
              fillColor: isDark
                  ? AppColors.white08
                  : scheme.surfaceContainerHighest,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 10,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(
                  color: isDark ? AppColors.white20 : scheme.outline,
                  width: 1,
                ),
              ),
            ),
          ),
        ),
        if (!widget.history)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                for (final filter in [
                  ('', '全部'),
                  for (final status in FollowStatus.values)
                    (status.name, status.label),
                  ('updates', '有更新'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      key: ValueKey('follow-filter-${filter.$1}'),
                      label: Text(filter.$2),
                      selected: _filter == filter.$1,
                      onSelected: (_) => setState(() => _filter = filter.$1),
                    ),
                  ),
              ],
            ),
          ),
        if (resume != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                key: const ValueKey('continue-watching'),
                leading: const Icon(Icons.play_circle_outline),
                title: Text(
                  '继续观看 · ${resume.drama.title}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  resume.drama.episodes > 0
                      ? '当前第 ${resume.episode}/${resume.drama.episodes} 集 · ${formatPosition(resume.position)}'
                      : formatWatchSubtitle(resume),
                ),
                onTap: () => widget.onContinue(resume.drama),
              ),
            ),
          ),
      ];
      final empty = StatusPanel(
        title: all.isEmpty
            ? widget.history
                  ? '还没有观看记录'
                  : '还没有追剧'
            : '没有匹配的记录',
        message: all.isEmpty ? '去发现页，挑一部喜欢的短剧。' : '可以更换搜索词或筛选条件。',
        icon: widget.history
            ? Icons.history_rounded
            : Icons.bookmark_border_rounded,
      );
      return LayoutBuilder(
        builder: (context, constraints) {
          if (AppLayout.isTelevision(context)) {
            final columns = ((constraints.maxWidth - 36) / 150).floor().clamp(
              1,
              8,
            );
            final tileWidth =
                (constraints.maxWidth - 36 - (columns - 1) * 14) / columns;
            return Column(
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: constraints.maxHeight * .5,
                  ),
                  child: SingleChildScrollView(child: Column(children: header)),
                ),
                Expanded(
                  child: items.isEmpty
                      ? empty
                      : RemoteGrid(
                          key: ValueKey(
                            'saved-tv-${widget.history}-$_filter-${_search.text}',
                          ),
                          itemKeys: items.map((item) => item.id).toList(),
                          columns: columns,
                          itemExtent:
                              DramaTile.extentFor(context, tileWidth - 14) + 14,
                          itemBuilder: (_, index, node, onFocus) => _tile(
                            items[index],
                            historyEntry: historyMap[items[index].id],
                            focusNode: node,
                            onFocus: onFocus,
                          ),
                        ),
                ),
              ],
            );
          }
          final padding = constraints.maxWidth < 600 ? 12.0 : 16.0;
          return CustomScrollView(
            key: PageStorageKey(
              'saved-${widget.history}-$_filter-${_search.text}',
            ),
            slivers: [
              SliverToBoxAdapter(child: Column(children: header)),
              if (items.isEmpty)
                SliverFillRemaining(hasScrollBody: false, child: empty)
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(padding, 0, padding, 16),
                  sliver: SliverGrid(
                    gridDelegate: compactDramaGridDelegate(
                      context,
                      constraints.maxWidth - 2 * padding,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (_, index) => _tile(
                        items[index],
                        historyEntry: historyMap[items[index].id],
                        compact: true,
                      ),
                      childCount: items.length,
                    ),
                  ),
                ),
            ],
          );
        },
      );
    },
  );
}
