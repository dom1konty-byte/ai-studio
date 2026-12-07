import 'dart:convert';

import 'package:path/path.dart' as p;

import 'steam_parser.dart';

// Автопоиск установленных игр Steam и Epic. Чистый Dart: файлы читаются через переданные функции.
// Всё, что прочитано из файлов лаунчеров, недоверенное и проверяется.

enum GameSource { steam, epic }

class FoundGame {
  const FoundGame({
    required this.source,
    required this.id,
    required this.name,
    required this.folder,
    this.epicTarget = '',
    this.exe = '',
  });

  final GameSource source;

  /// Steam: appid. Epic: AppName.
  final String id;
  final String name;

  /// Папка установки игры (существует). Пусто — папка слишком общая (корень диска), следим только за [exe].
  final String folder;

  /// Epic: полный путь к exe игры, если папку отслеживать нельзя; иначе пусто.
  final String exe;

  /// Epic: готовая часть ссылки `ns%3Aitem%3Aapp`; Steam — пусто.
  final String epicTarget;

  /// Что кладётся в LaunchConfig.target.
  String get target => source == GameSource.steam ? id : epicTarget;

  /// Ключ для сравнения «уже добавлена».
  String get key => '${source.name}:$target';
}

/// Служебные записи Steam, которые не игры.
bool isSteamServiceApp(String appId, String name) {
  if (appId == '228980') return true; // Steamworks Common Redistributables
  final n = name.toLowerCase();
  return n.contains('proton') ||
      n.contains('steamworks common redistributables') ||
      n.contains('steam linux runtime') ||
      n.contains('steamvr') ||
      n.contains('soundtrack') ||
      n.contains('dedicated server');
}

/// Имя из недоверенного файла: без управляющих символов, до 80 знаков.
String cleanGameName(String s) {
  final t = s.replaceAll(RegExp(r'[\u0000-\u001F\u007F]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  return t.length > 80 ? t.substring(0, 80).trim() : t;
}

/// appmanifest_*.acf -> игра или null. [libPath] — папка библиотеки Steam.
FoundGame? parseSteamManifest(String acf, {required String libPath, required bool Function(String) dirExists}) {
  final state = parseVdf(acf)['AppState'];
  if (state is! Map<String, dynamic>) return null;
  final appId = state['appid'];
  final installDir = state['installdir'];
  final nameRaw = state['name'];
  if (appId is! String || !isSafeSteamId(appId)) return null;
  if (installDir is! String || !isSafeDirName(installDir)) return null;
  final name = cleanGameName(nameRaw is String ? nameRaw : '');
  if (name.isEmpty || isSteamServiceApp(appId, name)) return null;
  // StateFlags: бит 4 = установлена полностью.
  final flags = int.tryParse('${state['StateFlags']}') ?? 0;
  if (flags & 4 == 0) return null;
  if (!isSafeSteamPath(libPath)) return null;
  final folder = p.windows.join(libPath, 'steamapps', 'common', installDir);
  if (!dirExists(folder)) return null;
  return FoundGame(source: GameSource.steam, id: appId, name: name, folder: folder);
}

/// Все установленные игры Steam. [listDir] даёт имена файлов папки (пусто, если папки нет).
List<FoundGame> scanSteamGames({
  required String steamPath,
  required String? Function(String path) readFile,
  required List<String> Function(String dir) listDir,
  required bool Function(String path) dirExists,
}) {
  if (!isSafeSteamPath(steamPath)) return const [];
  final libs = <String>[steamPath];
  final vdf = readFile(p.windows.join(steamPath, 'steamapps', 'libraryfolders.vdf'));
  if (vdf != null) libs.addAll(parseLibraryFolders(vdf));
  final seenLibs = <String>{};
  final seenIds = <String>{};
  final res = <FoundGame>[];
  for (final lib in libs) {
    if (!isSafeSteamPath(lib) || !seenLibs.add(p.windows.normalize(lib).toLowerCase())) continue;
    final apps = p.windows.join(lib, 'steamapps');
    for (final f in listDir(apps)) {
      if (!RegExp(r'^appmanifest_\d{1,12}\.acf$').hasMatch(f)) continue;
      final text = readFile(p.windows.join(apps, f));
      if (text == null) continue;
      final g = parseSteamManifest(text, libPath: lib, dirExists: dirExists);
      if (g != null && seenIds.add(g.id)) res.add(g);
    }
  }
  res.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return res;
}

final _epicPart = RegExp(r'^[A-Za-z0-9_.-]{1,64}$');

bool _safePart(String s) => _epicPart.hasMatch(s) && !s.contains('..');

/// `ns%3Aitem%3Aapp` для ссылки com.epicgames.launcher://apps/... или null, если части небезопасны.
String? epicLaunchTarget(String namespace, String itemId, String appName) =>
    _safePart(namespace) && _safePart(itemId) && _safePart(appName) ? '$namespace%3A$itemId%3A$appName' : null;

/// Строка вида `ns%3Aitem%3Aapp` с безопасными частями.
bool isSafeEpicTarget(String t) {
  final parts = t.split('%3A');
  return parts.length == 3 && parts.every(_safePart);
}

/// Полная ссылка запуска Epic (или null).
String? epicLaunchUrl(String namespace, String itemId, String appName) {
  final t = epicLaunchTarget(namespace, itemId, appName);
  return t == null ? null : 'com.epicgames.launcher://apps/$t?action=launch&silent=true';
}

/// Относительный путь из манифеста: без диска, «..» и начального разделителя.
bool _safeRelative(String path) =>
    path.isNotEmpty &&
    !p.windows.isAbsolute(path) &&
    !path.startsWith('/') &&
    !path.startsWith(r'\') &&
    !path.contains(':') &&
    !path.split(RegExp(r'[\\/]')).contains('..') &&
    !path.contains('..');

/// Минимум два сегмента после диска (C:\Games\X).
bool _deepEnough(String path) {
  final parts = p.windows.split(p.windows.normalize(path)).where((e) => e.isNotEmpty).toList();
  return parts.length >= 3; // диск + 2 папки
}

/// Файл .item Epic -> игра или null (неполная установка, мусор, чужие пути).
FoundGame? parseEpicItem(String json, {required bool Function(String) fileExists, required bool Function(String) dirExists}) {
  try {
    final j = jsonDecode(json);
    if (j is! Map) return null;
    String s(String k) => j[k] is String ? (j[k] as String) : '';
    if (j['bIsIncompleteInstall'] == true) return null;
    final name = cleanGameName(s('DisplayName'));
    final install = s('InstallLocation').replaceAll('/', r'\');
    final exe = s('LaunchExecutable').replaceAll('/', r'\');
    final app = s('AppName');
    final target = epicLaunchTarget(s('CatalogNamespace'), s('CatalogItemId'), app);
    if (name.isEmpty || target == null) return null;
    if (!isSafeSteamPath(install) || !dirExists(install)) return null;
    // Без исполняемого файла это не игра (DLC, дополнения).
    if (!_safeRelative(exe) || !exe.toLowerCase().endsWith('.exe')) return null;
    final full = p.windows.join(install, exe);
    if (!fileExists(full)) return null;
    // Корень диска или папка первого уровня (C:\, C:\Games): по папке следить нельзя, поймаем чужие программы.
    if (!_deepEnough(install)) {
      return FoundGame(source: GameSource.epic, id: app, name: name, folder: '', epicTarget: target, exe: full);
    }
    return FoundGame(source: GameSource.epic, id: app, name: name, folder: install, epicTarget: target);
  } catch (_) {
    return null;
  }
}

/// Игры Epic из папки Manifests. [programData] — значение %ProgramData% (проверяется).
List<FoundGame> scanEpicGames({
  required String programData,
  required String? Function(String path) readFile,
  required List<String> Function(String dir) listDir,
  required bool Function(String path) fileExists,
  required bool Function(String path) dirExists,
}) {
  if (!isSafeSteamPath(programData) || !dirExists(programData)) return const [];
  final dir = p.windows.join(programData, 'Epic', 'EpicGamesLauncher', 'Data', 'Manifests');
  final seen = <String>{};
  final res = <FoundGame>[];
  for (final f in listDir(dir)) {
    if (!f.toLowerCase().endsWith('.item') || f.contains(RegExp(r'[\\/]'))) continue;
    final text = readFile(p.windows.join(dir, f));
    if (text == null) continue;
    final g = parseEpicItem(text, fileExists: fileExists, dirExists: dirExists);
    if (g != null && seen.add(g.key)) res.add(g);
  }
  res.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return res;
}
