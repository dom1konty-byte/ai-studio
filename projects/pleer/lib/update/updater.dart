import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

const releaseApiUrl = 'https://api.github.com/repos/dom1konty-byte/ai-studio/releases/tags/pleer-latest';

final _assetName = RegExp(r'^pleer-(\d+)\.apk$');

/// Новая сборка из GitHub Releases.
class UpdateInfo {
  const UpdateInfo({required this.build, required this.url, this.size});

  final int build;
  final String url;
  final int? size;
}

/// Разбирает ответ GitHub. Нет подходящего файла или JSON битый — null.
UpdateInfo? parseRelease(String body) {
  try {
    final json = jsonDecode(body);
    if (json is! Map) return null;
    final assets = json['assets'];
    if (assets is! List) return null;
    UpdateInfo? best;
    for (final a in assets) {
      if (a is! Map) continue;
      final name = a['name'];
      final url = a['browser_download_url'];
      if (name is! String || url is! String) continue;
      final m = _assetName.firstMatch(name);
      if (m == null) continue;
      final build = int.parse(m.group(1)!);
      if (best == null || build > best.build) {
        final size = a['size'];
        best = UpdateInfo(build: build, url: url, size: size is int ? size : null);
      }
    }
    return best;
  } catch (_) {
    return null;
  }
}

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
