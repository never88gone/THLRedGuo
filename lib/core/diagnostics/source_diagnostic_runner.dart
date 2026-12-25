import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import 'package:THLRedLook/core/engine/dart_core_engine.dart';
import 'package:THLRedLook/core/js/catpaw_js_runtime.dart';
import 'package:THLRedLook/core/js/js_source_presets.dart';
import 'package:THLRedLook/core/js/js_source_service.dart';
import 'source_diagnostics.dart';

class DiagnosticSourceTarget {
  const DiagnosticSourceTarget({
    required this.sourceId,
    required this.sourceName,
    required this.script,
    this.version = '',
    this.origin = '',
  });

  final String sourceId;
  final String sourceName;
  final String script;
  final String version;
  final String origin;

  String get displayLabel {
    final name = sourceName.trim();
    if (name.isEmpty) return sourceId.isEmpty ? '当前数据源' : sourceId;
    if (sourceId.isEmpty || name == sourceId) return name;
    return '$name ($sourceId)';
  }

  String get sha256Hex =>
      script.isEmpty ? '' : sha256.convert(utf8.encode(script)).toString();
}

class SourceDiagnosticRunner extends ChangeNotifier {
  static final shared = SourceDiagnosticRunner();
  SourceDiagnosticRunner({
    this.diagnostics,
    this.runtimeFactory,
    this.scriptLoader,
    this.sourceResolver,
  });
  final SourceDiagnostics? diagnostics;
  final CatPawJsRuntime Function(SourceDiagnostics, String)? runtimeFactory;
  final Future<String> Function()? scriptLoader;
  final Future<DiagnosticSourceTarget?> Function()? sourceResolver;
  bool running = false;
  String result = '尚未检测';
  int successCount = 0;
  int failureCount = 0;

  Future<DiagnosticSourceTarget> _resolveTarget() async {
    if (scriptLoader != null) {
      final script = await scriptLoader!();
      return DiagnosticSourceTarget(
        sourceId: 'custom',
        sourceName: '当前数据源',
        script: script,
      );
    }
    if (sourceResolver != null) {
      final target = await sourceResolver!();
      if (target == null || target.script.trim().isEmpty) {
        throw const CatPawSourceFailure(
          '当前尚未导入或激活任何可用数据源，请先在「数据源管理」中导入后重试',
          code: 'SOURCE_UNAVAILABLE',
        );
      }
      return target;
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
        final script = inspect['script'] as String? ?? '';
        final meta = inspect['meta'] as Map?;
        final name =
            (meta?['name'] as String?)?.trim() ??
            activeMeta?.name.trim() ??
            inspectedId;
        final version =
            (meta?['version'] as String?)?.trim() ??
            activeMeta?.version.trim() ??
            '';
        final origin = (inspect['origin'] as String?)?.trim() ?? '';
        if (inspectedId.isNotEmpty && script.trim().isNotEmpty) {
          return DiagnosticSourceTarget(
            sourceId: inspectedId,
            sourceName: name,
            script: script,
            version: version,
            origin: origin,
          );
        }
        if (service != null && service.sources.isEmpty) {
          throw const CatPawSourceFailure(
            '当前尚未导入任何数据源，请先在「数据源管理」中导入后重试',
            code: 'SOURCE_UNAVAILABLE',
          );
        }
      } catch (e) {
        if (e is CatPawSourceFailure) rethrow;
      }
    }

    final presetId = activeId.isNotEmpty ? activeId : 'hongguo';
    final preset = findPresetSource(presetId);
    if (preset != null) {
      try {
        final script = await preset.loadScript();
        if (script.trim().isNotEmpty) {
          return DiagnosticSourceTarget(
            sourceId: preset.id,
            sourceName: preset.name,
            script: script,
            origin: 'bundled',
          );
        }
      } catch (_) {}
    }

    throw const CatPawSourceFailure(
      '当前未内置且尚未导入任何可用数据源，请先在「数据源管理」中导入后重试',
      code: 'SOURCE_UNAVAILABLE',
    );
  }

  Future<void> run() async {
    if (running) return;
    running = true;
    successCount = 0;
    failureCount = 0;
    result = '正在执行网络连接、JS引擎、搜索、详情与播放解析全链路诊断…';
    notifyListeners();

    final recorder = diagnostics ?? SourceDiagnostics.shared;
    final network = recorder.refreshNetworkEgress(force: true);
    final context = '主动检测 ${DateTime.now().toUtc().toIso8601String()}';
    CatPawJsRuntime? runtime;

    var currentStage = 'JS 脚本与引擎初始化';
    final stopwatch = Stopwatch()..start();

    try {
      // 1. 解析当前激活数据源并初始化 JS 引擎
      currentStage = 'JS 脚本与引擎初始化';
      stopwatch.reset();
      stopwatch.start();
      final target = await _resolveTarget();
      final isOfficialSource = target.sourceId == 'hongguo';
      runtime =
          runtimeFactory?.call(recorder, context) ??
          CatPawJsRuntime(null, recorder, context, isOfficialSource);
      await runtime.init(target.script);
      successCount++;
      final hashShort = target.sha256Hex.length >= 12
          ? target.sha256Hex.substring(0, 12)
          : target.sha256Hex;
      recorder.add(
        SourceDiagnosticEntry(
          at: DateTime.now().toUtc(),
          context: context,
          stage: currentStage,
          elapsedMs: stopwatch.elapsedMilliseconds,
          count: 1,
          sessionStatus:
              '${target.displayLabel}${hashShort.isNotEmpty ? ' · SHA256 $hashShort' : ''}',
        ),
      );

      // 2. 搜索第一页探测
      currentStage = '短剧搜索与检索';
      stopwatch.reset();
      stopwatch.start();
      final first = await runtime.search('短剧');
      if (first.list.isEmpty) {
        throw const CatPawSourceFailure(
          '诊断搜索未取得短剧样本，尚未验证分页、详情与播放解析',
          code: 'SEARCH_EMPTY',
        );
      }
      successCount++;
      recorder.add(
        SourceDiagnosticEntry(
          at: DateTime.now().toUtc(),
          context: context,
          stage: currentStage,
          elapsedMs: stopwatch.elapsedMilliseconds,
          count: first.list.length,
        ),
      );

      // 3. 搜索分页探测（若支持分页）
      if (first.hasMore) {
        currentStage = '搜索分页与游标';
        stopwatch.reset();
        stopwatch.start();
        final next = await runtime.search('短剧', page: 2);
        successCount++;
        recorder.add(
          SourceDiagnosticEntry(
            at: DateTime.now().toUtc(),
            context: context,
            stage: currentStage,
            elapsedMs: stopwatch.elapsedMilliseconds,
            count: next.list.length,
          ),
        );
      }

      // 4. 详情与分集数据探测
      CatPawDetailResult? detailResult;
      String sampleVodId = '';
      if (first.list.isNotEmpty) {
        currentStage = '剧集详情与分集解析';
        stopwatch.reset();
        stopwatch.start();

        final candidates = <String>[];
        for (final item in first.list) {
          final id = item['vod_id']?.toString() ?? '';
          if (id.isEmpty) continue;
          final total = (item['vod_total'] as num?)?.toInt() ?? 0;
          final remarks = item['vod_remarks']?.toString() ?? '';
          if (total > 0 || (remarks.contains('集') && !remarks.contains('0集'))) {
            candidates.add(id);
          }
        }
        if (candidates.isEmpty) {
          for (final item in first.list) {
            final id = item['vod_id']?.toString() ?? '';
            if (id.isNotEmpty) candidates.add(id);
          }
        }

        CatPawSourceFailure? lastFailure;
        for (final candId in candidates.take(3)) {
          try {
            final res = await runtime.detail(candId);
            final playUrl = res.vod['vod_play_url']?.toString() ?? '';
            if (playUrl.isNotEmpty) {
              detailResult = res;
              sampleVodId = candId;
              break;
            }
          } catch (e) {
            if (e is CatPawSourceFailure) {
              lastFailure = e;
            }
          }
        }

        if (detailResult == null) {
          throw lastFailure ??
              const CatPawSourceFailure(
                '剧集详情返回的数据中缺少分集播放列表 (vod_play_url 为空)',
                code: 'MISSING_EPISODE',
              );
        }

        successCount++;
        recorder.add(
          SourceDiagnosticEntry(
            at: DateTime.now().toUtc(),
            context: context,
            stage: currentStage,
            elapsedMs: stopwatch.elapsedMilliseconds,
            count: 1,
          ),
        );
      }

      // 5. 播放流解析探针测试
      currentStage = '播放流媒体解析探针';
      stopwatch.reset();
      final playUrl = detailResult?.vod['vod_play_url']?.toString() ?? '';
      final firstEpisode = playUrl.split(r'$$$').first.split('#').first.trim();
      final dollarIndex = firstEpisode.indexOf(r'$');
      final episodeId =
          (dollarIndex >= 0
                  ? firstEpisode.substring(dollarIndex + 1)
                  : firstEpisode)
              .trim();
      if (sampleVodId.isEmpty || episodeId.isEmpty) {
        throw CatPawSourceFailure.playback('MISSING_EPISODE');
      }
      final playResult = await runtime.play('play', episodeId);
      if (playResult.url.trim().isEmpty) {
        throw CatPawSourceFailure.playback(
          playResult.errorCode.isEmpty ? 'NO_STREAM_URL' : playResult.errorCode,
        );
      }
      successCount++;
      recorder.add(
        SourceDiagnosticEntry(
          at: DateTime.now().toUtc(),
          context: context,
          stage: currentStage,
          elapsedMs: stopwatch.elapsedMilliseconds,
          count: 1,
        ),
      );

      result =
          '检测完成（${target.displayLabel}）：脚本、搜索${first.hasMore ? '、分页' : ''}、详情、播放解析通过';
    } catch (error) {
      failureCount++;
      final analysis = SourceDiagnostics.analyzeError(error);
      recorder.add(
        SourceDiagnosticEntry(
          at: DateTime.now().toUtc(),
          context: context,
          stage: currentStage,
          elapsedMs: stopwatch.elapsedMilliseconds,
          errorCategory: analysis.category,
          errorTitle: analysis.title,
          errorMessage: analysis.message,
          advice: analysis.advice,
          errorCode: analysis.code,
        ),
      );
      result =
          '检测失败：【$currentStage】阶段发生【${analysis.title}】\n失败原因：${analysis.message}';
    } finally {
      await network.catchError((Object _) {});
      try {
        runtime?.dispose();
      } catch (_) {}
      running = false;
      notifyListeners();
    }
  }
}
