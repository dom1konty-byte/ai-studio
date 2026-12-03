import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../models/profile.dart';

const maxCoverBytes = 5 * 1024 * 1024;
const maxCoverSide = 4096;
const maxUserCoverBytes = 10 * 1024 * 1024;
const _maxSearchBytes = 512 * 1024;
const _maxTinyBytes = 300 * 1024;

class CoverException implements Exception {
  CoverException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Сервер ответил «нет такого файла» (404/403/410) — в отличие от сбоя сети.
class CoverNotFound extends CoverException {
  CoverNotFound(super.message);
}

/// Только https и хосты Steam (без логина и порта).
bool isSafeCoverUrl(Uri u) {
  if (u.scheme != 'https' || u.userInfo.isNotEmpty) return false;
  if (u.hasPort && u.port != 443) return false;
  final h = u.host.toLowerCase();
  return h == 'store.steampowered.com' || h.endsWith('.steamstatic.com');
}

bool isValidAppId(String s) => RegExp(r'^[0-9]{1,10}$').hasMatch(s);

/// Адреса обложки по порядку: вертикальная (два хоста), затем горизонтальная.
List<Uri> coverUrls(String appid) {
  if (!isValidAppId(appid)) return const [];
  return [
    Uri.parse('https://shared.cloudflare.steamstatic.com/store_item_assets/steam/apps/$appid/library_600x900.jpg'),
    Uri.parse('https://cdn.cloudflare.steamstatic.com/steam/apps/$appid/library_600x900.jpg'),
    Uri.parse('https://shared.cloudflare.steamstatic.com/store_item_assets/steam/apps/$appid/header.jpg'),
    Uri.parse('https://cdn.cloudflare.steamstatic.com/steam/apps/$appid/header.jpg'),
  ];
}

/// Широкий фон игры 1920×620 (два хоста).
List<Uri> heroUrls(String appid) => _artUrls(appid, 'library_hero.jpg');

/// Прозрачный логотип игры (два хоста).
List<Uri> logoUrls(String appid) => _artUrls(appid, 'logo.png');

List<Uri> _artUrls(String appid, String file) {
  if (!isValidAppId(appid)) return const [];
  return [
    Uri.parse('https://shared.cloudflare.steamstatic.com/store_item_assets/steam/apps/$appid/$file'),
    Uri.parse('https://cdn.cloudflare.steamstatic.com/steam/apps/$appid/$file'),
  ];
}

Uri searchUrl(String name) => Uri.https('store.steampowered.com', '/api/storesearch/', {
      'term': name,
      'l': 'russian',
      'cc': 'US',
    });

/// 'jpg' / 'png' / 'webp' по первым байтам или null.
String? detectImageExt(List<int> b) {
  if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return 'jpg';
  if (b.length >= 8 &&
      b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47 &&
      b[4] == 0x0D && b[5] == 0x0A && b[6] == 0x1A && b[7] == 0x0A) {
    return 'png';
  }
  if (b.length >= 12 &&
      String.fromCharCodes(b.sublist(0, 4)) == 'RIFF' &&
      String.fromCharCodes(b.sublist(8, 12)) == 'WEBP') {
    return 'webp';
  }
  return null;
}

/// Размеры WEBP из заголовка (VP8 / VP8L / VP8X) или null, если не прочиталось.
({int w, int h})? webpSize(List<int> b) {
  if (detectImageExt(b) != 'webp' || b.length < 30) return null;
  final tag = String.fromCharCodes(b.sublist(12, 16));
  if (tag == 'VP8X') {
    return (w: 1 + (b[24] | b[25] << 8 | b[26] << 16), h: 1 + (b[27] | b[28] << 8 | b[29] << 16));
  }
  if (tag == 'VP8L') {
    if (b[20] != 0x2F) return null;
    return (w: 1 + (b[21] | (b[22] & 0x3F) << 8), h: 1 + ((b[22] >> 6) | b[23] << 2 | (b[24] & 0x0F) << 10));
  }
  if (tag == 'VP8 ') {
    if (b[23] != 0x9D || b[24] != 0x01 || b[25] != 0x2A) return null;
    return (w: (b[26] | b[27] << 8) & 0x3FFF, h: (b[28] | b[29] << 8) & 0x3FFF);
  }
  return null;
}

/// Размеры (ширина, высота) из заголовка PNG/JPEG/WEBP или null, если не удалось.
({int w, int h})? imageSize(List<int> b) {
  if (b.length >= 12 && detectImageExt(b) == 'webp') return webpSize(b);
  if (b.length >= 24 && detectImageExt(b) == 'png') {
    int u32(int i) => (b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3];
    return (w: u32(16), h: u32(20));
  }
  if (b.length >= 4 && detectImageExt(b) == 'jpg') {
    var i = 2;
    while (i + 9 < b.length) {
      if (b[i] != 0xFF) {
        i++;
        continue;
      }
      final m = b[i + 1];
      if (m == 0xFF) {
        i++;
        continue;
      }
      if (m == 0xD8 || m == 0x01 || (m >= 0xD0 && m <= 0xD7)) {
        i += 2;
        continue;
      }
      final len = (b[i + 2] << 8) | b[i + 3];
      if (m >= 0xC0 && m <= 0xCF && m != 0xC4 && m != 0xC8 && m != 0xCC) {
        return (h: (b[i + 5] << 8) | b[i + 6], w: (b[i + 7] << 8) | b[i + 8]);
      }
      if (len < 2) return null;
      i += 2 + len;
    }
  }
  return null;
}

final _tempCoverRe = RegExp(r'^[A-Za-z0-9_-]{1,64}\.new\.(jpg|png|webp)$');

/// Временная обложка редактора: `id.new.ext`.
bool isTempCoverName(String name) => _tempCoverRe.hasMatch(name);

class SteamHit {
  const SteamHit({required this.id, required this.name, this.tinyImage});
  final String id;
  final String name;
  final Uri? tinyImage;
}

/// Разбор ответа storesearch; мусор пропускается.
List<SteamHit> parseStoreSearch(String body) {
  try {
    final j = jsonDecode(body);
    if (j is! Map || j['items'] is! List) return const [];
    final out = <SteamHit>[];
    for (final e in j['items'] as List) {
      if (e is! Map) continue;
      final id = e['id'];
      final name = e['name'];
      if (id is! int || id <= 0 || name is! String || name.trim().isEmpty) continue;
      Uri? tiny;
      final t = e['tiny_image'];
      if (t is String) {
        final u = Uri.tryParse(t);
        if (u != null && isSafeCoverUrl(u)) tiny = u;
      }
      out.add(SteamHit(id: '$id', name: name.trim(), tinyImage: tiny));
      if (out.length >= 10) break;
    }
    return out;
  } catch (_) {
    return const [];
  }
}

/// Сеть обложек за интерфейсом: в тестах подменяется фейком.
abstract class CoverNetwork {
  /// Байты по адресу (не больше [maxBytes]); ошибка — исключение.
  Future<Uint8List> getBytes(Uri url, int maxBytes);
}

class HttpCoverNetwork implements CoverNetwork {
  HttpCoverNetwork({this.timeout = const Duration(seconds: 15), this.totalTimeout = const Duration(seconds: 30)});
  final Duration timeout;

  /// Общий предел на всё скачивание (с перенаправлениями).
  final Duration totalTimeout;

  @override
  Future<Uint8List> getBytes(Uri url, int maxBytes) async {
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..userAgent = 'ProfiliPK';
    try {
      return await _fetch(client, url, maxBytes).timeout(totalTimeout);
    } on TimeoutException {
      throw CoverException('Слишком долго');
    } finally {
      client.close(force: true);
    }
  }

  Future<Uint8List> _fetch(HttpClient client, Uri url, int maxBytes) async {
    {
      var cur = url;
      for (var hop = 0; hop < 6; hop++) {
        if (!isSafeCoverUrl(cur)) throw CoverException('Небезопасный адрес');
        final req = await client.getUrl(cur).timeout(timeout);
        req.followRedirects = false;
        final resp = await req.close().timeout(timeout);
        if (resp.isRedirect) {
          final loc = resp.headers.value(HttpHeaders.locationHeader);
          await resp.drain<void>().timeout(timeout);
          if (loc == null) throw CoverException('Пустое перенаправление');
          cur = cur.resolve(loc);
          continue;
        }
        if (resp.statusCode != 200) {
          await resp.drain<void>().timeout(timeout);
          final code = resp.statusCode;
          if (code == 404 || code == 403 || code == 410) throw CoverNotFound('Сервер ответил $code');
          throw CoverException('Сервер ответил $code');
        }
        if (resp.contentLength > maxBytes) throw CoverException('Файл слишком большой');
        final b = BytesBuilder(copy: false);
        await for (final chunk in resp.timeout(timeout)) {
          b.add(chunk);
          if (b.length > maxBytes) throw CoverException('Файл слишком большой');
        }
        return b.takeBytes();
      }
      throw CoverException('Слишком много перенаправлений');
    }
  }
}

/// Папка covers/: запись и удаление только своих файлов id.jpg|png|webp.
class CoverStore {
  CoverStore(this.dir);
  final Directory dir;

  static final _idRe = RegExp(r'^[A-Za-z0-9_-]{1,64}$');

  /// Файл обложки по имени или null, если имя не годится.
  File? fileOf(String name) {
    if (safeCoverName(name).isEmpty && !isTempCoverName(name)) return null;
    return File('${dir.path}${Platform.pathSeparator}$name');
  }

  bool owns(String profileId, String name) =>
      (safeCoverName(name).isNotEmpty || isTempCoverName(name)) && name.startsWith('$profileId.') && name.indexOf('.') == profileId.length;

  /// Проверяет сигнатуру и размер, пишет атомарно (tmp+rename). Возвращает имя файла.
  Future<String> save(String profileId, Uint8List bytes, {int maxBytes = maxCoverBytes, bool temp = false}) async {
    if (!_idRe.hasMatch(profileId)) throw CoverException('Неверный профиль');
    if (bytes.isEmpty || bytes.length > maxBytes) throw CoverException('Неверный размер картинки');
    final ext = detectImageExt(bytes);
    if (ext == null) throw CoverException('Это не JPEG, PNG или WEBP');
    final name = temp ? '$profileId.new.$ext' : '$profileId.$ext';
    await dir.create(recursive: true);
    final dest = File('${dir.path}${Platform.pathSeparator}$name');
    final tmp = File('${dest.path}.$pid.tmp');
    try {
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(dest.path);
    } catch (_) {
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
      rethrow;
    }
    return name;
  }

  static const heroSuffix = 'hero.jpg';
  static const logoSuffix = 'logo.png';

  File? _art(String profileId, String suffix) =>
      _idRe.hasMatch(profileId) ? File('${dir.path}${Platform.pathSeparator}$profileId.$suffix') : null;

  /// Файл фона `id.hero.jpg` или null, если его нет.
  File? heroFile(String profileId) {
    final f = _art(profileId, heroSuffix);
    return f != null && f.existsSync() ? f : null;
  }

  /// Файл логотипа `id.logo.png` или null, если его нет.
  File? logoFile(String profileId) {
    final f = _art(profileId, logoSuffix);
    return f != null && f.existsSync() ? f : null;
  }

  /// Фон (только JPEG) или логотип (только PNG): проверка сигнатуры и размера, запись атомарно.
  Future<void> saveArt(String profileId, Uint8List bytes, {required bool logo}) async {
    final dest = _art(profileId, logo ? logoSuffix : heroSuffix);
    if (dest == null) throw CoverException('Неверный профиль');
    if (bytes.isEmpty || bytes.length > maxCoverBytes) throw CoverException('Неверный размер картинки');
    if (detectImageExt(bytes) != (logo ? 'png' : 'jpg')) throw CoverException('Неверный тип картинки');
    final size = imageSize(bytes);
    if (size == null || size.w <= 0 || size.h <= 0 || size.w > maxCoverSide || size.h > maxCoverSide) {
      throw CoverException('Неверный размер картинки');
    }
    await dir.create(recursive: true);
    final tmp = File('${dest.path}.$pid.tmp');
    try {
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(dest.path);
    } catch (_) {
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
      rethrow;
    }
  }

  /// Удаляет фон и логотип профиля (только свои файлы).
  Future<void> deleteArt(String profileId) async {
    for (final s in const [heroSuffix, logoSuffix]) {
      final f = _art(profileId, s);
      try {
        if (f != null && await f.exists()) await f.delete();
      } catch (_) {}
    }
  }

  /// Файл своего фона `id.bg.ext` по имени или null, если имя не годится.
  File? bgFileOf(String name) {
    final n = safeBackground(name);
    if (n.isEmpty || n.startsWith('builtin:')) return null;
    return File('${dir.path}${Platform.pathSeparator}$n');
  }

  /// Свой фон: сигнатура JPEG/PNG/WEBP, не больше 10 МБ и 4096 px, запись атомарно.
  /// Старые файлы с другим расширением удаляет [deleteOtherBackgrounds] после сохранения библиотеки. Возвращает имя файла.
  Future<String> saveBackground(String profileId, Uint8List bytes) async {
    if (!_idRe.hasMatch(profileId)) throw CoverException('Неверный профиль');
    if (bytes.isEmpty || bytes.length > maxUserCoverBytes) throw CoverException('Файл больше 10 МБ');
    final ext = detectImageExt(bytes);
    if (ext == null) throw CoverException('Это не JPEG, PNG или WEBP');
    final size = imageSize(bytes);
    if (ext == 'webp' && size == null) throw CoverException('Не удалось прочитать размер WEBP');
    if (size != null && (size.w <= 0 || size.h <= 0 || size.w > maxCoverSide || size.h > maxCoverSide)) {
      throw CoverException('Картинка больше $maxCoverSide×$maxCoverSide пикселей');
    }
    await dir.create(recursive: true);
    final name = '$profileId.bg.$ext';
    final dest = File('${dir.path}${Platform.pathSeparator}$name');
    final tmp = File('${dest.path}.$pid.tmp');
    try {
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(dest.path);
    } catch (_) {
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
      rethrow;
    }
    return name;
  }

  /// Удаляет файлы фона профиля, кроме [keep] (вызывать после сохранения библиотеки).
  Future<void> deleteOtherBackgrounds(String profileId, String keep) async {
    for (final e in const ['jpg', 'png', 'webp']) {
      final n = '$profileId.bg.$e';
      if (n != keep) await deleteBackground(profileId, n);
    }
  }

  /// Удаляет файл фона, только если он принадлежит профилю.
  Future<void> deleteBackground(String profileId, String name) async {
    if (!name.startsWith('$profileId.bg.')) return;
    final f = bgFileOf(name);
    try {
      if (f != null && await f.exists()) await f.delete();
    } catch (_) {}
  }

  /// Временная обложка -> постоянная `id.ext`; файлы профиля с другим расширением удаляются.
  Future<String> commit(String profileId, String tempName) async {
    if (!owns(profileId, tempName) || !isTempCoverName(tempName)) throw CoverException('Неверная обложка');
    final ext = tempName.substring(tempName.lastIndexOf('.') + 1);
    final name = '$profileId.$ext';
    await fileOf(tempName)!.rename(fileOf(name)!.path);
    for (final e in const ['jpg', 'png', 'webp']) {
      if (e == ext) continue;
      final f = fileOf('$profileId.$e');
      try {
        if (f != null && await f.exists()) await f.delete();
      } catch (_) {}
    }
    return name;
  }

  /// При старте: убрать свои недописанные *.tmp и временные *.new.*.
  Future<void> cleanup() async {
    try {
      if (!await dir.exists()) return;
      await for (final e in dir.list()) {
        if (e is! File) continue;
        final n = e.uri.pathSegments.last;
        if (n.endsWith('.tmp') || n.contains('.new.')) {
          try {
            await e.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  /// Удаляет файл, только если он принадлежит профилю.
  Future<void> delete(String profileId, String name) async {
    if (!owns(profileId, name)) return;
    final f = fileOf(name);
    try {
      if (f != null && await f.exists()) await f.delete();
    } catch (_) {}
  }
}

/// Скачивание и поиск обложек.
class CoverService {
  CoverService(this.net);
  final CoverNetwork net;

  Future<List<SteamHit>> search(String name) async {
    final t = name.trim();
    if (t.isEmpty) return const [];
    final bytes = await net.getBytes(searchUrl(t), _maxSearchBytes);
    return parseStoreSearch(utf8.decode(bytes, allowMalformed: true));
  }

  Future<Uint8List?> tiny(Uri url) async {
    if (!isSafeCoverUrl(url)) return null;
    try {
      final b = await net.getBytes(url, _maxTinyBytes);
      return detectImageExt(b) == null ? null : b;
    } catch (_) {
      return null;
    }
  }

  /// Первая подходящая картинка из списка адресов или null.
  Future<Uint8List?> fetchSteamCover(String appid) async {
    for (final u in coverUrls(appid)) {
      try {
        final b = await net.getBytes(u, maxCoverBytes);
        if (detectImageExt(b) != null) return b;
      } catch (_) {}
    }
    return null;
  }
}

/// Итог скачивания фона/логотипа: байты, либо «нет файла», либо сбой сети.
class ArtResult {
  const ArtResult(this.bytes, {this.netError = false});
  final Uint8List? bytes;
  final bool netError;
}

extension ArtFetch on CoverService {
  Future<ArtResult> _firstResult(List<Uri> urls, String ext) async {
    var netError = false;
    for (final u in urls) {
      try {
        final b = await net.getBytes(u, maxCoverBytes);
        if (detectImageExt(b) == ext) return ArtResult(b);
      } on CoverNotFound {
        // нет файла на этом хосте
      } catch (_) {
        netError = true;
      }
    }
    return ArtResult(null, netError: netError);
  }

  Future<ArtResult> fetchSteamHeroResult(String appid) => _firstResult(heroUrls(appid), 'jpg');

  Future<ArtResult> fetchSteamLogoResult(String appid) => _firstResult(logoUrls(appid), 'png');

  /// library_hero.jpg или null.
  Future<Uint8List?> fetchSteamHero(String appid) async => (await fetchSteamHeroResult(appid)).bytes;

  /// logo.png или null.
  Future<Uint8List?> fetchSteamLogo(String appid) async => (await fetchSteamLogoResult(appid)).bytes;
}

String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9а-яё]'), '');

/// Подходящий результат поиска Steam для названия игры: точное совпадение, иначе близкое
/// (одно название внутри другого и длины отличаются не сильно). Нет такого — null.
SteamHit? bestSteamMatch(String name, List<SteamHit> hits) {
  final n = _norm(name);
  if (n.isEmpty) return null;
  for (final h in hits) {
    if (_norm(h.name) == n) return h;
  }
  for (final h in hits) {
    final m = _norm(h.name);
    if (m.isEmpty) continue;
    final shortLen = m.length < n.length ? m.length : n.length;
    final longLen = m.length < n.length ? n.length : m.length;
    if ((m.contains(n) || n.contains(m)) && shortLen * 10 >= longLen * 6) return h;
  }
  return null;
}
