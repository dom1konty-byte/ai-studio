import 'dart:io' as io;

import 'package:path/path.dart' as p;

// Проверки путей из недоверенных мест: профиль, журнал, .url.

/// Интерпретаторы и «живые» утилиты: запускать их из профиля нельзя.
const blockedInterpreters = {
  'cmd', 'powershell', 'pwsh', 'wscript', 'cscript', 'mshta', 'rundll32', 'regsvr32', 'conhost', 'bash', 'wsl',
};

/// Имя файла без хвостовых пробелов и точек (Windows их отбрасывает: «cmd.exe.», «cmd.exe »).
String _cleanBase(String path) => p.windows.basename(path).trimRight().replaceAll(RegExp(r'[ .]+$'), '');

String _cleanExt(String path) => p.windows.extension(_cleanBase(path)).toLowerCase();

bool isInterpreter(String path) {
  final b = _cleanBase(path);
  return blockedInterpreters.contains(p.windows.basenameWithoutExtension(b).toLowerCase());
}

bool _isUnc(String path) => path.startsWith(r'\\') || path.startsWith('//');

bool _hasDotDot(String path) => path.split(RegExp(r'[\\/]')).contains('..');

/// Папка Windows (%SystemRoot%); [env] подменяют тесты.
bool inSystemRoot(String path, {Map<String, String>? env}) {
  final root = (env ?? io.Platform.environment)['SystemRoot'];
  if (root == null || root.isEmpty) return false;
  final r = p.windows.normalize(root).toLowerCase();
  return p.windows.normalize(path).toLowerCase().startsWith('$r\\');
}

/// Что запускать из профиля (exe/ярлык/.url): текст ошибки или null.
String? launchPathError(String path) {
  if (path.isEmpty) return 'Не задано, что запускать';
  if (_isUnc(path)) return 'Сетевые пути (\\\\сервер) не разрешены';
  if (!p.windows.isAbsolute(path)) return 'Нужен полный путь к файлу';
  if (_hasDotDot(path)) return 'В пути нельзя использовать «..»';
  final ext = _cleanExt(path);
  if (!const {'.exe', '.lnk', '.url'}.contains(ext)) return 'Можно запускать только .exe, .lnk и .url';
  if (isInterpreter(path)) return 'Эту программу запускать из профиля нельзя';
  return null;
}

/// Что перезапускать при откате «закрытых программ»: только обычный .exe.
String? relaunchPathError(String path, {Map<String, String>? env}) {
  if (path.isEmpty) return 'пустой путь';
  if (_isUnc(path)) return 'сетевой путь';
  if (!p.windows.isAbsolute(path)) return 'путь не полный';
  if (_hasDotDot(path)) return 'в пути «..»';
  if (_cleanExt(path) != '.exe') return 'не .exe';
  if (isInterpreter(path)) return 'запрещённая программа';
  if (inSystemRoot(path, env: env)) return 'системная папка Windows';
  return null;
}

final steamUrlPattern = RegExp(r'^steam://rungameid/\d{1,12}$');
final epicUrlPattern =
    RegExp(r'^com\.epicgames\.launcher://apps/(?!.*\.\.)[A-Za-z0-9%:._-]{1,200}(\?action=launch(&silent=true)?)?$');

/// Содержимое .url: разрешены только адреса Steam и Epic. Текст ошибки или null.
String? urlShortcutError(String? text) {
  if (text == null) return 'Не удалось прочитать файл .url';
  final m = RegExp(r'^\s*URL\s*=\s*(.+?)\s*$', multiLine: true, caseSensitive: false).firstMatch(text);
  final url = m?.group(1);
  if (url == null) return 'В файле .url нет адреса';
  if (steamUrlPattern.hasMatch(url) || epicUrlPattern.hasMatch(url)) return null;
  return 'Ярлык .url разрешён только для Steam и Epic';
}
