import 'test_helpers/official_source_fixture.dart';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:THLRedLook/core/diagnostics/source_diagnostics.dart';
import 'package:THLRedLook/core/diagnostics/network_egress_lookup.dart';
import 'package:THLRedLook/pages/settings/source_diagnostics_page.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:THLRedLook/core/account/hongguo_account_session.dart';
import 'package:THLRedLook/core/js/catpaw_js_runtime.dart';
import 'package:THLRedLook/core/js/hongguo_guest_session.dart';

void main() {
  final script = syntheticOfficialSource();
  test('取流诊断逐次记录请求头存在性与响应字节数', () async {
    const jsonBody = '{"code":0,"message":"成功"}';
    var attempt = 0;
    final client = MockClient((request) async {
      switch (attempt++) {
        case 0:
          return http.Response.bytes(utf8.encode(jsonBody), 200);
        case 1:
          return http.Response('', 200, headers: {'Content-Length': '0'});
        case 2:
          return http.Response('{"status_code":104}', 403);
        default:
          throw const SocketException('private-failure');
      }
    });
    addTearDown(client.close);
    final recorder = SourceDiagnostics();
    final runtime = CatPawJsRuntime(client, recorder, '诊断测试', false);
    addTearDown(runtime.dispose);
    await runtime.init('''
      var spider = {play: async function() {
        const url = 'https://reading.snssdk.com/novel/player/multi_video_model/v1/';
        for (const headers of [{'X-mEDusA':'private-marker'}, {}, {'x-medusa':' '}, {}]) {
          try { await fetch(url, {headers: headers}); } catch (_) {}
        }
        return {};
      }};
    ''');
    await runtime.play('', '1');
    final rows = recorder.entries.where((e) => e.stage == '播放解析').toList();
    expect(rows.map((e) => e.hasMedusa), [true, false, false, false]);
    expect(rows.first.bodyBytes, utf8.encode(jsonBody).length);
    expect(rows.first.businessCode, '0');
    expect(rows.first.failed, isFalse);
    expect(rows[1].bodyBytes, 0);
    expect(rows[1].declaredBodyBytes, 0);
    expect(rows[1].businessCode, isEmpty);
    expect(rows[1].errorCode, 'EMPTY_RESPONSE');
    expect(rows[2].businessCode, '104');
    expect(rows[2].errorCode, 'HTTP_403');
    expect(rows.last.bodyBytes, isNull);
    expect(rows.last.failed, isTrue);
    final report = recorder.report(version: '1.0.0', sourceHash: 'test');
    expect(report, isNot(contains('private-')));
    expect(report, contains('业务码：0'));
  });

  test('取流响应中断时保留已收到的长度，不误记成空响应', () async {
    final client = MockClient.streaming((request, body) async {
      Stream<List<int>> interrupted() async* {
        yield [1, 2, 3];
        throw const SocketException('private-detail');
      }

      return http.StreamedResponse(
        interrupted(),
        200,
        headers: {'content-length': '20'},
      );
    });
    addTearDown(client.close);
    final recorder = SourceDiagnostics();
    final runtime = CatPawJsRuntime(client, recorder, '诊断测试', false);
    addTearDown(runtime.dispose);
    await runtime.init('''
      var spider = {play: async function() {
        try { await fetch('https://reading.snssdk.com/novel/player/video_model/v1/'); } catch (_) {}
        return {};
      }};
    ''');
    await runtime.play('', '1');
    final row = recorder.entries.singleWhere((e) => e.stage == '播放解析');
    expect(row.hasMedusa, isFalse);
    expect(row.status, 200);
    expect(row.bodyBytes, 3);
    expect(row.declaredBodyBytes, 20);
    expect(row.errorCode, 'CONNECTION');
    expect(row.businessCode, isEmpty);
    expect(row.toReportBlock(), isNot(contains('private-')));
  });

  test('播放请求区分空白、传输失败、声明长度和业务码，导出不含敏感值', () {
    final recorder = SourceDiagnostics();
    const url =
        'https://reading.snssdk.com/novel/player/video_model/v1/?token=private-query';
    const payload =
        '{"BaseResp":{"StatusCode":101000},"message":"private-body"}';
    final rejected = recorder.record(
      url: url,
      context: '单集',
      elapsedMs: 4,
      status: 200,
      body: payload,
      hasMedusa: true,
      bodyBytes: utf8.encode(payload).length,
      headers: {'Content-Length': '21', 'X-Medusa': 'private-value'},
    )!;
    expect(rejected.businessCode, '101000');
    expect(rejected.errorCode, 'BUSINESS_REJECTED');
    expect(rejected.bodyBytes, utf8.encode(payload).length);
    expect(rejected.declaredBodyBytes, 21);
    final blank = recorder.record(
      url: url,
      context: '批量',
      elapsedMs: 2,
      status: 200,
      body: '   ',
      bodyBytes: 3,
      hasMedusa: false,
      headers: {'content-length': '-1'},
    )!;
    expect(blank.errorMessage, contains('空白'));
    expect(blank.errorMessage, isNot(contains('0 字节')));
    expect(blank.declaredBodyBytes, isNull);
    expect(blank.businessCode, isEmpty);
    final failure = recorder.record(
      url: url,
      context: '超时',
      elapsedMs: 2000,
      timedOut: true,
      error: const SocketException('timed out'),
      hasMedusa: true,
    )!;
    expect(failure.bodyBytes, isNull);
    final page = recorder.record(
      url: url,
      context: '单集',
      elapsedMs: 1,
      status: 200,
      body: '<html>private-page</html>',
      hasMedusa: false,
      bodyBytes: 25,
    )!;
    expect(page.errorCode, 'INVALID_RESPONSE');
    expect(page.businessCode, isEmpty);
    recorder.record(
      url: url,
      context: '无效响应',
      elapsedMs: 2,
      status: 200,
      body: 'private-invalid-json',
      hasMedusa: false,
      bodyBytes: 20,
    );
    final report = recorder.report(version: '1.0.0', sourceHash: 'test');
    for (final expected in [
      'X-Medusa 携带：是',
      'X-Medusa 携带：否',
      '业务码：101000',
      '业务码：未取得',
      '接收字节：未知',
    ]) {
      expect(report, contains(expected));
    }
    expect(report, isNot(contains('private-')));
  });

  http.Response registration() => http.Response(
    '{"device_id_str":"7345678901234567100","install_id_str":"7345678901234567200"}',
    200,
  );
  http.Response page(List<Map<String, Object?>> rows) => http.Response(
    jsonEncode({
      'code': 0,
      'search_tabs': [
        {'tab_type': 29, 'data': rows, 'has_more': false, 'next_offset': 0},
      ],
    }),
    200,
  );
  test('诊断保留注册 DNS 失败，报告不含设备标识或请求参数', () async {
    final diagnostics = SourceDiagnostics();
    var searches = 0;
    final client = MockClient((request) async {
      if (request.url.path == '/service/2/device_register/') {
        throw http.ClientException(
          'Failed host lookup: private-device-cookie-secret',
          request.url,
        );
      }
      searches++;
      return page([]);
    });
    final runtime = CatPawJsRuntime(client, diagnostics);
    addTearDown(runtime.dispose);
    addTearDown(client.close);
    await runtime.init(script);
    await expectLater(
      runtime.search('private-keyword-secret'),
      throwsA(isA<Exception>()),
    );
    final registration = diagnostics.entries.first;
    expect(registration.stage, '游客注册');
    expect(registration.errorCode, 'DNS');
    expect(searches, 0);
    final report = diagnostics.report(
      version: '1.0.0+123',
      sourceHash: 'synthetic',
    );
    expect(report, contains('DNS'));
    expect(report, isNot(contains('private-')));
    expect(registration.url, contains('%5B'));
    expect(registration.url, isNot(contains('private-')));
  });

  test('诊断识别 HTTP 200 内的业务拒绝与会话重建', () async {
    final diagnostics = SourceDiagnostics();
    var searches = 0;
    final client = MockClient((request) async {
      if (request.url.path == '/service/2/device_register/') {
        return registration();
      }
      searches++;
      return searches == 1
          ? http.Response(
              '{"code":1001,"message":"private-cookie-secret"}',
              200,
            )
          : page([]);
    });
    final runtime = CatPawJsRuntime(client, diagnostics);
    addTearDown(runtime.dispose);
    addTearDown(client.close);
    await runtime.init(script);
    expect((await runtime.search('合成')).list, isEmpty);
    final denied = diagnostics.entries.firstWhere((e) => e.failed);
    expect(denied.status, 200);
    expect(denied.businessCode, '1001');
    expect(denied.errorCode, 'BUSINESS_REJECTED');
    expect(diagnostics.entries.where((e) => e.stage == '游客注册').length, 2);
    final report = diagnostics.report(
      version: '1.0.0+123',
      sourceHash: 'synthetic',
    );
    expect(report, isNot(contains('7345678901234567100')));
    expect(report, isNot(contains('private-cookie-secret')));
    expect(report, isNot(contains('x-medusa')));
    expect(SourceDiagnostics.safeCode('7345678901234567100'), isEmpty);
    for (var i = 0; i < 70; i++) {
      diagnostics.record(
        url:
            'https://reading.snssdk.com/reading/bookapi/search/tab/v?secret=private',
        context: '测试',
        elapsedMs: 3,
        status: 403,
      );
    }
    expect(diagnostics.entries.length, 60);
    diagnostics.clear();
    expect(diagnostics.entries, isEmpty);
  });

  testWidgets('诊断页显示失败阶段、复制脱敏报告并清空记录', (tester) async {
    PackageInfo.setMockInitialValues(
      appName: 'THL',
      packageName: 'com.example.test',
      version: '1.0.0',
      buildNumber: '123',
      buildSignature: '',
    );
    final network = MockClient(
      (_) async => http.Response('{"ip":"127.0.0.1"}', 200),
    );
    final recorder = SourceDiagnostics(
      networkLookup: NetworkEgressLookup(client: network),
    );
    recorder.clear();
    recorder.record(
      url:
          'https://log.snssdk.com/service/2/device_register/?device_id=private-secret',
      context: '日常使用',
      elapsedMs: 12,
      errorCode: 'DNS',
    );
    String clipboard = '';
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(() {
      recorder.clear();
      network.close();
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });
    await tester.pumpWidget(
      MaterialApp(home: SourceDiagnosticsPage(diagnostics: recorder)),
    );
    await tester.pumpAndSettle();
    expect(find.text('数据源诊断'), findsOneWidget);
    expect(find.textContaining('DNS'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('source-diagnostics-copy')));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(clipboard, contains('1.0.0+123'));
    expect(clipboard, contains('DNS'));
    expect(clipboard, isNot(contains('private-secret')));
    await tester.tap(find.text('清空诊断记录'));
    await tester.pumpAndSettle();
    expect(find.text('暂无记录，请先复现问题或开始检测。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('官方数据源 (hongguo.js) 自动化规范与链路测试', () {
    late String hongguoScript;

    setUpAll(() async {
      final file = File('assets/sources/hongguo.js');
      expect(
        file.existsSync(),
        isTrue,
        reason: 'assets/sources/hongguo.js 文件必须存在',
      );
      hongguoScript = syntheticOfficialSource();
      expect(hongguoScript, isNotEmpty);
    });

    test('1. 元数据通过运行时接口保持官方 CatPawOpen 契约', () async {
      final runtime = CatPawJsRuntime();
      addTearDown(runtime.dispose);
      await runtime.init(hongguoScript);
      final meta = await runtime.getMeta();
      expect(meta['id'], 'hongguo');
      expect(meta['name'], '官方免费短剧');
      expect(meta['type'], 'video');
      expect(
        meta['features'],
        containsAll(['search', 'categories', 'danmaku']),
      );
    });
    test('2. 沙箱加载与 getMeta() 读取元数据测试', () async {
      final runtime = CatPawJsRuntime();
      await runtime.init(hongguoScript);
      expect(runtime.isReady, isTrue);

      final meta = await runtime.getMeta();
      expect(meta['id'], equals('hongguo'));
      expect(meta['name'], equals('官方免费短剧'));
      expect(meta['version'], matches(RegExp(r'^\d+\.\d+\.\d+')));
      expect(meta['type'], equals('video'));
      expect(
        meta['features'],
        containsAll(['search', 'categories', 'danmaku']),
      );

      runtime.dispose();
    });

    test('3. home() 统一调用官方找剧分类接口，不返回旧网页静态分类', () async {
      final client = MockClient((request) async {
        if (request.url.path == '/service/2/device_register/') {
          return registration();
        }
        expect(request.url.path, '/reading/bookapi/bookmall/tab/v');
        return http.Response(
          jsonEncode({
            'code': 0,
            'data': {
              'tab_item': [
                {
                  'tab_type': 8,
                  'cell_data': [
                    {
                      'cell_id_str': '6952850996422770718',
                      'cell_selector': {
                        'outer_row': {
                          'items': [
                            {
                              'selector_item_id': 'all',
                              'show_name': '全部',
                              'is_selected': true,
                            },
                            {
                              'selector_item_id': 'playlet',
                              'show_name': '真人剧',
                              'is_selected': false,
                            },
                            {
                              'selector_item_id': 'motion_comic',
                              'show_name': '漫剧',
                              'is_selected': false,
                            },
                            {
                              'selector_item_id': 'ai_playlet',
                              'show_name': 'AI剧',
                              'is_selected': false,
                            },
                          ],
                        },
                      },
                      'cell_data': const [],
                    },
                  ],
                },
              ],
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final runtime = CatPawJsRuntime(client);
      addTearDown(runtime.dispose);
      addTearDown(client.close);
      await runtime.init(hongguoScript);

      final homeRes = await runtime.home();
      final typeIds = homeRes.classes.map((c) => c['type_id']).toList();
      final typeNames = homeRes.classes.map((c) => c['type_name']).toList();

      expect(
        typeIds,
        equals([
          'app:discover:all',
          'app:discover:playlet',
          'app:discover:motion_comic',
          'app:discover:ai_playlet',
          'app:discover:subscribe',
        ]),
      );
      expect(typeNames, equals(['全部', '真人剧', '漫剧', 'AI剧', '新剧预约']));
    });

    test('4. category() 仅走官方分类接口，未知分类直接拒绝不回退网页抓取', () async {
      var webCategoryRequested = false;
      final mockClient = MockClient((request) async {
        if (request.url.path == '/service/2/device_register/') {
          return registration();
        }
        if (request.url.path.contains('/category/')) {
          webCategoryRequested = true;
          return http.Response('unexpected web fallback', 200);
        }
        if (request.url.path == '/reading/bookapi/bookmall/tab/v') {
          return http.Response(
            jsonEncode({
              'code': 0,
              'data': {
                'tab_item': [
                  {
                    'tab_type': 8,
                    'cell_data': [
                      {
                        'cell_id_str': '6952850996422770718',
                        'next_offset': 2,
                        'has_more': false,
                        'cell_selector': {
                          'outer_row': {
                            'items': [
                              {
                                'selector_item_id': 'all',
                                'show_name': '全部',
                                'is_selected': true,
                              },
                              {
                                'selector_item_id': 'playlet',
                                'show_name': '真人剧',
                                'is_selected': false,
                              },
                              {
                                'selector_item_id': 'motion_comic',
                                'show_name': '漫剧',
                                'is_selected': false,
                              },
                              {
                                'selector_item_id': 'ai_playlet',
                                'show_name': 'AI剧',
                                'is_selected': false,
                              },
                            ],
                          },
                        },
                        'cell_data': [
                          {
                            'video_data': [
                              {
                                'series_id_str': '7345678901234567890',
                                'title': '战神归来当赘婿',
                                'cover': 'https://p3.example.com/cover1.jpg',
                                'episode_cnt': 80,
                                'video_desc': '五年前他是一代战神，五年后回归都市隐姓埋名...',
                                'sub_title': '都市·爽文',
                              },
                              {
                                'series_id_str': '7345678901234567891',
                                'title': '龙王令之至尊归来',
                                'cover': 'https://p3.example.com/cover2.jpg',
                                'episode_cnt': 100,
                                'video_desc': '十万龙王将士恭迎龙王回朝！',
                                'sub_title': '热血',
                              },
                            ],
                          },
                        ],
                      },
                    ],
                  },
                ],
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('Not Found', 404);
      });

      final runtime = CatPawJsRuntime(mockClient);
      addTearDown(runtime.dispose);
      addTearDown(mockClient.close);
      await runtime.init(hongguoScript);

      final catRes = await runtime.category('app:discover:all', 1);
      expect(catRes.list.length, equals(2));
      expect(catRes.list.first['vod_id'], equals('7345678901234567890'));
      expect(catRes.list.first['vod_name'], equals('战神归来当赘婿'));
      expect(catRes.list.first['vod_remarks'], equals('80集'));
      expect(catRes.list[1]['vod_id'], equals('7345678901234567891'));
      expect(catRes.list[1]['vod_name'], equals('龙王令之至尊归来'));

      await expectLater(
        runtime.category('legacy-category', 1),
        throwsA(isA<Exception>()),
      );
      expect(webCategoryRequested, isFalse);
    });

    test('5. App 详情使用真实分集标识，不回退网页猜测', () async {
      final client = MockClient((request) async {
        if (request.url.path == '/service/2/device_register/') {
          return registration();
        }
        if (request.url.path == '/novel/player/multi_video_detail/v1/' ||
            request.url.path == '/reading/bookapi/directory/all_items/v') {
          return http.Response('', 200);
        }
        expect(request.url.path, '/novel/player/video_detail/v1/');
        return http.Response(
          jsonEncode({
            'data': {
              'video_data': {
                'series_title': '合成详情',
                'video_list': [
                  {'vid': '7345678901234568001'},
                  {'vid': '7345678901234568002'},
                ],
              },
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final runtime = CatPawJsRuntime(client);
      addTearDown(runtime.dispose);
      addTearDown(client.close);
      await runtime.init(hongguoScript);
      final result = await runtime.detail('7345678901234567001');
      expect(result.vod['vod_name'], '合成详情');
      expect((result.vod['vod_play_url'] as String).split('#'), hasLength(2));
      expect(result.vod['vod_play_url'], contains('7345678901234568001'));
    });
    test('批量详情按剧集 ID 匹配，播放器与备用接口沿用漫剧类型', () async {
      const series = '7683364678067555390';
      const video = '7345678901234568001';
      const media = 'https://synthetic.qznovelvod.com/video/test.mp4';
      final paths = <String>[];
      final client = MockClient((request) async {
        final path = request.url.path;
        if (path == '/service/2/device_register/') return registration();
        if (request.url.host == 'synthetic.qznovelvod.com') {
          return http.Response('', 200, headers: {'content-type': 'video/mp4'});
        }
        paths.add(path);
        final query = request.url.queryParameters;
        final isPlaybackV5 = path == '/novel/player/multi_video_model/player/v1';
        final expectedVerCode = isPlaybackV5 ? '74332' : '74932';
        final expectedVerName = isPlaybackV5 ? '7.4.3.32' : '7.4.9.32';
        for (final field in [
          'version_code',
          'manifest_version_code',
          'update_version_code',
          'pv_player',
        ]) {
          expect(query[field], expectedVerCode);
        }
        expect(query['version_name'], expectedVerName);
        expect(
          request.headers['user-agent'],
          startsWith('com.phoenix.read/$expectedVerCode '),
        );
        if (path == '/reading/bookapi/video_tab/multi_video_model/v') {
          expect(SourceDiagnostics.stageFor(request.url), '播放解析');
          expect(request.method, 'GET');
          expect(query['video_id'], video);
          expect(request.body, isEmpty);
          return http.Response('', 200);
        }
        final decodedBody = isPlaybackV5
            ? utf8.decode(gzip.decode(request.bodyBytes))
            : request.body;
        final body = jsonDecode(decodedBody) as Map;
        if (path.endsWith('video_detail/v1/')) {
          expect(SourceDiagnostics.stageFor(request.url), '详情');
          expect(body['series_id'], series);
          return http.Response(
            jsonEncode({
              'data': {
                '7683364678067555391': {
                  'video_data': {'series_title': 'other'},
                },
                series: {
                  'video_data': {
                    'series_id_str': series,
                    'series_title': 'selected',
                    'content_type': 1004,
                    'video_list': [
                      {'vid': video},
                    ],
                  },
                },
              },
            }),
            200,
          );
        }
        if (path.contains('/multi_video_model/')) {
          expect(body['mixed_video_id_map'], {
            '1004': [video],
          });
          return http.Response('', 200);
        }
        expect(body['video_id'], video);
        expect(body['content_type'], 1004);
        return http.Response(
          jsonEncode({
            'data': {
              'video_model': jsonEncode({
                'video_list': {
                  'main': {
                    'main_url': base64Encode(utf8.encode(media)),
                    'codec_type': 'h264',
                    'definition': '1080p',
                  },
                },
              }),
            },
          }),
          200,
        );
      });
      final runtime = CatPawJsRuntime(client);
      addTearDown(runtime.dispose);
      addTearDown(client.close);
      await runtime.init(hongguoScript);
      final detail = await runtime.detail(series);
      expect(detail.vod['vod_name'], 'selected');
      expect((await runtime.play('', '${series}_$video')).url, media);
      expect(paths, [
        '/novel/player/multi_video_detail/v1/',
        '/novel/player/multi_video_model/player/v1',
        '/novel/player/multi_video_model/player/v1',
        '/reading/bookapi/video_tab/multi_video_model/v',
        '/reading/bookapi/video_tab/multi_video_model/v',
        '/reading/bookapi/video_tab/multi_video_model/v',
        '/reading/bookapi/video_tab/multi_video_model/v',
        '/reading/bookapi/video_tab/multi_video_model/v',
        '/novel/player/multi_video_model/v1/',
        '/novel/player/video_model/v1/',
      ]);
    });

    test(
      '5b. 空正文切换老签名 multi_video_detail 并缓存，全空降级 directory/all_items/v 且保留非空拒绝',
      () async {
        http.Response jsonReply(Object? body) => http.Response(
          jsonEncode(body),
          200,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
        final firstCalls = <String?>[];
        final cacheClient = MockClient((request) async {
          if (request.url.path == '/service/2/device_register/') {
            return registration();
          }
          if (request.url.path == '/novel/player/multi_video_detail/v1/') {
            final medusa = request.headers['x-medusa'];
            firstCalls.add(medusa);
            if (medusa == 'synthetic-signature') {
              return http.Response('', 200);
            }
            expect(medusa, isNotNull);
            expect(medusa, isNotEmpty);
            final body = jsonDecode(request.body) as Map;
            final seriesId = body['series_id'] as String;
            return jsonReply({
              'data': {
                seriesId: {
                  'video_data': {
                    'series_id_str': seriesId,
                    'series_title': seriesId == '7683364678067555301'
                        ? '老签名恢复剧'
                        : '缓存命中老签名剧',
                    'episode_cnt': 1,
                    'video_list': [
                      {'vid': '${seriesId.substring(0, 17)}11'},
                    ],
                  },
                },
              },
            });
          }
          return http.Response('', 404);
        });
        final cacheRuntime = CatPawJsRuntime(cacheClient);
        addTearDown(cacheRuntime.dispose);
        addTearDown(cacheClient.close);
        await cacheRuntime.init(hongguoScript);

        final detail1 = await cacheRuntime.detail('7683364678067555301');
        final detail2 = await cacheRuntime.detail('7683364678067555302');
        expect(detail1.vod['vod_name'], '老签名恢复剧');
        expect(detail2.vod['vod_name'], '缓存命中老签名剧');
        expect(firstCalls.length, 3);
        expect(firstCalls[0], 'synthetic-signature');
        expect(firstCalls[1], isNot('synthetic-signature'));
        expect(firstCalls[2], isNot('synthetic-signature'));

        final dirPaths = <String>[];
        final dirClient = MockClient((request) async {
          if (request.url.path == '/service/2/device_register/') {
            return registration();
          }
          dirPaths.add(request.url.path);
          if (request.url.path == '/novel/player/multi_video_detail/v1/') {
            return http.Response('', 200);
          }
          if (request.url.path == '/reading/bookapi/directory/all_items/v') {
            expect(request.method, 'GET');
            expect(
              request.url.queryParameters['book_id'],
              '7683364678067555303',
            );
            expect(request.url.queryParameters['book_type'], '2');
            return jsonReply({
              'code': 0,
              'data': {
                'book_info': {
                  'book_id': '7683364678067555303',
                  'book_name': '目录接口恢复剧',
                  'thumb_url': 'https://p3.example.com/dir_cover.jpg',
                  'abstract': '目录标准化简介',
                  'serial_count': '2',
                },
                'item_data_list': [
                  {'item_id': '7683364678067555331', 'title': '第1集'},
                  {'item_id': '7683364678067555332', 'title': '第2集'},
                ],
              },
            });
          }
          return http.Response('', 404);
        });
        final dirRuntime = CatPawJsRuntime(dirClient);
        addTearDown(dirRuntime.dispose);
        addTearDown(dirClient.close);
        await dirRuntime.init(hongguoScript);

        final dirDetail = await dirRuntime.detail('7683364678067555303');
        expect(dirDetail.vod['vod_name'], '目录接口恢复剧');
        expect(
          dirDetail.vod['vod_pic'],
          'https://p3.example.com/dir_cover.jpg',
        );
        expect(dirDetail.vod['vod_play_url'], contains('7683364678067555331'));
        expect(dirDetail.vod['vod_play_url'], contains('7683364678067555332'));
        expect(dirPaths, [
          '/novel/player/multi_video_detail/v1/',
          '/novel/player/multi_video_detail/v1/',
          '/novel/player/multi_video_detail/v1/',
          '/novel/player/multi_video_detail/v1/',
          '/novel/player/multi_video_detail/v1/',
          '/reading/bookapi/directory/all_items/v',
        ]);

        final rejectClient = MockClient((request) async {
          if (request.url.path == '/service/2/device_register/') {
            return registration();
          }
          if (request.url.path == '/novel/player/multi_video_detail/v1/' ||
              request.url.path == '/reading/bookapi/directory/all_items/v') {
            return http.Response('', 200);
          }
          if (request.url.path == '/novel/player/video_detail/v1/') {
            return jsonReply({'Code': 110001, 'Message': '未知异常'});
          }
          return http.Response('', 404);
        });
        final rejectRuntime = CatPawJsRuntime(rejectClient);
        addTearDown(rejectRuntime.dispose);
        addTearDown(rejectClient.close);
        await rejectRuntime.init(hongguoScript);

        await expectLater(
          rejectRuntime.detail('7683364678067555304'),
          throwsA(isA<CatPawSourceFailure>()),
        );

        final singleRejectedPaths = <String>[];
        final singleRejectClient = MockClient((request) async {
          if (request.url.path == '/service/2/device_register/') {
            return registration();
          }
          singleRejectedPaths.add('${request.url.host}${request.url.path}');
          if (request.url.path == '/novel/player/multi_video_detail/v1/') {
            final body = jsonDecode(request.body) as Map;
            final seriesId = body['series_id'] as String;
            if (request.headers['x-medusa'] == 'synthetic-signature') {
              return http.Response('', 200);
            }
            if (seriesId == '7683364678067555306') {
              return jsonReply({'code': 101000, 'message': '数据异常'});
            }
            return jsonReply({
              'data': {
                seriesId: {
                  'video_data': {
                    'series_id_str': seriesId,
                    'series_title': '主线正常剧',
                    'episode_cnt': 1,
                    'video_list': [
                      {'vid': '7683364678067555391'},
                    ],
                  },
                },
              },
            });
          }
          if (request.url.path == '/reading/bookapi/directory/all_items/v') {
            return jsonReply({
              'code': 0,
              'data': {
                'book_info': {
                  'book_id': '7683364678067555306',
                  'book_name': '单剧101000目录救回剧',
                  'thumb_url': 'https://p3.example.com/sub_dir.jpg',
                  'abstract': '待上线目录数据',
                  'serial_count': '0',
                },
                'item_data_list': [],
              },
            });
          }
          return http.Response('', 404);
        });
        final singleRejectRuntime = CatPawJsRuntime(singleRejectClient);
        addTearDown(singleRejectRuntime.dispose);
        addTearDown(singleRejectClient.close);
        await singleRejectRuntime.init(hongguoScript);

        final normalFirst = await singleRejectRuntime.detail(
          '7683364678067555305',
        );
        expect(normalFirst.vod['vod_name'], '主线正常剧');
        final subFallback = await singleRejectRuntime.detail(
          '7683364678067555306',
        );
        expect(subFallback.vod['vod_name'], '单剧101000目录救回剧');
        expect(subFallback.vod['vod_release_status'], 'upcoming');
        final normalAfter = await singleRejectRuntime.detail(
          '7683364678067555307',
        );
        expect(normalAfter.vod['vod_name'], '主线正常剧');
        expect(singleRejectedPaths, [
          'reading.snssdk.com/novel/player/multi_video_detail/v1/',
          'reading.snssdk.com/novel/player/multi_video_detail/v1/',
          'reading.snssdk.com/novel/player/multi_video_detail/v1/',
          'reading.snssdk.com/reading/bookapi/directory/all_items/v',
          'reading.snssdk.com/novel/player/album_detail/v1/',
          'api5-normal-sinfonlineb.fqnovel.com/novel/player/album_detail/v1/',
          'api5-normal-sinfonlinea.fqnovel.com/novel/player/album_detail/v1/',
          'reading.snssdk.com/novel/player/multi_video_detail/v1/',
        ]);
      },
    );

    test('6b. video_tab 取流优先移除 x-medusa 并跨域名重试，全空后才携带 x-medusa', () async {
      const series = '7683364678067555400';
      const video = '7683364678067555401';
      http.Response jsonReply(Object? body) => http.Response(
        jsonEncode(body),
        200,
        headers: const {'content-type': 'application/json; charset=utf-8'},
      );

      http.Response detailResponse() => jsonReply({
        'data': {
          series: {
            'video_data': {
              'series_id_str': series,
              'series_title': '取流头校验剧',
              'content_type': 1,
              'video_list': [
                {'vid': video},
              ],
            },
          },
        },
      });

      http.Response modelResponse(String mediaUrl) => jsonReply({
        'code': 0,
        'data': {
          'video_model_data': {
            video: {
              'video_model': jsonEncode({
                'video_list': {
                  'main': {
                    'main_url': base64Encode(utf8.encode(mediaUrl)),
                    'codec_type': 'h264',
                    'definition': '1080p',
                  },
                },
              }),
            },
          },
        },
      });

      final directHeaders = <bool>[];
      final directClient = MockClient((request) async {
        if (request.url.host == 'fixture.qznovelvod.com') {
          return http.Response('', 200, headers: {'content-type': 'video/mp4'});
        }
        if (request.url.path == '/service/2/device_register/') {
          return registration();
        }
        if (request.url.path == '/novel/player/multi_video_detail/v1/') {
          return detailResponse();
        }
        if (request.url.path ==
            '/reading/bookapi/video_tab/multi_video_model/v') {
          directHeaders.add(request.headers.containsKey('x-medusa'));
          return modelResponse('https://fixture.qznovelvod.com/no-medusa.mp4');
        }
        return http.Response('', 404);
      });
      final directRuntime = CatPawJsRuntime(directClient);
      addTearDown(directRuntime.dispose);
      addTearDown(directClient.close);
      await directRuntime.init(hongguoScript);
      await directRuntime.detail(series);
      final directPlay = await directRuntime.play('', '${series}_$video');
      expect(directHeaders, [false]);
      expect(directPlay.errorCode, isEmpty);
      expect(directPlay.url, 'https://fixture.qznovelvod.com/no-medusa.mp4');

      final retryLog = <({String host, String? medusa})>[];
      final retryClient = MockClient((request) async {
        if (request.url.host == 'fixture.qznovelvod.com') {
          return http.Response('', 200, headers: {'content-type': 'video/mp4'});
        }
        if (request.url.path == '/service/2/device_register/') {
          return registration();
        }
        if (request.url.path == '/novel/player/multi_video_detail/v1/') {
          return detailResponse();
        }
        if (request.url.path ==
            '/reading/bookapi/video_tab/multi_video_model/v') {
          retryLog.add((
            host: request.url.host,
            medusa: request.headers['x-medusa'],
          ));
          if (retryLog.length <= 4) {
            expect(request.headers.containsKey('x-medusa'), isFalse);
            return http.Response('', 200);
          }
          expect(request.headers['x-medusa'], 'synthetic-signature');
          return modelResponse(
            'https://fixture.qznovelvod.com/with-medusa.mp4',
          );
        }
        return http.Response('', 404);
      });
      final retryDiagnostics = SourceDiagnostics();
      final retryRuntime = CatPawJsRuntime(retryClient, retryDiagnostics);
      addTearDown(retryRuntime.dispose);
      addTearDown(retryClient.close);
      await retryRuntime.init(hongguoScript);
      await retryRuntime.detail(series);
      final retryPlay = await retryRuntime.play('', '${series}_$video');
      expect(retryPlay.url, 'https://fixture.qznovelvod.com/with-medusa.mp4');
      expect(retryLog.length, 5);
      expect(retryLog.take(4).map((e) => e.host).toList(), [
        'reading.snssdk.com',
        'api5-normal-sinfonlineb.fqnovel.com',
        'api5-normal-sinfonlinea.fqnovel.com',
        'api5-normal.fqnovel.com',
      ]);
      expect(retryLog[4].medusa, 'synthetic-signature');
      final allPlayEntries = retryDiagnostics.entries
          .where((e) => e.stage == '播放解析')
          .toList();
      expect(
        allPlayEntries
            .where((e) => e.url.contains('/multi_video_model/player/v1'))
            .map((e) => e.hasMedusa),
        [true, true],
      );
      final entries = allPlayEntries
          .where((e) => e.url.contains('/video_tab/multi_video_model/'))
          .toList();
      expect(
        entries.map((e) => e.hasMedusa),
        retryLog.map((r) => r.medusa != null),
      );
      expect(
        entries
            .take(4)
            .every((e) => e.bodyBytes == 0 && e.businessCode.isEmpty),
        isTrue,
      );
      expect(entries.last.bodyBytes, greaterThan(0));
      expect(
        retryDiagnostics.report(version: '1.0.0', sourceHash: 'test'),
        isNot(contains('synthetic-signature')),
      );
    });

    test(
      '6c. 全域 EMPTY_RESPONSE 坏设备自动轮换注册并持久化，登录态使用独立取流设备不污染主会话且不带 Referer',
      () async {
        const series = '7683364678067555410';
        const video1 = '7683364678067555411';
        const video2 = '7683364678067555412';
        const badDid = '7345678901234567101';
        const goodDid = '7345678901234567102';

        http.Response jsonReply(Object? body) => http.Response(
          jsonEncode(body),
          200,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );

        http.Response modelFor(String vid, String mediaUrl) => jsonReply({
          'code': 0,
          'data': {
            'video_model_data': {
              vid: {
                'video_model': jsonEncode({
                  'video_list': {
                    'main': {
                      'main_url': base64Encode(utf8.encode(mediaUrl)),
                      'codec_type': 'h264',
                      'definition': '1080p',
                    },
                  },
                }),
              },
            },
          },
        });

        var guestRegs = 0;
        final guestModelDids = <String>[];
        final guestClient = MockClient((request) async {
          if (request.url.host == 'fixture.qznovelvod.com') {
            expect(
              request.headers.keys.any((k) => k.toLowerCase() == 'referer'),
              isFalse,
            );
            return http.Response(
              '',
              200,
              headers: {'content-type': 'video/mp4'},
            );
          }
          if (request.url.path == '/service/2/device_register/') {
            guestRegs++;
            final did = guestRegs == 1 ? badDid : goodDid;
            final iid = guestRegs == 1
                ? '7345678901234567201'
                : '7345678901234567202';
            return jsonReply({'device_id_str': did, 'install_id_str': iid});
          }
          if (request.url.path ==
              '/reading/bookapi/video_tab/multi_video_model/v') {
            final did = request.url.queryParameters['device_id'] ?? '';
            final vid = request.url.queryParameters['video_id'] ?? '';
            guestModelDids.add(did);
            if (did == badDid) return http.Response('', 200);
            return modelFor(vid, 'https://fixture.qznovelvod.com/$vid.mp4');
          }
          return http.Response('', 200);
        });
        final guestRuntime = CatPawJsRuntime.configured(
          client: guestClient,
          persistentDeviceSession: false,
        );
        addTearDown(guestRuntime.dispose);
        addTearDown(guestClient.close);
        await guestRuntime.init(hongguoScript);

        final ep1 = await guestRuntime.play('', '${series}_$video1');
        expect(ep1.url, 'https://fixture.qznovelvod.com/$video1.mp4');
        expect(
          ep1.header.keys.any((k) => k.toLowerCase() == 'referer'),
          isFalse,
        );
        expect(guestRegs, 2);

        final modelCallsBeforeEp2 = guestModelDids.length;
        final ep2 = await guestRuntime.play('', '${series}_$video2');
        expect(ep2.url, 'https://fixture.qznovelvod.com/$video2.mp4');
        expect(guestRegs, 2);
        expect(guestModelDids.sublist(modelCallsBeforeEp2), [goodDid]);

        SharedPreferences.setMockInitialValues({});
        FlutterSecureStorage.setMockInitialValues({});
        final accountSession = HongguoAccountSession.shared;
        await accountSession.bindProfile('synthetic-bad-bucket-account');
        final accountCookies = HongguoAccountCookies()
          ..merge(Uri.parse('https://hongguoduanju.com/'), [
            'sessionid=synthetic-account-session; Path=/; Secure',
          ]);
        await accountSession.accept(
          accountCookies,
          {'id': '123'},
          expectedRevision: accountSession.revision,
          device: jsonEncode({
            'device_id': badDid,
            'iid': '7345678901234567201',
            'cdid': '00000000-0000-4000-8000-000000000001',
          }),
        );
        addTearDown(accountSession.logout);

        var accountRegs = 0;
        final accountModelDids = <String>[];
        final accountClient = MockClient((request) async {
          if (request.url.host == 'fixture.qznovelvod.com') {
            return http.Response(
              '',
              200,
              headers: {'content-type': 'video/mp4'},
            );
          }
          if (request.url.path == '/service/2/device_register/') {
            accountRegs++;
            return jsonReply({
              'device_id_str': goodDid,
              'install_id_str': '7345678901234567202',
            });
          }
          if (request.url.path ==
              '/reading/bookapi/video_tab/multi_video_model/v') {
            final did = request.url.queryParameters['device_id'] ?? '';
            final vid = request.url.queryParameters['video_id'] ?? '';
            accountModelDids.add(did);
            if (did == badDid) return http.Response('', 200);
            return modelFor(vid, 'https://fixture.qznovelvod.com/acc_$vid.mp4');
          }
          if (request.url.path == '/reading/bookapi/search/tab/v') {
            expect(request.url.queryParameters['device_id'], badDid);
            return page([]);
          }
          return http.Response('', 200);
        });
        final accountScript = await rootBundle.loadString('assets/sources/hongguo.js');
        final accountRuntime = CatPawJsRuntime.configured(
          client: accountClient,
          persistentDeviceSession: false,
          signingConfig: syntheticNativeSigningConfig,
          bundledScriptLoader: () async => accountScript,
        );
        addTearDown(accountRuntime.dispose);
        addTearDown(accountClient.close);
        await accountRuntime.init(accountScript);

        final accEp1 = await accountRuntime.play('', '${series}_$video1');
        expect(accEp1.url, 'https://fixture.qznovelvod.com/acc_$video1.mp4');
        expect(accountRegs, 1);

        final accCallsBeforeEp2 = accountModelDids.length;
        final accEp2 = await accountRuntime.play('', '${series}_$video2');
        expect(accEp2.url, 'https://fixture.qznovelvod.com/acc_$video2.mp4');
        expect(accountRegs, 1);
        expect(accountModelDids.sublist(accCallsBeforeEp2), [goodDid]);
        expect((await accountRuntime.search('保留主设备')).list, isEmpty);
        expect(accountSession.deviceSession, contains(badDid));
      },
    );
    test('详情业务拒绝不会切换接口或重复请求', () async {
      var calls = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/service/2/device_register/') {
          return registration();
        }
        calls++;
        return http.Response('{"code":403}', 200);
      });
      final runtime = CatPawJsRuntime(client);
      addTearDown(runtime.dispose);
      addTearDown(client.close);
      await runtime.init(hongguoScript);
      await expectLater(
        runtime.detail('7683364678067555390'),
        throwsA(anything),
      );
      expect(calls, 1);
    });
    test('6. App 播放解析优先走 V5 gzip 接口并正确解密 spade_a v2，不使用网页预览兜底', () async {
      const media = 'https://synthetic.qznovelvod.com/video/synthetic.mp4';
      const spadeV2 =
          'lM5h2HX5ar0otS63LrItsC1P0O9Oh3GFcYWPh4+CjICMSHBZSEhnTgpnTF1LTA==';
      var modelRequests = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/service/2/device_register/') {
          return registration();
        }
        if (request.url.host.endsWith('qznovelvod.com')) {
          return http.Response(
            'x',
            206,
            headers: {
              'content-type': 'video/mp4',
              'content-range': 'bytes 0-0/1024',
              'content-length': '1',
            },
          );
        }
        modelRequests++;
        expect(request.method, 'POST');
        expect(
          request.url.path,
          '/novel/player/multi_video_model/player/v1',
        );
        expect(request.url.queryParameters['version_code'], '74332');
        expect(request.url.queryParameters['version_name'], '7.4.3.32');
        expect(request.headers['content-encoding'], 'gzip');
        expect(
          request.headers['x-ss-stub'],
          md5.convert(request.bodyBytes).toString().toUpperCase(),
        );
        expect(request.headers['x-medusa'], isNotEmpty);
        final payload =
            jsonDecode(utf8.decode(gzip.decode(request.bodyBytes))) as Map;
        expect(payload['dr_scene'], 'player');
        expect((payload['biz_param'] as Map)['device_level'], 1);
        expect(payload['mixed_video_id_map'], {
          '1': ['7345678901234568001'],
        });
        final model = {
          'video_list': {
            'main': {
              'main_url': base64Encode(utf8.encode(media)),
              'encrypt_info': {'spade_a': spadeV2},
              'video_meta': {
                'codec_type': 'bytevc1',
                'definition': '1080p',
                'vwidth': 1080,
                'vheight': 1920,
                'size': 2048,
              },
            },
          },
        };
        return http.Response(
          jsonEncode({
            'code': 0,
            'data': {
              '1004': {
                '7345678901234568000': {'video_model': '{}'},
                '7345678901234568001': {'video_model': jsonEncode(model)},
              },
            },
          }),
          200,
        );
      });
      final runtime = CatPawJsRuntime(client);
      addTearDown(runtime.dispose);
      addTearDown(client.close);
      await runtime.init(hongguoScript);
      final result = await runtime.play(
        '',
        '7345678901234567001_7345678901234568001',
      );
      expect(result.url, media);
      expect(result.quality, 1080);
      expect(result.decryptionKey, '00112233445566778899aabbccddeeff');
      expect(modelRequests, 1);
    });
    test('7. App 搜索注册会话、精确 ID 与分页传递', () async {
      SharedPreferences.setMockInitialValues({});
      await HongguoGuestSession.shared.clear();
      var registrations = 0;
      final mockClient = MockClient((request) async {
        if (request.url.path == '/service/2/device_register/') {
          registrations++;
          return http.Response(
            jsonEncode({
              'device_id_str': '7345678901234567001',
              'install_id_str': '7345678901234567002',
            }),
            200,
          );
        }
        expect(request.url.path, '/reading/bookapi/search/tab/v');
        expect(request.url.queryParameters['tab_type'], anyOf('11', '29'));
        return http.Response(
          jsonEncode({
            'code': 0,
            'search_tabs': [
              {
                'tab_type': 29,
                'has_more': false,
                'next_offset': 2,
                'data': [
                  {
                    'video_data': [
                      {
                        'series_id': '7345678909999999991',
                        'title': '重生后被霸总宠上天',
                        'cover':
                            'https://images.example.test/never-request.jpg',
                        'episode_cnt': 95,
                        'video_detail': {'series_intro': '重生归来逆袭人生'},
                      },
                    ],
                  },
                  {
                    'video_data': [
                      {
                        'series_id': '7345678909999999992',
                        'title': '真假千金重逢时',
                        'episode_cnt': 70,
                      },
                    ],
                  },
                ],
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final runtime = CatPawJsRuntime(mockClient);
      await runtime.init(hongguoScript);
      final result = await runtime.search('重生');
      expect(registrations, 1);
      expect(result.list.map((row) => row['vod_id']), [
        '7345678909999999991',
        '7345678909999999992',
      ]);
      expect(result.list.first['vod_remarks'], '全95集');
      expect(result.list.first['vod_content'], contains('逆袭人生'));
      expect(result.hasMore, isFalse);
      runtime.dispose();
    });

    test(
      '8. 仓库纯净红线验证：assets/sources 仅允许包含 hongguo.js (其余源归属于本地 GitLab thlredguojs)',
      () {
        final sourcesDir = Directory('assets/sources');
        expect(sourcesDir.existsSync(), isTrue);

        final files = sourcesDir
            .listSync()
            .whereType<File>()
            .where((f) => !f.path.endsWith('.DS_Store'))
            .toList();

        final fileNames = files.map((f) => f.uri.pathSegments.last).toList();
        expect(
          fileNames,
          equals(['hongguo.js']),
          reason:
              'GitHub 仓库 assets/sources 目录严禁混入任何第三方数据源，其余源应保存在本地 GitLab thlredguojs 项目',
        );
      },
    );

    test('9. detail() 透传 contentType=1003 时直接命中 album_detail 接口', () async {
      const albumId = '7699818221737610265';
      final requestedPaths = <String>[];
      final mockClient = MockClient((request) async {
        if (request.url.path == '/service/2/device_register/') {
          return http.Response(
            jsonEncode({
              'install_id_str': '7123456789012345678',
              'device_id_str': '7234567890123456789',
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        requestedPaths.add(request.url.path);
        if (request.url.path == '/novel/player/album_detail/v1/') {
          return http.Response(
            jsonEncode({
              'code': 0,
              'data': {
                'album_data': {
                  'album_id_str': albumId,
                  'title': '《反相之地》续集',
                  'cover': 'https://p3-novel.byteimg.com/novel-pic/test.image',
                  'intro': '合集测试',
                  'episode_cnt': 1,
                  'video_detail_list': [
                    {
                      'series_id_str': '7699812380099742744',
                      'series_title': '反相之地7-1',
                      'content_type': 1001,
                    },
                  ],
                },
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('unexpected', 500);
      });
      final runtime = CatPawJsRuntime.configured(
        client: mockClient,
        signingConfig: syntheticNativeSigningConfig,
        bundledScriptLoader: () async => hongguoScript,
      );
      await runtime.init(hongguoScript);
      final res = await runtime.detail(albumId, contentType: 1003);
      expect(requestedPaths, ['/novel/player/album_detail/v1/']);
      expect(res.vod['vod_name'], '《反相之地》续集');
      expect(res.vod['vod_release_status'], isNot('upcoming'));
      expect(res.vod['vod_episodes'], 1);
      runtime.dispose();
    });

    test('10. directoryApi 返回空分集时仍回退 album_detail 避免合集被误判为待上线', () async {
      const albumId = '7699818221737610265';
      final requestedPaths = <String>[];
      final mockClient = MockClient((request) async {
        if (request.url.path == '/service/2/device_register/') {
          return http.Response(
            jsonEncode({
              'install_id_str': '7123456789012345678',
              'device_id_str': '7234567890123456789',
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        requestedPaths.add(request.url.path);
        if (request.url.path == '/novel/player/multi_video_detail/v1/') {
          return http.Response(
            jsonEncode({'code': 101000, 'message': 'not found'}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (request.url.path == '/reading/bookapi/directory/all_items/v') {
          return http.Response(
            jsonEncode({
              'code': 0,
              'data': {
                'book_info': {
                  'book_id': albumId,
                  'book_name': '《反相之地》续集',
                  'serial_count': '0',
                },
                'item_data_list': [],
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (request.url.path == '/novel/player/album_detail/v1/') {
          return http.Response(
            jsonEncode({
              'code': 0,
              'data': {
                'album_data': {
                  'album_id_str': albumId,
                  'title': '《反相之地》续集',
                  'cover': 'https://p3-novel.byteimg.com/novel-pic/test.image',
                  'intro': '合集救回测试',
                  'episode_cnt': 1,
                  'video_detail_list': [
                    {
                      'series_id_str': '7699812380099742744',
                      'series_title': '反相之地7-1',
                      'content_type': 1001,
                    },
                  ],
                },
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('unexpected', 500);
      });
      final runtime = CatPawJsRuntime.configured(
        client: mockClient,
        signingConfig: syntheticNativeSigningConfig,
        bundledScriptLoader: () async => hongguoScript,
      );
      await runtime.init(hongguoScript);
      final res = await runtime.detail(albumId);
      expect(requestedPaths, [
        '/novel/player/multi_video_detail/v1/',
        '/reading/bookapi/directory/all_items/v',
        '/novel/player/album_detail/v1/',
      ]);
      expect(res.vod['vod_name'], '《反相之地》续集');
      expect(res.vod['vod_release_status'], isNot('upcoming'));
      expect(res.vod['vod_episodes'], 1);
      runtime.dispose();
    });
  });
}
