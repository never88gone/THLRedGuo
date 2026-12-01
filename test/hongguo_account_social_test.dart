import 'dart:async';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:THLRedLook/core/account/hongguo_account_service.dart';
import 'package:THLRedLook/core/account/hongguo_account_session.dart';
import 'package:THLRedLook/core/account/hongguo_account_social.dart';
import 'package:THLRedLook/core/account/hongguo_collection_models.dart';
import 'package:THLRedLook/core/account/hongguo_social_models.dart';
import 'package:THLRedLook/models/catalog/models.dart';

class _Service extends HongguoAccountService {
  _Service(HongguoAccountSession session) : super(session: session);
  bool fail = false;
  bool failSocial = false;
  List<HongguoSubscribeItem> reservedItems = const [];
  Completer<HongguoSocialSnapshot>? gate;
  HongguoSocialSnapshot value = const HongguoSocialSnapshot([
    HongguoEpisodeLike('7345678901234567998', 1, false, 10),
  ], []);
  @override
  Future<HongguoSocialSnapshot> social(Drama drama) async {
    if (failSocial) {
      throw const HongguoAccountFailure('官方详情接口服务异常');
    }
    return value;
  }

  @override
  Future<HongguoCollectionPage<HongguoSubscribeItem>> subscribedDramas({
    int offset = 0,
    bool isOnline = false,
    int tabType = 13,
    String sessionId = '',
  }) async => HongguoCollectionPage(
    isOnline ? const [] : reservedItems,
    hasMore: false,
    nextOffset: reservedItems.length,
  );

  @override
  Future<void> setDramaSubscribed(Drama drama, bool subscribe) async {}
  @override
  Future<HongguoSocialSnapshot> setLiked(
    Drama drama,
    HongguoEpisodeLike episode,
    bool liked,
  ) async {
    if (fail) throw const HongguoAccountFailure('synthetic failure');
    return gate?.future ??
        HongguoSocialSnapshot([
          HongguoEpisodeLike(episode.id, episode.number, liked, 11),
        ], []);
  }
}

final drama = Drama(
  id: 'hongguo:7345678901234567999',
  source: 'hongguo',
  sourceId: '7345678901234567999',
  title: '合成',
  cover: '',
  description: '',
  episodes: 2,
);
Future<void> login(HongguoAccountSession session, String id) async {
  final jar = HongguoAccountCookies()
    ..merge(Uri.parse('https://hongguoduanju.com/'), [
      'sessionid=synthetic; Path=/; Secure',
    ]);
  await session.accept(jar, {'id': id}, expectedRevision: session.revision);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('失败保留已确认点赞状态，服务端确认后才更新', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final session = HongguoAccountSession();
    await session.bindProfile('social');
    await login(session, '123');
    final service = _Service(session);
    final controller = HongguoAccountSocial(service: service);
    addTearDown(controller.dispose);
    await controller.load(drama);
    final episode = controller.snapshot(drama)!.episode(1)!;
    service.fail = true;
    await expectLater(
      controller.like(drama, episode, true),
      throwsA(isA<HongguoAccountFailure>()),
    );
    expect(controller.snapshot(drama)!.episode(1)!.liked, false);
    service.fail = false;
    await controller.like(drama, episode, true);
    expect(controller.snapshot(drama)!.episode(1)!.liked, true);
  });
  test('账号切换后拒绝旧账号的进行中响应', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final session = HongguoAccountSession();
    await session.bindProfile('social-race');
    await login(session, '123');
    final service = _Service(session);
    final controller = HongguoAccountSocial(service: service);
    addTearDown(controller.dispose);
    await controller.load(drama);
    service.gate = Completer();
    final pending = controller.like(
      drama,
      controller.snapshot(drama)!.episode(1)!,
      true,
    );
    final rejected = expectLater(
      pending,
      throwsA(isA<HongguoAccountFailure>()),
    );
    await Future<void>.delayed(Duration.zero);
    await session.logout();
    await login(session, '456');
    service.gate!.complete(
      const HongguoSocialSnapshot([
        HongguoEpisodeLike('7345678901234567998', 1, true, 11),
      ], []),
    );
    await rejected;
    expect(controller.snapshot(drama), isNull);
    expect(controller.busy(drama), false);
  });
  test('待上线剧在 socialDetail 失败或返回未预约时，以个人预约列表为准同步为已预约', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final session = HongguoAccountSession();
    await session.bindProfile('social-subscribe-sync');
    await login(session, '123');
    final service = _Service(session);
    final upcoming = Drama(
      id: 'hongguo:7712340773387111448',
      source: 'hongguo',
      sourceId: '7712340773387111448',
      title: '待上线官方已预约测试剧',
      cover: '',
      description: '',
      episodes: 0,
      releaseStatus: 'upcoming',
      onlineDate: '即将上线',
    );
    service.reservedItems = [
      HongguoSubscribeItem(
        id: upcoming.cleanSourceId,
        title: upcoming.title,
        releaseStatus: 'upcoming',
        isOnline: false,
        subscribed: true,
      ),
    ];
    service.failSocial = true;

    final controller = HongguoAccountSocial(service: service);
    addTearDown(controller.dispose);
    await controller.load(upcoming);
    expect(controller.isSubscribed(upcoming), isTrue);
    expect(controller.snapshot(upcoming)?.onlineSubscribed, isTrue);

    service.failSocial = false;
    service.value = const HongguoSocialSnapshot(
      [],
      [],
      onlineSubscribed: false,
      isOnline: false,
    );
    await controller.load(upcoming);
    expect(controller.isSubscribed(upcoming), isTrue);

    await controller.subscribe(upcoming, false);
    expect(controller.isSubscribed(upcoming), isFalse);

    await session.logout();
    expect(controller.isSubscribed(upcoming), isFalse);
  });
}
