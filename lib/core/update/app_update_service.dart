import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

enum AppUpdateErrorKind { rateLimit, timeout, network, http, parse }

class AppUpdateException implements Exception {
  const AppUpdateException(this.kind, this.message, {this.statusCode});

  final AppUpdateErrorKind kind;
  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class UpdateAsset {
  const UpdateAsset({
    required this.name,
    required this.downloadUrl,
    required this.sizeBytes,
    this.description = '',
    this.abi = '',
    this.buildNumber = '',
  });

  final String name;
  final String downloadUrl;
  final int sizeBytes;
  final String description;
  final String abi;
  final String buildNumber;

  String get formattedSize {
    if (sizeBytes <= 0) return '';
    if (sizeBytes < 1024 * 1024) {
      return '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.currentVersion,
    required this.currentBuildNumber,
    required this.remoteVersion,
    required this.remoteBuildNumber,
    required this.remoteTagName,
    required this.title,
    required this.releaseNotes,
    required this.changelog,
    required this.htmlUrl,
    required this.hasUpdate,
    this.primaryAsset,
    this.availableAssets = const [],
    this.checksumAsset,
    this.publishedAt,
    this.recommendedAbi = '',
    this.buildSource = '',
  });

  final String currentVersion;
  final String currentBuildNumber;
  final String remoteVersion;
  final String remoteBuildNumber;
  final String remoteTagName;
  final String title;
  final String releaseNotes;
  final String changelog;
  final String htmlUrl;
  final bool hasUpdate;
  final UpdateAsset? primaryAsset;
  final List<UpdateAsset> availableAssets;
  final UpdateAsset? checksumAsset;
  final DateTime? publishedAt;
  final String recommendedAbi;
  final String buildSource;

  String get updateKey => remoteBuildNumber.isNotEmpty
      ? '$remoteVersion+$remoteBuildNumber'
      : (remoteTagName.isNotEmpty ? remoteTagName : remoteVersion);

  String get displayRemoteVersion {
    final v = remoteVersion.isNotEmpty ? 'v$remoteVersion' : remoteTagName;
    if (remoteBuildNumber.isNotEmpty) {
      return '$v (Build $remoteBuildNumber)';
    }
    return v;
  }

  String get displayCurrentVersion {
    final v = 'v$currentVersion';
    if (currentBuildNumber.isNotEmpty) {
      return '$v (Build $currentBuildNumber)';
    }
    return v;
  }
}

class AppUpdateService {
  AppUpdateService._();
  static final AppUpdateService instance = AppUpdateService._();

  static const String repoOwner = 'never88gone';
  static const String repoName = 'THLRedGuo';
  static const String githubReleasesApi =
      'https://api.github.com/repos/$repoOwner/$repoName/releases/latest';
  static const String githubReleasesListApi =
      'https://api.github.com/repos/$repoOwner/$repoName/releases?per_page=5';
  static const String changelogStartMarker = '<!-- THL_CHANGELOG_START -->';
  static const String changelogEndMarker = '<!-- THL_CHANGELOG_END -->';
  static const Duration autoCheckInterval = Duration(hours: 24);
  static const MethodChannel _deviceChannel = MethodChannel('duanju/device');

  static bool get isSupportedPlatform {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS;
  }

  static bool shouldAutoCheck(
    int lastCheckAtMs, {
    Duration interval = autoCheckInterval,
    DateTime? now,
  }) {
    if (lastCheckAtMs <= 0) return true;
    final currentMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
    return currentMs - lastCheckAtMs >= interval.inMilliseconds;
  }

  static Future<List<String>> detectSupportedAbis() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const [];
    }
    try {
      final raw = await _deviceChannel.invokeMethod<List<Object?>>(
        'supportedAbis',
      );
      if (raw == null) return const [];
      return raw
          .map((item) => item?.toString().trim() ?? '')
          .where((item) => item.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<AppUpdateInfo> checkUpdate({
    http.Client? client,
    String? overrideCurrentVersion,
    String? overrideCurrentBuild,
    TargetPlatform? targetPlatform,
    List<String>? supportedAbis,
  }) async {
    var currentVersion = overrideCurrentVersion ?? '';
    var currentBuild = overrideCurrentBuild ?? '';

    if (currentVersion.isEmpty || currentBuild.isEmpty) {
      try {
        final info = await PackageInfo.fromPlatform();
        if (currentVersion.isEmpty) {
          currentVersion = info.version.isNotEmpty ? info.version : '1.0.0';
        }
        if (currentBuild.isEmpty) {
          currentBuild = info.buildNumber;
        }
      } catch (_) {
        if (currentVersion.isEmpty) currentVersion = '1.0.0';
      }
    }

    final platform = targetPlatform ?? defaultTargetPlatform;
    final abis = supportedAbis ?? await detectSupportedAbis();
    final httpClient = client ?? http.Client();
    final shouldCloseClient = client == null;

    try {
      final releaseJson = await _fetchLatestReleaseJson(
        httpClient,
        currentVersion: currentVersion,
      );
      return parseReleaseJson(
        json: releaseJson,
        currentVersion: currentVersion,
        currentBuild: currentBuild,
        platform: platform,
        supportedAbis: abis,
      );
    } on AppUpdateException {
      rethrow;
    } on TimeoutException {
      throw const AppUpdateException(
        AppUpdateErrorKind.timeout,
        '连接 GitHub 超时，请检查网络或稍后重试',
      );
    } on SocketException {
      throw const AppUpdateException(
        AppUpdateErrorKind.network,
        '无法连接到 GitHub，请检查网络连接',
      );
    } on http.ClientException {
      throw const AppUpdateException(
        AppUpdateErrorKind.network,
        '网络请求异常，请检查网络或代理设置',
      );
    } on FormatException {
      throw const AppUpdateException(
        AppUpdateErrorKind.parse,
        'GitHub 返回数据格式异常，请稍后重试',
      );
    } finally {
      if (shouldCloseClient) {
        httpClient.close();
      }
    }
  }

  Future<Map<String, dynamic>> _fetchLatestReleaseJson(
    http.Client client, {
    required String currentVersion,
  }) async {
    final headers = <String, String>{
      'Accept': 'application/vnd.github.v3+json',
      'User-Agent': 'THLRedGuo-UpdateChecker/$currentVersion',
    };
    final candidates = <String>[
      githubReleasesApi,
      if (cleanVersion(currentVersion).isNotEmpty)
        'https://api.github.com/repos/$repoOwner/$repoName/releases/tags/v${cleanVersion(currentVersion)}',
      githubReleasesListApi,
    ];

    AppUpdateException? lastError;
    for (final url in candidates) {
      final uri = Uri.parse(url);
      final response = await client
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final decoded = jsonDecode(
          utf8.decode(response.bodyBytes, allowMalformed: true),
        );
        if (decoded is Map<String, dynamic>) {
          return decoded;
        }
        if (decoded is List) {
          for (final entry in decoded) {
            if (entry is Map<String, dynamic> &&
                entry['draft'] != true &&
                entry['prerelease'] != true) {
              return entry;
            }
          }
        }
        lastError = const AppUpdateException(
          AppUpdateErrorKind.parse,
          '未找到有效的发布记录',
        );
        continue;
      }

      if (response.statusCode == 403 || response.statusCode == 429) {
        final remaining = response.headers['x-ratelimit-remaining'];
        final resetRaw = response.headers['x-ratelimit-reset'];
        if (remaining == '0' || response.statusCode == 429) {
          final resetHint = _formatRateLimitReset(resetRaw);
          throw AppUpdateException(
            AppUpdateErrorKind.rateLimit,
            resetHint.isNotEmpty
                ? 'GitHub API 请求过于频繁，请于 $resetHint 后重试'
                : 'GitHub API 请求过于频繁，请稍后再试',
            statusCode: response.statusCode,
          );
        }
      }

      lastError = AppUpdateException(
        AppUpdateErrorKind.http,
        'GitHub API 请求失败 (HTTP ${response.statusCode})',
        statusCode: response.statusCode,
      );

      if (response.statusCode != 404) {
        throw lastError;
      }
    }

    throw lastError ??
        const AppUpdateException(AppUpdateErrorKind.http, '未找到 GitHub 发布信息');
  }

  static String _formatRateLimitReset(String? resetRaw) {
    final epochSeconds = int.tryParse(resetRaw ?? '');
    if (epochSeconds == null || epochSeconds <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(
      epochSeconds * 1000,
    ).toLocal();
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  static Future<String?> fetchSha256ForAsset({
    required UpdateAsset asset,
    required UpdateAsset checksumAsset,
    http.Client? client,
  }) async {
    final httpClient = client ?? http.Client();
    final shouldCloseClient = client == null;
    try {
      final response = await httpClient
          .get(
            Uri.parse(checksumAsset.downloadUrl),
            headers: const {'User-Agent': 'THLRedGuo-UpdateChecker'},
          )
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return null;
      return parseSha256FromSums(
        utf8.decode(response.bodyBytes, allowMalformed: true),
        asset.name,
      );
    } catch (_) {
      return null;
    } finally {
      if (shouldCloseClient) {
        httpClient.close();
      }
    }
  }

  static String? parseSha256FromSums(String sumsText, String assetName) {
    for (final rawLine in sumsText.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final match = RegExp(r'^([0-9a-fA-F]{64})\s+\*?(.+)$').firstMatch(line);
      if (match == null) continue;
      final hash = match.group(1)!.toLowerCase();
      final name = match.group(2)!.trim();
      if (name == assetName || name.endsWith('/$assetName')) {
        return hash;
      }
    }
    return null;
  }

  static AppUpdateInfo parseReleaseJson({
    required Map<String, dynamic> json,
    required String currentVersion,
    required String currentBuild,
    required TargetPlatform platform,
    List<String> supportedAbis = const [],
  }) {
    final tagName = (json['tag_name'] as String?)?.trim() ?? '';
    final title = (json['name'] as String?)?.trim() ?? tagName;
    final body = (json['body'] as String?)?.trim() ?? '';
    final htmlUrl =
        (json['html_url'] as String?)?.trim() ??
        'https://github.com/$repoOwner/$repoName/releases';

    DateTime? publishedAt;
    if (json['published_at'] != null) {
      publishedAt = DateTime.tryParse(json['published_at'] as String);
    }

    final remoteVersion = cleanVersion(tagName);
    final rawAssets = json['assets'] as List<dynamic>? ?? [];
    final platformAssets = <UpdateAsset>[];
    UpdateAsset? checksumAsset;

    for (final item in rawAssets) {
      if (item is! Map<String, dynamic>) continue;
      final name = (item['name'] as String?)?.trim() ?? '';
      final downloadUrl =
          (item['browser_download_url'] as String?)?.trim() ?? '';
      final size = (item['size'] as num?)?.toInt() ?? 0;
      if (downloadUrl.isEmpty || name.isEmpty) continue;

      if (name.toUpperCase() == 'SHA256SUMS.TXT') {
        checksumAsset = UpdateAsset(
          name: name,
          downloadUrl: downloadUrl,
          sizeBytes: size,
          description: '完整性校验文件',
        );
        continue;
      }

      if (_matchesPlatform(name, platform)) {
        final abi = _extractAbi(name);
        platformAssets.add(
          UpdateAsset(
            name: name,
            downloadUrl: downloadUrl,
            sizeBytes: size,
            description: _describeAsset(name, platform),
            abi: abi,
            buildNumber: extractBuildNumberFromAssetName(name),
          ),
        );
      }
    }

    final sortedAssets = List<UpdateAsset>.of(platformAssets)
      ..sort((a, b) {
        final ba = int.tryParse(a.buildNumber) ?? 0;
        final bb = int.tryParse(b.buildNumber) ?? 0;
        return bb.compareTo(ba);
      });

    UpdateAsset? primaryAsset;
    var recommendedAbi = '';
    if (sortedAssets.isNotEmpty) {
      if (platform == TargetPlatform.android) {
        final preferred = _pickAndroidAsset(sortedAssets, supportedAbis);
        primaryAsset = preferred;
        recommendedAbi = preferred.abi;
      } else {
        primaryAsset = sortedAssets.first;
      }
    }

    final assetBuild = primaryAsset?.buildNumber.isNotEmpty == true
        ? primaryAsset!.buildNumber
        : sortedAssets
              .map((asset) => asset.buildNumber)
              .firstWhere((value) => value.isNotEmpty, orElse: () => '');

    final String remoteBuild;
    final String buildSource;
    if (assetBuild.isNotEmpty) {
      remoteBuild = assetBuild;
      buildSource = 'asset';
    } else {
      remoteBuild = extractBuildNumber(title, tagName, body);
      buildSource = remoteBuild.isNotEmpty ? 'release' : '';
    }

    final hasUpdate = isNewerVersion(
      currentVersion: currentVersion,
      currentBuild: currentBuild,
      remoteVersion: remoteVersion,
      remoteBuild: remoteBuild,
    );

    final changelog = extractChangelog(body);

    return AppUpdateInfo(
      currentVersion: currentVersion,
      currentBuildNumber: currentBuild,
      remoteVersion: remoteVersion,
      remoteBuildNumber: remoteBuild,
      remoteTagName: tagName,
      title: title,
      releaseNotes: body,
      changelog: changelog,
      htmlUrl: htmlUrl,
      hasUpdate: hasUpdate,
      primaryAsset: primaryAsset,
      availableAssets: sortedAssets,
      checksumAsset: checksumAsset,
      publishedAt: publishedAt,
      recommendedAbi: recommendedAbi,
      buildSource: buildSource,
    );
  }

  static UpdateAsset _pickAndroidAsset(
    List<UpdateAsset> assets,
    List<String> supportedAbis,
  ) {
    for (final rawAbi in supportedAbis) {
      final abi = rawAbi.toLowerCase();
      for (final asset in assets) {
        if (asset.abi == abi) return asset;
      }
    }
    return assets.firstWhere(
      (asset) => asset.abi == 'arm64-v8a',
      orElse: () => assets.first,
    );
  }

  static String _extractAbi(String name) {
    final lower = name.toLowerCase();
    for (final abi in const ['arm64-v8a', 'armeabi-v7a', 'x86_64', 'x86']) {
      if (lower.contains(abi)) return abi;
    }
    return '';
  }

  static bool _matchesPlatform(String name, TargetPlatform platform) {
    final lower = name.toLowerCase();
    switch (platform) {
      case TargetPlatform.android:
        return lower.endsWith('.apk');
      case TargetPlatform.windows:
        return lower.endsWith('.exe') ||
            (lower.contains('win') && lower.endsWith('.zip'));
      case TargetPlatform.macOS:
        return lower.endsWith('.dmg') ||
            (lower.contains('mac') && lower.endsWith('.zip'));
      default:
        return false;
    }
  }

  static String _describeAsset(String name, TargetPlatform platform) {
    final lower = name.toLowerCase();
    if (platform == TargetPlatform.android) {
      if (lower.contains('arm64-v8a')) return '64位主流手机与平板（arm64-v8a）';
      if (lower.contains('armeabi-v7a')) return '32位设备或部分电视盒子（armeabi-v7a）';
      if (lower.contains('x86_64')) return 'PC 安卓模拟器或 x86 设备（x86_64）';
      return 'Android 安装包';
    }
    if (platform == TargetPlatform.windows) {
      return 'Windows 64位绿色便携包';
    }
    if (platform == TargetPlatform.macOS) {
      return 'macOS 原生磁盘映像安装包 (DMG)';
    }
    return '';
  }

  static String extractBuildNumberFromAssetName(String name) {
    final plusMatch = RegExp(r'\+(\d{5,})').firstMatch(name);
    if (plusMatch != null) return plusMatch.group(1) ?? '';
    final buildMatch = RegExp(
      r'build[-_.]?(\d{5,})',
      caseSensitive: false,
    ).firstMatch(name);
    if (buildMatch != null) return buildMatch.group(1) ?? '';
    return '';
  }

  static String extractChangelog(String body) {
    final trimmed = body.trim();
    if (trimmed.isEmpty) return '';

    final startIndex = trimmed.indexOf(changelogStartMarker);
    final endIndex = trimmed.indexOf(changelogEndMarker);
    if (startIndex >= 0 && endIndex > startIndex) {
      final extracted = trimmed
          .substring(startIndex + changelogStartMarker.length, endIndex)
          .trim();
      if (extracted.isNotEmpty) return _stripSimpleMarkdown(extracted);
    }

    final lines = <String>[];
    var skipSection = false;
    for (final rawLine in trimmed.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('### ') || line.startsWith('## ')) {
        final lower = line.toLowerCase();
        skipSection =
            lower.contains('直接下载') ||
            lower.contains('安装包') ||
            lower.contains('安全校验') ||
            lower.contains('哈希') ||
            lower.contains('downloads') ||
            lower.contains('checksum');
        continue;
      }
      if (line.startsWith('#### ') ||
          line.startsWith('---') ||
          line.startsWith('>') ||
          line.contains('/releases/download/') ||
          line.contains('testflight.apple.com/join/') ||
          line.contains('SHA256SUMS.txt')) {
        continue;
      }
      if (skipSection) continue;
      if (line.contains('全平台独立运行的短剧与流媒体聚合播放器')) continue;
      lines.add(_stripSimpleMarkdown(line));
    }

    return lines.join('\n').trim();
  }

  static String _stripSimpleMarkdown(String line) {
    var text = line;
    text = text.replaceAllMapped(
      RegExp(r'\[([^\]]+)\]\(([^)]+)\)'),
      (match) => match.group(1) ?? '',
    );
    text = text.replaceAll('**', '').replaceAll('`', '');
    return text.trim();
  }

  static String cleanVersion(String raw) {
    var v = raw.trim();
    if (v.startsWith('v') || v.startsWith('V')) {
      v = v.substring(1).trim();
    }
    if (v.contains('+')) {
      v = v.split('+').first;
    }
    if (v.contains('-')) {
      v = v.split('-').first;
    }
    return v;
  }

  static String extractBuildNumber(String title, String tag, String body) {
    final buildRegex = RegExp(r'Build\s*(\d+)', caseSensitive: false);
    final matchInTitle = buildRegex.firstMatch(title);
    if (matchInTitle != null) {
      return matchInTitle.group(1) ?? '';
    }

    final plusRegex = RegExp(r'\+(\d+)');
    final matchInTag = plusRegex.firstMatch(tag);
    if (matchInTag != null) {
      return matchInTag.group(1) ?? '';
    }

    final dashRegex = RegExp(r'-(\d{6,})');
    final matchDash = dashRegex.firstMatch(tag);
    if (matchDash != null) {
      return matchDash.group(1) ?? '';
    }

    final matchInBody = buildRegex.firstMatch(body);
    if (matchInBody != null) {
      return matchInBody.group(1) ?? '';
    }

    return '';
  }

  static bool isNewerVersion({
    required String currentVersion,
    required String currentBuild,
    required String remoteVersion,
    required String remoteBuild,
  }) {
    final curParts = _parseVersionParts(currentVersion);
    final remParts = _parseVersionParts(remoteVersion);
    final maxLen = curParts.length > remParts.length
        ? curParts.length
        : remParts.length;

    for (var i = 0; i < maxLen; i++) {
      final c = i < curParts.length ? curParts[i] : 0;
      final r = i < remParts.length ? remParts[i] : 0;
      if (r > c) return true;
      if (r < c) return false;
    }

    final cBuild = int.tryParse(currentBuild);
    final rBuild = int.tryParse(remoteBuild);

    if (cBuild != null && rBuild != null) {
      return rBuild > cBuild;
    }

    return false;
  }

  static List<int> _parseVersionParts(String version) {
    final clean = cleanVersion(version);
    if (clean.isEmpty) return [0];
    return clean.split('.').map((part) => int.tryParse(part) ?? 0).toList();
  }

  static Future<bool> openDownloadUrl(
    BuildContext context,
    String url, {
    String? fallbackLabel,
    ScaffoldMessengerState? messenger,
  }) async {
    final resolvedMessenger =
        messenger ??
        (context.mounted ? ScaffoldMessenger.maybeOf(context) : null);
    try {
      final uri = Uri.parse(url.trim());
      if (uri.scheme != 'https' && uri.scheme != 'http') {
        await _copyAndNotifyWithMessenger(
          resolvedMessenger,
          url,
          fallbackLabel ?? '下载链接',
        );
        return false;
      }
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (launched) return true;

      final fallback = await launchUrl(uri);
      if (fallback) return true;

      await _copyAndNotifyWithMessenger(
        resolvedMessenger,
        url,
        fallbackLabel ?? '下载链接',
      );
      return false;
    } catch (_) {
      await _copyAndNotifyWithMessenger(
        resolvedMessenger,
        url,
        fallbackLabel ?? '下载链接',
      );
      return false;
    }
  }

  static Future<void> _copyAndNotifyWithMessenger(
    ScaffoldMessengerState? messenger,
    String text,
    String label,
  ) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (messenger == null || !messenger.mounted) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text('已复制 $label 到剪贴板，可在浏览器中打开'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }
}
