import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/download/download_preferences.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/pages/downloads/downloads_page.dart';
import 'package:THLRedLook/views/browser/episode_browser.dart';
import 'package:THLRedLook/views/common/app_toast.dart';

const int _maxBatchDownloadCount = 500;

class _EpisodeRangeSelection {
  const _EpisodeRangeSelection({
    required this.start,
    required this.end,
    required this.toLast,
  });

  final int start;
  final int end;
  final bool toLast;
}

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
      .take(_maxBatchDownloadCount)
      .map((episode) => episode.number)
      .toSet();
  late int _quality = widget.preferences.quality;
  bool _submitting = false;
  String? _rangeNotice;
  bool _rangeOverLimit = false;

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
              .take(_maxBatchDownloadCount)
              .map((episode) => episode.number),
        );
      _rangeNotice = null;
      _rangeOverLimit = false;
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('当前范围内的视频均已下载或已在队列中')));
      return;
    }
    setState(() {
      _selected.clear();
      _selected.addAll(
        choices.take(_maxBatchDownloadCount).map((episode) => episode.number),
      );
      if (choices.length > _maxBatchDownloadCount) {
        final firstSelected = choices.first.number;
        final lastSelected = choices[_maxBatchDownloadCount - 1].number;
        final nextBatchStart = choices[_maxBatchDownloadCount].number;
        _rangeOverLimit = true;
        _rangeNotice =
            '已选前 $_maxBatchDownloadCount 集（第 $firstSelected–$lastSelected 集）；可使用「按范围选择」从第 $nextBatchStart 集起分批下载';
      } else {
        _rangeOverLimit = false;
        _rangeNotice = null;
      }
    });
  }

  Future<void> _selectByRange() async {
    final episodes = widget.detail.episodes;
    if (episodes.isEmpty || _selectableEpisodes.isEmpty) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('当前范围内的视频均已下载或已在队列中')));
      return;
    }
    final selection = await showDialog<_EpisodeRangeSelection>(
      context: context,
      builder: (_) => _EpisodeRangeSelectDialog(
        episodes: episodes,
        existingNumbers: _existing,
      ),
    );
    if (selection == null || !mounted) return;
    final inRange = episodes
        .where(
          (episode) =>
              episode.number >= selection.start &&
              episode.number <= selection.end,
        )
        .toList();
    final choices = inRange
        .where((episode) => !_existing.contains(episode.number))
        .toList();
    if (choices.isEmpty) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('第 ${selection.start}–${selection.end} 集均已下载或已在下载列表中'),
        ),
      );
      return;
    }
    final skippedCount = inRange.length - choices.length;
    final picked = choices.take(_maxBatchDownloadCount).toList();
    final firstPicked = picked.first.number;
    final lastPicked = picked.last.number;
    final overLimit = choices.length > _maxBatchDownloadCount;
    final nextStart = overLimit ? choices[_maxBatchDownloadCount].number : null;
    final skippedHint = skippedCount > 0 ? '，已跳过 $skippedCount 集已下载/队列中' : '';
    setState(() {
      _selected
        ..clear()
        ..addAll(picked.map((episode) => episode.number));
      _rangeOverLimit = overLimit;
      _rangeNotice = overLimit
          ? '所选范围共 ${choices.length} 集未下载$skippedHint，超过单次 $_maxBatchDownloadCount 集上限；已先选第 $firstPicked–$lastPicked 集，加入下载后可再从第 $nextStart 集起选下一批。'
          : '已选中第 $firstPicked–$lastPicked 集（共 ${picked.length} 集$skippedHint）。';
    });
  }

  void _toggle(Episode episode) {
    if (_existing.contains(episode.number)) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('第 ${episode.number} 集已下载或已在下载列表中')),
      );
      return;
    }
    if (!_selected.contains(episode.number) &&
        _selected.length >= _maxBatchDownloadCount) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('一次最多加入 $_maxBatchDownloadCount 集，请分批下载')),
      );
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
          _rangeNotice = null;
          _rangeOverLimit = false;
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
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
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
                key: const ValueKey('download-select-range'),
                onPressed: _submitting || selectableEmpty
                    ? null
                    : _selectByRange,
                child: const Text('按范围选择'),
              ),
              TextButton(
                onPressed: _submitting || _selected.isEmpty
                    ? null
                    : () => setState(() {
                        _selected.clear();
                        _rangeNotice = null;
                        _rangeOverLimit = false;
                      }),
                child: Text(widget.embedded ? '清空' : '取消全选'),
              ),
              TextButton(
                onPressed: _submitting || selectableEmpty
                    ? null
                    : () => _select(episodes.where((episode) => !episode.vip)),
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
                  const DropdownMenuItem(value: 0, child: Text('自动 · 高清')),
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
          padding: EdgeInsets.symmetric(horizontal: widget.embedded ? 10 : 18),
          child: Text(
            '保存源站原始视频；指定画质不可用时自动使用可用版本。',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12,
            ),
          ),
        ),
        if (_rangeNotice != null)
          Padding(
            padding: EdgeInsets.fromLTRB(
              widget.embedded ? 10 : 18,
              6,
              widget.embedded ? 10 : 18,
              0,
            ),
            child: Container(
              key: const ValueKey('download-range-notice'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: _rangeOverLimit
                    ? Theme.of(
                        context,
                      ).colorScheme.tertiaryContainer.withValues(alpha: 0.45)
                    : Theme.of(context).colorScheme.surfaceContainerHighest
                          .withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                _rangeNotice!,
                style: TextStyle(
                  color: _rangeOverLimit
                      ? Theme.of(context).colorScheme.onTertiaryContainer
                      : Theme.of(context).colorScheme.onSurface,
                  fontSize: 12,
                  height: 1.35,
                ),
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

class _EpisodeRangeSelectDialog extends StatefulWidget {
  const _EpisodeRangeSelectDialog({
    required this.episodes,
    required this.existingNumbers,
  });

  final List<Episode> episodes;
  final Set<int> existingNumbers;

  @override
  State<_EpisodeRangeSelectDialog> createState() =>
      _EpisodeRangeSelectDialogState();
}

class _EpisodeRangeSelectDialogState extends State<_EpisodeRangeSelectDialog> {
  late final int _minEpisode;
  late final int _maxEpisode;
  late final TextEditingController _startController;
  late final TextEditingController _endController;
  bool _toLast = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final numbers = widget.episodes.map((episode) => episode.number);
    _minEpisode = numbers.reduce(math.min);
    _maxEpisode = numbers.reduce(math.max);
    final firstSelectable = widget.episodes.firstWhere(
      (episode) => !widget.existingNumbers.contains(episode.number),
      orElse: () => widget.episodes.first,
    );
    _startController = TextEditingController(text: '${firstSelectable.number}');
    _endController = TextEditingController();
  }

  @override
  void dispose() {
    _startController.dispose();
    _endController.dispose();
    super.dispose();
  }

  ({int? start, int? end, List<Episode> inRange, List<Episode> available})
  _preview() {
    final start = int.tryParse(_startController.text.trim());
    final end = _toLast
        ? _maxEpisode
        : int.tryParse(_endController.text.trim());
    if (start == null || end == null || start <= 0 || end <= 0 || start > end) {
      return (start: start, end: end, inRange: const [], available: const []);
    }
    final inRange = widget.episodes
        .where((episode) => episode.number >= start && episode.number <= end)
        .toList();
    final available = inRange
        .where((episode) => !widget.existingNumbers.contains(episode.number))
        .toList();
    return (start: start, end: end, inRange: inRange, available: available);
  }

  void _submit() {
    final start = int.tryParse(_startController.text.trim());
    if (start == null || start <= 0) {
      setState(() => _error = '请输入有效的起始集数');
      return;
    }
    final end = _toLast
        ? _maxEpisode
        : int.tryParse(_endController.text.trim());
    if (end == null || end <= 0) {
      setState(() => _error = '请输入有效的结束集数，或勾选「最后一集」');
      return;
    }
    if (start > end) {
      setState(() => _error = '起始集不能大于结束集');
      return;
    }
    final inRange = widget.episodes
        .where((episode) => episode.number >= start && episode.number <= end)
        .toList();
    if (inRange.isEmpty) {
      setState(
        () =>
            _error = '第 $start–$end 集范围内没有可选分集（共第 $_minEpisode–$_maxEpisode 集）',
      );
      return;
    }
    final available = inRange
        .where((episode) => !widget.existingNumbers.contains(episode.number))
        .toList();
    if (available.isEmpty) {
      setState(() => _error = '第 $start–$end 集均已下载或已在下载列表中');
      return;
    }
    Navigator.pop(
      context,
      _EpisodeRangeSelection(start: start, end: end, toLast: _toLast),
    );
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview();
    final skippedCount = preview.inRange.length - preview.available.length;
    final colors = Theme.of(context).colorScheme;
    Widget? previewWidget;
    if (preview.available.isNotEmpty) {
      final firstPicked = preview.available.first.number;
      final overLimit = preview.available.length > _maxBatchDownloadCount;
      final lastPicked = overLimit
          ? preview.available[_maxBatchDownloadCount - 1].number
          : preview.available.last.number;
      final nextBatchStart = overLimit
          ? preview.available[_maxBatchDownloadCount].number
          : null;
      final skippedText = skippedCount > 0
          ? '，自动跳过 $skippedCount 集已下载/队列中'
          : '';
      previewWidget = Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: overLimit
              ? colors.tertiaryContainer.withValues(alpha: 0.45)
              : colors.surfaceContainerHighest.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          overLimit
              ? '该范围共 ${preview.available.length} 集未下载$skippedText，超过单次 $_maxBatchDownloadCount 集上限。应用后将先选第 $firstPicked–$lastPicked 集（$_maxBatchDownloadCount 集），加入下载后再从第 $nextBatchStart 集起分批选择。'
              : '将选中第 $firstPicked–$lastPicked 集（共 ${preview.available.length} 集$skippedText）。',
          style: TextStyle(
            fontSize: 12,
            height: 1.4,
            color: overLimit ? colors.onTertiaryContainer : colors.onSurface,
          ),
        ),
      );
    }

    return AlertDialog(
      title: const Text('按范围选择'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '当前共 ${widget.episodes.length} 集（第 $_minEpisode–$_maxEpisode 集），仅勾选尚未下载且未加入队列的分集。',
              style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('download-range-start'),
                    controller: _startController,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: '起始集',
                      isDense: true,
                    ),
                    onChanged: (_) => setState(() => _error = null),
                    onSubmitted: (_) => _submit(),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10),
                  child: Text('至'),
                ),
                Expanded(
                  child: TextField(
                    key: const ValueKey('download-range-end'),
                    controller: _endController,
                    enabled: !_toLast,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      labelText: '结束集',
                      hintText: _toLast ? '第 $_maxEpisode 集' : '$_maxEpisode',
                      isDense: true,
                    ),
                    onChanged: (_) => setState(() => _error = null),
                    onSubmitted: (_) => _submit(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            CheckboxListTile(
              key: const ValueKey('download-range-to-last'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text('结束集选为最后一集（第 $_maxEpisode 集）'),
              value: _toLast,
              onChanged: (checked) => setState(() {
                _toLast = checked ?? false;
                _error = null;
              }),
            ),
            if (_error != null) ...[
              const SizedBox(height: 4),
              Text(
                _error!,
                style: TextStyle(fontSize: 12, color: colors.error),
              ),
            ] else if (previewWidget != null) ...[
              const SizedBox(height: 6),
              previewWidget,
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const ValueKey('download-range-apply'),
          onPressed: _submit,
          child: const Text('应用'),
        ),
      ],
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
  final message = added == 0 ? '所选集数已在下载列表中' : '已加入 $added 集，已有任务自动跳过';
  final action = navigator == null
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
        );
  if (added > 0) {
    AppToast.success(
      context,
      message,
      duration: const Duration(seconds: 3),
      action: action,
    );
  } else {
    AppToast.show(
      context,
      message,
      duration: const Duration(seconds: 3),
      action: action,
    );
  }
}
