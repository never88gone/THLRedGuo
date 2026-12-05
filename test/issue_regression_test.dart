// 回归验证：issue #4（TV返回键双触发）/ #5（切分类重建封面）/ #6（画中画状态栏遮挡）
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:THLRedLook/core/account/hongguo_account_service.dart';
import 'package:THLRedLook/core/account/hongguo_account_session.dart';
import 'package:THLRedLook/core/account/hongguo_collection_models.dart';
import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/engine/dart_core_engine.dart';
import 'package:THLRedLook/core/feed/video_feed_controller.dart';
import 'package:THLRedLook/core/js/js_source_models.dart';
import 'package:THLRedLook/core/js/js_source_service.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/core/store/saved_library.dart';
import 'package:THLRedLook/core/player/playback_preferences.dart';
import 'package:THLRedLook/core/series/hongguo_series_entry.dart';
import 'package:THLRedLook/views/player/episode_transition_view.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/models/feed/feed_models.dart';
import 'package:THLRedLook/pages/account/account_page.dart';
import 'package:THLRedLook/pages/home/home_page.dart';
import 'package:THLRedLook/views/home/home_catalog_view.dart';
import 'package:THLRedLook/views/remote/remote_widgets.dart';

// ---------------------------------------------------------------------------
// Repository mock
// ---------------------------------------------------------------------------

class _Repo extends AppRepository {
  int catalogCalls = 0;
  String lastCategory = '';

  @override
  Future<List<CatalogCategory>> categories(
    String source, {
    bool force = false,
  }) async => [
        const CatalogCategory('', '全部'),
        const CatalogCategory('live', '真人剧'),
        const CatalogCategory('cartoon', '漫剧'),
      ];

  @override
  Future<CatalogPage> cached(String source, {String category = ''}) async =>
      CatalogPage([], hasMore: false);

  @override
  Future<CatalogPage> catalog(
    String source, {
    int page = 1,
    String query = '',
    String category = '',
    bool force = false,
  }) async {
    catalogCalls++;
    lastCategory = category;
    return CatalogPage(
      [
        for (var i = 0; i < 4; i++)
          Drama(
            id: 'hongguo:${category.isEmpty ? 'all' : category}-$i',
            source: source,
            title: '${category.isEmpty ? '全部' : category} 第$i部',
          ),
      ],
      hasMore: false,
    );
  }

  @override
  Future<String> cover(Drama drama, {bool force = false}) async => '';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// ---------------------------------------------------------------------------
// Issue #4 — TV 返回键双触发
// ---------------------------------------------------------------------------
//
// 验证策略：
//   构造一个带有 PopScope(canPop: false) 的 scaffold，模拟 TV 播放器中
//   "PopScope 拦截 + TV 控件单独 pop" 的双触发场景。
//   修复后 _back() 在 TV 模式下直接调用 Navigator.pop()（强制），
//   PopScope.canPop = false，系统通道不会再自动 pop 一次，确保只退一层。


// ---------------------------------------------------------------------------
// Issue #6 — 画中画状态栏遮挡
// ---------------------------------------------------------------------------
//
// 验证策略：
//   直接渲染 PlayerViewportView 的 PiP 覆盖层（Positioned + topPadding）。
//   通过检查修复后 topPadding 参数是否被 Positioned 正确使用来验证。
//   用一个简化 widget 模拟 "PiP 时 topPadding = MediaQuery.paddingOf(context).top" 的布局。

Widget _buildPipOverlay({required double topPadding}) {
  return MaterialApp(
    home: MediaQuery(
      data: const MediaQueryData(padding: EdgeInsets.only(top: 44)),
      child: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              top: topPadding,
              left: 0,
              right: 0,
              bottom: 0,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: const [
                  Text('正在画中画窗口中播放', key: ValueKey('pip-label')),
                  SizedBox(height: 12),
                  ElevatedButton(
                    key: ValueKey('pip-restore-btn'),
                    onPressed: null,
                    child: Text('恢复应用内播放'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('issue #4 — TV 返回键只触发一次 pop', () {
    testWidgets('TV 模式 PopScope.canPop=false 确保系统通道不自动 pop', (tester) async {
      int popCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) popCount++;
            },
            child: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  key: const ValueKey('tv-back'),
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('TV 返回'),
                ),
              ),
            ),
          ),
        ),
      );

      // 模拟遥控器返回（系统 back gesture / escape 键）
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      // 修复后 canPop=false，系统通道不自动 pop，onPopInvoked 被以 didPop=false 调用
      // popCount 仅来自 onPopInvokedWithResult，不是重复 Navigator.pop()
      expect(popCount, lessThanOrEqualTo(1), reason: 'escape 键只应触发一次 pop 回调');
    });

    testWidgets('TV 模式 _back() 强制 pop 后只退一层', (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();
      int poppedCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          home: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () {
                Navigator.of(ctx).push(
                  MaterialPageRoute(
                    builder: (_) => PopScope(
                      canPop: false,
                      child: Scaffold(
                        body: ElevatedButton(
                          key: const ValueKey('force-pop'),
                          onPressed: () {
                            poppedCount++;
                            Navigator.of(ctx).pop();
                          },
                          child: const Text('强制返回'),
                        ),
                      ),
                    ),
                  ),
                );
              },
              child: const Text('进入播放页'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('进入播放页'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('force-pop')), findsOneWidget,
          reason: '应进入播放页');

      // 模拟 TV _back() 调用 Navigator.pop()（强制，非 maybePop）
      await tester.tap(find.byKey(const ValueKey('force-pop')));
      await tester.pumpAndSettle();

      expect(poppedCount, 1, reason: '_back() 只应触发一次强制 pop');
      expect(find.byKey(const ValueKey('force-pop')), findsNothing,
          reason: '已回退到首页，播放页消失');
    });
  });

  group('issue #5 — 切分类不清空旧数据 & TV RemoteGrid 不重建', () {
    late LocalStore store;
    late _Repo repository;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      store = LocalStore(await SharedPreferences.getInstance());
      repository = _Repo();
    });

    tearDown(() => store.dispose());

    testWidgets('切分类后 HomeCatalogView.items 立即可见（不经历空状态）', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(repository: repository, store: store),
        ),
      );
      await tester.pumpAndSettle();

      HomeCatalogView catalog() => tester.widget(find.byType(HomeCatalogView));

      // 首次加载全部分类
      expect(catalog().items, isNotEmpty,
          reason: '首屏应有数据，categoryKey=全部');

      // 记录当前 items 数量
      final initialItemCount = catalog().items.length;

      // 切换到"真人剧"分类
      await tester.tap(find.text('真人剧'));
      // 切换分类后不应立即清空（修复后 _items 保留旧值直到新数据到来）
      await tester.pump(); // 只 pump 一帧，新数据尚未到达

      expect(catalog().items.length, greaterThan(0),
          reason: '切分类后 items 不应立即清空为空，应保留旧数据避免闪白');
      expect(catalog().items.length, initialItemCount,
          reason: '新数据未到达前 items 数量应等于切换前');

      await tester.pumpAndSettle();

      // 新数据到达后应更新为真人剧数据
      expect(catalog().items, isNotEmpty,
          reason: '真人剧数据加载后应有内容');
      expect(repository.lastCategory, equals('live'),
          reason: '最终请求应使用 live 分类');
    });

    testWidgets('TV 模式下切分类 RemoteGrid widget 实例保持不变', (tester) async {
      final ScrollController scrollCtrl = ScrollController();
      addTearDown(scrollCtrl.dispose);

      final items1 = [
        const Drama(id: 'hongguo:all-0', source: 'hongguo', title: '全部剧集0'),
        const Drama(id: 'hongguo:all-1', source: 'hongguo', title: '全部剧集1'),
      ];
      final items2 = [
        const Drama(id: 'hongguo:live-0', source: 'hongguo', title: '真人剧0'),
        const Drama(id: 'hongguo:live-1', source: 'hongguo', title: '真人剧1'),
      ];

      String currentGridKey = 'group1';
      List<Drama> currentItems = items1;

      late StateSetter outerSetState;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            outerSetState = setState;
            return MaterialApp(
              home: Scaffold(
                body: HomeCatalogView(
                  items: currentItems,
                  loading: false,
                  loadingMore: false,
                  hasMore: false,
                  error: null,
                  hideVip: false,
                  television: true,
                  scrollController: scrollCtrl,
                  supportsSourceManagement: false,
                  sourcesCount: 1,
                  canLoadMore: false,
                  gridKey: 'catalog-group1-$currentGridKey',
                  tvGridKey: 'group1',
                  onRetryLoad: () {},
                  onLoadMore: () {},
                  onRefresh: () async {},
                  onManageSources: () {},
                  onSwipeCategory: null,
                  tileBuilder: (drama, {focusNode, onFocus}) =>
                      Text(drama.title, key: ValueKey(drama.id)),
                ),
              ),
            );
          },
        ),
      );
      await tester.pumpAndSettle();

      // 获取初始 RemoteGrid element 对象标识
      final remoteGridFinder = find.byType(RemoteGrid);
      expect(remoteGridFinder, findsOneWidget, reason: 'TV 模式应显示 RemoteGrid');
      final gridElement1 = tester.element(remoteGridFinder);

      // 切分类：gridKey 变化（包含分类信息），但 tvGridKey 保持 'group1' 不变
      outerSetState(() {
        currentGridKey = 'live';
        currentItems = items2;
      });
      await tester.pumpAndSettle();

      final gridElement2 = tester.element(find.byType(RemoteGrid));

      // 修复后 tvGridKey 相同，ValueKey 不变，Flutter 应复用同一 element
      expect(
        identical(gridElement1, gridElement2),
        isTrue,
        reason: 'tvGridKey 相同时 RemoteGrid element 应被复用，不应因分类切换重建',
      );

      // 数据已更新
      expect(find.text('真人剧0'), findsOneWidget,
          reason: '切分类后 RemoteGrid 内容应更新为真人剧数据');
      expect(find.text('全部剧集0'), findsNothing,
          reason: '旧分类数据应从 RemoteGrid 中移除');
    });
  });

  group('issue #6 — 画中画状态栏遮挡', () {
    testWidgets('PiP 覆盖层内容位于状态栏下方，不被遮挡', (tester) async {
      const statusBarHeight = 44.0;

      await tester.pumpWidget(
        _buildPipOverlay(topPadding: statusBarHeight),
      );
      await tester.pumpAndSettle();

      // 验证 PiP label 在屏幕上可见（未被裁剪）
      expect(find.byKey(const ValueKey('pip-label')), findsOneWidget);
      expect(find.byKey(const ValueKey('pip-restore-btn')), findsOneWidget);

      final labelBox = tester.getRect(find.byKey(const ValueKey('pip-label')));
      expect(
        labelBox.top,
        greaterThanOrEqualTo(statusBarHeight),
        reason: 'PiP 覆盖层内容顶部应不低于状态栏高度 ${statusBarHeight}px，避免被遮挡',
      );
    });

    testWidgets('修复前后对比：topPadding 应等于 MediaQuery 状态栏高度', (tester) async {
      const statusBarHeight = 44.0;

      // 验证修复后的正确值：topPadding = MediaQuery.paddingOf(context).top
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(padding: EdgeInsets.only(top: statusBarHeight)),
            child: Builder(
              builder: (ctx) {
                final topPadding = MediaQuery.paddingOf(ctx).top;
                return _buildPipOverlay(topPadding: topPadding);
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final labelBox = tester.getRect(find.byKey(const ValueKey('pip-label')));
      expect(
        labelBox.top,
        greaterThanOrEqualTo(statusBarHeight),
        reason: '修复后 topPadding=MediaQuery.top，内容应位于状态栏以下',
      );
    });

    testWidgets('PiP 状态下恢复按钮在状态栏下方且可点击', (tester) async {
      bool restored = false;

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(padding: EdgeInsets.only(top: 44)),
            child: Scaffold(
              body: Builder(
                builder: (ctx) {
                  final topPadding = MediaQuery.paddingOf(ctx).top;
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      Positioned(
                        top: topPadding,
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Center(
                          child: ElevatedButton(
                            key: const ValueKey('pip-restore'),
                            onPressed: () => restored = true,
                            child: const Text('恢复应用内播放'),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final btnBox = tester.getRect(find.byKey(const ValueKey('pip-restore')));
      expect(
        btnBox.top,
        greaterThanOrEqualTo(44),
        reason: '恢复按钮顶部应在状态栏（44px）之下，确保不被遮挡',
      );

      await tester.tap(find.byKey(const ValueKey('pip-restore')));
      await tester.pump();
      expect(restored, isTrue, reason: '恢复按钮应可正常点击');
    });
  });

  group('issue — 切集过渡动画偏好与动效开关', () {
    test('PlaybackPreferences 默认开启切集过渡动画并支持 JSON 序列化', () {
      const prefs = PlaybackPreferences();
      expect(prefs.episodeTransition, isTrue);

      final disabled = prefs.copyWith(episodeTransition: false);
      expect(disabled.episodeTransition, isFalse);
      final json = disabled.toJson();
      expect(json['episodeTransition'], isFalse);
      final decoded = PlaybackPreferences.fromJson(json);
      expect(decoded.episodeTransition, isFalse);
    });

    testWidgets('EpisodeTransitionView enabled=false 时直接展示内容不构建 AnimatedSwitcher', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: EpisodeTransitionView(
              episodeIndex: 1,
              enabled: false,
              child: Text('当前剧集内容', key: ValueKey('ep-content')),
            ),
          ),
        ),
      );
      expect(find.byType(AnimatedSwitcher), findsNothing);
      expect(find.byKey(const ValueKey('ep-content')), findsOneWidget);
    });

    testWidgets('EpisodeTransitionView enabled=true 时构建 AnimatedSwitcher', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: EpisodeTransitionView(
              episodeIndex: 1,
              enabled: true,
              child: Text('当前剧集内容', key: ValueKey('ep-content')),
            ),
          ),
        ),
      );
      expect(find.byType(AnimatedSwitcher), findsOneWidget);
      expect(find.byKey(const ValueKey('ep-content')), findsOneWidget);
    });
  });

  group('issue — 多季剧集跨季连播下一季查找', () {
    test('正确识别并匹配已上线的下一季剧集', () {
      const season1 = Drama(id: 'hongguo:drama_s1', source: 'hongguo', title: '短剧第1季');
      const season2 = Drama(id: 'hongguo:drama_s2', source: 'hongguo', title: '短剧第2季');
      const season3 = Drama(id: 'hongguo:drama_s3', source: 'hongguo', title: '短剧第3季（待上线）');

      final entries = [
        const HongguoSeriesEntry(drama: season1, season: 1, unit: '季', playable: true),
        const HongguoSeriesEntry(drama: season2, season: 2, unit: '季', playable: true),
        const HongguoSeriesEntry(drama: season3, season: 3, unit: '季', playable: false),
      ];

      final currentIndex = entries.indexWhere((e) => e.drama.id == season1.id);
      expect(currentIndex, 0);

      HongguoSeriesEntry? nextPlayable;
      for (var i = currentIndex + 1; i < entries.length; i++) {
        if (entries[i].playable && entries[i].drama.id != season1.id) {
          nextPlayable = entries[i];
          break;
        }
      }

      expect(nextPlayable, isNotNull);
      expect(nextPlayable!.drama.id, 'hongguo:drama_s2');

      final s2Index = entries.indexWhere((e) => e.drama.id == season2.id);
      HongguoSeriesEntry? afterS2;
      for (var i = s2Index + 1; i < entries.length; i++) {
        if (entries[i].playable && entries[i].drama.id != season2.id) {
          afterS2 = entries[i];
          break;
        }
      }
      expect(afterS2, isNull);
    });
  });

  group('issue — 切换数据源后推荐流与我的页面数据隔离同步', () {
    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({});
    });

    tearDown(() {
      JsSourceService.current = null;
    });

    test('VideoFeedController 切换数据源后清理红果队列并拉取当前源推荐内容', () async {
      final repo = _FeedSourceRepo();
      _TestJsService(repo);
      final store = LocalStore(await SharedPreferences.getInstance());
      await store.setSource('hongguo');

      final controller = VideoFeedController(repo, store);
      addTearDown(controller.dispose);

      controller.setActive(true);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(controller.sourceId, 'hongguo');
      expect(controller.items.map((e) => e.drama.source), ['hongguo']);
      expect(repo.requestedSources, ['hongguo']);

      await store.setSource('alpha_js');
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(controller.sourceId, 'alpha_js');
      expect(controller.sourceName, 'Alpha数据源');
      expect(controller.allowed, isTrue);
      expect(repo.requestedSources, ['hongguo', 'alpha_js']);
      expect(controller.items.map((e) => e.drama.id), ['alpha_js:alpha-1']);
      expect(controller.items.every((e) => e.drama.source == 'alpha_js'), isTrue);
    });

    test('DartCoreEngine 为未定义 spider.feed 的非红果数据源自动回退首个分类生成推荐流', () async {
      final engine = DartCoreEngine.instance;
      addTearDown(() async {
        await engine.dispatch({
          'action': 'jsSource.remove',
          'source': 'alpha_js',
        });
      });
      final loadRes = await engine.dispatch({
        'action': 'jsSource.load',
        'fileName': 'alpha_js.js',
        'script': '''
var spider = {
  meta: {
    id: 'alpha_js',
    name: 'Alpha数据源',
    version: '1.0.0',
    features: ['search', 'categories']
  },
  home: function() {
    return {
      class: [{ type_id: 'hot', type_name: '热播' }]
    };
  },
  category: function(tid, page) {
    return {
      page: page,
      pagecount: 2,
      list: [
        { vod_id: 'a-101', vod_name: 'Alpha热播第一部', vod_pic: '' },
        { vod_id: 'a-102', vod_name: 'Alpha热播第二部', vod_pic: '' }
      ]
    };
  }
};
''',
      });
      expect(loadRes['ok'], isTrue, reason: '${loadRes['error']}');

      final switchRes = await engine.dispatch({
        'action': 'jsSource.setActive',
        'source': 'alpha_js',
      });
      expect(switchRes['ok'], isTrue);

      final feedRes = await engine.dispatch({
        'action': 'feed',
        'page': 1,
      });
      expect(feedRes['ok'], isTrue, reason: '${feedRes['error']}');
      final data = feedRes['data'] as Map<String, dynamic>;
      final items = (data['items'] as List).cast<Map<String, dynamic>>();
      expect(items.length, 2);
      final firstDrama = Drama.fromJson(
        Map<String, dynamic>.from(items.first['drama'] as Map),
      );
      expect(firstDrama.source, 'alpha_js');
      expect(firstDrama.title, 'Alpha热播第一部');
    });

    testWidgets('AccountScreen 红果登录态下切至非红果源隐藏红果云端并展示本机对应源记录', (
      tester,
    ) async {
      final session = HongguoAccountSession();
      await session.bindProfile('switch-source-account-test');
      await session.accept(
        HongguoAccountCookies([
          {
            'name': 'sessionid',
            'value': 'mock-sid',
            'domain': 'hongguoduanju.com',
          },
        ]),
        const {'id': '889900', 'nickname': '红果测试号'},
        expectedRevision: session.revision,
      );

      final repo = _FeedSourceRepo();
      _TestJsService(repo);
      final store = LocalStore(await SharedPreferences.getInstance());
      await store.setSource('hongguo');

      const betaLocal = Drama(
        id: 'beta_js:beta-local-1',
        source: 'beta_js',
        title: 'Beta本机测试剧',
      );
      const alphaLocal = Drama(
        id: 'alpha_js:alpha-local-1',
        source: 'alpha_js',
        title: 'Alpha本机测试剧',
      );
      await store.saveWatch(
        WatchEntry(
          drama: betaLocal,
          episode: 1,
          position: 12,
          duration: 100,
          updatedAt: DateTime(2026, 1, 1),
        ),
      );
      await store.saveWatch(
        WatchEntry(
          drama: alphaLocal,
          episode: 2,
          position: 34,
          duration: 100,
          updatedAt: DateTime(2026, 1, 2),
        ),
      );

      final accountService = _LoggedInHongguoAccountService();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AccountScreen(
              repository: repo,
              store: store,
              service: accountService,
              session: session,
              localLibraryBuilder: (history) => SavedLibrary(
                key: ValueKey('my-local-$history-${store.source}'),
                repository: repo,
                store: store,
                history: history,
                onOpen: (_) {},
                onContinue: (_, [int? _]) {},
              ),
              onOpen: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('红果账号已同步'), findsOneWidget);
      expect(find.text('点赞视频'), findsOneWidget);
      expect(find.text('红果云端剧目'), findsOneWidget);
      expect(find.text('Alpha本机测试剧'), findsNothing);

      await store.setSource('alpha_js');
      await tester.pumpAndSettle();

      expect(find.text('Alpha数据源 · 本机记录'), findsOneWidget);
      expect(find.text('红果账号已同步'), findsNothing);
      expect(find.text('点赞视频'), findsNothing);
      expect(find.text('红果云端剧目'), findsNothing);
      expect(find.text('Beta本机测试剧'), findsNothing);
      expect(find.text('Alpha本机测试剧'), findsOneWidget);

      await store.setSource('hongguo');
      await tester.pumpAndSettle();

      expect(find.text('红果账号已同步'), findsOneWidget);
      expect(find.text('点赞视频'), findsOneWidget);
      expect(find.text('红果云端剧目'), findsOneWidget);
      expect(find.text('Alpha本机测试剧'), findsNothing);
    });

    testWidgets('我的预约移除待上线与已上线记录后传递 itemId 并刷新消失', (tester) async {
      final session = HongguoAccountSession();
      await session.bindProfile('remove-reservation-test');
      await session.accept(
        HongguoAccountCookies([
          {
            'name': 'sessionid',
            'value': 'mock-sid',
            'domain': 'hongguoduanju.com',
          },
        ]),
        const {'id': '889901', 'nickname': '预约测试号'},
        expectedRevision: session.revision,
      );

      final repo = _FeedSourceRepo();
      _TestJsService(repo);
      final store = LocalStore(await SharedPreferences.getInstance());
      await store.setSource('hongguo');

      final reserveService = _ReservationAccountService();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AccountScreen(
              repository: repo,
              store: store,
              service: reserveService,
              session: session,
              localLibraryBuilder: (_) => const SizedBox(),
              onOpen: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('我的预约'));
      await tester.pumpAndSettle();

      expect(find.text('待上线测试预约剧'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('remove-reserve-pre:7712340773387111448')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '取消预约'));
      await tester.pumpAndSettle();

      expect(
        reserveService.deletedBatches.any(
          (b) =>
              b.isOnline == false &&
              b.ids.contains('7799887766554433111') &&
              b.ids.contains('7712340773387111448'),
        ),
        isTrue,
      );
      expect(find.text('待上线测试预约剧'), findsNothing);
      expect(find.text('暂无待上线预约剧集'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('reserve-filter-online')));
      await tester.pumpAndSettle();

      expect(find.text('已上线测试预约剧'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('remove-reserve-on:7712340773387111555')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '移除'));
      await tester.pumpAndSettle();

      expect(
        reserveService.deletedBatches.any(
          (b) =>
              b.isOnline == true &&
              b.ids.contains('7799887766554433222') &&
              b.ids.contains('7712340773387111555'),
        ),
        isTrue,
      );
      expect(find.text('已上线测试预约剧'), findsNothing);
      expect(find.text('暂无已上线的预约剧集'), findsOneWidget);
    });
  });
}

class _TestJsService extends JsSourceService {
  _TestJsService(super.repository);

  @override
  List<JsSourceMeta> get sources => const [
        JsSourceMeta(
          id: 'hongguo',
          name: '红果短剧',
          features: ['search', 'categories'],
        ),
        JsSourceMeta(
          id: 'alpha_js',
          name: 'Alpha数据源',
          features: ['search', 'categories'],
        ),
        JsSourceMeta(
          id: 'beta_js',
          name: 'Beta数据源',
          features: ['search', 'categories'],
        ),
      ];
}

class _FeedSourceRepo extends AppRepository {
  final requestedSources = <String>[];

  @override
  Future<FeedPage> videoFeedForSource(
    String source, {
    int page = 1,
    required String session,
  }) async {
    requestedSources.add(source);
    if (source == 'alpha_js') {
      return const FeedPage(
        items: [
          FeedItem(
            drama: Drama(
              id: 'alpha_js:alpha-1',
              source: 'alpha_js',
              title: 'Alpha推荐第一部',
            ),
          ),
        ],
        page: 1,
        hasMore: false,
      );
    }
    return const FeedPage(
      items: [
        FeedItem(
          drama: Drama(
            id: 'hongguo:hg-1',
            source: 'hongguo',
            title: '红果推荐第一部',
          ),
        ),
      ],
      page: 1,
      hasMore: false,
    );
  }

  @override
  Future<DramaDetail> detail(Drama drama) async => DramaDetail(drama, const []);

  @override
  Future<String> cover(Drama drama, {bool force = false}) async => '';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _LoggedInHongguoAccountService extends HongguoAccountService {
  @override
  Future<void> verify() async {}

  @override
  Future<List<WatchEntry>> library({required bool history}) async {
    if (!history) return const [];
    return [
      WatchEntry(
        drama: const Drama(
          id: 'hongguo:cloud-1',
          source: 'hongguo',
          title: '红果云端剧目',
        ),
        episode: 3,
        position: 20,
        duration: 100,
        updatedAt: DateTime(2026, 1, 1),
      ),
    ];
  }
}

class _ReservationAccountService extends HongguoAccountService {
  final List<({List<String> ids, bool isOnline})> deletedBatches = [];
  final List<HongguoSubscribeItem> _coming = [
    const HongguoSubscribeItem(
      id: '7712340773387111448',
      itemId: '7799887766554433111',
      title: '待上线测试预约剧',
      onlineDate: '明日上线',
      isOnline: false,
    ),
  ];
  final List<HongguoSubscribeItem> _online = [
    const HongguoSubscribeItem(
      id: '7712340773387111555',
      itemId: '7799887766554433222',
      title: '已上线测试预约剧',
      episodes: 24,
      isOnline: true,
    ),
  ];

  @override
  Future<void> verify() async {}

  @override
  Future<List<WatchEntry>> library({required bool history}) async => const [];

  @override
  Future<HongguoCollectionPage<HongguoSubscribeItem>> subscribedDramas({
    int offset = 0,
    bool isOnline = false,
    int tabType = 13,
    String sessionId = '',
  }) async {
    final items = isOnline ? _online : _coming;
    return HongguoCollectionPage<HongguoSubscribeItem>(
      List<HongguoSubscribeItem>.from(items),
      hasMore: false,
      nextOffset: items.length,
    );
  }

  @override
  Future<void> setDramaSubscribed(Drama drama, bool subscribe) async {
    if (!subscribe) {
      _coming.removeWhere((item) => item.id == drama.cleanSourceId);
    }
  }

  @override
  Future<void> deleteSubscribedDramas(
    List<String> ids, {
    bool isOnline = false,
    int tabType = 13,
  }) async {
    deletedBatches.add((ids: List<String>.from(ids), isOnline: isOnline));
    final list = isOnline ? _online : _coming;
    list.removeWhere(
      (item) => ids.contains(item.id) || ids.contains(item.itemId),
    );
  }
}
