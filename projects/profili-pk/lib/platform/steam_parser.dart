import 'package:path/path.dart' as p;

// Разбор текстового VDF/ACF Steam. Чистый Dart.

/// Простейший парсер: "ключ" "значение" и вложенные { }. Возвращает дерево Map.
Map<String, dynamic> parseVdf(String text) {
  final tokens = <String>[];
  var i = 0;
  while (i < text.length) {
    final c = text[i];
    if (c == '"') {
      final buf = StringBuffer();
      i++;
      while (i < text.length && text[i] != '"') {
        if (text[i] == r'\' && i + 1 < text.length) {
          i++;
          final n = text[i];
          buf.write(n == 'n' ? '\n' : n == 't' ? '\t' : n);
        } else {
          buf.write(text[i]);
        }
        i++;
      }
      i++;
      tokens.add('s$buf');
    } else if (c == '{' || c == '}') {
      tokens.add(c);
      i++;
    } else if (c == '/' && i + 1 < text.length && text[i + 1] == '/') {
      while (i < text.length && text[i] != '\n') {
        i++;
      }
    } else {
      i++;
    }
  }
  var pos = 0;
  Map<String, dynamic> block() {
    final m = <String, dynamic>{};
    while (pos < tokens.length) {
      final t = tokens[pos];
      if (t == '}') {
        pos++;
        return m;
      }
      if (!t.startsWith('s')) {
        pos++;
        continue;
      }
      final key = t.substring(1);
      pos++;
      if (pos >= tokens.length) break;
      final v = tokens[pos];
      if (v == '{') {
        pos++;
        m[key] = block();
      } else if (v.startsWith('s')) {
        m[key] = v.substring(1);
        pos++;
      }
    }
    return m;
  }

  return block();
}

/// Пути библиотек из libraryfolders.vdf (старый и новый формат).
List<String> parseLibraryFolders(String text) {
  final root = parseVdf(text);
  final lf = root['libraryfolders'] ?? root['LibraryFolders'];
  final res = <String>[];
  if (lf is! Map<String, dynamic>) return res;
  for (final e in lf.entries) {
    if (int.tryParse(e.key) == null) continue;
    final v = e.value;
    if (v is String) {
      res.add(v);
    } else if (v is Map<String, dynamic> && v['path'] is String) {
      res.add(v['path'] as String);
    }
  }
  return res;
}

/// installdir из appmanifest_ID.acf.
String? parseInstallDir(String text) {
  final state = parseVdf(text)['AppState'];
  if (state is Map<String, dynamic> && state['installdir'] is String) return state['installdir'] as String;
  return null;
}

/// Путь из реестра/vdf: абсолютный локальный, без «..» и без UNC (\\сервер\папка).
bool isSafeSteamPath(String path) =>
    path.isNotEmpty &&
    !path.contains('..') &&
    !path.startsWith(r'\\') &&
    !path.startsWith('//') &&
    p.windows.isAbsolute(path);

bool isSafeSteamId(String id) => RegExp(r'^\d{1,12}$').hasMatch(id);

/// Имя папки из недоверенного источника: без разделителей и «..».
bool isSafeDirName(String name) =>
    name.isNotEmpty &&
    name != '.' &&
    name != '..' &&
    !name.contains(RegExp(r'[\\/:*?"<>|]')) &&
    !name.contains('..');

/// Папка игры: ищем appmanifest в библиотеках (по appid). [readFile] возвращает текст или null,
/// [dirExists] проверяет папку. Все пути из реестра/файлов недоверенные.
String? findSteamGameFolder({
  required String appId,
  required String steamPath,
  required String? Function(String path) readFile,
  required bool Function(String path) dirExists,
}) {
  if (!isSafeSteamId(appId)) return null;
  if (!isSafeSteamPath(steamPath)) return null;
  final libs = <String>[steamPath];
  final vdf = readFile(p.windows.join(steamPath, 'steamapps', 'libraryfolders.vdf'));
  if (vdf != null) libs.addAll(parseLibraryFolders(vdf));
  for (final lib in libs) {
    if (!isSafeSteamPath(lib)) continue;
    final acf = readFile(p.windows.join(lib, 'steamapps', 'appmanifest_$appId.acf'));
    if (acf == null) continue;
    final dir = parseInstallDir(acf);
    if (dir == null || !isSafeDirName(dir)) continue;
    final full = p.windows.join(lib, 'steamapps', 'common', dir);
    if (dirExists(full)) return full;
  }
  return null;
}
