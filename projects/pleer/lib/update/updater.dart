import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

/// Релизы студии `pleer-app-v<N>` (их выкладывает CI на каждый push в ветку pleer),
/// в каждом `pleer.apk` и `pleer.apk.sha256`.
const releaseApiUrl = 'https://api.github.com/repos/dom1konty-byte/ai-studio/releases?per_page=100';
const apkAssetName = 'pleer.apk';
const shaAssetName = 'pleer.apk.sha256';

final _tagRe = RegExp(r'^pleer-app-v(\d+)$');

/// Скачивание только по https с хостов GitHub.
bool isAllowedUrl(Uri u) =>
    u.scheme == 'https' &&
    const {'github.com', 'objects.githubusercontent.com', 'release-assets.githubusercontent.com'}.contains(u.host.toLowerCase());

/// Новая сборка из GitHub Releases.
class UpdateInfo {
  const UpdateInfo({required this.build, required this.url, required this.shaUrl, this.size});

  final int build;
  final String url;
  final String shaUrl;
  final int? size;
}

/// Разбирает список релизов: самый большой номер `pleer-app-v<N>` с обоими файлами. Битый JSON — null.
UpdateInfo? parseRelease(String body) {
  try {
    final json = jsonDecode(body);
    if (json is! List) return null;
    UpdateInfo? best;
    for (final r in json) {
      if (r is! Map) continue;
      final tag = r['tag_name'];
      if (tag is! String) continue;
      final m = _tagRe.firstMatch(tag);
      if (m == null) continue;
      final build = int.parse(m.group(1)!);
      final assets = r['assets'];
      if (assets is! List) continue;
      String? apk, sha;
      int? size;
      for (final a in assets) {
        if (a is! Map) continue;
        final name = a['name'], url = a['browser_download_url'];
        if (name is! String || url is! String || !isAllowedUrl(Uri.parse(url))) continue;
        if (name == apkAssetName) {
          apk = url;
          final s = a['size'];
          size = s is int ? s : null;
        } else if (name == shaAssetName) {
          sha = url;
        }
      }
      if (apk == null || sha == null) continue;
      if (best == null || build > best.build) best = UpdateInfo(build: build, url: apk, shaUrl: sha, size: size);
    }
    return best;
  } catch (_) {
    return null;
  }
}

/// Первое 64-символьное hex-слово из файла `.sha256`.
String? parseSha(String text) => RegExp(r'\b[0-9a-fA-F]{64}\b').firstMatch(text)?.group(0)?.toLowerCase();

enum CheckOutcome { upToDate, available, failed }

class CheckResult {
  const CheckResult(this.outcome, [this.info]);

  final CheckOutcome outcome;
  final UpdateInfo? info;
}

/// Спрашивает GitHub, есть ли сборка новее [currentBuild].
class Updater {
  Updater(this._client);

  final http.Client _client;

  Future<CheckResult> check(int currentBuild) async {
    try {
      final r = await _client
          .get(Uri.parse(releaseApiUrl), headers: {'Accept': 'application/vnd.github+json'})
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) return const CheckResult(CheckOutcome.failed);
      final info = parseRelease(utf8.decode(r.bodyBytes));
      if (info == null) return const CheckResult(CheckOutcome.failed);
      if (info.build > currentBuild) return CheckResult(CheckOutcome.available, info);
      return const CheckResult(CheckOutcome.upToDate);
    } catch (_) {
      return const CheckResult(CheckOutcome.failed);
    }
  }

  /// Скачивает APK в [dir], сообщая прогресс 0..1 (null, если размер неизвестен).
  Future<File> download(UpdateInfo info, String dir, void Function(double? progress) onProgress) async {
    final shaResp = await _client.get(Uri.parse(info.shaUrl)).timeout(const Duration(seconds: 30));
    final expected = shaResp.statusCode == 200 ? parseSha(utf8.decode(shaResp.bodyBytes)) : null;
    if (expected == null) throw const HttpException('Нет контрольной суммы обновления');
    final file = File('$dir/pleer-${info.build}.apk');
    final response = await _client.send(http.Request('GET', Uri.parse(info.url)));
    if (response.statusCode != 200) throw HttpException('HTTP ${response.statusCode}');
    final total = response.contentLength ?? info.size;
    final sink = file.openWrite();
    var got = 0;
    try {
      await for (final chunk in response.stream) {
        sink.add(chunk);
        got += chunk.length;
        onProgress(total != null && total > 0 ? (got / total).clamp(0.0, 1.0) : null);
      }
    } finally {
      await sink.close();
    }
    final actual = (await sha256.bind(file.openRead()).first).toString();
    if (actual != expected) {
      await file.delete();
      throw const HttpException('Файл обновления повреждён — попробуй ещё раз');
    }
    return file;
  }
}

/// Установка APK через Kotlin (канал `wolna/update`).
abstract class ApkInstaller {
  Future<String> cacheDir();
  Future<bool> canInstall();
  Future<void> openInstallSettings();
  Future<void> install(String path);
}

class ChannelApkInstaller implements ApkInstaller {
  static const _channel = MethodChannel('wolna/update');

  @override
  Future<String> cacheDir() async => (await _channel.invokeMethod<String>('cacheDir'))!;

  @override
  Future<bool> canInstall() async => (await _channel.invokeMethod<bool>('canInstall')) ?? false;

  @override
  Future<void> openInstallSettings() => _channel.invokeMethod<void>('openInstallSettings');

  @override
  Future<void> install(String path) => _channel.invokeMethod<void>('install', {'path': path});
}
