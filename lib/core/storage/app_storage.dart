import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:THLRedLook/core/storage/windows_portable_storage.dart';

const MethodChannel _deviceStorageChannel = MethodChannel('duanju/device');

Future<int> directoryBytes(Directory directory) async {
  if (!await directory.exists()) return 0;
  var bytes = 0;
  await for (final entity in directory.list(
    recursive: true,
    followLinks: false,
  )) {
    if (entity is File) bytes += await entity.length();
  }
  return bytes;
}

String _resolveExistingDirectory(String directory) {
  var current = Directory(directory);
  while (!current.existsSync()) {
    final parent = current.parent;
    if (parent.path == current.path) break;
    current = parent;
  }
  return current.path;
}

int _unixAvailableDiskBytes(String directory) {
  try {
    final target = _resolveExistingDirectory(directory);
    final result = Process.runSync('df', ['-k', target]);
    if (result.exitCode != 0) return -1;
    final lines = result.stdout
        .toString()
        .trim()
        .split(RegExp(r'\r?\n'))
        .where((line) => line.trim().isNotEmpty)
        .toList();
    if (lines.length < 2) return -1;
    final columns = lines.last.trim().split(RegExp(r'\s+'));
    if (columns.length < 4) return -1;
    final availableKb = int.tryParse(columns[3]);
    return availableKb != null && availableKb >= 0 ? availableKb * 1024 : -1;
  } catch (_) {
    return -1;
  }
}

int availableDiskBytes(String directory) {
  if (Platform.isWindows) {
    final nativePath = directory.toNativeUtf16();
    final available = calloc<Uint64>();
    final total = calloc<Uint64>();
    final free = calloc<Uint64>();
    try {
      final query = DynamicLibrary.open('kernel32.dll')
          .lookupFunction<
            Int32 Function(
              Pointer<Utf16>,
              Pointer<Uint64>,
              Pointer<Uint64>,
              Pointer<Uint64>,
            ),
            int Function(
              Pointer<Utf16>,
              Pointer<Uint64>,
              Pointer<Uint64>,
              Pointer<Uint64>,
            )
          >('GetDiskFreeSpaceExW');
      return query(nativePath, available, total, free) != 0
          ? available.value
          : -1;
    } finally {
      calloc.free(nativePath);
      calloc.free(available);
      calloc.free(total);
      calloc.free(free);
    }
  }
  if (Platform.isMacOS || Platform.isLinux) {
    return _unixAvailableDiskBytes(directory);
  }
  return -1;
}

Future<int> availableDiskBytesAsync(String directory) async {
  if (Platform.isAndroid || Platform.isIOS) {
    try {
      final target = _resolveExistingDirectory(directory);
      final bytes = await _deviceStorageChannel.invokeMethod<int>(
        'availableStorageBytes',
        {'path': target},
      );
      if (bytes != null && bytes >= 0) return bytes;
    } catch (_) {}
  }
  return availableDiskBytes(directory);
}

class AppCacheStorage {
  AppCacheStorage(
    this.applicationCache, {
    this.temporaryDirectory,
    Iterable<String> protectedPaths = const [],
    this.includeVideoEnhancement = false,
    this.includeNativeCache = false,
    this.inMemoryCacheBytes = 0,
    this.onClearInMemory,
  }) : _protectedPaths = protectedPaths.toSet();

  final Directory applicationCache;
  final Directory? temporaryDirectory;
  final Set<String> _protectedPaths;
  final bool includeVideoEnhancement;
  final bool includeNativeCache;
  final int inMemoryCacheBytes;
  final Future<void> Function()? onClearInMemory;

  static const _exportPrefixes = [
    'thl_saf_export_',
    'thl_ios_files_export_',
    'thl_gallery_export_',
  ];

  Future<Directory?> _resolvedChildDirectory(
    Directory rootDir,
    List<String> segments,
  ) async {
    if (!await rootDir.exists()) return null;
    final root = await rootDir.resolveSymbolicLinks();
    final expected = path.joinAll([root, ...segments]);
    final directory = Directory(expected);
    if (!await directory.exists()) return null;
    if (!path.equals(expected, await directory.resolveSymbolicLinks())) {
      throw const FileSystemException('缓存目录不能指向应用缓存之外的位置');
    }
    return directory;
  }

  Future<List<FileSystemEntity>> _collectTargets() async {
    final targets = <FileSystemEntity>[];
    final seen = <String>{};

    Future<void> addDir(Directory? dir) async {
      if (dir == null) return;
      final resolved = await dir.resolveSymbolicLinks();
      if (seen.add(resolved)) {
        targets.add(Directory(resolved));
      }
    }

    await addDir(
      await _resolvedChildDirectory(applicationCache, ['pure_core', 'covers']),
    );
    await addDir(
      await _resolvedChildDirectory(applicationCache, [
        'pure_core',
        'network_images',
      ]),
    );

    if (includeVideoEnhancement) {
      await addDir(
        await _resolvedChildDirectory(applicationCache, ['video_enhancement']),
      );
    }
    if (!kIsWeb &&
        Platform.isWindows &&
        WindowsPortableStorage.instance.isActivated) {
      await addDir(
        await _resolvedChildDirectory(applicationCache, ['webview2']),
      );
    }

    final tempDir = temporaryDirectory;
    if (tempDir != null && await tempDir.exists()) {
      await addDir(
        await _resolvedChildDirectory(tempDir, ['encrypted_playback']),
      );
      final tempResolved = await tempDir.resolveSymbolicLinks();
      await for (final entity in Directory(
        tempResolved,
      ).list(followLinks: false)) {
        final base = path.basename(entity.path);
        if (_exportPrefixes.any(base.startsWith)) {
          final resolved = await entity.resolveSymbolicLinks().catchError(
            (_) => entity.path,
          );
          if (seen.add(resolved)) {
            targets.add(entity);
          }
        }
      }
      if ((Platform.isIOS || Platform.isMacOS) &&
          await applicationCache.exists() &&
          !path.equals(
            tempResolved,
            await applicationCache.resolveSymbolicLinks(),
          )) {
        await for (final entity in Directory(
          tempResolved,
        ).list(followLinks: false)) {
          final base = path.basename(entity.path);
          if (base == 'pure_core' ||
              base == 'encrypted_playback' ||
              _exportPrefixes.any(base.startsWith) ||
              base.startsWith('.')) {
            continue;
          }
          if (entity is File &&
              (base.endsWith('.mp4') ||
                  base.endsWith('.tmp') ||
                  base.endsWith('.part') ||
                  base.endsWith('.jpg') ||
                  base.endsWith('.png') ||
                  base.endsWith('.webp'))) {
            final resolved = await entity.resolveSymbolicLinks().catchError(
              (_) => entity.path,
            );
            if (seen.add(resolved)) {
              targets.add(entity);
            }
          }
        }
      }
    }

    return targets;
  }

  Future<bool> _isProtected(String resolvedPath) async {
    for (final protectedRaw in _protectedPaths) {
      if (protectedRaw.isEmpty) continue;
      final protectedDir = Directory(protectedRaw);
      final protected = await protectedDir.exists()
          ? await protectedDir.resolveSymbolicLinks()
          : protectedRaw;
      if (path.equals(resolvedPath, protected) ||
          path.isWithin(protected, resolvedPath) ||
          path.isWithin(resolvedPath, protected)) {
        return true;
      }
    }
    return false;
  }

  Future<int> _measureTarget(FileSystemEntity target) async {
    if (target is File) {
      final resolved = await target.resolveSymbolicLinks().catchError(
        (_) => target.path,
      );
      if (await _isProtected(resolved)) return 0;
      return await target.exists() ? await target.length() : 0;
    }
    if (target is Directory) {
      if (!await target.exists()) return 0;
      final rootResolved = await target.resolveSymbolicLinks();
      var bytes = 0;
      await for (final entity in Directory(
        rootResolved,
      ).list(recursive: true, followLinks: false)) {
        if (entity is! File) continue;
        final resolved = await entity.resolveSymbolicLinks().catchError(
          (_) => entity.path,
        );
        if (!path.isWithin(rootResolved, resolved)) continue;
        if (await _isProtected(resolved)) continue;
        try {
          bytes += await entity.length();
        } on FileSystemException {
          continue;
        }
      }
      return bytes;
    }
    return 0;
  }

  Future<int> _clearTarget(
    FileSystemEntity target, {
    required bool keepRootDir,
  }) async {
    if (target is File) {
      final resolved = await target.resolveSymbolicLinks().catchError(
        (_) => target.path,
      );
      if (await _isProtected(resolved)) return 0;
      try {
        final len = await target.length();
        await target.delete();
        return len;
      } on FileSystemException {
        return 0;
      }
    }
    if (target is Directory) {
      if (!await target.exists()) return 0;
      final rootResolved = await target.resolveSymbolicLinks();
      var freed = 0;
      final subDirs = <Directory>[];
      await for (final entity in Directory(
        rootResolved,
      ).list(recursive: true, followLinks: false)) {
        if (entity is Directory) {
          subDirs.add(entity);
          continue;
        }
        if (entity is! File) continue;
        final resolved = await entity.resolveSymbolicLinks().catchError(
          (_) => entity.path,
        );
        if (!path.isWithin(rootResolved, resolved)) {
          throw const FileSystemException('缓存文件不在允许清理的目录中');
        }
        if (await _isProtected(resolved)) continue;
        try {
          final size = await entity.length();
          await entity.delete();
          freed += size;
        } on FileSystemException {
          continue;
        }
      }
      subDirs.sort((a, b) => b.path.length.compareTo(a.path.length));
      for (final dir in subDirs) {
        final resolved = await dir.resolveSymbolicLinks().catchError(
          (_) => dir.path,
        );
        if (await _isProtected(resolved)) continue;
        try {
          if (await dir.exists() &&
              await dir.list(followLinks: false).isEmpty) {
            await dir.delete();
          }
        } on FileSystemException {
          continue;
        }
      }
      if (!keepRootDir) {
        try {
          if (await Directory(rootResolved).list(followLinks: false).isEmpty) {
            await Directory(rootResolved).delete();
          }
        } on FileSystemException {
          return freed;
        }
      }
      return freed;
    }
    return 0;
  }

  Future<int> _queryNativeCacheBytes() async {
    if (!includeNativeCache) return 0;
    try {
      final res = await _deviceStorageChannel.invokeMapMethod<String, dynamic>(
        'cacheStats',
      );
      return (res?['bytes'] as num?)?.toInt() ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<int> _clearNativeCacheBytes() async {
    if (!includeNativeCache) return 0;
    try {
      final res = await _deviceStorageChannel.invokeMapMethod<String, dynamic>(
        'clearNativeCache',
      );
      return (res?['freedBytes'] as num?)?.toInt() ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<int> size() async {
    final targets = await _collectTargets();
    var total = inMemoryCacheBytes;
    for (final target in targets) {
      total += await _measureTarget(target);
    }
    total += await _queryNativeCacheBytes();
    return total;
  }

  Future<int> clear() async {
    final targets = await _collectTargets();
    var freed = inMemoryCacheBytes;
    if (onClearInMemory != null) {
      await onClearInMemory!();
    }
    for (final target in targets) {
      final base = path.basename(target.path);
      final keepRoot =
          target is Directory && (base == 'covers' || base == 'network_images');
      freed += await _clearTarget(target, keepRootDir: keepRoot);
    }
    freed += await _clearNativeCacheBytes();
    return freed;
  }
}
