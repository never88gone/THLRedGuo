import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/player/carplay_bridge_service.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/utils/privacy/privacy_lock_controller.dart';

class _CarPlayMockRepo extends AppRepository {
  List<Drama> catalogItems = const [];
  List<CatalogCategory> mockCategories = const [];
  Map<String, CatalogPage> pagedCatalog = {};
  final List<({int page, String category, bool force})> catalogCalls = [];
  Map<String, DramaDetail> detailsById = {};
  List<DownloadJob> downloadJobs = const [];
  Map<String, PlaybackPlan> localPlans = {};
  Map<String, PlaybackPlan> onlinePlans = {};
  bool failDetail = false;

  @override
  Future<dynamic> initialize() async {}

  @override
  Future<List<CatalogCategory>> categories(
    String source, {
    bool force = false,
  }) async {
    if (mockCategories.isNotEmpty) return mockCategories;
    return super.categories(source, force: force);
  }

  @override
  Future<CatalogPage> catalog(
    String source, {
    int page = 1,
    String query = '',
    String category = '',
    bool force = false,
  }) async {
    catalogCalls.add((page: page, category: category, force: force));
    if (query.isNotEmpty) {
      return CatalogPage(
        catalogItems.where((d) => d.title.contains(query)).toList(),
      );
    }
    final exact = pagedCatalog['$category|$page'];
    if (exact != null) return exact;
    return CatalogPage(catalogItems);
  }

  @override
  Future<CatalogPage> cached(String source, {String category = ''}) async =>
      CatalogPage(const []);

  @override
  Future<String> cover(Drama drama, {bool force = false}) async => drama.cover;

  @override
  Future<DramaDetail> detail(Drama drama) async {
    if (failDetail) throw AppFailure('模拟断网');
    final found = detailsById[drama.id];
    if (found != null) return found;
    throw AppFailure('未找到剧集详情');
  }

  @override
  Future<List<DownloadJob>> downloads() async => downloadJobs;

  @override
  Future<PlaybackPlan?> localPlayback(Drama drama, Episode episode) async =>
      localPlans['${drama.id}:${episode.number}'];

  @override
  Future<PlaybackPlan> resolve(
    Drama drama,
    Episode episode, {
    int quality = 0,
  }) async {
    final found = onlinePlans['${drama.id}:${episode.number}'];
    if (found != null) return found;
    throw AppFailure('未找到在线播放地址');
  }

  @override
  Future<PlaybackPlan> fallback(PlaybackPlan current) async => current;

  @override
  Future<void> cancelPlayback() async {}

  @override
  Future<void> release(String session) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channelName = 'duanju/carplay_test';
  const channel = MethodChannel(channelName);

  const sampleDrama = Drama(
    id: 'hongguo:cp_101',
    source: 'hongguo',
    sourceId: 'cp_101',
    title: '车载热播短剧',
    category: 'app:discover:playlet',
    episodes: 3,
  );

  final sampleEpisodes = [
    Episode(const {'id': 'ep1', 'title': '初遇', 'currentEpisode': 1}, 1),
    Episode(const {'id': 'ep2', 'title': '转折', 'currentEpisode': 2}, 2),
    Episode(const {'id': 'ep3', 'title': '终章', 'currentEpisode': 3}, 3),
  ];

  group('CarPlayBridgeService 数据桥接与视频播放解析验证', () {
    late SharedPreferences prefs;
    late LocalStore store;
    late _CarPlayMockRepo repo;
    late CarPlayBridgeService service;
    final nativeReceivedCalls = <MethodCall>[];

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      store = LocalStore(prefs);
      repo = _CarPlayMockRepo()
        ..catalogItems = [sampleDrama]
        ..detailsById = {
          sampleDrama.id: DramaDetail(sampleDrama, sampleEpisodes),
        }
        ..onlinePlans = {
          '${sampleDrama.id}:1': const PlaybackPlan(
            url: 'https://video.example.com/cp_101_1.mp4',
            headers: {'Referer': 'https://example.com'},
          ),
          '${sampleDrama.id}:2': const PlaybackPlan(
            url: 'https://video.example.com/cp_101_2.mp4',
          ),
        };
      nativeReceivedCalls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            nativeReceivedCalls.add(call);
            if (call.method == 'getConnectionState') {
              return {
                'connected': true,
                'supportsVideoPlayback': true,
                'playing': true,
              };
            }
            return true;
          });

      service = CarPlayBridgeService(
        channel: channel,
        isIosOverride: true,
      );
    });

    tearDown(() {
      service.detach();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('getDashboard 聚合播放历史、收藏、推荐与已下载离线剧集，并支持显示分类转换', () async {
      await store.toggleFavorite(sampleDrama);
      await store.saveWatch(
        WatchEntry(
          drama: sampleDrama,
          episode: 2,
          position: 35.5,
          duration: 120.0,
          updatedAt: DateTime.now(),
        ),
      );
      repo.downloadJobs = [
        DownloadJob(
          id: 'job_1',
          drama: sampleDrama,
          episode: sampleEpisodes[0],
          state: 'completed',
        ),
        DownloadJob(
          id: 'job_2',
          drama: sampleDrama,
          episode: sampleEpisodes[1],
          state: 'completed',
        ),
      ];

      service.attach(repository: repo, store: store);
      final dashboard =
          await service.handleMethodCall(const MethodCall('getDashboard'))
              as Map<String, dynamic>;

      expect(dashboard['ready'], isTrue);
      expect(dashboard['locked'], isFalse);

      final history = dashboard['history'] as List;
      expect(history, hasLength(1));
      expect((history.first as Map)['episode'], 2);
      expect((history.first as Map)['position'], 35.5);
      expect(((history.first as Map)['drama'] as Map)['category'], '真人剧');

      final favorites = dashboard['favorites'] as List;
      expect(favorites, hasLength(1));

      final offline = dashboard['offlineDramas'] as List;
      expect(offline, hasLength(1));
      expect((offline.first as Map)['downloadedCount'], 2);
      expect((offline.first as Map)['firstEpisode'], 1);

      final recs = dashboard['recommendations'] as List;
      expect(recs, hasLength(1));
    });

    test('隐私锁处于锁定状态时 getDashboard 与 resolvePlayback 均安全拦截', () async {
      SharedPreferences.setMockInitialValues({
        'privacy_mode_enabled': true,
        'privacy_gesture_salt': 'salt123',
        'privacy_gesture_hash': 'hash123',
      });
      final lockedPrefs = await SharedPreferences.getInstance();
      final privacy = PrivacyLockController(lockedPrefs);
      expect(privacy.isLocked, isTrue);

      service.attach(
        repository: repo,
        store: store,
        privacyController: privacy,
      );

      final dashboard =
          await service.handleMethodCall(const MethodCall('getDashboard'))
              as Map<String, dynamic>;
      expect(dashboard['ready'], isFalse);
      expect(dashboard['locked'], isTrue);
      expect(dashboard['history'], isEmpty);

      await expectLater(
        () => service.handleMethodCall(
          MethodCall('resolvePlayback', {
            'drama': sampleDrama.toJson(),
            'episodeNumber': 1,
          }),
        ),
        throwsA(isA<PlatformException>()),
      );
    });

    test('resolvePlayback 优先采用本地离线缓存，无离线时回退在线地址并携带历史续播秒数', () async {
      await store.saveWatch(
        WatchEntry(
          drama: sampleDrama,
          episode: 2,
          position: 42.0,
          duration: 100.0,
          updatedAt: DateTime.now(),
        ),
      );
      repo.localPlans['${sampleDrama.id}:1'] = const PlaybackPlan(
        url: '/var/mobile/Containers/Data/Downloads/cp_101_1.mp4',
        local: true,
      );

      service.attach(repository: repo, store: store);

      final ep1Resolved =
          await service.handleMethodCall(
                MethodCall('resolvePlayback', {
                  'drama': sampleDrama.toJson(),
                  'episodeNumber': 1,
                }),
              )
              as Map<String, dynamic>;
      expect(ep1Resolved['local'], isTrue);
      expect(
        ep1Resolved['url'],
        '/var/mobile/Containers/Data/Downloads/cp_101_1.mp4',
      );
      expect(ep1Resolved['resumePosition'], 0.0);

      final ep2Resolved =
          await service.handleMethodCall(
                MethodCall('resolvePlayback', {
                  'drama': sampleDrama.toJson(),
                  'episodeNumber': 2,
                }),
              )
              as Map<String, dynamic>;
      expect(ep2Resolved['local'], isFalse);
      expect(ep2Resolved['url'], 'https://video.example.com/cp_101_2.mp4');
      expect(ep2Resolved['resumePosition'], 42.0);
      expect(ep2Resolved['episodes'], hasLength(3));
    });

    test('断网时 getDramaDetail 自动降级展示本地已下载离线剧集', () async {
      repo.failDetail = true;
      repo.downloadJobs = [
        DownloadJob(
          id: 'job_1',
          drama: sampleDrama,
          episode: sampleEpisodes[0],
          state: 'completed',
        ),
      ];
      service.attach(repository: repo, store: store);

      final detail =
          await service.handleMethodCall(
                MethodCall('getDramaDetail', {
                  'drama': sampleDrama.toJson(),
                  'offlineOnly': false,
                }),
              )
              as Map<String, dynamic>;
      final episodes = detail['episodes'] as List;
      expect(episodes, hasLength(1));
      expect((episodes.first as Map)['number'], 1);
      expect((episodes.first as Map)['downloaded'], isTrue);
    });

    test('reportProgress 回写观看历史且 pauseInAppPlayer 触发应用内播放器暂停', () async {
      var pausedInApp = false;
      service.attach(repository: repo, store: store);
      service.registerInAppPauseCallback('player_1', () {
        pausedInApp = true;
      });

      final paused = await service.handleMethodCall(
        const MethodCall('pauseInAppPlayer'),
      );
      expect(paused, isTrue);
      expect(pausedInApp, isTrue);

      final reported = await service.handleMethodCall(
        MethodCall('reportProgress', {
          'drama': {
            ...sampleDrama.toJson(),
            'category': '真人剧',
            'rawCategory': sampleDrama.category,
          },
          'episodeNumber': 3,
          'position': 68.0,
          'duration': 95.0,
          'force': true,
        }),
      );
      expect(reported, isTrue);

      final saved = store.watched(sampleDrama.id);
      expect(saved, isNotNull);
      expect(saved!.episode, 3);
      expect(saved.position, 68.0);
      expect(saved.drama.category, '真人剧');
    });

    test('loadRecommendationsPage 与 getDashboard 支持推荐分页、分类切换及 force 强刷', () async {
      const dramaPage1 = Drama(
        id: 'hongguo:p1_1',
        source: 'hongguo',
        sourceId: 'p1_1',
        title: '第一页热剧',
      );
      const dramaPage2 = Drama(
        id: 'hongguo:p2_1',
        source: 'hongguo',
        sourceId: 'p2_1',
        title: '第二页新剧',
      );
      const dramaRomance = Drama(
        id: 'hongguo:rom_1',
        source: 'hongguo',
        sourceId: 'rom_1',
        title: '甜宠分类短剧',
      );

      repo.mockCategories = const [
        CatalogCategory.all,
        CatalogCategory('romance', '甜宠'),
      ];
      repo.pagedCatalog = {
        '|1': CatalogPage(const [dramaPage1], hasMore: true, page: 1),
        '|2': CatalogPage(const [dramaPage2], hasMore: false, page: 2),
        'romance|1': CatalogPage(const [dramaRomance], hasMore: true, page: 1),
      };
      service.attach(repository: repo, store: store);

      final firstDash =
          await service.handleMethodCall(const MethodCall('getDashboard'))
              as Map<String, dynamic>;
      expect(firstDash['recommendPage'], 1);
      expect(firstDash['recommendHasMore'], isTrue);
      expect(firstDash['categories'], hasLength(2));
      expect(
        ((firstDash['recommendations'] as List).first as Map)['title'],
        '第一页热剧',
      );
      expect(repo.catalogCalls, hasLength(1));

      await service.handleMethodCall(const MethodCall('getDashboard'));
      expect(repo.catalogCalls, hasLength(1));

      await service.handleMethodCall(
        const MethodCall('getDashboard', {'force': true}),
      );
      expect(repo.catalogCalls, hasLength(2));
      expect(repo.catalogCalls.last.force, isTrue);

      final secondPage =
          await service.handleMethodCall(
                const MethodCall('loadRecommendationsPage', {
                  'page': 2,
                  'category': '',
                }),
              )
              as Map<String, dynamic>;
      expect(secondPage['page'], 2);
      expect(secondPage['hasMore'], isFalse);
      expect(
        ((secondPage['items'] as List).first as Map)['title'],
        '第二页新剧',
      );

      final romancePage =
          await service.handleMethodCall(
                const MethodCall('loadRecommendationsPage', {
                  'page': 1,
                  'category': 'romance',
                  'force': true,
                }),
              )
              as Map<String, dynamic>;
      expect(romancePage['category'], 'romance');
      expect(romancePage['hasMore'], isTrue);
      expect(
        ((romancePage['items'] as List).first as Map)['title'],
        '甜宠分类短剧',
      );
    });
  });
}
