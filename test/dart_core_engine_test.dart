import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:THLRedLook/core/diagnostics/network_egress_lookup.dart';
import 'package:THLRedLook/core/diagnostics/source_diagnostic_runner.dart';
import 'package:THLRedLook/core/diagnostics/source_diagnostics.dart';
import 'package:THLRedLook/core/engine/dart_core_engine.dart';
import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/js/catpaw_js_runtime.dart';
import 'package:THLRedLook/core/js/hongguo_guest_session.dart';
import 'package:THLRedLook/views/diagnostics/diagnostic_entry_card.dart';
import 'package:THLRedLook/core/player/playback_diagnostics.dart';
import 'package:THLRedLook/core/player/playback_loader.dart';
import 'package:THLRedLook/core/player/playback_recovery.dart';
import 'package:THLRedLook/core/sources/source_reset_coordinator.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/views/browser/catalog_browser.dart';

class _ConfigurationFailureRepository extends AppRepository {
  @override
  Future<CatalogPage> catalog(
    String source, {
    int page = 1,
    String query = '',
    String category = '',
    bool force = false,
  }) async {
    throw AppFailure('数据源缺少配置', code: 'SOURCE_CONFIGURATION_MISSING');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _RecoveryRepository extends AppRepository {
  final pending = <String, Completer<PlaybackPlan>>{};
  final released = <String>[];
  int cancellations = 0;
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
  @override
  Future<PlaybackPlan> resolve(
    Drama drama,
    Episode episode, {
    int quality = 0,
  }) => (pending[drama.id] ??= Completer<PlaybackPlan>()).future;
  @override
  Future<void> cancelPlayback() async {
    cancellations++;
  }

  @override
  Future<void> release(String session) async {
    released.add(session);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('数据源运行环境与游客隔离', () {
    const old = '{"iid":"10000000001","device_id":"10000000002"}';
    const newer = '{"iid":"10000000003","device_id":"10000000004"}';
    const script = r"""
var spider = {
  meta: {id:'hongguo',name:'测试'},
  home: async function(){return {};},
  detail: async function(){
    await fetch('https://synthetic.test/pending');
    __native_save_device(JSON.stringify({iid:'10000000001',device_id:'10000000002'}));
    return {vod_play_url:'第一集$example'};
  },
  play: async function(flag,id){
    if(flag === 'batch'){
      for(let i=0;i<Number(id);i++){
        try { await fetch('https://synthetic.fqnovel.com/video_model/test'); } catch (_) {}
      }
    }
    return {url:'',error:'EMPTY_RESPONSE'};
  }
};
""";
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      rootBundle.evict('assets/sources/hongguo.js');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMessageHandler('flutter/assets', (data) async {
        final key = utf8.decode(
          data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        );
        if (key != 'assets/sources/hongguo.js') return null;
        return ByteData.sublistView(utf8.encode(script));
      });
      addTearDown(() {
        messenger.setMockMessageHandler('flutter/assets', null);
        rootBundle.evict('assets/sources/hongguo.js');
      });
    });

    test('在途详情不能把更新后的游客记录回滚', () async {
      final sessions = HongguoGuestSession()..accept(old);
      await sessions.pendingWrites;
      final started = Completer<void>();
      final reply = Completer<http.Response>();
      final client = MockClient((_) {
        started.complete();
        return reply.future;
      });
      final runtime = CatPawJsRuntime.configured(
        client: client,
        guestSessions: sessions,
      );
      addTearDown(client.close);
      addTearDown(runtime.dispose);
      await runtime.init(script);
      final pending = runtime.detail('1');
      await started.future.timeout(const Duration(seconds: 5));
      sessions.accept(newer);
      reply.complete(http.Response('{}', 200));
      await pending;
      await sessions.pendingWrites;
      expect(sessions.value == newer, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(HongguoGuestSession.sessionKey) == newer, isTrue);
    });

    for (final batch in [4, 8]) {
      test('同一轮$batch次空响应且其他环境刚更新会话时，只重新执行一次', () async {
        final sessions = HongguoGuestSession()..accept(old);
        await sessions.pendingWrites;
        var calls = 0;
        final client = MockClient((_) async {
          calls++;
          if (calls == batch) sessions.accept(newer);
          return http.Response('', 200);
        });
        final runtime = CatPawJsRuntime.configured(
          client: client,
          guestSessions: sessions,
        );
        addTearDown(client.close);
        addTearDown(runtime.dispose);
        await runtime.init(script);
        final result = await runtime.play('batch', '$batch');
        await sessions.pendingWrites;
        expect(result.errorCode, 'EMPTY_RESPONSE');
        expect(calls, batch * 2);
        expect(sessions.value == newer, isTrue);
      });
    }

    for (final mode in ['会话未变', '混有拒绝', '混有网络错误']) {
      test('空响应$mode时不额外取流', () async {
        final sessions = HongguoGuestSession()..accept(old);
        await sessions.pendingWrites;
        var calls = 0;
        final client = MockClient((_) async {
          calls++;
          if (calls == 1 && mode != '会话未变') sessions.accept(newer);
          if (calls == 5 && mode == '混有网络错误') {
            throw const SocketException('offline');
          }
          return http.Response('', calls == 5 && mode == '混有拒绝' ? 403 : 200);
        });
        final runtime = CatPawJsRuntime.configured(
          client: client,
          guestSessions: sessions,
        );
        addTearDown(client.close);
        addTearDown(runtime.dispose);
        await runtime.init(script);
        await runtime.play('batch', '5');
        await sessions.pendingWrites;
        expect(calls, 5);
      });
    }

    test('旧存储中的无时间戳记录不能覆盖已知时间的新游客', () async {
      final sessions = HongguoGuestSession()..accept(newer);
      await sessions.pendingWrites;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(HongguoGuestSession.sessionKey, old);
      expect(await sessions.refresh(), isFalse);
      expect(sessions.value == newer, isTrue);
    });

    test('历史版本的异常存储类型不会导致初始化失败或游客回退', () async {
      SharedPreferences.setMockInitialValues({
        HongguoGuestSession.sessionKey: true,
        HongguoGuestSession.createdKey: 'invalid',
      });
      final when = DateTime.fromMillisecondsSinceEpoch(10000);
      final sessions = HongguoGuestSession(now: () => when);
      await sessions.preload();
      expect(sessions.value, isNull);
      sessions.accept(newer);
      await sessions.pendingWrites;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(HongguoGuestSession.sessionKey, old);
      expect(await sessions.refresh(), isFalse);
      await prefs.setInt(HongguoGuestSession.createdKey, 10000);
      expect(await sessions.refresh(), isFalse);
      expect(sessions.value == newer, isTrue);
      await prefs.setInt(HongguoGuestSession.createdKey, 10001);
      expect(await sessions.refresh(), isTrue);
      expect(sessions.value == old, isTrue);
    });

    test('同名非内置脚本不能读取或替换持久游客', () async {
      final sessions = HongguoGuestSession()..accept(newer);
      await sessions.pendingWrites;
      final client = MockClient((_) async => http.Response('{}', 200));
      final runtime = CatPawJsRuntime.configured(
        client: client,
        guestSessions: sessions,
      );
      addTearDown(client.close);
      addTearDown(runtime.dispose);
      await runtime.init('''
$script
spider.home = async () => ({class: globalThis.__hongguoCachedDevice ? [{type_id: 'unexpected'}] : []});
''');
      expect(runtime.sourceStatus, contains('与内置脚本不同'));
      expect((await runtime.home()).classes, isEmpty);
      await runtime.detail('1');
      await sessions.pendingWrites;
      expect(sessions.value == newer, isTrue);
    });

    test('不同运行环境共享首个有效游客，重复保存不改变修订号', () async {
      final sessions = HongguoGuestSession();
      final client = MockClient((_) async => http.Response('{}', 200));
      addTearDown(client.close);
      for (final scope in ['详情', '播放']) {
        final runtime = CatPawJsRuntime.configured(
          client: client,
          guestSessions: sessions,
          diagnosticContext: scope,
        );
        addTearDown(runtime.dispose);
        await runtime.init(script);
        await runtime.detail('1');
        await sessions.pendingWrites;
        expect(sessions.value == old, isTrue);
        expect(sessions.revision, 1);
      }
    });

    testWidgets('窄屏可查看取流失败的完整错误码和运行环境', (tester) async {
      final entry = SourceDiagnosticEntry(
        at: DateTime.now(),
        context: '正式播放',
        stage: '播放取流（排队 12ms）',
        elapsedMs: 1356,
        errorCode: 'SOURCE_CONFIGURATION_MISSING',
        sessionStatus: '内置脚本一致；原生配置桥接未注册；未载入游客会话',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 280,
              child: SingleChildScrollView(
                child: DiagnosticEntryCard(entry: entry),
              ),
            ),
          ),
        ),
      );
      expect(find.text(entry.errorCode), findsOneWidget);
      expect(find.textContaining(entry.sessionStatus), findsOneWidget);
    });

    test('运行记录明确区分首页、详情、取流，并且不导出设备标识', () async {
      final sessions = HongguoGuestSession()..accept(old);
      await sessions.pendingWrites;
      final diagnostics = SourceDiagnostics();
      final client = MockClient((_) async => http.Response('{}', 200));
      final runtime = CatPawJsRuntime.configured(
        client: client,
        guestSessions: sessions,
        recorder: diagnostics,
      );
      addTearDown(client.close);
      addTearDown(runtime.dispose);
      await runtime.init(script);
      await runtime.search('查询');
      expect(diagnostics.entries.single.sessionStatus, contains('内置脚本一致'));
      diagnostics.clear();
      await runtime.home();
      await runtime.detail('1');
      await runtime.play('', '1');
      await sessions.pendingWrites;
      final entries = diagnostics.entries;
      expect(entries.map((e) => e.stage.split('（').first), [
        '首页分类',
        '详情解析',
        '播放取流',
      ]);
      expect(entries.last.errorCode, 'EMPTY_RESPONSE');
      final report = diagnostics.report(version: '1.0.0', sourceHash: 'test');
      expect(report, isNot(contains('10000000002')));
      expect(report, contains('游客会话'));
      expect(report, contains('内置脚本一致'));
    });
  });

  group('切季播放恢复与 JS 响应解析回归', () {
    test('旧记录的剧集编号在详情、播放、预加载和交接中一致', () async {
      final engine = DartCoreEngine.instance;
      final loaded = await engine.dispatch({
        'action': 'jsSource.load',
        'fileName': 'hongguo.js',
        'script': r"""
var spider = {
  meta: {id:'hongguo',name:'测试'},
  detail: async id => ({vod_name:id,vod_play_url:'1#2'}),
  play: async (flag,id,flags) => ({
    error: flags[0].seriesId === '7688558312157088793' && id === '7688558312157088793_2' ? 'CHECKED' : 'WRONG_SERIES'
  })
};
""",
      });
      expect(loaded['ok'], isTrue);
      const series = '7688558312157088793';
      for (final id in [
        series,
        'hongguo_$series',
        'hongguo:$series',
        'hongguo:hongguo_$series',
      ]) {
        final drama = {'source': 'hongguo', 'id': id};
        final detail = await engine.dispatch({
          'action': 'detail',
          'drama': drama,
        });
        expect(detail['data']['drama']['title'], series);
        for (final action in ['resolve', 'preload', 'prepareHandoff']) {
          final result = await engine.dispatch({
            'action': action,
            'drama': drama,
            'index': 2,
          });
          expect(result['code'], 'CHECKED', reason: '$action $id');
        }
      }
    });

    test('JS 初始化失败不误报无片源、重复取流或引导重置游客', () async {
      final engine = DartCoreEngine.instance;
      final loaded = await engine.dispatch({
        'action': 'jsSource.load',
        'fileName': 'hongguo.js',
        'script':
            "var spider={meta:{id:'hongguo',name:'测试'}}; throw new Error('private-marker');",
      });
      expect(loaded['ok'], isTrue);
      for (final action in ['resolve', 'preload', 'detail', 'catalog']) {
        final result = await engine.dispatch({
          'action': action,
          'source': 'hongguo',
          'query': 'test',
          'drama': {'source': 'hongguo', 'id': 'hongguo:1'},
          'index': 1,
        });
        expect(result['code'], 'SOURCE_INIT_FAILED', reason: action);
        expect(result['error'], isNot(contains('private-marker')));
        expect(PlaybackRecovery.attemptLimitFor(result['code']), 0);
        expect(
          SourceResetCoordinator.shouldOfferReset(
            errorCode: result['code'],
            dramaSource: 'hongguo',
          ),
          isFalse,
        );
      }
      final direct = await engine.dispatch({
        'action': 'resolve',
        'drama': {'source': 'hongguo', 'id': 'hongguo:1'},
        'chapter': {'url': 'https://synthetic.test/direct.mp4'},
      });
      expect(direct['ok'], isTrue);
    });

    test('发现与搜索保留配置错误码，避免引导用户重置凭证', () async {
      final browser = CatalogBrowser(_ConfigurationFailureRepository());
      const group = SourceGroup('hongguo', '红果', [SourceSite.hongguo]);
      for (final query in ['', '雾锁情迷']) {
        await expectLater(
          browser.load(group, query: query, force: true),
          throwsA(
            isA<AppFailure>()
                .having((e) => e.code, 'code', 'SOURCE_CONFIGURATION_MISSING')
                .having(
                  (e) => SourceResetCoordinator.shouldOfferReset(
                    error: e,
                    dramaSource: 'hongguo',
                  ),
                  'shouldOfferReset',
                  isFalse,
                ),
          ),
        );
      }
    });

    test('更新分集后保留最后一次取流失败，不再按缺集反复请求', () async {
      final engine = DartCoreEngine.instance;
      for (final mode in ['thrown', 'rejected', 'returned', 'success']) {
        final loaded = await engine.dispatch({
          'action': 'jsSource.load',
          'fileName': 'hongguo.js',
          'script':
              '''
var spider = {
  meta: {id: "hongguo", name: "测试", version: "1.0.0"},
  detail: async function() { return {vod_play_url: "fresh_id"}; },
  play: async function(flag, id) {
    if (id === "old_id") {
      if ("$mode" === "returned") return {url: "", error: "MISSING_EPISODE"};
      throw Object.assign(new Error("missing"), {code: "MISSING_EPISODE"});
    }
    if (id === "fresh_id" && "$mode" === "success") return {url: "https://synthetic.test/fresh.mp4"};
    if ("$mode" === "returned") return {url: "", error: id === "fresh_id" ? "MISSING_EPISODE" : "SOURCE_CONFIGURATION_MISSING"};
    if ("$mode" === "rejected") throw Object.assign(new Error("empty"), {code: "EMPTY_RESPONSE"});
    return {url: "", error: "EMPTY_RESPONSE"};
  }
};
''',
        });
        expect(loaded['ok'], isTrue);
        final response = await engine.dispatch({
          'action': 'resolve',
          'drama': {'id': 'hongguo:synthetic', 'source': 'hongguo'},
          'chapter': {'raw': 'old_id'},
          'index': 1,
        });
        if (mode == 'success') {
          expect(response['data']['url'], 'https://synthetic.test/fresh.mp4');
        } else {
          expect(
            response['code'],
            mode == 'returned'
                ? 'SOURCE_CONFIGURATION_MISSING'
                : 'EMPTY_RESPONSE',
            reason: mode,
          );
        }
      }
    });

    test('详情存在但第一集没有编号时，检测不得跳过播放后报告成功', () async {
      final client = MockClient((_) async => http.Response('{}', 200));
      addTearDown(client.close);
      final recorder = SourceDiagnostics(
        networkLookup: NetworkEgressLookup(client: client),
      );
      final runner = SourceDiagnosticRunner(
        diagnostics: recorder,
        runtimeFactory: (log, context) => CatPawJsRuntime.configured(
          recorder: log,
          persistentDeviceSession: false,
          enableHongguoBindings: false,
        ),
        scriptLoader: () async => r"""
var spider = {
  search: async function() { return {list:[{vod_id:"s1",vod_total:2}],page:1,pagecount:1}; },
  detail: async function() { return {vod_play_url:"第一集$#第二集$second"}; },
  play: async function() { return {url:"https://synthetic.test/other.mp4"}; }
};
""",
      );
      addTearDown(runner.dispose);
      await runner.run();
      expect(runner.failureCount, 1);
      expect(recorder.entries.last.errorCode, 'MISSING_EPISODE');
    });

    test('取流诊断仅依据最终结果判断成败，并过滤原始错误内容', () async {
      final recorder = SourceDiagnostics();
      final runtime = CatPawJsRuntime.configured(
        recorder: recorder,
        persistentDeviceSession: false,
        enableHongguoBindings: false,
      );
      addTearDown(runtime.dispose);
      await runtime.init(r"""
var spider = {
  play: async function(flag, id) {
    if (id === 'success') return {url: 'https://synthetic.test/current.mp4'};
    if (id === 'missing') return {url: ''};
    if (id === 'wrong_type') return {url: {}};
    if (id === 'exception') throw Object.assign(new Error('synthetic'), {code: 'SOURCE_CONFIGURATION_MISSING'});
    return {url: '', error: id};
  }
};
""");
      for (final entry in {
        'EMPTY_RESPONSE': 'EMPTY_RESPONSE',
        'missing': 'NO_STREAM_URL',
        'wrong_type': 'NO_STREAM_URL',
        'https://synthetic.test/private?token=hidden': 'NO_STREAM_URL',
        'SOURCE_CONFIGURATION_MISSING': 'SOURCE_CONFIGURATION_MISSING',
        'success': '',
      }.entries) {
        recorder.clear();
        await runtime.play('', entry.key);
        final record = recorder.entries.single;
        expect(record.errorCode, entry.value);
        expect(record.failed, entry.value.isNotEmpty);
        expect(record.toReportBlock(), isNot(contains('hidden')));
      }
      recorder.clear();
      await expectLater(
        runtime.play('', 'exception'),
        throwsA(isA<CatPawSourceFailure>()),
      );
      expect(recorder.entries.single.errorCode, 'SOURCE_CONFIGURATION_MISSING');
    });

    test('缺少播放配置时不刷新地址，空正文仍允许有限重试', () {
      const code = 'SOURCE_CONFIGURATION_MISSING';
      final recovery = PlaybackRecovery();
      expect(recovery.next(null, errorCode: code), PlaybackRecoveryAction.stop);
      expect(recovery.attempts, 0);
      final error = CatPawSourceFailure.playback(code);
      expect(error.message, contains('配置'));
      expect(
        SourceDiagnosticAnalyzer.analyzeError(error).category,
        'CONFIGURATION',
      );
      expect(PlaybackRecovery.attemptLimitFor('EMPTY_RESPONSE'), 2);
    });

    test('音频设备初始化失败必须恢复，不能仅以画面进度判定成功', () {
      expect(
        PlaybackRecovery.audioOutputFailed(
          'Could not open/initialize audio device -> no sound.',
        ),
        isTrue,
      );
      expect(
        PlaybackRecovery.audioOutputFailed(
          'COULD NOT OPEN/INITIALIZE AUDIO DEVICE',
        ),
        isTrue,
      );
      expect(
        PlaybackRecovery.audioOutputFailed('temporary network warning'),
        isFalse,
      );
      expect(PlaybackRecovery.audioOutputFailed(''), isFalse);
    });
    const encrypted = PlaybackPlan(
      url: 'https://synthetic.test/current.mp4',
      decryptionKey: '11111111111111111111111111111111',
      session: 'same-episode',
    );
    final episode = Episode({'id': 'synthetic-1'}, 1);
    const oldSeason = Drama(
      id: 'hongguo:synthetic-five',
      source: 'hongguo',
      title: '合成第五季',
    );
    const newSeason = Drama(
      id: 'hongguo:synthetic-four',
      source: 'hongguo',
      title: '合成第四季',
    );

    test('同一集稳定播放十秒后可处理新一轮中断，暂停和跳播不计入', () {
      final recovery = PlaybackRecovery();
      void playRange(int start, int end) {
        for (var i = start; i <= end; i++) {
          recovery.recordPosition(Duration(seconds: i), playing: true);
        }
      }

      for (var i = 0; i < PlaybackRecovery.maxAttempts; i++) {
        expect(recovery.next(null), PlaybackRecoveryAction.refresh);
        playRange(0, 3);
      }
      expect(recovery.next(null), PlaybackRecoveryAction.stop);
      playRange(4, 11);
      playRange(44, 48);
      recovery.recordPosition(const Duration(seconds: 49), playing: false);
      playRange(49, 55);
      recovery.interruptProgress();
      playRange(56, 65);
      expect(recovery.attempts, PlaybackRecovery.maxAttempts);
      expect(
        recovery.recordPosition(const Duration(seconds: 66), playing: true),
        isTrue,
      );
      expect(recovery.attempts, 0);
      expect(recovery.next(null), PlaybackRecoveryAction.refresh);
      expect(recovery.attempts, 1);
    });

    test('解密缓存使用当前准确分集，失败重试共用上限且不重复首轮缓存', () {
      final recovery = PlaybackRecovery();
      expect(
        recovery.next(encrypted, allowCache: true),
        PlaybackRecoveryAction.cache,
      );
      expect(recovery.cacheAttempted, isTrue);
      for (var i = 1; i < PlaybackRecovery.maxAttempts; i++) {
        expect(
          recovery.next(encrypted, allowCache: true),
          PlaybackRecoveryAction.refresh,
        );
        expect(recovery.retryDelay.inMilliseconds, inInclusiveRange(300, 1500));
      }
      expect(
        recovery.next(encrypted, allowCache: true),
        PlaybackRecoveryAction.stop,
      );
      recovery.reset();
      expect(recovery.cacheAttempted, isFalse);
      expect(
        recovery.next(encrypted, allowCache: true),
        PlaybackRecoveryAction.cache,
      );
    });

    test('未加密、本地或不支持缓存的播放器不选缓存恢复', () {
      for (final plan in [
        const PlaybackPlan(url: 'https://synthetic.test/plain.mp4'),
        const PlaybackPlan(
          url: '/synthetic/local.mp4',
          local: true,
          decryptionKey: '11111111111111111111111111111111',
        ),
      ]) {
        expect(
          PlaybackRecovery().next(plan, allowCache: true),
          PlaybackRecoveryAction.refresh,
        );
      }
      expect(
        PlaybackRecovery().next(encrypted),
        PlaybackRecoveryAction.refresh,
      );
    });

    test('旧季空闲加载器退出不取消新季的取流', () async {
      final repository = _RecoveryRepository();
      final previous = PlaybackLoader(repository);
      final next = PlaybackLoader(repository);
      final first = previous.load(oldSeason, episode);
      repository.pending[oldSeason.id]!.complete(encrypted);
      await first;
      final second = next.load(newSeason, episode);
      await previous.close();
      expect(repository.cancellations, 0);
      repository.pending[newSeason.id]!.complete(
        const PlaybackPlan(
          url: 'https://synthetic.test/new.mp4',
          session: 'new-season',
        ),
      );
      expect((await second)!.session, 'new-season');
      await next.close();
      expect(repository.cancellations, 0);
    });

    test('退出仍会取消自己的在途取流，并释放迟到会话', () async {
      final repository = _RecoveryRepository();
      final loader = PlaybackLoader(repository);
      final pending = loader.load(oldSeason, episode);
      await loader.close();
      expect(repository.cancellations, 1);
      repository.pending[oldSeason.id]!.complete(encrypted);
      expect(await pending, isNull);
      expect(repository.released, ['same-episode']);
    });

    test('快速换集忽略旧结果，保持最后一次请求', () async {
      final repository = _RecoveryRepository();
      final loader = PlaybackLoader(repository);
      final first = loader.load(oldSeason, episode);
      final second = loader.load(newSeason, episode);
      await Future<void>.delayed(Duration.zero);
      expect(repository.cancellations, 1);
      repository.pending[oldSeason.id]!.complete(encrypted);
      repository.pending[newSeason.id]!.complete(
        const PlaybackPlan(
          url: 'https://synthetic.test/new.mp4',
          session: 'new-season',
        ),
      );
      expect(await first, isNull);
      expect((await second)!.session, 'new-season');
      expect(repository.released, ['same-episode']);
      await loader.close();
    });

    test('没有错误码的站源失败也保留说明，诊断移除地址和凭据', () {
      final summary = playbackFailureSummary(
        AppFailure(
          '合成失败 https://synthetic.test/a.mp4?token=private access_token="synthetic-token" contentKey="11111111111111111111111111111111"\n请重试',
        ),
      );
      expect(summary, contains('source_error: 合成失败'));
      expect(summary, contains('请重试'));
      for (final value in [
        'https://',
        'synthetic-token',
        '11111111111111111111111111111111',
        '\n',
      ]) {
        expect(summary, isNot(contains(value)));
      }
    });

    test('长整数保护不改写字符串内的游标 JSON、转义引号和数字文本', () async {
      final runtime = CatPawJsRuntime();
      try {
        await runtime.init(r"""
var spider = {
  play: async function() {
    var text = String.raw`{"id":7695704804978330649,"nested":{"ids":[7688558312157088793,-7695704804978330649]},"passback":"{\"id\":7695704804978330649,\"list\":[7688558312157088793]}","description":"数字:7695704804978330649,数组[7688558312157088793]","escaped":"\\\"id:7695704804978330649,","fraction":123456789012345.5,"exponent":1.25e18}`;
    var parsed = JSON.parse(text);
    var revived = JSON.parse('{"id":7695704804978330649}', function(key,value){return key === 'id' ? 'revived:'+value : value;});
    var malformedRejected = false;
    try { JSON.parse('{"id":07695704804978330649}'); } catch(e) {malformedRejected=true;}
    return {url:'https://synthetic.test/video.mp4',header:{id:parsed.id,negative:parsed.nested.ids[1],array:parsed.nested.ids[0],passback:parsed.passback,description:parsed.description,escaped:parsed.escaped,fractionType:typeof parsed.fraction,exponentType:typeof parsed.exponent,revived:revived.id,malformed:String(malformedRejected)}};
  }
};
""");
        final result = await runtime.play('', 'synthetic');
        expect(result.header['id'], '7695704804978330649');
        expect(result.header['negative'], '-7695704804978330649');
        expect(result.header['array'], '7688558312157088793');
        expect(
          result.header['passback'],
          '{"id":7695704804978330649,"list":[7688558312157088793]}',
        );
        expect(
          result.header['description'],
          '数字:7695704804978330649,数组[7688558312157088793]',
        );
        expect(result.header['escaped'], contains('id:7695704804978330649,'));
        expect(result.header['fractionType'], 'number');
        expect(result.header['exponentType'], 'number');
        expect(result.header['revived'], 'revived:7695704804978330649');
        expect(result.header['malformed'], 'true');
      } finally {
        runtime.dispose();
      }
    });

    test('取消中的 JS 请求返回明确取消，新调用不继承取消状态', () async {
      final started = Completer<void>();
      final response = Completer<http.Response>();
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        if (calls == 1) {
          started.complete();
          return response.future;
        }
        return http.Response('{}', 200);
      });
      final runtime = CatPawJsRuntime(client);
      try {
        await runtime.init(
          '''var spider={play:async function(){await fetch('https://synthetic.test/hold');return {url:'https://synthetic.test/video.mp4'};}};''',
        );
        final first = runtime.play('', 'synthetic');
        final failed = expectLater(
          first,
          throwsA(
            isA<CatPawSourceFailure>().having(
              (e) => e.code,
              'code',
              'cancelled',
            ),
          ),
        );
        await started.future;
        runtime.cancelPending();
        response.complete(http.Response('{}', 200));
        await failed;
        expect(
          (await runtime.play('', 'synthetic')).url,
          'https://synthetic.test/video.mp4',
        );
      } finally {
        runtime.dispose();
        client.close();
      }
    });
  });
  group('DartCoreEngine 核心引擎与内置源调度自动化测试', () {
    late DartCoreEngine engine;
    late String hongguoScript;
    late Directory tempDir;

    setUpAll(() async {
      final jsFile = File('assets/sources/hongguo.js');
      expect(jsFile.existsSync(), isTrue);
      hongguoScript = await jsFile.readAsString();
      hongguoScript += r"""
globalThis.__hongguoLocalSign = function() { return {}; };
globalThis.fetch = async function(url, options) {
  if (String(url).indexOf('/service/2/device_register/') >= 0) return {status:200,text:async()=>JSON.stringify({device_id_str:"7345678901234567001",install_id_str:"7345678901234567002"})};
  if (String(url).indexOf('/reading/bookapi/bookmall/tab/v') >= 0) {
    const names = {all:'全部',playlet:'真人剧',motion_comic:'漫剧',ai_playlet:'AI剧'};
    return {status:200,text:async()=>JSON.stringify({code:0,data:{tab_item:[{tab_type:8,cell_data:[{cell_id_str:'synthetic',cell_data:[],cell_selector:{outer_row:{items:Object.keys(names).map(id=>({selector_item_id:id,show_name:names[id],is_selected:id==='all'}))}}}]}]}})};
  }
  if (String(url).indexOf('/reading/bookapi/search/tab/v') >= 0) {
    const offset = /[?&]offset=(\d+)/.exec(String(url));
    const first = !offset || offset[1] === "0";
    return {status:200,text:async()=>JSON.stringify({code:0,search_tabs:[{tab_type:29,has_more:first,next_offset:first?10:20,passback:first?"opaque-next":"",search_id:"synthetic-search",data:[{video_data:[{series_id:first?"7345678901234567000":"7345678901234567001",title:"合成搜索结果"}]}]}]})};
  }
  if (String(url).indexOf('/novel/player/video_detail/v1/') >= 0) {
    return { status: 200, text: async function() {
      return JSON.stringify({ data: { video_data: {
        series_title: "合成引擎剧集",
        video_list: [{vid: "7345678901234568000"}, {vid: "7345678901234568001"}]
      } } });
    } };
  }
  return { status: 404, headers: {}, text: async function() { return ""; } };
};
""";

      tempDir = await Directory.systemTemp.createTemp('thl_engine_test_');
      engine = DartCoreEngine.instance;

      final initRes = await engine.dispatch({
        'action': 'initialize',
        'directory': tempDir.path,
      });
      expect(initRes['ok'], isTrue);
    });

    tearDownAll(() async {
      try {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      } catch (_) {}
    });

    test('搜索分页从源结果贯穿核心', () async {
      await engine.dispatch({
        'action': 'jsSource.load',
        'script': hongguoScript,
        'fileName': 'hongguo.js',
      });
      final first = await engine.dispatch({
        'action': 'catalog',
        'source': 'hongguo',
        'query': '合成搜索',
        'page': 1,
      });
      final second = await engine.dispatch({
        'action': 'catalog',
        'source': 'hongguo',
        'query': '合成搜索',
        'page': 2,
      });
      expect(first['data']['hasMore'], isTrue);
      expect(second['data']['hasMore'], isFalse);
      expect(second['data']['page'], 2);
      expect(
        first['data']['items'].first['id'],
        isNot(second['data']['items'].first['id']),
      );
    });

    test('1. 引擎初始化状态与环境配置验证', () async {
      expect(engine.isInitialized, isTrue);

      final settingsRes = await engine.dispatch({'action': 'resourceSettings'});
      expect(settingsRes['ok'], isTrue);
      expect(settingsRes['data']['catalogConcurrency'], equals(3));
      expect(settingsRes['data']['catalogIntervalMs'], equals(250));

      final saveRes = await engine.dispatch({
        'action': 'saveResourceSettings',
        'settings': {'concurrency': 5, 'intervalMs': 300},
      });
      expect(saveRes['ok'], isFalse);
      expect(saveRes['error'], contains('尚未接入'));
    });

    test('2. 载入并安装官方数据源插件 (jsSource.saveAndLoad & setActive)', () async {
      final loadRes = await engine.dispatch({
        'action': 'jsSource.saveAndLoad',
        'script': hongguoScript,
        'fileName': 'hongguo.js',
      });
      expect(loadRes['ok'], isTrue);
      expect(loadRes['data']['meta']['id'], equals('hongguo'));
      expect(loadRes['data']['meta']['name'], equals('官方免费短剧'));

      final listRes = await engine.dispatch({'action': 'jsSource.list'});
      expect(listRes['ok'], isTrue);
      final items = (listRes['data']['items'] as List);
      expect(items.any((item) => item['id'] == 'hongguo'), isTrue);

      final setActiveRes = await engine.dispatch({
        'action': 'jsSource.setActive',
        'source': 'hongguo',
      });
      expect(setActiveRes['ok'], isTrue);
      expect(setActiveRes['data']['active'], equals('hongguo'));

      final activeRes = await engine.dispatch({'action': 'jsSource.getActive'});
      expect(activeRes['ok'], isTrue);
      expect(activeRes['data']['active'], equals('hongguo'));
    });

    test('3. 分类获取 (categories) 与官方找剧、预约入口验证', () async {
      await engine.dispatch({
        'action': 'jsSource.load',
        'script': hongguoScript,
        'fileName': 'hongguo.js',
      });
      final catRes = await engine.dispatch({
        'action': 'categories',
        'source': 'hongguo',
      });
      expect(catRes['ok'], isTrue);
      final list = (catRes['data']['items'] as List);
      final ids = list.map((c) => c['id']).toList();
      final names = list.map((c) => c['name']).toList();

      expect(ids, [
        'app:discover:all',
        'app:discover:playlet',
        'app:discover:motion_comic',
        'app:discover:ai_playlet',
        'app:discover:subscribe',
      ]);
      expect(names, ['全部', '真人剧', '漫剧', 'AI剧', '新剧预约']);
    });

    test('4. 榜单配置 (rankingBoards) 验证', () async {
      final boardRes = await engine.dispatch({'action': 'rankingBoards'});
      expect(boardRes['ok'], isTrue);
      final boards = (boardRes['data']['items'] as List);
      expect(boards.length, greaterThanOrEqualTo(3));

      final boardIds = boards.map((b) => b['id']).toList();
      expect(
        boardIds,
        containsAll(['hongguo-hot', 'hongguo-new', 'hongguo-search']),
      );
    });

    test('5. 缺少准确弹幕分集标识时明确返回不支持', () async {
      final result = await engine.dispatch({
        'action': 'danmaku',
        'dramaId': 'hongguo:7345678901234567890',
        'episode': 1,
      });
      expect(result['ok'], isFalse);
      expect(result['error'], contains('本集暂不支持弹幕'));
      expect(result.containsKey('data'), isFalse);
    });

    test('6. 剧集详情 (detail) 与多集章节解析验证', () async {
      final inputDrama = {
        'id': 'hongguo:7345678901234567890',
        'source': 'hongguo',
        'sourceId': '7345678901234567890',
        'title': '至尊天骄归来',
        'cover': 'https://p3.example.com/cover.jpg',
      };

      final detailRes = await engine.dispatch({
        'action': 'detail',
        'drama': inputDrama,
      });
      expect(detailRes['ok'], isTrue);
      final data = detailRes['data'];
      expect(data['drama']['source'], equals('hongguo'));
      expect(data['drama']['sourceId'], equals('7345678901234567890'));
      expect(data['chapters'], hasLength(2));
      expect(data['chapters'][0]['raw'], contains('7345678901234568000'));
    });

    test('7. 播放解析 (resolve) 兜底与直链调度测试', () async {
      final input = {
        'action': 'resolve',
        'drama': {'id': 'hongguo:7345678901234567890', 'source': 'hongguo'},
        'index': 1,
        'chapter': {
          'url': 'https://v9-dy-y.hongguoduanju.com/video/stream.m3u8',
          'raw': 'https://v9-dy-y.hongguoduanju.com/video/stream.m3u8',
        },
        'quality': 1080,
      };

      final resolveRes = await engine.dispatch(input);
      expect(resolveRes['ok'], isTrue);
      final playData = resolveRes['data'];
      expect(
        playData['url'],
        equals('https://v9-dy-y.hongguoduanju.com/video/stream.m3u8'),
      );
      expect(playData['mimeType'], equals('application/x-mpegURL'));
      expect(playData['quality'], equals(0));
      expect(playData['qualities'], isEmpty);
      expect(playData['session'], contains('hongguo'));
      expect(playData['danmakuId'], isEmpty);
    });

    test('当前分集取流失败时不把网页或拼接地址作为视频返回', () async {
      final result = await engine.dispatch({
        'action': 'resolve',
        'drama': {'id': 'hongguo:7345678901234567890', 'source': 'hongguo'},
        'index': 2,
        'chapter': {
          'url':
              'https://hongguoduanju.com/player/7345678901234567890/7345678901234568001',
        },
      });
      expect(result['ok'], isFalse);
      expect(result['error'], contains('站源暂未返回本集可播放地址'));
      expect(result['code'], 'HTTP_404');
    });

    test('8. 下载使用所选分集，移除后任务列表为空', () async {
      final result = await engine.dispatch({
        'action': 'enqueueDownloads',
        'drama': {'id': 'hongguo:synthetic'},
        'entries': [
          {'index': 1},
        ],
      });
      expect(result['ok'], isTrue);
      expect(result['data']['added'], 1);
      final jobs = (await engine.dispatch({
        'action': 'downloads',
      }))['data']['jobs'];
      expect(jobs, hasLength(1));
      expect(jobs.single['id'], 'hongguo:synthetic_1');
      expect(jobs.single['index'], 1);
      expect(jobs.single['state'], isNot('completed'));
      await engine.dispatch({
        'action': 'controlDownloads',
        'command': 'remove',
        'jobId': 'hongguo:synthetic_1',
      });
      expect(
        (await engine.dispatch({'action': 'downloads'}))['data']['jobs'],
        isEmpty,
      );
    });
    test('JS 内容密钥和有效期完整传入播放方案', () async {
      final script =
          '''
var spider = {
  meta: { id: "hongguo", name: "合成密钥契约", version: "1.0.0", type: "video" },
  play: async function() {
    return { url: "https://media.example.test/encrypted.mp4", decryptionKey: "${'1' * 32}", expiresAt: 1800000000000, mediaBytes: 400000000, quality: 1080, header: { "X-Synthetic": "required" } };
  }
};
''';
      final installed = await engine.dispatch({
        'action': 'jsSource.saveAndLoad',
        'fileName': 'hongguo.js',
        'script': script,
      });
      expect(installed['ok'], isTrue);
      final result = await engine.dispatch({
        'action': 'resolve',
        'drama': {
          'id': 'hongguo:7345678901234567000',
          'source': 'hongguo',
          'sourceId': '7345678901234567000',
        },
        'chapter': {
          'raw':
              'https://hongguoduanju.com/player/7345678901234567000/7345678901234568000',
        },
        'index': 1,
      });
      expect(result['ok'], isTrue);
      expect(result['data']['decryptionKey'], '1' * 32);
      expect(result['data']['mediaBytes'], 400000000);
      expect(result['data']['expiresAt'], 1800000000000);
      expect(result['data']['headers']['X-Synthetic'], 'required');
      expect(result['data']['quality'], 1080);
    });
    test('取流失败保留源错误码，拒绝结果不被合并为空错误', () async {
      await engine.dispatch({
        'action': 'jsSource.load',
        'fileName': 'hongguo.js',
        'script':
            "$hongguoScript\nspider.play=async function(){return {url:'',error:'MEDIA_REJECTED'};};",
      });
      final result = await engine.dispatch({
        'action': 'resolve',
        'drama': {
          'id': 'hongguo:7345678901234567000',
          'source': 'hongguo',
          'sourceId': '7345678901234567000',
        },
        'chapter': {
          'raw':
              'https://hongguoduanju.com/player/7345678901234567000/7345678901234568000',
        },
        'index': 1,
      });
      expect(result['ok'], isFalse);
      expect(result['code'], 'MEDIA_REJECTED');
      expect(result['error'], contains('本集媒体地址暂不可用'));
    });
  });
}
