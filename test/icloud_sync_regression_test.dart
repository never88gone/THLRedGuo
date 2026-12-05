import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/js/js_source_models.dart';
import 'package:THLRedLook/core/js/js_source_service.dart';
import 'package:THLRedLook/core/store/follow_state.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/core/sync/cloud_sync_merger.dart';
import 'package:THLRedLook/core/sync/icloud_sync_service.dart';
import 'package:THLRedLook/core/sync/webdav_client.dart';
import 'package:THLRedLook/core/sync/webdav_payload_codec.dart';
import 'package:THLRedLook/core/sync/webdav_sync_service.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/pages/settings/webdav_sync_page.dart';

class _TwoSourceRepo extends AppRepository {
  String _active = 'hongguo';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<int> jsSourceScan() async => 2;

  @override
  Future<List<JsSourceMeta>> jsSourceList() async => const [
    JsSourceMeta(id: 'hongguo', name: '红果短剧'),
    JsSourceMeta(id: 'ext_source', name: '外部测试源'),
  ];

  @override
  Future<bool> jsSourceSetActive(String sourceId) async {
    _active = sourceId;
    return true;
  }

  @override
  Future<String> jsSourceGetActive() async => _active;
}

void main() => runICloudRegressionTests();

void runICloudRegressionTests({String? fixtureJson}) {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('duanju/icloud.regression');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late LocalStore store;
  late ICloudSyncService service;
  late Map<String, String> cloud;
  late List<String> writes;
  late Map<String, dynamic> fixture;
  Future<void> Function(String)? beforeRead;
  var available = true;

  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    store = LocalStore(prefs);
    await prefs.setBool(ICloudSyncService.prefSyncEnabled, true);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    service = ICloudSyncService(channel: channel);
    fixture =
        jsonDecode(
              fixtureJson ??
                  File(
                    'test/fixtures/icloud_flutter_v1.json',
                  ).readAsStringSync(),
            )
            as Map<String, dynamic>;
    cloud = {
      ICloudSyncService.keyHistory: jsonEncode(fixture['history']),
      ICloudSyncService.keyFollows: jsonEncode(fixture['follows']),
      ICloudSyncService.keySettings: jsonEncode(fixture['settings']),
    };
    writes = [];
    beforeRead = null;
    available = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments as Map?;
      final key = args?['key'] as String?;
      switch (call.method) {
        case 'synchronize':
          return available;
        case 'getString':
          final value = cloud[key];
          await beforeRead?.call(key!);
          return value;
        case 'setString':
          writes.add(key!);
          cloud[key] = args!['value'] as String;
          return true;
      }
      return null;
    });
  });

  tearDown(() async {
    await ICloudSyncService.instance.setSyncEnabled(false, store);
    service.dispose();
    store.dispose();
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test(
    'shared fixture matches Flutter serializer with exact long ID and UTC fractions',
    () {
      final entry = WatchEntry.fromJson(
        Map<String, dynamic>.from((fixture['history'] as List).single as Map),
      );
      expect(entry.toJson(), (fixture['history'] as List).single);
      expect(entry.drama.cleanSourceId, '7688558312157088793');
      expect(entry.updatedAt.microsecond, 456);
    },
  );

  test(
    'tvOS compatible payload merges favorites and history without echo upload',
    () async {
      final history = jsonDecode(cloud[ICloudSyncService.keyHistory]!) as List;
      (history.single as Map)['updatedAt'] = '2026-10-24T08:05:01Z';
      (history.single as Map)['drama'].remove('metadataSchema');
      cloud[ICloudSyncService.keyHistory] = jsonEncode(history);
      final follows = jsonDecode(cloud[ICloudSyncService.keyFollows]!) as Map;
      (follows['follows'] as Map)['hongguo:7688558312157088793'] = 'wishlist';
      cloud[ICloudSyncService.keyFollows] = jsonEncode(follows);
      await service.syncWithCloud(store);
      expect(store.history.single.episode, 3);
      expect(store.history.single.position, 45.25);
      expect(store.favorites.single.id, 'hongguo:7688558312157088793');
      expect(store.playbackPreferences.danmaku, false);
      await service.syncWithCloud(store);
      expect(writes, isEmpty);
    },
  );

  test(
    'new local history is uploaded once and the next pull does not rewrite metadata',
    () async {
      final remote = WatchEntry.fromJson(
        Map<String, dynamic>.from((fixture['history'] as List).single as Map),
      );
      await store.saveWatch(
        WatchEntry(
          drama: remote.drama,
          episode: 7,
          position: 61,
          duration: 120,
          updatedAt: remote.updatedAt.add(const Duration(hours: 1)),
        ),
      );
      await service.syncWithCloud(store);
      expect(
        (jsonDecode(cloud[ICloudSyncService.keyHistory]!) as List)
            .single['episode'],
        7,
      );
      expect(
        writes.where((key) => key == ICloudSyncService.keyHistory),
        hasLength(1),
      );
      final count = writes.length;
      await service.syncWithCloud(store);
      expect(writes.length, count);
    },
  );

  test(
    'notification while reading triggers a second pull with the latest progress',
    () async {
      final entered = Completer<void>();
      final release = Completer<void>();
      var held = false;
      beforeRead = (key) async {
        if (key == ICloudSyncService.keyHistory && !held) {
          held = true;
          entered.complete();
          await release.future;
        }
      };
      final pending = service.syncWithCloud(store);
      await entered.future;
      final history = jsonDecode(cloud[ICloudSyncService.keyHistory]!) as List;
      (history.single as Map)['episode'] = 9;
      (history.single as Map)['updatedAt'] = '2026-10-24T09:05:01.123456Z';
      cloud[ICloudSyncService.keyHistory] = jsonEncode(history);
      await service.syncWithCloud(store);
      release.complete();
      await pending;
      for (
        var i = 0;
        i < 100 && (service.isSyncing || store.history.single.episode != 9);
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(store.history.single.episode, 9);
    },
  );

  test(
    'disabling sync during a read preserves local data and cancels upload',
    () async {
      final entered = Completer<void>();
      final release = Completer<void>();
      beforeRead = (key) async {
        if (key == ICloudSyncService.keyHistory) {
          entered.complete();
          await release.future;
        }
      };
      final pending = service.syncWithCloud(store);
      await entered.future;
      await service.setSyncEnabled(false, store);
      release.complete();
      await pending;
      expect(store.history, isEmpty);
      expect(writes, isEmpty);
      expect(service.lastStatusMessage, '已停用');
    },
  );

  test(
    'bad record preserves the original cloud value and imports other records',
    () async {
      final history = jsonDecode(cloud[ICloudSyncService.keyHistory]!) as List;
      history.insert(0, {'drama': false, 'updatedAt': false});
      final raw = jsonEncode(history);
      cloud[ICloudSyncService.keyHistory] = raw;
      await service.syncWithCloud(store);
      expect(store.history, hasLength(1));
      expect(cloud[ICloudSyncService.keyHistory], raw);
      expect(service.lastStatusMessage, contains('格式不兼容'));
    },
  );

  test(
    'old playback cache uploads on startup without replaying or changing timestamps',
    () async {
      const backupPath = String.fromEnvironment('OLD_HISTORY_LOCAL_BACKUP');
      final rows = backupPath.isNotEmpty
          ? jsonDecode(File(backupPath).readAsStringSync()) as List
          : List.generate(180, (index) {
              final row = Map<String, dynamic>.from(
                (fixture['history'] as List).single as Map,
              );
              row['drama'] = {
                ...Map<String, dynamic>.from(row['drama'] as Map),
                'id': 'hongguo:old-ios-$index',
                'sourceId': 'old-ios-$index',
                'title': '旧记录合成剧 $index',
                'cover': '',
              };
              row['episode'] = index % 24 + 1;
              row['position'] = index + 0.25;
              row['duration'] = 300;
              row['updatedAt'] = DateTime(
                2026,
                9,
                1,
                10,
                index,
              ).toIso8601String();
              return row;
            });
      store.dispose();
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      SharedPreferences.setMockInitialValues({
        'history': jsonEncode(rows),
        'favorites': jsonEncode((fixture['follows'] as Map)['dramas']),
      });
      final prefs = await SharedPreferences.getInstance();
      store = LocalStore(prefs);
      await prefs.setBool(ICloudSyncService.prefSyncEnabled, true);
      await prefs.setInt(
        ICloudSyncService.prefLastSyncDate,
        DateTime.now().millisecondsSinceEpoch,
      );
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(store.history, hasLength(rows.length));
      final expected = [
        for (final entry in store.history)
          {
            'id': entry.drama.id,
            'episode': entry.episode,
            'position': entry.position,
            'duration': entry.duration,
            'updatedAtMillis': entry.updatedAt.millisecondsSinceEpoch,
          },
      ];
      cloud.clear();
      service.initialize(store);
      for (
        var i = 0;
        i < 300 &&
            (!cloud.containsKey(ICloudSyncService.keyHistory) ||
                service.isSyncing);
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      final uploaded = jsonDecode(cloud[ICloudSyncService.keyHistory]!) as List;
      expect(uploaded, hasLength(ICloudSyncService.maxHistoryCount));
      final byId = {
        for (final row in uploaded) (row['drama'] as Map)['id']: row,
      };
      for (final row in expected.take(ICloudSyncService.maxHistoryCount)) {
        final actual = byId[row['id']]!;
        expect(actual['episode'], row['episode']);
        expect(actual['position'], row['position']);
        expect(actual['duration'], row['duration']);
        expect(
          DateTime.parse(actual['updatedAt'] as String).millisecondsSinceEpoch,
          row['updatedAtMillis'],
        );
        expect(actual['updatedAt'], endsWith('Z'));
      }
      expect(store.favorites, hasLength(1));
      final writeCount = writes.length;
      await service.syncWithCloud(store);
      expect(writes.length, writeCount);
      const exportPath = String.fromEnvironment('OLD_HISTORY_EXPORT');
      if (exportPath.isNotEmpty) {
        await File(exportPath).writeAsString(
          jsonEncode({
            'history': cloud[ICloudSyncService.keyHistory],
            'expected': expected,
            'count': rows.length,
          }),
        );
      }
    },
  );

  test('unavailable iCloud is reported as failure and never uploads', () async {
    available = false;
    await service.syncWithCloud(store);
    expect(store.history, isEmpty);
    expect(writes, isEmpty);
    expect(service.lastSyncDate, isNull);
    expect(service.lastStatusMessage, contains('失败'));
  });

  test(
    'local source switch is never reverted by older or slightly skewed cloud settings and syncs cleanly',
    () async {
      final jsService = JsSourceService(_TwoSourceRepo());
      addTearDown(jsService.dispose);
      await jsService.reload();

      cloud[ICloudSyncService.keySettings] = jsonEncode({
        'source': 'hongguo',
        'danmaku': false,
        'updatedAt': DateTime.now()
            .toUtc()
            .add(const Duration(seconds: 30))
            .toIso8601String(),
      });

      await store.setCatalogSource('ext_source', allSources: false);
      expect(store.source, 'ext_source');
      expect(store.hasPendingSourceSync, isTrue);

      await service.syncWithCloud(store);

      expect(store.source, 'ext_source');
      expect(store.hasPendingSourceSync, isFalse);
      final uploadedSettings =
          jsonDecode(cloud[ICloudSyncService.keySettings]!) as Map;
      expect(uploadedSettings['source'], 'ext_source');

      final futureMs = DateTime.now()
          .toUtc()
          .add(const Duration(minutes: 5))
          .millisecondsSinceEpoch;
      cloud[ICloudSyncService.keySettings] = jsonEncode({
        'source': 'hongguo',
        'danmaku': false,
        'updatedAt': DateTime.fromMillisecondsSinceEpoch(
          futureMs,
          isUtc: true,
        ).toIso8601String(),
      });
      await service.syncWithCloud(store);
      expect(store.source, 'hongguo');
      final writeCountAfterPull = writes.length;
      await service.syncWithCloud(store);
      expect(writes.length, writeCountAfterPull);
    },
  );

  group('WebDAV 全平台同步、端到端加密与双云冲突防循环回归', () {
    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      SyncCoordinator.instance.clearConflict();
    });

    test('WebDavPayloadCodec AES-256-GCM 加解密与错密校验', () async {
      const drama = Drama(
        id: 'hongguo:enc-1',
        source: 'hongguo',
        title: '加密同步测试剧',
      );
      final encoded = await WebDavPayloadCodec.encodePayload(
        history: [
          WatchEntry(
            drama: drama,
            episode: 5,
            position: 42,
            duration: 120,
            updatedAt: DateTime.utc(2026, 6, 1, 10, 0),
          ),
        ],
        favorites: {drama.id: drama},
        followStates: {drama.id: FollowState.initial(drama, null)},
        deletedFollows: const {'hongguo:del-f': 1700000000000},
        deletedHistory: const {'hongguo:del-h': 1700000001000},
        source: 'hongguo',
        danmaku: false,
        settingsUpdatedAtMs: 1700000002000,
        passphrase: 'strong-sync-password',
      );

      final outer = jsonDecode(encoded) as Map<String, dynamic>;
      expect(outer['encrypted'], isTrue);
      expect(outer['cipher'], 'aes-256-gcm');
      expect(encoded.contains('加密同步测试剧'), isFalse);

      await expectLater(
        WebDavPayloadCodec.decodePayload(encoded),
        throwsA(
          isA<WebDavSyncFailure>().having(
            (e) => e.code,
            'code',
            'ENCRYPTION_PASSWORD_REQUIRED',
          ),
        ),
      );

      await expectLater(
        WebDavPayloadCodec.decodePayload(encoded, passphrase: 'wrong-pass'),
        throwsA(
          isA<WebDavSyncFailure>().having(
            (e) => e.code,
            'code',
            'ENCRYPTION_WRONG_PASSWORD',
          ),
        ),
      );

      final decoded = await WebDavPayloadCodec.decodePayload(
        encoded,
        passphrase: 'strong-sync-password',
      );
      expect(decoded.wasEncrypted, isTrue);
      expect(decoded.state.history.single.drama.title, '加密同步测试剧');
      expect(decoded.state.history.single.episode, 5);
      expect(decoded.state.dramas.single.id, drama.id);
      expect(decoded.state.danmaku, isFalse);
      expect(decoded.state.deletedFollows['hongguo:del-f'], 1700000000000);
    });

    test('WebDavSyncService 自定义文件名首次创建、幂等防回写及 412 并发重拉合并', () async {
      final remoteFiles = <String, String>{};
      final remoteEtags = <String, String>{};
      final createdDirs = <String>{};
      var putCount = 0;
      var etagSeq = 1;
      var simulateConflict412Once = false;

      final mockHttp = MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'PROPFIND') {
          if (createdDirs.contains(path) || path == '/dav/') {
            return http.Response('', 207);
          }
          return http.Response('', 404);
        }
        if (request.method == 'MKCOL') {
          createdDirs.add(path);
          return http.Response('', 201);
        }
        if (request.method == 'GET') {
          final body = remoteFiles[path];
          if (body == null) return http.Response('Not Found', 404);
          return http.Response(
            body,
            200,
            headers: {
              'etag': remoteEtags[path] ?? 'etag-0',
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }
        if (request.method == 'PUT') {
          if (simulateConflict412Once) {
            simulateConflict412Once = false;
            const otherDrama = Drama(
              id: 'hongguo:peer-1',
              source: 'hongguo',
              title: '另一设备并发新剧',
            );
            remoteFiles[path] = await WebDavPayloadCodec.encodePayload(
              history: [
                WatchEntry(
                  drama: otherDrama,
                  episode: 2,
                  position: 10,
                  duration: 60,
                  updatedAt: DateTime.utc(2026, 7, 1, 12, 0),
                ),
              ],
              favorites: {otherDrama.id: otherDrama},
              followStates: {otherDrama.id: FollowState.initial(otherDrama, null)},
              deletedFollows: const {},
              deletedHistory: const {},
              source: 'hongguo',
              danmaku: true,
              settingsUpdatedAtMs: 1000,
            );
            remoteEtags[path] = 'etag-concurrent';
            return http.Response('Precondition Failed', 412);
          }
          final ifMatch = request.headers['if-match'];
          if (ifMatch != null &&
              remoteEtags[path] != null &&
              ifMatch != remoteEtags[path]) {
            return http.Response('Precondition Failed', 412);
          }
          putCount++;
          remoteFiles[path] = request.body;
          final nextEtag = 'etag-${etagSeq++}';
          remoteEtags[path] = nextEtag;
          return http.Response('', 201, headers: {'etag': nextEtag});
        }
        return http.Response('Method Not Allowed', 405);
      });

      final webdav = WebDavSyncService(client: WebDavClient(client: mockHttp));
      addTearDown(webdav.dispose);

      await webdav.saveConfig(
        store.preferences,
        serverUrl: 'https://dav.example.com/dav',
        username: 'user1',
        password: 'app-password',
        remoteFolder: '/THLRedGuo/Family',
        fileName: 'ipad_profile',
        encryptionEnabled: false,
        encryptionPassword: '',
      );
      await store.saveWatch(
        WatchEntry(
          drama: const Drama(
            id: 'hongguo:local-w1',
            source: 'hongguo',
            title: '本机剧一',
          ),
          episode: 3,
          position: 15,
          duration: 100,
          updatedAt: DateTime.utc(2026, 7, 1, 10, 0),
        ),
      );
      await webdav.setSyncEnabled(true, store);

      const expectedFilePath = '/dav/THLRedGuo/Family/ipad_profile.json';
      expect(remoteFiles.containsKey(expectedFilePath), isTrue);
      expect(putCount, 1);

      // 无变更再次同步时不应该发出冗余 PUT
      await webdav.syncWithCloud(store);
      expect(putCount, 1);

      // 模拟写入时遭遇 412 并发冲突：自动重拉合并另一设备数据后再回写
      await store.saveWatch(
        WatchEntry(
          drama: const Drama(
            id: 'hongguo:local-w2',
            source: 'hongguo',
            title: '本机剧二',
          ),
          episode: 1,
          position: 5,
          duration: 80,
          updatedAt: DateTime.utc(2026, 7, 1, 11, 0),
        ),
      );
      simulateConflict412Once = true;
      await webdav.syncWithCloud(store);

      expect(
        store.history.map((e) => e.drama.id),
        containsAll(['hongguo:local-w1', 'hongguo:local-w2', 'hongguo:peer-1']),
      );
      expect(putCount, 2);
    });

    test('双云冲突检测：本地与 WebDAV 设置冲突保留本地并触发冲突提醒，往返震荡自动熔断', () async {
      final jsService = JsSourceService(_TwoSourceRepo());
      addTearDown(jsService.dispose);
      await jsService.reload();

      final remotePayload = await WebDavPayloadCodec.encodePayload(
        history: const [],
        favorites: const {},
        followStates: const {},
        deletedFollows: const {},
        deletedHistory: const {},
        source: 'hongguo',
        danmaku: true,
        settingsUpdatedAtMs: DateTime.now()
            .toUtc()
            .add(const Duration(minutes: 2))
            .millisecondsSinceEpoch,
      );
      final remoteFiles = <String, String>{
        '/dav/THLRedGuo/sync_v1.json': remotePayload,
      };
      final mockHttp = MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'PROPFIND') return http.Response('', 207);
        if (request.method == 'GET') {
          final body = remoteFiles[path];
          return body == null
              ? http.Response('', 404)
              : http.Response(body, 200, headers: {'etag': 'etag-1'});
        }
        if (request.method == 'PUT') {
          remoteFiles[path] = request.body;
          return http.Response('', 200, headers: {'etag': 'etag-2'});
        }
        return http.Response('', 405);
      });

      final webdav = WebDavSyncService(client: WebDavClient(client: mockHttp));
      addTearDown(webdav.dispose);
      await webdav.saveConfig(
        store.preferences,
        serverUrl: 'https://dav.example.com/dav',
        username: 'user1',
        password: 'pwd',
        remoteFolder: '/THLRedGuo',
        fileName: 'sync_v1.json',
        encryptionEnabled: false,
        encryptionPassword: '',
      );
      await store.preferences.setBool(WebDavSyncService.prefSyncEnabled, true);

      // 本地主动切换为 ext_source（待同步脏标记），而 WebDAV 云端时间更新但仍是 hongguo
      await store.setCatalogSource('ext_source', allSources: false);
      expect(store.hasPendingSourceSync, isTrue);

      await webdav.syncWithCloud(store);
      expect(store.source, 'ext_source');
      expect(SyncCoordinator.instance.activeConflict, isNotNull);
      expect(SyncCoordinator.instance.activeConflict!.code, 'SETTINGS_CONFLICT');
      expect(SyncCoordinator.instance.isCrossSyncPaused, isTrue);

      SyncCoordinator.instance.clearConflict();
      expect(SyncCoordinator.instance.activeConflict, isNull);
      expect(SyncCoordinator.instance.isCrossSyncPaused, isFalse);

      // 模拟短时间内 iCloud 与 WebDAV 往返切换不同状态摘要，触发防循环熔断
      SyncCoordinator.instance.notifyChannelAppliedChange(
        origin: SyncChannelKind.icloud,
        digest: 'digest-a',
        conflictDetails: const [],
      );
      SyncCoordinator.instance.notifyChannelAppliedChange(
        origin: SyncChannelKind.webdav,
        digest: 'digest-b',
        conflictDetails: const [],
      );
      SyncCoordinator.instance.notifyChannelAppliedChange(
        origin: SyncChannelKind.icloud,
        digest: 'digest-a',
        conflictDetails: const [],
      );
      expect(SyncCoordinator.instance.activeConflict?.code, 'PING_PONG_LOOP');
      expect(SyncCoordinator.instance.isCrossSyncPaused, isTrue);
    });

    testWidgets('WebDavSyncPage 配置输入、测试连接及冲突提醒卡片渲染与清理', (tester) async {
      debugDefaultTargetPlatformOverride = null;
      final mockHttp = MockClient((request) async {
        if (request.method == 'PROPFIND') return http.Response('', 207);
        if (request.method == 'MKCOL') return http.Response('', 201);
        return http.Response('', 404);
      });
      final webdav = WebDavSyncService(client: WebDavClient(client: mockHttp));
      addTearDown(webdav.dispose);

      SyncCoordinator.instance.reportConflict(
        SyncConflictNotice(
          code: 'PING_PONG_LOOP',
          title: '检测到双端来回同步冲突',
          message: '测试冲突提示文案',
          detectedAt: DateTime(2026, 7, 1),
          details: const ['数据源冲突：hongguo vs ext_source'],
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: WebDavSyncPage(store: store, service: webdav),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('webdav-conflict-card')), findsOneWidget);
      expect(find.text('检测到双端来回同步冲突'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const ValueKey('webdav-server-field')),
      );
      await tester.enterText(
        find.byKey(const ValueKey('webdav-server-field')),
        'https://dav.jianguoyun.com/dav/',
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('webdav-user-field')),
      );
      await tester.enterText(
        find.byKey(const ValueKey('webdav-user-field')),
        'test@example.com',
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('webdav-password-field')),
      );
      await tester.enterText(
        find.byKey(const ValueKey('webdav-password-field')),
        'secret-token',
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('webdav-filename-field')),
      );
      await tester.enterText(
        find.byKey(const ValueKey('webdav-filename-field')),
        'custom_sync.json',
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('webdav-test-btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('webdav-test-btn')));
      await tester.pumpAndSettle();
      expect(find.text('连接成功，目录读写校验正常'), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, 800));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('webdav-conflict-dismiss-btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('webdav-conflict-card')), findsNothing);
    });
  });
}
