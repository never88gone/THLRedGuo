import 'dart:convert';
import 'dart:io';

import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/engine/dart_core_engine.dart';
import 'package:THLRedLook/core/js/js_source_models.dart';
import 'package:THLRedLook/core/js/js_source_presets.dart';
import 'package:THLRedLook/core/js/js_source_service.dart';
import 'package:THLRedLook/core/store/follow_state.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/models/lan/lan_document.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _EngineBackedRepository extends AppRepository {
  _EngineBackedRepository(this.engine);

  final DartCoreEngine engine;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  Future<Map<String, dynamic>> _callAction(
    String action, [
    Map<String, dynamic> input = const {},
  ]) async {
    final res = await engine.dispatch({'action': action, ...input});
    if (res['ok'] == true) {
      return Map<String, dynamic>.from(res['data'] as Map? ?? const {});
    }
    throw Exception(res['error']?.toString() ?? '引擎调用失败');
  }

  @override
  Future<int> jsSourceScan() async {
    final res = await _callAction('jsSource.scan');
    return (res['count'] as num?)?.toInt() ?? 0;
  }

  @override
  Future<List<JsSourceMeta>> jsSourceList() async {
    final res = await _callAction('jsSource.list');
    return (res['items'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => JsSourceMeta.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  @override
  Future<bool> jsSourceSaveAndLoad(String script, String fileName) async {
    final res = await _callAction('jsSource.saveAndLoad', {
      'script': script,
      'fileName': fileName,
    });
    return res['ok'] == true;
  }

  @override
  Future<bool> jsSourceSetActive(String sourceId) async {
    final res = await _callAction('jsSource.setActive', {'source': sourceId});
    return res['ok'] == true;
  }

  @override
  Future<bool> jsSourceRemove(String sourceId) async {
    final res = await _callAction('jsSource.remove', {'source': sourceId});
    return res['ok'] == true;
  }

  @override
  Future<bool> jsSourceClearAll() async {
    final res = await _callAction('jsSource.clearAll');
    return res['ok'] == true;
  }

  @override
  Future<List<CatalogCategory>> categories(
    String source, {
    bool force = false,
  }) async {
    final res = await _callAction('categories', {
      'source': source,
      'force': force,
    });
    return (res['items'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => CatalogCategory.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }
}

class _DirectHttpOverrides extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late DartCoreEngine engine;
  late _EngineBackedRepository repository;
  late JsSourceService jsService;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('thl_js_follow_test_');
    engine = DartCoreEngine.instance;
    await engine.dispatch({'action': 'initialize', 'directory': tempDir.path});
    await engine.dispatch({'action': 'jsSource.clearAll'});
    repository = _EngineBackedRepository(engine);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    jsService = JsSourceService(repository, prefs);
  });

  tearDown(() async {
    await engine.dispatch({'action': 'jsSource.clearAll'});
    jsService.dispose();
    JsSourceService.current = null;
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('存在已卸载站源的历史 lanRecords 时，已导入 JS 源仍可正常追剧且远端 LAN 校验维持严格', () async {
    const legacyDoc = {
      'schema': 1,
      'replica': '0123456789abcdef0123456789abcdef',
      'counter': 2,
      'records': [
        {
          'drama': {
            'metadataSchema': 1,
            'id': 'removed_source:9001',
            'source': 'removed_source',
            'sourceId': '9001',
            'title': '旧源追剧记录',
            'description': '历史残留',
            'cover': '',
            'episodes': 10,
            'category': '短剧',
            'vip': false,
            'heat': '',
            'views': '',
            'onlineDate': '',
            'tags': <String>[],
            'releaseStatus': '',
          },
          'member': [
            {
              'v': {'0123456789abcdef0123456789abcdef': 1},
              'value': true,
            },
          ],
          'status': [
            {
              'v': {'0123456789abcdef0123456789abcdef': 2},
              'value': {'status': 'planned', 'manual': false},
            },
          ],
          'progress': [
            {
              'v': {'0123456789abcdef0123456789abcdef': 2},
              'value': null,
            },
          ],
          'known': 10,
          'read': null,
        },
      ],
    };

    SharedPreferences.setMockInitialValues({
      'profiles': jsonEncode([
        {
          'id': 'default',
          'name': '管理员',
          'admin': true,
          'sources': <String>[],
          'download': true,
          'salt': '',
          'pinHash': '',
        },
      ]),
      'activeProfile': 'default',
      'lanRecords': jsonEncode(legacyDoc),
    });
    final prefs = await SharedPreferences.getInstance();

    expect(
      await jsService.importScript('''
const meta = {
  id: "synth_alpha",
  name: "合成源 Alpha",
  version: "1.0.0",
  description: "合成测试源"
};
''', 'synth_alpha.js'),
      isTrue,
    );

    final store = LocalStore(prefs);
    await store.setSource('synth_alpha');

    final dramaWithControlChars = Drama(
      id: 'synth_alpha:12345',
      source: 'synth_alpha',
      sourceId: '12345',
      title: '测试剧目\x0b标题',
      description: '包含控制字符\x0c和正常说明',
      cover: 'https://user:pass@example.com/poster.jpg',
      episodes: -3,
      tags: ['\x07都市', '甜宠'],
    );

    await store.setFavorite(dramaWithControlChars, true);
    expect(store.isFavorite('synth_alpha:12345'), isTrue);

    await store.setFollowStatus(dramaWithControlChars, FollowStatus.watching);
    expect(store.following('synth_alpha:12345')?.status, FollowStatus.watching);

    await store.saveWatch(
      WatchEntry(
        drama: dramaWithControlChars,
        episode: 1,
        position: 12,
        duration: 60,
        updatedAt: DateTime.now(),
      ),
    );
    expect(store.watched('synth_alpha:12345')?.episode, 1);

    final doc = store.lanDocument;
    expect(doc.records.containsKey('removed_source:9001'), isTrue);
    expect(doc.records.containsKey('synth_alpha:12345'), isTrue);

    expect(
      () => LanDocument.fromJson(doc.toJson()),
      throwsA(isA<FormatException>()),
    );

    await store.setFavorite(dramaWithControlChars, false);
    expect(store.isFavorite('synth_alpha:12345'), isFalse);
    store.dispose();
  });

  test('元信息解析兼容引号键名、BOM、前置干扰字段及带正则表达式的脚本', () async {
    const noisyScript = '\uFEFF'
        '// const meta = { id: "commented_out", name: "注释里" };\n'
        'var helper = { androidId: "wrong_id", name: "wrong_name" };\n'
        'var regex = /["\']/g;\n'
        'var CATS = [{ id: "1", name: "全部" }];\n'
        'const meta = {\n'
        '  // 行内注释\n'
        '  "id": "synth_beta",\n'
        '  \'name\': "合成源 Beta",\n'
        '  "version": "2.1.0",\n'
        '  features: ["search", `categories`]\n'
        '};\n'
        'var spider = { meta: meta };\n';

    expect(await jsService.importScript(noisyScript, 'synth_beta.js'), isTrue);
    final installed = jsService.sources.firstWhere((s) => s.id == 'synth_beta');
    expect(installed.name, '合成源 Beta');
    expect(installed.version, '2.1.0');
    expect(installed.features, ['search', 'categories']);
  });

  test('URL 导入兼容带说明文本的链接、无后缀链接不互相覆盖且给出清晰错误提示', () async {
    await HttpOverrides.runWithHttpOverrides(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        if (req.uri.path == '/sub/one') {
          req.response
            ..statusCode = HttpStatus.ok
            ..write(
              '\uFEFFconst meta = { id: "url_src_1", name: "URL源1", version: "1.0.0" };',
            );
        } else if (req.uri.path == '/sub/two') {
          req.response
            ..statusCode = HttpStatus.ok
            ..write(
              'const meta = { "id": "url_src_2", "name": "URL源2", "version": "1.2.0" };',
            );
        } else if (req.uri.path == '/broken') {
          req.response
            ..statusCode = HttpStatus.ok
            ..write('console.log("no meta here");');
        } else {
          req.response.statusCode = HttpStatus.notFound;
        }
        await req.response.close();
      });

      final base = 'http://${server.address.address}:${server.port}';
      expect(
        await jsService.importFromUrl('• 测试源1：$base/sub/one ，请导入'),
        isTrue,
      );
      expect(await jsService.importFromUrl('$base/sub/two'), isTrue);

      await jsService.reload();
      expect(jsService.sources.any((s) => s.id == 'url_src_1'), isTrue);
      expect(jsService.sources.any((s) => s.id == 'url_src_2'), isTrue);

      expect(await jsService.importFromUrl('not-a-valid-url'), isFalse);
      expect(jsService.lastImportError, contains('链接格式无效'));

      expect(await jsService.importFromUrl('$base/missing.js'), isFalse);
      expect(jsService.lastImportError, contains('HTTP 404'));

      expect(await jsService.importFromUrl('$base/broken'), isFalse);
      expect(jsService.lastImportError, contains('meta'));
    }, _DirectHttpOverrides());
  });

  test('原有红果数据源初始化、元数据解析、追剧与严格同步校验完全不受影响', () async {
    await jsService.initialize();
    expect(jsService.activeSourceId, 'hongguo');
    final hongguoMeta = jsService.sources.firstWhere((s) => s.id == 'hongguo');
    expect(hongguoMeta.name, '官方免费短剧');
    expect(
      hongguoMeta.version,
      JsSourceMeta.scriptVersion(
        File('assets/sources/hongguo.js').readAsStringSync(),
      ),
    );
    expect(
      hongguoMeta.features,
      containsAll(['search', 'categories', 'danmaku', 'seriesSeasons', 'account']),
    );

    expect(
      await jsService.importScript('''
const meta = {
  id: "synth_gamma",
  name: "合成源 Gamma",
  version: "1.0.0"
};
''', 'synth_gamma.js'),
      isTrue,
    );

    SharedPreferences.setMockInitialValues({
      'profiles': jsonEncode([
        {
          'id': 'default',
          'name': '管理员',
          'admin': true,
          'sources': <String>[],
          'download': true,
          'salt': '',
          'pinHash': '',
        },
      ]),
      'activeProfile': 'default',
    });
    final prefs = await SharedPreferences.getInstance();
    final store = LocalStore(prefs);
    await store.setSource('hongguo');

    final hongguoDrama = const Drama(
      id: 'hongguo:7345678901234567890',
      source: 'hongguo',
      sourceId: '7345678901234567890',
      title: '红果原源测试剧集',
      description: '验证红果追剧与严格校验正常',
      episodes: 60,
    );
    await store.setFavorite(hongguoDrama, true);
    expect(store.isFavorite('hongguo:7345678901234567890'), isTrue);

    await store.setFollowStatus(hongguoDrama, FollowStatus.watching);
    expect(
      store.following('hongguo:7345678901234567890')?.status,
      FollowStatus.watching,
    );

    await store.saveWatch(
      WatchEntry(
        drama: hongguoDrama,
        episode: 3,
        position: 20,
        duration: 90,
        updatedAt: DateTime.now(),
      ),
    );
    expect(store.watched('hongguo:7345678901234567890')?.episode, 3);

    final parsedStrict = LanDocument.fromJson(store.lanDocument.toJson());
    expect(parsedStrict.records.containsKey('hongguo:7345678901234567890'), isTrue);

    await store.setFavorite(hongguoDrama, false);
    expect(store.isFavorite('hongguo:7345678901234567890'), isFalse);

    expect(await jsService.removeSource('synth_gamma'), isTrue);
    expect(jsService.sources.any((s) => s.id == 'hongguo'), isTrue);
    store.dispose();
  });

  test('导入 JS 插件解析并保留 author、type 与 icon 元信息', () async {
    const script = '''
var meta = {
  id: "synth_meta_author",
  name: "合成作者测试源",
  version: "2.1.0",
  description: "验证元信息完整解析",
  author: "社区开发者",
  type: "short",
  icon: "https://synthetic.test/icon.png",
  features: ["search", "categories"]
};
''';
    final ok = await jsService.importScript(script, 'synth_meta_author.js');
    expect(ok, isTrue);
    final loaded = jsService.sources.firstWhere(
      (s) => s.id == 'synth_meta_author',
    );
    expect(loaded.author, '社区开发者');
    expect(loaded.type, 'short');
    expect(loaded.icon, 'https://synthetic.test/icon.png');
  });

  test('removeSource 优先回落官方内置源 hongguo', () async {
    const hongguoScript =
        'var meta = { id: "hongguo", name: "官方源", version: "1.0.0" };';
    const customScript =
        'var meta = { id: "synth_ext", name: "外源", version: "1.0.0" };';
    expect(await jsService.importScript(hongguoScript, 'hongguo.js'), isTrue);
    expect(await jsService.importScript(customScript, 'synth_ext.js'), isTrue);
    expect(await jsService.switchSource('synth_ext'), isTrue);
    expect(jsService.activeSourceId, 'synth_ext');

    expect(await jsService.removeSource('synth_ext'), isTrue);
    expect(jsService.activeSourceId, 'hongguo');
    expect(jsService.sources.any((s) => s.id == 'synth_ext'), isFalse);
  });

  testWidgets('showJsUrlImportDialog 支持回车提交并安全释放控制器', (tester) async {
    String? captured;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                captured = await showJsUrlImportDialog(context);
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      '  https://synthetic.test/plugin.js  ',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(captured, 'https://synthetic.test/plugin.js');
    expect(find.byType(AlertDialog), findsNothing);
  });
}
