import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/download/download_preferences.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/pages/downloads/downloads_page.dart';
import 'package:THLRedLook/views/browser/episode_browser.dart';

class DownloadSelection {
  const DownloadSelection(this.episodes, this.quality);
  final List<Episode> episodes;
  final int quality;
}

class DownloadPicker extends StatefulWidget {
  const DownloadPicker({
    super.key,
    required this.detail,
    this.preferences = const DownloadPreferences(),
    this.existingNumbers = const {},
    this.repository,
    this.embedded = false,
    this.onSubmit,
  });
  final DramaDetail detail;
  final DownloadPreferences preferences;
  final Set<int> existingNumbers;
  final AppRepository? repository;
  final bool embedded;
  final Future<void> Function(DownloadSelection selection)? onSubmit;

  @override
  State<DownloadPicker> createState() => _DownloadPickerState();
}

class _DownloadPickerState extends State<DownloadPicker> {
  late final Set<int> _existing = {...widget.existingNumbers};
  late final _selected = widget.detail.episodes
      .where(
        (episode) =>
            !_existing.contains(episode.number) &&
            (widget.preferences.includeVip || !episode.vip),
      )
      .take(500)
      .map((episode) => episode.number)
      .toSet();
  late int _quality = widget.preferences.quality;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    unawaited(_syncExistingJobs());
  }

  @override
  void didUpdateWidget(DownloadPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.detail.drama.id != widget.detail.drama.id) {
      _existing
        ..clear()
        ..addAll(widget.existingNumbers);
      _selected
        ..clear()
        ..addAll(
          widget.detail.episodes
              .where(
                (episode) =>
                    !_existing.contains(episode.number) &&
                    (widget.preferences.includeVip || !episode.vip),
              )
              .take(500)
              .map((episode) => episode.number),
        );
      unawaited(_syncExistingJobs());
    } else if (!setEquals(oldWidget.existingNumbers, widget.existingNumbers)) {
      _existing
        ..clear()
        ..addAll(widget.existingNumbers);
      _selected.removeAll(_existing);
    }
  }

  Future<void> _syncExistingJobs() async {
    final repo = widget.repository;
    if (repo == null || !repo.supportsDownloads) return;
    try {
      final jobs = await repo.downloads();
      if (!mounted) return;
      final existing = {
        for (final job in jobs)
          if (job.drama.id == widget.detail.drama.id && job.state != 'failed')
            job.episode.number,
      };
      if (existing.isEmpty) return;
      setState(() {
        _existing.addAll(existing);
        _selected.removeAll(existing);
      });
    } catch (_) {}
  }

  Iterable<Episode> get _selectableEpisodes => widget.detail.episodes.where(
    (episode) => !_existing.contains(episode.number),
  );

  void _select(Iterable<Episode> episodes) {
    final choices = episodes
        .where((episode) => !_existing.contains(episode.number))
        .toList();
    if (choices.isEmpty) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('当前范围内的视频均已下载或已在队列中')),
      );
      return;
    }
    setState(() {
      _selected.clear();
      _selected.addAll(choices.take(500).map((episode) => episode.number));
    });
    if (choices.length > 500) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已选前 500 集；可清空后按分组选择其他集数，或从发现页使用整剧批量下载')),
      );
    }
  }

  void _toggle(Episode episode) {
    if (_existing.contains(episode.number)) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('第 ${episode.number} 集已下载或已在下载列表中')),
      );
      return;
    }
    if (!_selected.contains(episode.number) && _selected.length >= 500) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('一次最多加入 500 集，请分批下载')));
      return;
    }
    setState(() {
      if (!_selected.remove(episode.number)) _selected.add(episode.number);
    });
  }

  Future<void> _submit() async {
    if (_selected.isEmpty || _submitting) return;
    final episodes = widget.detail.episodes
        .where(
          (episode) =>
              _selected.contains(episode.number) &&
              !_existing.contains(episode.number),
        )
        .toList();
    if (episodes.isEmpty) {
      setState(() => _selected.clear());
      return;
    }
    final selection = DownloadSelection(episodes, _quality);
    if (widget.onSubmit == null) {
      if (mounted) Navigator.pop(context, selection);
      return;
    }
    setState(() => _submitting = true);
    try {
      await widget.onSubmit!(selection);
      if (mounted) {
        setState(() {
          _existing.addAll(episodes.map((episode) => episode.number));
          _selected.clear();
        });
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final episodes = widget.detail.episodes;
    final selectableEmpty = _selectableEpisodes.isEmpty;
    final hasVip = episodes.any(
      (episode) => episode.vip && _selected.contains(episode.number),
    );
    final downloadHeader = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            widget.embedded ? 10 : 18,
            widget.embedded ? 6 : 8,
            widget.embedded ? 10 : 18,
            0,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.embedded ? '下载选集' : widget.detail.drama.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                '已选 ${_selected.length}',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            widget.embedded ? 8 : 12,
            6,
            widget.embedded ? 8 : 12,
            4,
          ),
          child: Wrap(
            spacing: 4,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton(
                onPressed: _submitting || selectableEmpty
                    ? null
                    : () => _select(episodes),
                child: const Text('全选'),
              ),
              TextButton(
                onPressed: _submitting || _selected.isEmpty
                    ? null
                    : () => setState(() => _selected.clear()),
                child: Text(widget.embedded ? '清空' : '取消全选'),
              ),
              TextButton(
                onPressed: _submitting || selectableEmpty
                    ? null
                    : () => _select(
                        episodes.where((episode) => !episode.vip),
                      ),
                child: const Text('仅非 VIP'),
              ),
              const SizedBox(width: 4),
              const Text('画质'),
              DropdownButton<int>(
                key: const ValueKey('download-quality'),
                value: _quality,
                onChanged: _submitting
                    ? null
                    : (value) => setState(() => _quality = value ?? 0),
                items: [
                  const DropdownMenuItem(
                    value: 0,
                    child: Text('自动 · 高清'),
                  ),
                  for (final quality in [1080, 720, 480])
                    DropdownMenuItem(
                      value: quality,
                      child: Text('${quality}P'),
                    ),
                ],
              ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: widget.embedded ? 10 : 18,
          ),
          child: Text(
            '保存源站原始视频；指定画质不可用时自动使用可用版本。',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12,
            ),
          ),
        ),
        if (_existing.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(
              widget.embedded ? 10 : 18,
              6,
              widget.embedded ? 10 : 18,
              0,
            ),
            child: Text(
              selectableEmpty
                  ? '本剧所有分集均已下载或已在下载列表中。'
                  : '已有 ${_existing.length} 集已下载或已在下载列表中，已自动跳过。',
              style: TextStyle(
                color: Theme.of(context).colorScheme.primary,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        if (hasVip)
          Padding(
            padding: EdgeInsets.fromLTRB(
              widget.embedded ? 10 : 18,
              6,
              widget.embedded ? 10 : 18,
              0,
            ),
            child: Text(
              '已选 VIP 集可能只能下载试看内容。',
              style: TextStyle(
                color: Theme.of(context).colorScheme.tertiary,
                fontSize: 12,
              ),
            ),
          ),
      ],
    );

    final content = SafeArea(
      top: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: EpisodeBrowser(
                  header: downloadHeader,
                  episodes: episodes,
                  selectedNumbers: _selected,
                  downloadedNumbers: _existing,
                  keyPrefix: 'download-episode',
                  compact: widget.embedded,
                  onSelected: (index) => _toggle(episodes[index]),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  widget.embedded ? 10 : 18,
                  4,
                  widget.embedded ? 10 : 18,
                  widget.embedded ? 8 : 16,
                ),
                child: FilledButton.icon(
                  key: const ValueKey('enqueue-downloads'),
                  onPressed: _selected.isEmpty || _submitting || selectableEmpty
                      ? null
                      : _submit,
                  icon: _submitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          selectableEmpty
                              ? Icons.download_done_rounded
                              : Icons.download_rounded,
                        ),
                  label: Text(
                    selectableEmpty
                        ? '全部已下载'
                        : (_submitting
                              ? '正在加入下载…'
                              : '加入下载 · ${_selected.length} 集'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (widget.embedded) {
      return ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child: content,
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('下载选集'),
        automaticallyImplyLeading: true,
      ),
      body: content,
    );
  }
}

void showDownloadEnqueuedSnackBar(
  BuildContext context, {
  required int added,
  required AppRepository repository,
  required LocalStore store,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final navigator = Navigator.maybeOf(context);
  if (messenger == null) return;
  messenger.clearSnackBars();
  messenger.showSnackBar(
    SnackBar(
      content: Text(added == 0 ? '所选集数已在下载列表中' : '已加入 $added 集，已有任务自动跳过'),
      duration: const Duration(seconds: 3),
      behavior: SnackBarBehavior.floating,
      persist: false,
      action: navigator == null
          ? null
          : SnackBarAction(
              label: '查看',
              onPressed: () {
                messenger.clearSnackBars();
                navigator.push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        DownloadsScreen(repository: repository, store: store),
                  ),
                );
              },
            ),
    ),
  );
}
