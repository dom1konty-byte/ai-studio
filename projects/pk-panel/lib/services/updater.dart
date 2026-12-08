import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

/// Обновление приложения без переустановки: релизы GitHub `pk-panel-v<N>` (общий: APK + агент) и старые `pk-panel-app-v<N>`.

const releasesUrl =
    'https://api.github.com/repos/dom1konty-byte/ai-studio/releases?per_page=100';
const apkAssetName = 'PK-panel.apk';
const shaAssetName = 'PK-panel.apk.sha256';
const allowedHosts = {
  'github.com',
  'objects.githubusercontent.com',
  'release-assets.githubusercontent.com',
};

/// Только https и хосты GitHub.
bool isAllowedUrl(Uri u) =>
    u.scheme == 'https' && allowedHosts.contains(u.host.toLowerCase());

final _tagRe = RegExp(r'^pk-panel(?:-app)?-v(\d+)$');

/// Номер сборки из тега `pk-panel-v12` или `pk-panel-app-v12`; другие теги — null.
int? buildFromTag(String tag) {
  final m = _tagRe.firstMatch(tag);
  return m == null ? null : int.tryParse(m.group(1)!);
}

/// Найденное обновление.
class UpdateInfo {
  const UpdateInfo({
    required this.build,
    required this.apkUrl,
    required this.shaUrl,
  });
  final int build;
  final Uri apkUrl;
  final Uri shaUrl;
}

/// Ошибка с текстом, который можно показать человеку.
class UpdateException implements Exception {
  const UpdateException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Из ответа GitHub выбирает релиз с наибольшим номером > [currentBuild], у которого есть оба файла.
UpdateInfo? pickUpdate(Object? json, int currentBuild) {
  if (json is! List) return null;
  UpdateInfo? best;
  for (final r in json) {
    if (r is! Map) continue;
    if (r['draft'] == true) continue;
    final tag = r['tag_name'];
    if (tag is! String) continue;
    final n = buildFromTag(tag);
    if (n == null || n <= currentBuild) continue;
    if (best != null && n <= best.build) continue;
    Uri? apk, sha;
    final assets = r['assets'];
    if (assets is List) {
      for (final a in assets) {
        if (a is! Map) continue;
        final url = a['browser_download_url'];
        if (url is! String) continue;
        final u = Uri.tryParse(url);
        if (u == null || !isAllowedUrl(u)) continue;
        if (a['name'] == apkAssetName) apk = u;
        if (a['name'] == shaAssetName) sha = u;
      }
    }
    if (apk != null && sha != null) {
      best = UpdateInfo(build: n, apkUrl: apk, shaUrl: sha);
    }
  }
  return best;
}

/// Первое 64-символьное hex-слово из файла `.sha256` (формат «hex  имя» тоже подходит).
String? parseSha256(String text) {
  final m = RegExp(r'(?<![0-9a-fA-F])[0-9a-fA-F]{64}(?![0-9a-fA-F])')
      .firstMatch(text);
  return m?.group(0)!.toLowerCase();
}

/// Android-часть: разрешение, папка кеша, открытие установщика.
abstract class ApkInstaller {
  Future<bool> canInstall();
  Future<void> openInstallSettings();
  Future<String> cacheDir();
  Future<void> install(String path);
}

class AndroidApkInstaller implements ApkInstaller {
  const AndroidApkInstaller();
  static const _ch = MethodChannel('pk_panel/installer');

  @override
  Future<bool> canInstall() async =>
      (await _ch.invokeMethod<bool>('canInstall')) ?? false;

  @override
  Future<void> openInstallSettings() => _ch.invokeMethod<void>('openSettings');

  @override
  Future<String> cacheDir() async =>
      (await _ch.invokeMethod<String>('cacheDir'))!;

  @override
  Future<void> install(String path) =>
      _ch.invokeMethod<void>('install', {'path': path});
}

/// Номер своей сборки (buildNumber из pubspec `version: x.y.z+N`).
Future<int> realBuildNumber() async {
  final info = await PackageInfo.fromPlatform();
  return int.tryParse(info.buildNumber) ?? 0;
}

class UpdateService {
  UpdateService({
    required this.client,
    required this.installer,
    required this.currentBuild,
  });

  final http.Client client;
  final ApkInstaller installer;
  final Future<int> Function() currentBuild;

  static const _timeout = Duration(seconds: 20);
  static const _maxRedirects = 5;

  /// Есть ли обновление новее своей сборки. Сеть недоступна — [UpdateException].
  Future<UpdateInfo?> check() async {
    final mine = await currentBuild();
    try {
      final r = await client
          .get(
            Uri.parse(releasesUrl),
            headers: {'Accept': 'application/vnd.github+json'},
          )
          .timeout(_timeout);
      if (r.statusCode != 200) {
        throw UpdateException(
          r.statusCode == 403 || r.statusCode == 429
              ? 'GitHub просит подождать, попробуй позже'
              : 'GitHub ответил ошибкой ${r.statusCode}',
        );
      }
      return pickUpdate(jsonDecode(utf8.decode(r.bodyBytes)), mine);
    } on UpdateException {
      rethrow;
    } on FormatException {
      throw const UpdateException('GitHub прислал непонятный ответ');
    } on TimeoutException {
      throw const UpdateException('GitHub не отвечает');
    } on http.ClientException {
      throw const UpdateException('Нет интернета');
    } on SocketException {
      throw const UpdateException('Нет интернета');
    }
  }

  /// GET с ручными редиректами: каждый шаг — только https и разрешённый хост.
  Future<http.StreamedResponse> _open(Uri url) async {
    var u = url;
    for (var i = 0; i <= _maxRedirects; i++) {
      if (!isAllowedUrl(u)) {
        throw const UpdateException(
          'Ссылка на файл небезопасна, загрузка отменена',
        );
      }
      final req = http.Request('GET', u)..followRedirects = false;
      final resp = await client.send(req).timeout(_timeout);
      final code = resp.statusCode;
      if (code >= 300 && code < 400) {
        final loc = resp.headers['location'];
        await resp.stream.drain<void>();
        if (loc == null) {
          throw const UpdateException('GitHub вернул пустое перенаправление');
        }
        u = u.resolve(loc);
        continue;
      }
      if (code != 200) {
        await resp.stream.drain<void>();
        throw UpdateException('Не удалось скачать файл (ошибка $code)');
      }
      return resp;
    }
    throw const UpdateException('Слишком много перенаправлений');
  }

  /// Качает sha256 и APK в кеш, сверяет хеш. Возвращает путь к APK.
  Future<String> download(
    UpdateInfo info, {
    void Function(double fraction)? onProgress,
  }) async {
    try {
      final shaResp = await _open(info.shaUrl);
      final shaText = utf8.decode(
        (await shaResp.stream.toBytes()),
        allowMalformed: true,
      );
      final expected = parseSha256(shaText);
      if (expected == null) {
        throw const UpdateException('Файл контрольной суммы повреждён');
      }
      final resp = await _open(info.apkUrl);
      final dir = Directory(await installer.cacheDir());
      await dir.create(recursive: true);
      final file = File('${dir.path}/$apkAssetName');
      if (await file.exists()) await file.delete();
      final sink = file.openWrite();
      final total = resp.contentLength ?? 0;
      var got = 0;
      final digestOut = _DigestSink();
      final hasher = sha256.startChunkedConversion(digestOut);
      try {
        await for (final chunk in resp.stream) {
          sink.add(chunk);
          hasher.add(chunk);
          got += chunk.length;
          if (total > 0) onProgress?.call((got / total).clamp(0, 1));
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      hasher.close();
      if (digestOut.digest.toString() != expected) {
        await file.delete();
        throw const UpdateException(
          'Файл повреждён: контрольная сумма не совпала. Установка отменена',
        );
      }
      onProgress?.call(1);
      return file.path;
    } on UpdateException {
      rethrow;
    } on TimeoutException {
      throw const UpdateException('GitHub не отвечает');
    } on http.ClientException {
      throw const UpdateException('Загрузка прервалась: нет интернета');
    } on SocketException {
      throw const UpdateException('Загрузка прервалась: нет интернета');
    } on FileSystemException {
      throw const UpdateException('Не удалось сохранить файл (мало места?)');
    }
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? digest;
  @override
  void add(Digest data) => digest = data;
  @override
  void close() {}
}

enum UpdatePhase {
  idle,
  checking,
  available,
  downloading,
  needPermission,
  error,
}

/// Состояние обновления для интерфейса: проверка раз в 6 часов, загрузка, установка.
class UpdateController extends ChangeNotifier {
  UpdateController(this.service);

  final UpdateService service;

  UpdatePhase phase = UpdatePhase.idle;
  UpdateInfo? info;
  double progress = 0;
  String? error;

  /// Для какой сборки уже показывали диалог (не повторять при каждой проверке).
  int? promptedBuild;

  Timer? _timer;

  void startPeriodic() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(hours: 6), (_) => check());
    check();
  }

  Future<bool> check() async {
    if (phase == UpdatePhase.checking || phase == UpdatePhase.downloading) {
      return info != null;
    }
    phase = UpdatePhase.checking;
    error = null;
    notifyListeners();
    try {
      info = await service.check();
      phase = info == null ? UpdatePhase.idle : UpdatePhase.available;
    } on UpdateException catch (e) {
      info = null;
      error = e.message;
      phase = UpdatePhase.error;
    }
    notifyListeners();
    return info != null;
  }

  /// «Обновить»: нет разрешения → [UpdatePhase.needPermission]; иначе скачать и открыть установщик.
  Future<void> install() async {
    final i = info;
    if (i == null || phase == UpdatePhase.downloading) return;
    if (!await service.installer.canInstall()) {
      phase = UpdatePhase.needPermission;
      notifyListeners();
      return;
    }
    phase = UpdatePhase.downloading;
    progress = 0;
    error = null;
    notifyListeners();
    try {
      final path = await service.download(
        i,
        onProgress: (p) {
          progress = p;
          notifyListeners();
        },
      );
      await service.installer.install(path);
      phase = UpdatePhase.available;
    } on UpdateException catch (e) {
      error = e.message;
      phase = UpdatePhase.error;
    } on PlatformException {
      error = 'Не удалось открыть установщик';
      phase = UpdatePhase.error;
    }
    notifyListeners();
  }

  Future<void> openPermissionSettings() async {
    await service.installer.openInstallSettings();
    phase = UpdatePhase.available;
    notifyListeners();
  }

  void stop() => _timer?.cancel();

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
