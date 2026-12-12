import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

/// Самообновление: релизы GitHub `damir-trade-app-v<N>` (Android, APK)
/// и `damir-trade-ios-v<N>` (iPhone, .ipa через AltStore).

const releasesUrl =
    'https://api.github.com/repos/dom1konty-byte/ai-studio/releases?per_page=100';
const altStoreSourceUrl =
    'https://github.com/dom1konty-byte/ai-studio/releases/download/damir-trade-test/altstore.json';
const allowedHosts = {
  'github.com',
  'objects.githubusercontent.com',
  'release-assets.githubusercontent.com',
};

/// Только https и хосты GitHub.
bool isAllowedUrl(Uri u) =>
    u.scheme == 'https' && allowedHosts.contains(u.host.toLowerCase());

enum UpdatePlatform {
  android(
    tagPrefix: 'damir-trade-app-v',
    fileName: 'damir-trade.apk',
    needsSha: true,
  ),
  ios(
    tagPrefix: 'damir-trade-ios-v',
    fileName: 'damir-trade.ipa',
    needsSha: false,
  );

  const UpdatePlatform({
    required this.tagPrefix,
    required this.fileName,
    required this.needsSha,
  });
  final String tagPrefix;
  final String fileName;
  final bool needsSha;

  String get shaName => '$fileName.sha256';

  /// Номер сборки из тега своей платформы; чужие теги — null.
  int? buildFromTag(String tag) {
    if (!tag.startsWith(tagPrefix)) return null;
    final rest = tag.substring(tagPrefix.length);
    if (!RegExp(r'^\d+$').hasMatch(rest)) return null;
    return int.tryParse(rest);
  }
}

/// Найденное обновление.
class UpdateInfo {
  const UpdateInfo({required this.build, required this.fileUrl, this.shaUrl});
  final int build;
  final Uri fileUrl;
  final Uri? shaUrl;

  String get version => '1.0.$build';
}

/// Ошибка с текстом, который можно показать человеку.
class UpdateException implements Exception {
  const UpdateException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Из ответа GitHub выбирает релиз своей платформы с наибольшим номером
/// > [currentBuild], у которого есть нужные файлы по безопасным ссылкам.
UpdateInfo? pickUpdate(Object? json, int currentBuild, UpdatePlatform pf) {
  if (json is! List) return null;
  UpdateInfo? best;
  for (final r in json) {
    if (r is! Map) continue;
    if (r['draft'] == true) continue;
    final tag = r['tag_name'];
    if (tag is! String) continue;
    final n = pf.buildFromTag(tag);
    if (n == null || n <= currentBuild) continue;
    if (best != null && n <= best.build) continue;
    Uri? file, sha;
    final assets = r['assets'];
    if (assets is List) {
      for (final a in assets) {
        if (a is! Map) continue;
        final url = a['browser_download_url'];
        if (url is! String) continue;
        final u = Uri.tryParse(url);
        if (u == null || !isAllowedUrl(u)) continue;
        if (a['name'] == pf.fileName) file = u;
        if (a['name'] == pf.shaName) sha = u;
      }
    }
    if (file != null && (!pf.needsSha || sha != null)) {
      best = UpdateInfo(build: n, fileUrl: file, shaUrl: sha);
    }
  }
  return best;
}

/// Первое 64-символьное hex-слово из файла `.sha256`.
String? parseSha256(String text) {
  final m = RegExp(
    r'(?<![0-9a-fA-F])[0-9a-fA-F]{64}(?![0-9a-fA-F])',
  ).firstMatch(text);
  return m?.group(0)!.toLowerCase();
}

/// Ссылка для AltStore: установить .ipa.
Uri altStoreInstallUri(Uri ipa) => Uri.parse(
  'altstore://install?url=${Uri.encodeComponent(ipa.toString())}',
);

/// Ссылка для AltStore: добавить источник.
Uri altStoreSourceUri([String source = altStoreSourceUrl]) =>
    Uri.parse('altstore://source?url=${Uri.encodeComponent(source)}');

/// Android-часть: разрешение, папка кеша, открытие установщика.
abstract class ApkInstaller {
  Future<bool> canInstall();
  Future<void> openInstallSettings();
  Future<String> cacheDir();
  Future<void> install(String path);
}

class AndroidApkInstaller implements ApkInstaller {
  const AndroidApkInstaller();
  static const _ch = MethodChannel('damir_trade/installer');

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

/// Текущая сборка и версия (buildNumber из `--build-number`).
Future<({int build, String version})> currentAppVersion() async {
  final info = await PackageInfo.fromPlatform();
  return (
    build: int.tryParse(info.buildNumber) ?? 0,
    version: info.version,
  );
}

class UpdateService {
  UpdateService({
    required this.client,
    required this.platform,
    required this.currentBuild,
    this.installer,
  });

  final http.Client client;
  final UpdatePlatform platform;
  final ApkInstaller? installer;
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
              ? 'GitHub просит подождать, попробуйте позже'
              : 'GitHub ответил ошибкой ${r.statusCode}',
        );
      }
      return pickUpdate(jsonDecode(utf8.decode(r.bodyBytes)), mine, platform);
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
    final inst = installer;
    final shaUrl = info.shaUrl;
    if (inst == null || shaUrl == null) {
      throw const UpdateException('Установка из приложения недоступна');
    }
    try {
      final shaResp = await _open(shaUrl);
      final shaText = utf8.decode(
        await shaResp.stream.toBytes(),
        allowMalformed: true,
      );
      final expected = parseSha256(shaText);
      if (expected == null) {
        throw const UpdateException('Файл контрольной суммы повреждён');
      }
      final resp = await _open(info.fileUrl);
      final dir = Directory(await inst.cacheDir());
      await dir.create(recursive: true);
      final file = File('${dir.path}/${platform.fileName}');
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

/// Открывает ссылку; true — получилось.
typedef UrlOpener = Future<bool> Function(Uri url);

/// Состояние обновления для интерфейса.
class UpdateController extends ChangeNotifier {
  UpdateController(this.service, {this.openUrl});

  final UpdateService service;

  /// Нужен на iPhone: AltStore и запасной вариант — браузер.
  final UrlOpener? openUrl;

  /// Версия установленного приложения («1.0.N»); задаётся при старте.
  String? currentVersion;

  UpdatePhase phase = UpdatePhase.idle;
  UpdateInfo? info;
  double progress = 0;
  String? error;

  /// Для какой сборки уже показывали окно при запуске.
  int? promptedBuild;

  bool get isIos => service.platform == UpdatePlatform.ios;

  /// Проверка. [silent]: ошибки сети не попадают в [error].
  Future<bool> check({bool silent = false}) async {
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
      error = silent ? null : e.message;
      phase = silent ? UpdatePhase.idle : UpdatePhase.error;
    } catch (_) {
      info = null;
      error = silent ? null : 'Не удалось проверить обновления';
      phase = silent ? UpdatePhase.idle : UpdatePhase.error;
    }
    notifyListeners();
    return info != null;
  }

  /// «Обновить». Android: скачать, сверить, открыть установщик. iPhone: AltStore.
  Future<void> install() async {
    final i = info;
    if (i == null || phase == UpdatePhase.downloading) return;
    if (isIos) {
      await _installIos(i);
      return;
    }
    final inst = service.installer;
    if (inst == null) return;
    if (!await inst.canInstall()) {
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
      await inst.install(path);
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

  Future<void> _installIos(UpdateInfo i) async {
    var ok = false;
    try {
      ok = await openUrl?.call(altStoreInstallUri(i.fileUrl)) ?? false;
      if (!ok) ok = await openUrl?.call(i.fileUrl) ?? false;
    } catch (_) {
      ok = false;
    }
    if (ok) {
      phase = UpdatePhase.available;
      error = null;
    } else {
      error = 'Не удалось открыть AltStore';
      phase = UpdatePhase.error;
    }
    notifyListeners();
  }

  /// Только iPhone: добавить источник в AltStore.
  Future<bool> addAltStoreSource() async {
    try {
      return await openUrl?.call(altStoreSourceUri()) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> openPermissionSettings() async {
    await service.installer?.openInstallSettings();
    phase = UpdatePhase.available;
    notifyListeners();
  }
}
