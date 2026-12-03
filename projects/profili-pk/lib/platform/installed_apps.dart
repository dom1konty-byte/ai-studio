import 'package:path/path.dart' as p;

import '../actions/close_apps_action.dart';
import '../models/action_config.dart';
import '../models/group.dart' show actionOrder;
import 'apis.dart';
import 'proc_match.dart';
import 'safe_paths.dart';

// Установленные программы: чистая фильтрация и сортировка (без обращения к Windows).

class InstalledApp {
  const InstalledApp({required this.name, this.path = '', this.aumid = ''});
  final String name;

  /// Полный путь к exe (у приложений Store пусто).
  final String path;

  /// Код приложения Microsoft Store («Пакет!Приложение»); у обычных программ пусто.
  final String aumid;

  bool get isStore => aumid.isNotEmpty;
}

/// Установленные программы (только чтение, без прав администратора).
abstract class InstalledAppsApi {
  /// Уже отфильтрованный список; тяжёлая работа — в фоне.
  Future<List<InstalledApp>> scan();
}

/// Строка списка выбора: [running] = запущена сейчас.
class PickApp {
  const PickApp({required this.name, this.path = '', this.aumid = '', this.running = false});
  final String name;
  final String path;
  final String aumid;
  final bool running;

  bool get isStore => aumid.isNotEmpty;

  /// Ключ для выбора и дублей.
  String get key => isStore ? 'store:${aumid.toLowerCase()}' : normPath(path);
}

final _badExe = RegExp(r'^(unins|uninstall|setup_uninstall)', caseSensitive: false);
final _badName = RegExp(
    r'(удалить|удаление|uninstall|деинсталл|справка|справочн|руководство|\bhelp\b|\breadme\b|\bmanual\b|документация)',
    caseSensitive: false);

/// Служебные приложения Windows в «Все приложения» (не для запуска из профиля).
final _systemAumid = RegExp(r'^(windows\.|microsoft\.windows\.|microsoft\.aad|microsoft\.lockapp|microsoft\.xboxgamecallableui|microsoft\.creddialoghost|microsoft\.accountscontrol|microsoft\.ecapp|microsoft\.win32webviewhost|microsoft\.microsoftedgedevtoolsclient)', caseSensitive: false);

String _exeBase(String path) => p.windows.basenameWithoutExtension(p.windows.basename(path.trim()));

/// Подходит ли программа для списка закрытия (путь + имя).
bool isCandidate(String name, String path, {Map<String, String>? env}) {
  if (relaunchPathError(path, env: env) != null) return false;
  final base = _exeBase(path);
  if (_badExe.hasMatch(base) || base.toLowerCase() == 'help') return false;
  if (_badName.hasMatch(name)) return false;
  if (isProtectedProc(ProcInfo(pid: -1, name: p.windows.basename(path), path: path), env: env)) return false;
  return true;
}

/// Отсеивает лишнее, убирает дубли по пути (первый побеждает — ярлык раньше реестра), сортирует по имени.
List<InstalledApp> filterInstalled(Iterable<InstalledApp> raw, {Map<String, String>? env}) {
  final seen = <String>{};
  final res = <InstalledApp>[];
  for (final a in raw) {
    if (a.isStore) {
      final n = a.name.trim();
      if (n.isEmpty || !aumidPattern.hasMatch(a.aumid) || _badName.hasMatch(n) || _systemAumid.hasMatch(a.aumid)) continue;
      if (seen.add('store:${a.aumid.toLowerCase()}')) res.add(InstalledApp(name: n, aumid: a.aumid));
      continue;
    }
    final name = a.name.trim().isEmpty ? _exeBase(a.path) : a.name.trim();
    if (!isCandidate(name, a.path, env: env)) continue;
    if (!seen.add(normPath(a.path))) continue;
    res.add(InstalledApp(name: name, path: a.path));
  }
  res.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return res;
}

/// Раскрывает %ПЕРЕМЕННЫЕ% из [env] (без учёта регистра). Неизвестные остаются как есть.
String expandEnvVars(String s, Map<String, String> env) {
  if (!s.contains('%')) return s;
  final low = {for (final e in env.entries) e.key.toLowerCase(): e.value};
  return s.replaceAllMapped(RegExp(r'%([^%\\/:*?"<>|]+)%'), (m) => low[m[1]!.toLowerCase()] ?? m[0]!);
}

/// exe из записи реестра Uninstall. [listExes] — имена .exe в папке (для InstallLocation).
String? exeFromUninstall({
  String? displayIcon,
  String? installLocation,
  List<String> Function(String)? listExes,
  Map<String, String> env = const {},
}) {
  var icon = expandEnvVars((displayIcon ?? '').trim(), env);
  if (icon.startsWith('"')) {
    final end = icon.indexOf('"', 1);
    if (end > 0) icon = icon.substring(1, end);
  } else {
    icon = icon.replaceFirst(RegExp(r',\s*-?\d+$'), '');
  }
  if (icon.toLowerCase().endsWith('.exe') && !_badExe.hasMatch(_exeBase(icon))) return icon;
  final dir = expandEnvVars((installLocation ?? '').trim().replaceAll('"', ''), env);
  if (dir.isEmpty || listExes == null) return null;
  final exes = [for (final e in listExes(dir)) if (!_badExe.hasMatch(_exeBase(e))) e];
  if (exes.length != 1) return null;
  return p.windows.join(dir, exes.first);
}

/// Лаунчеры игр: в общий список закрытия их добавлять нельзя (нужны для запуска игр).
const _launcherExes = {
  'steam.exe',
  'epicgameslauncher.exe',
  'battle.net.exe',
  'battle.net launcher.exe',
  'eadesktop.exe',
  'origin.exe',
  'ubisoftconnect.exe',
  'upc.exe',
  'galaxyclient.exe',
  'gog galaxy.exe',
};

bool isLauncherPath(String path) => _launcherExes.contains(baseName(path));

/// Склеивает установленные и запущенные (по пути), применяет поиск; запущенные сверху, дальше по алфавиту.
List<PickApp> arrangePick({
  required Iterable<InstalledApp> installed,
  required Iterable<ProcInfo> running,
  String query = '',
}) {
  final map = <String, PickApp>{};
  for (final a in installed) {
    final pa = PickApp(name: a.name, path: a.path, aumid: a.aumid);
    map[pa.key] = pa;
  }
  for (final r in running) {
    if (r.path.isEmpty) continue;
    final k = normPath(r.path);
    final known = map[k];
    map[k] = PickApp(name: known?.name ?? _exeBase(r.path), path: known?.path ?? r.path, running: true);
  }
  return searchPick(map.values.toList(), query);
}

List<PickApp> searchPick(List<PickApp> all, String query) {
  final q = query.trim().toLowerCase();
  final res = [
    for (final a in all)
      if (q.isEmpty || a.name.toLowerCase().contains(q) || (!a.isStore && baseName(a.path).contains(q))) a,
  ];
  res.sort((a, b) {
    if (a.running != b.running) return a.running ? -1 : 1;
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return res;
}


final _knownPrefix = RegExp(r'^\{([0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12})\}\\(.+)$');

/// Строка «Все приложения» (AppsFolder) -> приложение Store или exe; остальное (null) отбрасывается.
/// [parsing] — относительное имя разбора: «Пакет!Приложение» у Store, полный путь или
/// «{GUID папки}\Каталог\app.exe» у обычных программ; GUID разворачивает [resolveKnown] (null = не знаю).
InstalledApp? parseAppsFolderEntry(String name, String parsing, {String? Function(String guid)? resolveKnown}) {
  var t = parsing.trim();
  const prefix = 'shell:appsfolder\\';
  if (t.toLowerCase().startsWith(prefix)) t = t.substring(prefix.length);
  final n = name.trim();
  if (n.isEmpty || t.isEmpty) return null;
  if (aumidPattern.hasMatch(t)) return InstalledApp(name: n, aumid: t);
  final km = _knownPrefix.firstMatch(t);
  if (km != null) {
    final dir = resolveKnown?.call(km[1]!.toLowerCase());
    if (dir == null || dir.isEmpty || !p.windows.isAbsolute(dir)) return null;
    final rest = km[2]!;
    if (rest.split(RegExp(r'[\\/]')).any((s) => s == '..' || s.isEmpty)) return null;
    t = p.windows.join(dir, rest);
  }
  if (!t.contains('!') && p.windows.isAbsolute(t) && t.toLowerCase().endsWith('.exe')) {
    return InstalledApp(name: n, path: t);
  }
  return null;
}

/// Подбор программы по имени для шаблона «Работа»: сначала точное совпадение, потом «начинается с», потом «содержит».
/// [exclude] — слова, которых в имени быть не должно (например «Code» у «Claude»).
InstalledApp? findByName(Iterable<InstalledApp> apps, String query, {Iterable<String> exclude = const []}) {
  final q = query.toLowerCase();
  final ex = [for (final e in exclude) e.toLowerCase()];
  final list = [
    for (final a in apps)
      if (!ex.any(a.name.toLowerCase().contains)) a,
  ];
  for (final test in <bool Function(String)>[(n) => n == q, (n) => n.startsWith(q), (n) => n.contains(q)]) {
    final hit = list.where((a) => test(a.name.toLowerCase())).toList()
      ..sort((a, b) {
        if (a.isStore != b.isStore) return a.isStore ? 1 : -1; // обычная программа надёжнее
        return a.name.length.compareTo(b.name.length);
      });
    if (hit.isNotEmpty) return hit.first;
  }
  return null;
}

OpenEntry openEntryOf(InstalledApp a) => a.isStore
    ? OpenEntry(name: a.name, kind: OpenKind.store, target: a.aumid)
    : OpenEntry(name: a.name, kind: OpenKind.exe, target: a.path);

/// Записи «Работы»: Chrome, Claude, ChatGPT, TradingView по установленным; нет программы — сайт (Chrome — пропуск).
List<OpenEntry> workOpenEntries(Iterable<InstalledApp> apps) {
  final res = <OpenEntry>[];
  final chrome = findByName(apps, 'Google Chrome') ??
      apps.where((a) => !a.isStore && baseName(a.path) == 'chrome.exe').firstOrNull;
  if (chrome != null) res.add(openEntryOf(chrome));
  final sites = [
    ('Claude', 'https://claude.ai/', 'Claude'),
    ('ChatGPT', 'https://chatgpt.com/', 'ChatGPT'),
    ('TradingView', 'https://www.tradingview.com/', 'TradingView'),
  ];
  for (final (q, url, title) in sites) {
    final a = findByName(apps, q);
    res.add(a != null ? openEntryOf(a) : OpenEntry(name: title, kind: OpenKind.url, target: url));
  }
  return res;
}

/// Запись Discord для «Открыть программы» по найденным приложениям (ярлык «Discord» в меню Пуск).
/// Ярлык Discord ведёт на Update.exe: запуск «Update.exe --processStart Discord.exe», процесс — Discord.exe.
/// Нет Discord (или это PTB/Canary) — null.
OpenEntry? discordOpenEntry(Iterable<InstalledApp> apps) {
  final hits = [for (final a in apps) if (a.name.trim().toLowerCase() == 'discord') a]
    ..sort((a, b) => a.isStore == b.isStore ? 0 : (a.isStore ? 1 : -1));
  final a = hits.firstOrNull;
  if (a == null) return null;
  if (a.isStore) return openEntryOf(a);
  final base = baseName(a.path);
  if (base == 'update.exe') {
    return OpenEntry(
        name: 'Discord', kind: OpenKind.exe, target: a.path, args: '--processStart Discord.exe', match: 'Discord.exe');
  }
  if (base == 'discord.exe') {
    return OpenEntry(name: 'Discord', kind: OpenKind.exe, target: a.path, match: 'Discord.exe');
  }
  return null;
}

bool _isDiscordEntry(OpenEntry e) =>
    e.name.trim().toLowerCase() == 'discord' || e.match.toLowerCase() == 'discord.exe' || baseName(e.target) == 'discord.exe';

/// «Открыть программы» с Discord: уже есть в списке — без изменений, иначе добавляем в конец.
OpenAppsConfig openAppsWithDiscord(OpenAppsConfig? cur, OpenEntry discord) {
  final c = cur ?? const OpenAppsConfig();
  if (c.apps.any(_isDiscordEntry)) return c;
  return OpenAppsConfig(apps: [...c.apps, discord], closeAfter: c.closeAfter);
}

/// Действия профиля с Discord в «Открыть программы» (нет действия — создаём на своём месте по порядку).
List<ActionConfig> actionsWithDiscord(List<ActionConfig> actions, OpenEntry discord) {
  final cur = actions.whereType<OpenAppsConfig>().firstOrNull;
  final next = openAppsWithDiscord(cur, discord);
  if (cur != null) {
    if (identical(next, cur)) return actions;
    return [for (final a in actions) a is OpenAppsConfig ? next : a];
  }
  final res = [...actions, next];
  res.sort((a, b) => actionOrder.indexOf(a.type).compareTo(actionOrder.indexOf(b.type)));
  return res;
}
