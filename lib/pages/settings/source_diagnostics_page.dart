import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:THLRedLook/core/diagnostics/diagnostic_log_exporter.dart';
import 'package:THLRedLook/core/diagnostics/network_egress_lookup.dart';
import 'package:THLRedLook/core/diagnostics/source_diagnostic_runner.dart';
import 'package:THLRedLook/core/diagnostics/source_diagnostics.dart';
import 'package:THLRedLook/core/engine/dart_core_engine.dart';
import 'package:THLRedLook/core/js/hongguo_guest_session.dart';
import 'package:THLRedLook/core/js/js_source_presets.dart';
import 'package:THLRedLook/core/js/js_source_service.dart';
import 'package:THLRedLook/utils/theme/app_colors.dart';
import 'package:THLRedLook/views/diagnostics/diagnostic_entry_card.dart';
import 'package:THLRedLook/views/diagnostics/diagnostic_stat_pill.dart';

class SourceDiagnosticsPage extends StatefulWidget {
  const SourceDiagnosticsPage({super.key, this.diagnostics});
  final SourceDiagnostics? diagnostics;

  @override
  State<SourceDiagnosticsPage> createState() => _SourceDiagnosticsPageState();
}

class _SourceDiagnosticsPageState extends State<SourceDiagnosticsPage> {
  late final recorder = widget.diagnostics ?? SourceDiagnostics.shared;
  final runner = SourceDiagnosticRunner.shared;
  String version = '版本信息读取中';
  late final Future<void> _metadata;
  bool _exporting = false;
  bool _resettingGuest = false;
  String sourceId = '';
  String sourceName = '数据源状态读取中';
  String sourceVersion = '';
  String sourceOrigin = '';
  String sourceHash = '';

  @override
  void initState() {
    super.initState();
    _metadata = _loadMetadata();
    recorder.refreshNetworkEgress().ignore();
  }

  Future<void> _loadMetadata() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) {
        setState(() => version = '${info.version}+${info.buildNumber}');
      }
    } catch (_) {
      if (mounted) {
        setState(() => version = '1.0.0（构建号读取失败）');
      }
    }

    final service = JsSourceService.current;
    final activeId = service?.activeSourceId.trim() ?? '';
    final activeMeta = service?.activeSource;

    if (DartCoreEngine.instance.isInitialized) {
      try {
        final inspect = await DartCoreEngine.instance.dispatch({
          'action': 'jsSource.inspect',
          'source': activeId,
        });
        final inspectedId =
            (inspect['sourceId'] as String?)?.trim() ?? activeId;
        final meta = inspect['meta'] as Map?;
        final inspectedName =
            (meta?['name'] as String?)?.trim() ?? activeMeta?.name.trim() ?? '';
        final inspectedVersion =
            (meta?['version'] as String?)?.trim() ??
            activeMeta?.version.trim() ??
            '';
        final inspectedHash = (inspect['sha256'] as String?)?.trim() ?? '';
        final inspectedOrigin = (inspect['origin'] as String?)?.trim() ?? '';
        if (mounted) {
          setState(() {
            sourceId = inspectedId;
            sourceName = inspectedName.isNotEmpty
                ? inspectedName
                : (inspectedId.isNotEmpty ? inspectedId : '未导入数据源');
            sourceVersion = inspectedVersion;
            sourceOrigin = inspectedOrigin.isNotEmpty
                ? inspectedOrigin
                : (inspectedId.isEmpty ? 'none' : 'custom');
            sourceHash = inspectedHash;
          });
        }
        return;
      } catch (_) {}
    }

    if (service != null && activeId.isNotEmpty) {
      if (mounted) {
        setState(() {
          sourceId = activeId;
          sourceName = activeMeta?.name.trim().isNotEmpty == true
              ? activeMeta!.name.trim()
              : activeId;
          sourceVersion = activeMeta?.version.trim() ?? '';
          sourceOrigin = activeId == 'hongguo' ? 'imported' : 'custom';
        });
      }
      if (activeId != 'hongguo') return;
    } else if (service != null && service.sources.isEmpty) {
      if (mounted) {
        setState(() {
          sourceId = '';
          sourceName = '未导入数据源';
          sourceVersion = '';
          sourceOrigin = 'none';
          sourceHash = '';
        });
      }
      return;
    }

    try {
      final preset = findPresetSource('hongguo');
      if (preset != null) {
        final bytes = await rootBundle.load(preset.assetPath);
        if (mounted) {
          setState(() {
            sourceId = preset.id;
            sourceName = preset.name;
            sourceOrigin = 'bundled';
            sourceHash = sha256
                .convert(Uint8List.sublistView(bytes))
                .toString();
          });
        }
        return;
      }
    } catch (_) {}

    if (mounted) {
      setState(() {
        sourceId = '';
        sourceName = '未内置 / 未导入数据源';
        sourceVersion = '';
        sourceOrigin = 'none';
        sourceHash = '';
      });
    }
  }

  Future<void> _resetGuestSession() async {
    if (_resettingGuest || runner.running) return;
    setState(() => _resettingGuest = true);
    try {
      if (DartCoreEngine.instance.isInitialized) {
        try {
          await DartCoreEngine.instance.dispatch({
            'action': 'jsSource.resetOfficial',
          });
        } catch (_) {}
      }
      await HongguoGuestSession.shared.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('已重置官方数据源与游客设备凭证（追剧、历史与下载已保留），请重试播放或检测'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _resettingGuest = false);
    }
  }

  String _buildReportText() => recorder.report(
    version: version,
    sourceHash: sourceHash,
    sourceId: sourceId,
    sourceName: sourceName,
    sourceVersion: sourceVersion,
    sourceOrigin: sourceOrigin,
  );

  Future<void> _copy() async {
    await _metadata;
    await Clipboard.setData(ClipboardData(text: _buildReportText()));
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已复制详细脱敏诊断报告')));
    }
  }

  Future<void> _export() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      await _metadata;
      final completed = await DiagnosticLogExporter.export(_buildReportText());
      if (mounted && completed) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('已完成诊断日志导出')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('日志导出失败，请重试；也可复制报告')));
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  String get _sourceHeaderTitle {
    if (sourceId.isEmpty) return sourceName;
    if (sourceName.isEmpty || sourceName == sourceId) return sourceId;
    return '$sourceName ($sourceId)';
  }

  String get _sourceBadgeText {
    final originLabel = switch (sourceOrigin) {
      'bundled' => '内置',
      'imported' => '导入',
      'custom' => '自定义',
      _ => '未导入',
    };
    if (sourceHash.isEmpty) {
      return sourceOrigin == 'none' ? '未内置 · 尚未导入' : '$originLabel · 指纹未读取';
    }
    final shortHash = sourceHash.length >= 12
        ? sourceHash.substring(0, 12)
        : sourceHash;
    final ver = sourceVersion.isNotEmpty ? 'v$sourceVersion · ' : '';
    return '$originLabel · ${ver}SHA256 $shortHash';
  }

  bool get _showGuestResetAction {
    if (sourceId == 'hongguo') return true;
    final service = JsSourceService.current;
    if (service == null) return true;
    return service.sources.any((s) => s.id == 'hongguo');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text('数据源诊断'),
        actions: [
          IconButton(
            tooltip: '复制详细诊断报告',
            onPressed: _copy,
            icon: const Icon(Icons.copy_rounded),
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: Listenable.merge([recorder, runner]),
        builder: (context, _) {
          final entries = recorder.entries.reversed.toList();
          final failures = entries.where((e) => e.failed).toList();
          final successes = entries.where((e) => !e.failed).toList();

          return ListView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
            children: [
              // 1. 顶部基础信息与指纹卡片
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isDark
                      ? AppColors.glassCapsuleDarkTop
                      : colors.surfaceContainer,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isDark
                        ? AppColors.whiteWithAlpha(0.08)
                        : colors.outlineVariant.withValues(alpha: 0.3),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.network_check_rounded,
                              color: AppColors.hongguoRed,
                              size: 22,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _sourceHeaderTitle,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.hongguoRed.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: AppColors.hongguoRed.withValues(
                                alpha: 0.3,
                              ),
                              width: 0.8,
                            ),
                          ),
                          child: Text(
                            _sourceBadgeText,
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.hongguoRed,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '应用版本 $version · 保留最近 60 条脱敏记录。主动检测使用当前激活数据源与运行时会话。排查播放问题时，请先复现，再导出报告。报告不会自动上传。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      recorder.networkEgress?.summary ?? '出口 IP：正在检测…',
                      key: const ValueKey('source-diagnostics-egress'),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${NetworkEgressResult.notice} 来源：${recorder.networkEgress?.provider ?? 'IP.SB / IPWho.is'}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 2. 操作按钮行
              Wrap(
                spacing: 12,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton.icon(
                    key: const ValueKey('source-diagnostics-run'),
                    onPressed: runner.running ? null : runner.run,
                    icon: runner.running
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.white,
                            ),
                          )
                        : const Icon(Icons.play_arrow_rounded),
                    label: Text(runner.running ? '检测中…' : '开始检测'),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.hongguoRed,
                      foregroundColor: AppColors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey('source-diagnostics-copy'),
                    onPressed: _copy,
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: const Text('复制报告'),
                    style: OutlinedButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey('source-diagnostics-export'),
                    onPressed: _exporting ? null : _export,
                    icon: _exporting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.ios_share_rounded, size: 18),
                    label: Text(_exporting ? '导出中…' : '导出日志'),
                  ),
                  if (_showGuestResetAction)
                    TextButton.icon(
                      key: const ValueKey('source-diagnostics-reset-guest'),
                      onPressed: (runner.running || _resettingGuest)
                          ? null
                          : _resetGuestSession,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: Text(_resettingGuest ? '重置中…' : '重置游客会话'),
                    ),
                  TextButton.icon(
                    onPressed: runner.running ? null : recorder.clear,
                    icon: const Icon(Icons.delete_sweep_rounded, size: 18),
                    label: const Text('清空诊断记录'),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // 3. 诊断状态横幅与线性进度条
              if (runner.running) ...[
                const LinearProgressIndicator(),
                const SizedBox(height: 12),
              ],
              Container(
                key: const ValueKey('source-diagnostics-result'),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color:
                      runner.result.contains('失败') ||
                          runner.result.contains('未通过')
                      ? colors.errorContainer.withValues(alpha: 0.35)
                      : (runner.result.contains('完成') ||
                                runner.result.contains('通过')
                            ? AppColors.green.withValues(alpha: 0.12)
                            : (isDark
                                  ? AppColors.glassSurfaceDarkTop
                                  : colors.surfaceContainerLow)),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color:
                        runner.result.contains('失败') ||
                            runner.result.contains('未通过')
                        ? colors.error.withValues(alpha: 0.5)
                        : (runner.result.contains('完成') ||
                                  runner.result.contains('通过')
                              ? AppColors.green.withValues(alpha: 0.4)
                              : colors.outlineVariant.withValues(alpha: 0.2)),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      runner.result.contains('失败') ||
                              runner.result.contains('未通过')
                          ? Icons.error_rounded
                          : (runner.result.contains('完成') ||
                                    runner.result.contains('通过')
                                ? Icons.check_circle_rounded
                                : Icons.info_outline_rounded),
                      color:
                          runner.result.contains('失败') ||
                              runner.result.contains('未通过')
                          ? colors.error
                          : (runner.result.contains('完成') ||
                                    runner.result.contains('通过')
                                ? AppColors.green
                                : colors.primary),
                      size: 22,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        runner.result,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          fontWeight: FontWeight.w600,
                          color:
                              runner.result.contains('失败') ||
                                  runner.result.contains('未通过')
                              ? colors.error
                              : colors.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 4. 统计指标栏（当有记录时展示）
              if (entries.isNotEmpty) ...[
                Row(
                  children: [
                    DiagnosticStatPill(
                      label: '总记录',
                      value: '${entries.length}',
                      color: colors.primary,
                    ),
                    const SizedBox(width: 8),
                    DiagnosticStatPill(
                      label: '正常',
                      value: '${successes.length}',
                      color: AppColors.green,
                    ),
                    const SizedBox(width: 8),
                    DiagnosticStatPill(
                      label: '异常',
                      value: '${failures.length}',
                      color: failures.isNotEmpty
                          ? colors.error
                          : colors.outline,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
              ],

              // 5. 详细记录列表
              if (entries.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 36),
                  child: Center(child: Text('暂无记录，请先复现问题或开始检测。')),
                ),
              for (final entry in entries) DiagnosticEntryCard(entry: entry),
            ],
          );
        },
      ),
    );
  }
}
