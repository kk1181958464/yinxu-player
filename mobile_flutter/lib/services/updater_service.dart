import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

class LatestApkInfo {
  final String version;
  final String url;

  const LatestApkInfo({required this.version, required this.url});
}

class UpdaterService {
  static const _channel = MethodChannel('com.yunyin.player/updater');
  static const _repo = 'kk1181958464/yinxu-player';
  static const _latestPage = 'https://github.com/$_repo/releases/latest';
  static const _releaseApi = 'https://api.github.com/repos/$_repo/releases/latest';
  static const _ua = 'Yinxu-Android-Updater';

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 60),
      headers: {'User-Agent': _ua},
    ),
  );

  static List<int> parseVersion(String value) {
    return value
        .replaceFirst(RegExp(r'^v', caseSensitive: false), '')
        .split(RegExp(r'[.+-]'))
        .map((p) => int.tryParse(p.replaceAll(RegExp(r'\D'), '')) ?? 0)
        .toList();
  }

  static int compareVersions(String a, String b) {
    final l = parseVersion(a);
    final r = parseVersion(b);
    final len = l.length > r.length ? l.length : r.length;
    for (var i = 0; i < len; i++) {
      final diff = (i < l.length ? l[i] : 0) - (i < r.length ? r[i] : 0);
      if (diff != 0) return diff;
    }
    return 0;
  }

  Future<LatestApkInfo> checkLatest() async {
    Object? firstError;
    try {
      final fromHtml = await _checkFromHtml();
      if (fromHtml != null) return fromHtml;
    } catch (e) {
      firstError = e;
    }

    try {
      final fromApi = await _checkFromApi();
      if (fromApi != null) return fromApi;
    } catch (e) {
      if (firstError != null) throw Exception(firstError.toString());
      rethrow;
    }

    throw Exception('最新版本没有找到 APK 安装包');
  }

  String _extractTag(String text) {
    final m = RegExp(r'/releases/(?:tag|expanded_assets)/([^"' "'" r'?#\s<>]+)')
        .firstMatch(text);
    if (m == null) return '';
    try {
      return Uri.decodeComponent(m.group(1) ?? '');
    } catch (_) {
      return m.group(1) ?? '';
    }
  }

  Future<LatestApkInfo?> _checkFromHtml() async {
    var tag = '';
    final res = await _dio.get<String>(
      _latestPage,
      options: Options(
        followRedirects: false,
        validateStatus: (code) => code != null && code < 400,
      ),
    );
    final loc = res.headers.value('location') ?? '';
    tag = _extractTag(loc);
    if (tag.isEmpty && res.data != null) {
      tag = _extractTag(res.data!);
    }
    if (tag.isEmpty) throw Exception('无法识别最新版本');

    final assetsUrl =
        'https://github.com/$_repo/releases/expanded_assets/${Uri.encodeComponent(tag)}';
    final assetsRes = await _dio.get<String>(assetsUrl);
    final html = assetsRes.data ?? '';
    final pattern = RegExp(
      r'href="([^"]*?/releases/download/[^"]*?Yinxu-(\d+(?:\.\d+)+)\.apk[^"]*)"',
      caseSensitive: false,
    );
    LatestApkInfo? best;
    for (final m in pattern.allMatches(html)) {
      final href = (m.group(1) ?? '').replaceAll('&amp;', '&');
      final ver = m.group(2) ?? '';
      if (href.isEmpty || ver.isEmpty) continue;
      final url = href.startsWith('http') ? href : 'https://github.com$href';
      if (best == null || compareVersions(ver, best.version) > 0) {
        best = LatestApkInfo(version: ver, url: url);
      }
    }
    return best;
  }

  Future<LatestApkInfo?> _checkFromApi() async {
    final res = await _dio.get<Map<String, dynamic>>(
      _releaseApi,
      options: Options(headers: {'Accept': 'application/vnd.github+json', 'User-Agent': _ua}),
    );
    final assets = res.data?['assets'];
    if (assets is! List) return null;
    final nameRe = RegExp(r'Yinxu-(\d+(?:\.\d+)+)\.apk$', caseSensitive: false);
    LatestApkInfo? best;
    for (final item in assets.whereType<Map>()) {
      final name = (item['name'] ?? '').toString();
      final url = (item['browser_download_url'] ?? '').toString();
      final m = nameRe.firstMatch(name);
      if (m == null || url.isEmpty) continue;
      final ver = m.group(1) ?? '';
      if (best == null || compareVersions(ver, best.version) > 0) {
        best = LatestApkInfo(version: ver, url: url);
      }
    }
    return best;
  }

  Future<void> downloadAndInstall(
    String url, {
    required void Function(int percent) onProgress,
  }) async {
    if (Platform.isAndroid) {
      final allowed = await _channel.invokeMethod<bool>('canRequestPackageInstalls') ?? true;
      if (!allowed) {
        await _channel.invokeMethod('openUnknownSourcesSettings');
        throw Exception('请先允许音序安装未知应用，然后再点一次更新');
      }
    }

    final cacheDir = await getTemporaryDirectory();
    final updateDir = Directory('${cacheDir.path}/updates');
    if (!await updateDir.exists()) {
      await updateDir.create(recursive: true);
    }
    final apkFile = File('${updateDir.path}/yinxu-update.apk');
    if (await apkFile.exists()) {
      await apkFile.delete();
    }

    await _dio.download(
      url,
      apkFile.path,
      options: Options(
        followRedirects: true,
        maxRedirects: 8,
        receiveTimeout: const Duration(minutes: 5),
      ),
      onReceiveProgress: (received, total) {
        if (total > 0) {
          onProgress(((received * 100) / total).round().clamp(0, 100));
        }
      },
    );

    if (!await apkFile.exists() || await apkFile.length() == 0) {
      throw Exception('下载的更新包为空');
    }

    if (Platform.isAndroid) {
      await _channel.invokeMethod('installApk', {'path': apkFile.path});
    }
  }
}
