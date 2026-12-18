import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

class WindowsPortableStorage {
  WindowsPortableStorage({
    String? executableDirectory,
    this.pathContext,
  }) : _explicitExecutableDirectory = executableDirectory;

  static final WindowsPortableStorage instance = WindowsPortableStorage();

  static const String configFileName = 'thl_portable_path.txt';
  static const String defaultRelativeRoot = './THLData';
  static const List<String> managedSubdirectories = [
    'cache',
    'temp',
    'userdata',
    'exports',
  ];

  final String? _explicitExecutableDirectory;
  final p.Context? pathContext;

  bool _activated = false;
  String? _rootDirectory;

  _PortableSharedPreferencesStore? _prefsStore;
  _PortableSharedPreferencesAsyncStore? _asyncPrefsStore;
  _PortableSecureStoragePlatform? _secureStorage;

  p.Context get _ctx => pathContext ?? p.context;

  bool get isSupported => !kIsWeb && Platform.isWindows;
  bool get isActivated => _activated;

  String get executableDirectory {
    final explicit = _explicitExecutableDirectory;
    if (explicit != null && explicit.trim().isNotEmpty) {
      return _ctx.normalize(explicit.trim());
    }
    return _ctx.normalize(File(Platform.resolvedExecutable).parent.path);
  }

  File get bootstrapConfigFile =>
      File(_ctx.join(executableDirectory, configFileName));

  String get defaultRootDirectory => resolvePortablePath(
    defaultRelativeRoot,
    baseDirectory: executableDirectory,
    pathContext: _ctx,
  );

  String get rootDirectory => _rootDirectory ??= loadConfiguredRootDirectory();

  String get configuredRelativeOrAbsolutePath =>
      encodePortablePath(
        rootDirectory,
        baseDirectory: executableDirectory,
        pathContext: _ctx,
      );

  bool get isUsingExecutableDirectoryTree => isSameOrWithinBase(
    rootDirectory,
    baseDirectory: executableDirectory,
    pathContext: _ctx,
  );

  String get cacheDirectory => _ctx.join(rootDirectory, 'cache');
  String get tempDirectory => _ctx.join(rootDirectory, 'temp');
  String get userDataDirectory => _ctx.join(rootDirectory, 'userdata');
  String get exportsDirectory => _ctx.join(rootDirectory, 'exports');
  String get webViewUserDataDirectory => _ctx.join(cacheDirectory, 'webview2');
  String get pureCoreDirectory => _ctx.join(cacheDirectory, 'pure_core');
  String get defaultDownloadsDirectory =>
      _ctx.join(pureCoreDirectory, 'downloads');

  static bool isSameOrWithinBase(
    String targetPath, {
    required String baseDirectory,
    p.Context? pathContext,
  }) {
    final ctx = pathContext ?? p.context;
    final normTarget = ctx.normalize(targetPath);
    final normBase = ctx.normalize(baseDirectory);
    return ctx.equals(normTarget, normBase) ||
        ctx.isWithin(normBase, normTarget);
  }

  static String resolvePortablePath(
    String rawPath, {
    required String baseDirectory,
    p.Context? pathContext,
  }) {
    final ctx = pathContext ?? p.context;
    final normBase = ctx.normalize(baseDirectory);
    final trimmed = rawPath.trim();
    if (trimmed.isEmpty) {
      return ctx.normalize(ctx.join(normBase, 'THLData'));
    }
    final normalizedInput = trimmed
        .replaceAll('\\', ctx.separator)
        .replaceAll('/', ctx.separator);
    if (normalizedInput == '.') {
      return normBase;
    }
    if (ctx.isAbsolute(normalizedInput)) {
      return ctx.normalize(normalizedInput);
    }
    return ctx.normalize(ctx.join(normBase, normalizedInput));
  }

  static String encodePortablePath(
    String targetPath, {
    required String baseDirectory,
    p.Context? pathContext,
  }) {
    final ctx = pathContext ?? p.context;
    final normTarget = ctx.normalize(targetPath);
    final normBase = ctx.normalize(baseDirectory);
    if (ctx.equals(normTarget, normBase)) {
      return '.';
    }
    if (ctx.isWithin(normBase, normTarget)) {
      final rel = ctx.relative(normTarget, from: normBase).replaceAll('\\', '/');
      return './$rel';
    }
    return normTarget;
  }

  String resolvePath(String rawPath) => resolvePortablePath(
    rawPath,
    baseDirectory: executableDirectory,
    pathContext: _ctx,
  );

  String encodePath(String targetPath) => encodePortablePath(
    targetPath,
    baseDirectory: executableDirectory,
    pathContext: _ctx,
  );

  String loadConfiguredRootDirectory() {
    try {
      final file = bootstrapConfigFile;
      if (file.existsSync()) {
        final raw = file.readAsStringSync().trim();
        if (raw.isNotEmpty) {
          return resolvePath(raw);
        }
      }
    } catch (_) {}
    return defaultRootDirectory;
  }

  Future<void> ensureDirectories() async {
    for (final dirPath in [
      rootDirectory,
      cacheDirectory,
      tempDirectory,
      userDataDirectory,
      exportsDirectory,
      webViewUserDataDirectory,
    ]) {
      await Directory(dirPath).create(recursive: true);
    }
  }

  Future<void> activate({bool force = false}) async {
    if (!force && !isSupported) return;
    _rootDirectory = loadConfiguredRootDirectory();
    await ensureDirectories();

    PathProviderPlatform.instance = _PortablePathProviderPlatform(this);
    _prefsStore = _PortableSharedPreferencesStore(this);
    _asyncPrefsStore = _PortableSharedPreferencesAsyncStore(this);
    SharedPreferencesStorePlatform.instance = _prefsStore!;
    SharedPreferencesAsyncPlatform.instance = _asyncPrefsStore!;
    _secureStorage = _PortableSecureStoragePlatform(this);
    FlutterSecureStoragePlatform.instance = _secureStorage!;
    _activated = true;
  }

  Future<String> switchRootDirectory(String requestedTarget) async {
    final trimmed = requestedTarget.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('目标数据与缓存目录不能为空');
    }
    final resolvedTarget = resolvePath(trimmed);
    final currentRoot = rootDirectory;
    if (_ctx.equals(_ctx.normalize(resolvedTarget), _ctx.normalize(currentRoot))) {
      await _writeBootstrapConfig(resolvedTarget);
      return currentRoot;
    }

    if (_ctx.isWithin(_ctx.normalize(currentRoot), _ctx.normalize(resolvedTarget)) &&
        managedSubdirectories.any(
          (sub) => isSameOrWithinBase(
            resolvedTarget,
            baseDirectory: _ctx.join(currentRoot, sub),
            pathContext: _ctx,
          ),
        )) {
      throw ArgumentError('不能将数据与缓存目录迁移到当前缓存子目录中');
    }

    if (_prefsStore != null) {
      await _prefsStore!.flushPending();
    }
    if (_asyncPrefsStore != null) {
      await _asyncPrefsStore!.flushPending();
    }
    if (_secureStorage != null) {
      await _secureStorage!.flushPending();
    }

    await Directory(resolvedTarget).create(recursive: true);
    for (final sub in managedSubdirectories) {
      final srcDir = Directory(_ctx.join(currentRoot, sub));
      if (!await srcDir.exists()) continue;
      final dstDir = Directory(_ctx.join(resolvedTarget, sub));
      await _copyDirectoryRecursive(srcDir, dstDir);
    }

    _rootDirectory = resolvedTarget;
    await ensureDirectories();
    await _writeBootstrapConfig(resolvedTarget);

    for (final sub in managedSubdirectories) {
      final oldDir = Directory(_ctx.join(currentRoot, sub));
      if (!await oldDir.exists()) continue;
      try {
        await oldDir.delete(recursive: true);
      } catch (_) {}
    }
    await _cleanupEmptyParentRoot(currentRoot);

    _prefsStore?.invalidateCache();
    _asyncPrefsStore?.invalidateCache();
    _secureStorage?.invalidateCache();
    return resolvedTarget;
  }

  Future<void> _cleanupEmptyParentRoot(String oldRoot) async {
    if (_ctx.equals(_ctx.normalize(oldRoot), executableDirectory)) return;
    try {
      final dir = Directory(oldRoot);
      if (await dir.exists() && await dir.list(followLinks: false).isEmpty) {
        await dir.delete();
      }
    } catch (_) {}
  }

  Future<void> _writeBootstrapConfig(String targetRoot) async {
    final encoded = encodePath(targetRoot);
    final file = bootstrapConfigFile;
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString('$encoded\n', flush: true);
    if (await file.exists()) {
      await file.delete();
    }
    await tmp.rename(file.path);
  }

  Future<void> _copyDirectoryRecursive(Directory src, Directory dst) async {
    await dst.create(recursive: true);
    await for (final entity in src.list(recursive: false, followLinks: false)) {
      final destPath = _ctx.join(dst.path, _ctx.basename(entity.path));
      if (entity is File) {
        final expectedLength = await entity.length();
        final copied = await entity.copy(destPath);
        if (await copied.length() != expectedLength) {
          throw FileSystemException('目录迁移校验失败，文件大小不一致', destPath);
        }
      } else if (entity is Directory) {
        await _copyDirectoryRecursive(entity, Directory(destPath));
      }
    }
  }
}

class _PortablePathProviderPlatform extends PathProviderPlatform {
  _PortablePathProviderPlatform(this._storage);

  final WindowsPortableStorage _storage;

  Future<String> _ensureDir(String path) async {
    final dir = Directory(path);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir.path;
  }

  @override
  Future<String?> getTemporaryPath() => _ensureDir(_storage.tempDirectory);

  @override
  Future<String?> getApplicationSupportPath() =>
      _ensureDir(_storage.userDataDirectory);

  @override
  Future<String?> getLibraryPath() => _ensureDir(_storage.userDataDirectory);

  @override
  Future<String?> getApplicationDocumentsPath() =>
      _ensureDir(_storage.userDataDirectory);

  @override
  Future<String?> getApplicationCachePath() =>
      _ensureDir(_storage.cacheDirectory);

  @override
  Future<String?> getDownloadsPath() => _ensureDir(_storage.exportsDirectory);

  @override
  Future<String?> getExternalStoragePath() async => null;

  @override
  Future<List<String>?> getExternalCachePaths() async => const [];

  @override
  Future<List<String>?> getExternalStoragePaths({StorageDirectory? type}) async =>
      const [];
}

class _PortableSharedPreferencesStore extends SharedPreferencesStorePlatform {
  _PortableSharedPreferencesStore(this._storage);

  static const String _defaultPrefix = 'flutter.';
  final WindowsPortableStorage _storage;
  final Map<String, Map<String, Object>> _caches = {};
  Future<void> _pendingWrite = Future.value();

  File _fileFor(String fileName) =>
      File(_storage._ctx.join(_storage.userDataDirectory, '$fileName.json'));

  void invalidateCache() {
    _caches.clear();
  }

  Future<void> flushPending() => _pendingWrite;

  Future<Map<String, Object>> _read([
    String fileName = 'shared_preferences',
  ]) async {
    await _pendingWrite;
    final cached = _caches[fileName];
    if (cached != null) return cached;
    final loaded = <String, Object>{};
    final file = _fileFor(fileName);
    try {
      if (await file.exists()) {
        final raw = await file.readAsString();
        if (raw.trim().isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            for (final entry in decoded.entries) {
              final k = entry.key?.toString();
              final v = entry.value;
              if (k != null && v != null) {
                loaded[k] = v;
              }
            }
          }
        }
      }
    } catch (_) {}
    _caches[fileName] = loaded;
    return loaded;
  }

  Future<bool> _persist(
    Map<String, Object> data, [
    String fileName = 'shared_preferences',
  ]) {
    final snapshot = jsonEncode(data);
    final task = _pendingWrite.then((_) async {
      final file = _fileFor(fileName);
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(snapshot, flush: true);
      if (await file.exists()) {
        await file.delete();
      }
      await tmp.rename(file.path);
    });
    _pendingWrite = task.catchError((Object _) {});
    return task.then((_) => true, onError: (Object _) => false);
  }

  @override
  Future<bool> clear() => clearWithParameters(
    ClearParameters(filter: PreferencesFilter(prefix: _defaultPrefix)),
  );

  @override
  Future<bool> clearWithPrefix(String prefix) => clearWithParameters(
    ClearParameters(filter: PreferencesFilter(prefix: prefix)),
  );

  @override
  Future<bool> clearWithParameters(ClearParameters parameters) async {
    final filter = parameters.filter;
    final prefs = await _read();
    prefs.removeWhere(
      (key, _) =>
          key.startsWith(filter.prefix) &&
          (filter.allowList == null || filter.allowList!.contains(key)),
    );
    return _persist(prefs);
  }

  @override
  Future<Map<String, Object>> getAll() => getAllWithParameters(
    GetAllParameters(filter: PreferencesFilter(prefix: _defaultPrefix)),
  );

  @override
  Future<Map<String, Object>> getAllWithPrefix(String prefix) =>
      getAllWithParameters(
        GetAllParameters(filter: PreferencesFilter(prefix: prefix)),
      );

  @override
  Future<Map<String, Object>> getAllWithParameters(
    GetAllParameters parameters,
  ) async {
    final filter = parameters.filter;
    final prefs = Map<String, Object>.from(await _read());
    prefs.removeWhere(
      (key, _) =>
          !(key.startsWith(filter.prefix) &&
              (filter.allowList?.contains(key) ?? true)),
    );
    return prefs;
  }

  @override
  Future<bool> remove(String key) async {
    final prefs = await _read();
    prefs.remove(key);
    return _persist(prefs);
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    final prefs = await _read();
    prefs[key] = value;
    return _persist(prefs);
  }
}

base class _PortableSharedPreferencesAsyncStore
    extends SharedPreferencesAsyncPlatform {
  _PortableSharedPreferencesAsyncStore(this._storage);

  final WindowsPortableStorage _storage;
  final Map<String, Map<String, Object>> _caches = {};
  Future<void> _pendingWrite = Future.value();

  File _fileFor(String fileName) =>
      File(_storage._ctx.join(_storage.userDataDirectory, '$fileName.json'));

  String _fileName(SharedPreferencesOptions options) => 'shared_preferences';

  void invalidateCache() {
    _caches.clear();
  }

  Future<void> flushPending() => _pendingWrite;

  Future<Map<String, Object>> _read(String fileName) async {
    await _pendingWrite;
    final cached = _caches[fileName];
    if (cached != null) return cached;
    final loaded = <String, Object>{};
    final file = _fileFor(fileName);
    try {
      if (await file.exists()) {
        final raw = await file.readAsString();
        if (raw.trim().isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            for (final entry in decoded.entries) {
              final k = entry.key?.toString();
              final v = entry.value;
              if (k != null && v != null) {
                loaded[k] = v;
              }
            }
          }
        }
      }
    } catch (_) {}
    _caches[fileName] = loaded;
    return loaded;
  }

  Future<void> _persist(Map<String, Object> data, String fileName) {
    final snapshot = jsonEncode(data);
    final task = _pendingWrite.then((_) async {
      final file = _fileFor(fileName);
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(snapshot, flush: true);
      if (await file.exists()) {
        await file.delete();
      }
      await tmp.rename(file.path);
    });
    _pendingWrite = task.catchError((Object _) {});
    return task;
  }

  Future<void> _setValue(
    String key,
    Object value,
    SharedPreferencesOptions options,
  ) async {
    final name = _fileName(options);
    final prefs = await _read(name);
    prefs[key] = value;
    await _persist(prefs, name);
  }

  Future<Map<String, Object>> _readFiltered(
    Set<String>? allowList,
    SharedPreferencesOptions options,
  ) async {
    final prefs = Map<String, Object>.from(await _read(_fileName(options)));
    prefs.removeWhere((key, _) => !(allowList?.contains(key) ?? true));
    return prefs;
  }

  @override
  Future<void> setString(
    String key,
    String value,
    SharedPreferencesOptions options,
  ) => _setValue(key, value, options);

  @override
  Future<void> setBool(
    String key,
    bool value,
    SharedPreferencesOptions options,
  ) => _setValue(key, value, options);

  @override
  Future<void> setDouble(
    String key,
    double value,
    SharedPreferencesOptions options,
  ) => _setValue(key, value, options);

  @override
  Future<void> setInt(String key, int value, SharedPreferencesOptions options) =>
      _setValue(key, value, options);

  @override
  Future<void> setStringList(
    String key,
    List<String> value,
    SharedPreferencesOptions options,
  ) => _setValue(key, value, options);

  @override
  Future<String?> getString(String key, SharedPreferencesOptions options) async =>
      (await _readFiltered({key}, options))[key] as String?;

  @override
  Future<bool?> getBool(String key, SharedPreferencesOptions options) async =>
      (await _readFiltered({key}, options))[key] as bool?;

  @override
  Future<double?> getDouble(String key, SharedPreferencesOptions options) async =>
      (await _readFiltered({key}, options))[key] as double?;

  @override
  Future<int?> getInt(String key, SharedPreferencesOptions options) async =>
      (await _readFiltered({key}, options))[key] as int?;

  @override
  Future<List<String>?> getStringList(
    String key,
    SharedPreferencesOptions options,
  ) async =>
      ((await _readFiltered({key}, options))[key] as List<Object?>?)
          ?.cast<String>()
          .toList();

  @override
  Future<void> clear(
    ClearPreferencesParameters parameters,
    SharedPreferencesOptions options,
  ) async {
    final name = _fileName(options);
    final prefs = await _read(name);
    prefs.removeWhere(
      (key, _) =>
          parameters.filter.allowList == null ||
          parameters.filter.allowList!.contains(key),
    );
    await _persist(prefs, name);
  }

  @override
  Future<Map<String, Object>> getPreferences(
    GetPreferencesParameters parameters,
    SharedPreferencesOptions options,
  ) => _readFiltered(parameters.filter.allowList, options);

  @override
  Future<Set<String>> getKeys(
    GetPreferencesParameters parameters,
    SharedPreferencesOptions options,
  ) async => (await getPreferences(parameters, options)).keys.toSet();
}

class _PortableSecureStoragePlatform extends FlutterSecureStoragePlatform {
  _PortableSecureStoragePlatform(this._storage);

  static const String _vaultFileName = 'secure_storage.json';
  static final AesGcm _cipher = AesGcm.with256bits();
  static final SecretKey _portableKey = SecretKey(
    sha256
        .convert(utf8.encode('THLRedLook.WindowsPortableVault.v1'))
        .bytes,
  );

  final WindowsPortableStorage _storage;
  Map<String, String>? _cache;
  Future<void> _pendingWrite = Future.value();

  File get _vaultFile =>
      File(_storage._ctx.join(_storage.userDataDirectory, _vaultFileName));

  void invalidateCache() {
    _cache = null;
  }

  Future<void> flushPending() => _pendingWrite;

  Future<Map<String, String>> _readMap() async {
    await _pendingWrite;
    if (_cache != null) return _cache!;
    final loaded = <String, String>{};
    final file = _vaultFile;
    try {
      if (await file.exists()) {
        final raw = await file.readAsString();
        if (raw.trim().isNotEmpty) {
          final envelope = jsonDecode(raw);
          if (envelope is Map &&
              envelope['v'] == 1 &&
              envelope['nonce'] is String &&
              envelope['cipherText'] is String &&
              envelope['mac'] is String) {
            final box = SecretBox(
              base64Decode(envelope['cipherText'] as String),
              nonce: base64Decode(envelope['nonce'] as String),
              mac: Mac(base64Decode(envelope['mac'] as String)),
            );
            final clearBytes = await _cipher.decrypt(
              box,
              secretKey: _portableKey,
            );
            final decoded = jsonDecode(utf8.decode(clearBytes));
            if (decoded is Map) {
              for (final entry in decoded.entries) {
                final k = entry.key?.toString();
                final v = entry.value?.toString();
                if (k != null && v != null) {
                  loaded[k] = v;
                }
              }
            }
          }
        }
      }
    } catch (_) {}
    _cache = loaded;
    return loaded;
  }

  Future<void> _writeMap(Map<String, String> data) {
    final task = _pendingWrite.then((_) async {
      final clearBytes = utf8.encode(jsonEncode(data));
      final box = await _cipher.encrypt(
        clearBytes,
        secretKey: _portableKey,
      );
      final encoded = jsonEncode({
        'v': 1,
        'nonce': base64Encode(box.nonce),
        'cipherText': base64Encode(box.cipherText),
        'mac': base64Encode(box.mac.bytes),
      });
      final file = _vaultFile;
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(encoded, flush: true);
      if (await file.exists()) {
        await file.delete();
      }
      await tmp.rename(file.path);
    });
    _pendingWrite = task.catchError((Object _) {});
    return task;
  }

  @override
  Future<bool> containsKey({
    required String key,
    required Map<String, String> options,
  }) async => (await _readMap()).containsKey(key);

  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) async {
    final map = await _readMap();
    if (map.remove(key) != null) {
      await _writeMap(map);
    }
  }

  @override
  Future<void> deleteAll({required Map<String, String> options}) async {
    final map = await _readMap();
    map.clear();
    await _writeMap(map);
  }

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) async => (await _readMap())[key];

  @override
  Future<Map<String, String>> readAll({
    required Map<String, String> options,
  }) async => Map<String, String>.from(await _readMap());

  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) async {
    final map = await _readMap();
    map[key] = value;
    await _writeMap(map);
  }
}
