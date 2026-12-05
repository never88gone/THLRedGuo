import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:THLRedLook/core/account/hongguo_account_service.dart';
import 'package:THLRedLook/core/account/hongguo_account_session.dart';
import 'package:THLRedLook/core/account/hongguo_account_social.dart';
import 'package:THLRedLook/core/account/hongguo_social_models.dart';
import 'package:THLRedLook/core/js/catpaw_js_runtime.dart';
import 'package:THLRedLook/models/catalog/models.dart';

class _Service extends HongguoAccountService {
  _Service(HongguoAccountSession session) : super(session: session);
  bool fail = false;
  bool failSocial = false;
  Drama? lastSocialDrama;
  Drama? lastSubscribedDrama;
  bool? lastSubscribeFlag;
  Completer<HongguoSocialSnapshot>? gate;
  HongguoSocialSnapshot value = const HongguoSocialSnapshot([
    HongguoEpisodeLike('7345678901234567998', 1, false, 10),
  ], []);
  @override
  Future<HongguoSocialSnapshot> social(Drama drama) async {
    lastSocialDrama = drama;
    if (failSocial) {
      throw const HongguoAccountFailure('官方详情接口服务异常');
    }
    return value;
  }

  @override
  Future<void> setDramaSubscribed(Drama drama, bool subscribe) async {
    lastSubscribedDrama = drama;
    lastSubscribeFlag = subscribe;
  }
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
  test('待上线剧直接透传内容类型并信任官方 socialDetail 预约状态，失败时不掩盖异常', () async {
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
      contentType: 1007,
      itemType: 14,
    );

    final controller = HongguoAccountSocial(service: service);
    addTearDown(controller.dispose);
    service.value = const HongguoSocialSnapshot(
      [],
      [],
      onlineSubscribed: true,
      isOnline: false,
    );
    await controller.load(upcoming);
    expect(service.lastSocialDrama?.contentType, 1007);
    expect(service.lastSocialDrama?.itemType, 14);
    expect(controller.isSubscribed(upcoming), isTrue);
    expect(controller.snapshot(upcoming)?.onlineSubscribed, isTrue);

    controller.markUnsubscribedIds([upcoming.cleanSourceId]);
    expect(controller.isSubscribed(upcoming), isFalse);

    await controller.subscribe(upcoming, true);
    expect(service.lastSubscribedDrama?.itemType, 14);
    expect(service.lastSubscribeFlag, isTrue);
    expect(controller.isSubscribed(upcoming), isTrue);

    service.failSocial = true;
    await expectLater(
      controller.load(upcoming),
      throwsA(isA<HongguoAccountFailure>()),
    );

    await session.logout();
    expect(controller.isSubscribed(upcoming), isFalse);
  });

  test('subscribeDelete 发送 64 位整数数组与 reading.snssdk.com 且 subscribeList 保留 itemId', () async {
    final client = MockClient((request) async {
      if (request.url.path == '/service/2/device_register/') {
        return http.Response(
          '{"device_id_str":"7345678901234567100","install_id_str":"7345678901234567200"}',
          200,
        );
      }
      return http.Response('{"code":0}', 200);
    });
    final runtime = CatPawJsRuntime(client);
    addTearDown(runtime.dispose);
    await runtime.init(await rootBundle.loadString('assets/sources/hongguo.js'));

    final req = await runtime.accountRequest('subscribeDelete', {
      'itemIds': ['7712340773387111448', '7712340773387111449'],
      'isOnline': 'true',
      'tabType': 13,
    });
    final uri = Uri.parse(req['url'] as String);
    expect(uri.host, 'reading.snssdk.com');
    expect(uri.path, '/reading/user/subscribe/delete/v');
    expect(
      req['body'],
      '{"item_id":[7712340773387111448,7712340773387111449],"all_select":false,"not_del_item_id":[],"is_online":true,"tab_type":13}',
    );

    final parsedList = runtime.accountParse(
      'subscribeList',
      '{"code":0,"data":{"has_more":false,"next_offset":0,"subscribe_items":[{"item_id":7799887766554433221,"is_online":true,"subscribe_data":{"series_id":7712340773387111448,"title":"已上线短剧","episode_cnt":20}}]}}',
    );
    final items = parsedList['items'] as List;
    expect(items.length, 1);
    final row = Map<String, dynamic>.from(items.first as Map);
    expect(row['id'], '7712340773387111448');
    expect(row['itemId'], '7799887766554433221');

    final parsedDel = runtime.accountParse(
      'subscribeDelete',
      '{"status_code":0,"data":{"is_online":true}}',
    );
    expect(parsedDel['valid'], isTrue);
  });
}
