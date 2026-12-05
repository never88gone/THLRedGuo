import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'package:THLRedLook/core/sync/webdav_payload_codec.dart';

class WebDavConfig {
  const WebDavConfig({
    required this.serverUrl,
    required this.username,
    required this.password,
    this.remoteFolder = '/THLRedGuo',
    this.fileName = 'sync_v1.json',
    this.encryptionPassword = '',
  });

  final String serverUrl;
  final String username;
  final String password;
  final String remoteFolder;
  final String fileName;
  final String encryptionPassword;

  bool get isComplete =>
      serverUrl.trim().isNotEmpty &&
      username.trim().isNotEmpty &&
      password.isNotEmpty;

  String get normalizedFileName {
    final trimmed = fileName.trim();
    if (trimmed.isEmpty) return 'sync_v1.json';
    return trimmed.endsWith('.json') ? trimmed : '$trimmed.json';
  }
}

class WebDavFileSnapshot {
  const WebDavFileSnapshot({
    required this.exists,
    this.content = '',
    this.etag,
  });

  final bool exists;
  final String content;
  final String? etag;
}

class WebDavClient {
  WebDavClient({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const Duration _timeout = Duration(seconds: 20);

  static String validateAndNormalizeBaseUrl(String raw) {
    final trimmed = raw.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        !uri.hasAuthority ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw const WebDavSyncFailure('请输入有效的 WebDAV 服务器地址（http 或 https）', 'INVALID_URL');
    }
    var path = uri.path;
    while (path.endsWith('/') && path.length > 1) {
      path = path.substring(0, path.length - 1);
    }
    if (path == '/') path = '';
    return uri.replace(path: path, query: null, fragment: null).toString();
  }

  static List<String> normalizeFolderSegments(String folder) {
    final raw = folder.trim().replaceAll('\\', '/');
    if (raw.isEmpty || raw == '/') return const [];
    final segments = raw
        .split('/')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    for (final s in segments) {
      if (s == '.' || s == '..' || s.contains('\x00')) {
        throw const WebDavSyncFailure('同步目录路径无效', 'INVALID_PATH');
      }
    }
    return segments;
  }

  static String validateFileName(String fileName) {
    final name = fileName.trim();
    if (name.isEmpty ||
        name == '.' ||
        name == '..' ||
        name.contains('/') ||
        name.contains('\\') ||
        name.length > 120 ||
        RegExp(r'[<>:"|?*\x00-\x1F]').hasMatch(name)) {
      throw const WebDavSyncFailure('同步文件名格式无效，不能包含特殊字符或路径分隔符', 'INVALID_FILENAME');
    }
    return name.endsWith('.json') ? name : '$name.json';
  }

  Map<String, String> _authHeaders(WebDavConfig config) {
    final token = base64Encode(utf8.encode('${config.username}:${config.password}'));
    return {
      'Authorization': 'Basic $token',
      'User-Agent': 'THLRedLook-WebDAV/1.0',
    };
  }

  Uri _buildUri(String baseUrl, List<String> segments, {bool trailingSlash = false}) {
    final base = Uri.parse(baseUrl);
    final combined = <String>[
      ...base.pathSegments.where((s) => s.isNotEmpty),
      ...segments,
    ];
    final joined = '/${combined.map(Uri.encodeComponent).join('/')}${trailingSlash && combined.isNotEmpty ? '/' : ''}';
    return base.replace(path: joined.isEmpty ? '/' : joined);
  }

  Future<http.StreamedResponse> _send(
    String method,
    Uri uri,
    Map<String, String> headers, {
    String? body,
  }) async {
    final request = http.Request(method, uri)..headers.addAll(headers);
    if (body != null) {
      request.bodyBytes = utf8.encode(body);
    }
    try {
      return await _client.send(request).timeout(_timeout);
    } on TimeoutException {
      throw const WebDavSyncFailure('连接 WebDAV 服务器超时，请检查网络与地址', 'TIMEOUT');
    } on SocketException catch (e) {
      throw WebDavSyncFailure('无法连接 WebDAV 服务器：${e.message}', 'NETWORK_ERROR');
    } on HandshakeException {
      throw const WebDavSyncFailure('WebDAV TLS/SSL 证书握手失败', 'TLS_ERROR');
    }
  }

  Never _throwForStatus(int status, {String context = '请求失败'}) {
    if (status == 401 || status == 403) {
      throw const WebDavSyncFailure('WebDAV 账号或密码认证失败（请确认已使用应用专用密码）', 'AUTH_FAILED');
    }
    if (status == 404) {
      throw const WebDavSyncFailure('远端路径不存在（404），请检查服务器地址', 'NOT_FOUND');
    }
    if (status == 412) {
      throw const WebDavSyncFailure('云端文件已被其他设备更新，需要重新合并', 'PRECONDITION_FAILED');
    }
    if (status == 423) {
      throw const WebDavSyncFailure('云端文件处于锁定状态（423），请稍后重试', 'LOCKED');
    }
    if (status == 507) {
      throw const WebDavSyncFailure('WebDAV 云盘剩余空间不足（507）', 'INSUFFICIENT_STORAGE');
    }
    throw WebDavSyncFailure('WebDAV $context（HTTP $status）', 'HTTP_$status');
  }

  Future<void> ensureDirectory(WebDavConfig config) async {
    final baseUrl = validateAndNormalizeBaseUrl(config.serverUrl);
    final segments = normalizeFolderSegments(config.remoteFolder);
    if (segments.isEmpty) {
      await _probeRoot(baseUrl, _authHeaders(config));
      return;
    }

    final headers = _authHeaders(config);
    final partial = <String>[];
    for (final seg in segments) {
      partial.add(seg);
      final dirUri = _buildUri(baseUrl, partial, trailingSlash: true);
      final propRes = await _send('PROPFIND', dirUri, {
        ...headers,
        'Depth': '0',
      });
      await propRes.stream.drain<void>();
      if (propRes.statusCode == 200 || propRes.statusCode == 207) {
        continue;
      }
      if (propRes.statusCode == 401 || propRes.statusCode == 403) {
        _throwForStatus(propRes.statusCode);
      }
      if (propRes.statusCode == 404 || propRes.statusCode == 405 || propRes.statusCode == 409) {
        final mkRes = await _send('MKCOL', dirUri, headers);
        await mkRes.stream.drain<void>();
        if (mkRes.statusCode >= 200 && mkRes.statusCode < 300 ||
            mkRes.statusCode == 405) {
          continue;
        }
        _throwForStatus(mkRes.statusCode, context: '创建远端目录失败');
      }
      _throwForStatus(propRes.statusCode, context: '检查远端目录失败');
    }
  }

  Future<void> _probeRoot(String baseUrl, Map<String, String> headers) async {
    final rootUri = Uri.parse(baseUrl.endsWith('/') ? baseUrl : '$baseUrl/');
    final res = await _send('PROPFIND', rootUri, {...headers, 'Depth': '0'});
    await res.stream.drain<void>();
    if (res.statusCode == 200 || res.statusCode == 207) return;
    _throwForStatus(res.statusCode, context: '探测服务根目录失败');
  }

  Future<void> testConnection(WebDavConfig config) async {
    validateFileName(config.fileName);
    await ensureDirectory(config);
  }

  Future<WebDavFileSnapshot> getFile(WebDavConfig config) async {
    final baseUrl = validateAndNormalizeBaseUrl(config.serverUrl);
    final segments = normalizeFolderSegments(config.remoteFolder);
    final fileName = validateFileName(config.fileName);
    final fileUri = _buildUri(baseUrl, [...segments, fileName]);
    final res = await _send('GET', fileUri, {
      ..._authHeaders(config),
      'Cache-Control': 'no-cache',
    });
    final bytes = await res.stream.toBytes();
    if (res.statusCode == 404) {
      return const WebDavFileSnapshot(exists: false);
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwForStatus(res.statusCode, context: '读取云端文件失败');
    }
    return WebDavFileSnapshot(
      exists: true,
      content: utf8.decode(bytes),
      etag: res.headers['etag'],
    );
  }

  Future<String?> putFile(
    WebDavConfig config,
    String content, {
    String? ifMatchEtag,
  }) async {
    final baseUrl = validateAndNormalizeBaseUrl(config.serverUrl);
    final segments = normalizeFolderSegments(config.remoteFolder);
    final fileName = validateFileName(config.fileName);
    final fileUri = _buildUri(baseUrl, [...segments, fileName]);
    final headers = <String, String>{
      ..._authHeaders(config),
      'Content-Type': 'application/json; charset=utf-8',
      if (ifMatchEtag != null && ifMatchEtag.trim().isNotEmpty)
        'If-Match': ifMatchEtag.trim(),
    };
    final res = await _send('PUT', fileUri, headers, body: content);
    await res.stream.drain<void>();
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return res.headers['etag'];
    }
    _throwForStatus(res.statusCode, context: '上传云端文件失败');
  }

  void dispose() {
    _client.close();
  }
}
