import 'package:path/path.dart' as p;

import '../actions/close_apps_action.dart';
import 'apis.dart';
import 'proc_match.dart';
import 'safe_paths.dart';

// Установленные программы: чистая фильтрация и сортировка (без обращения к Windows).

class InstalledApp {
  const InstalledApp({required this.name, required this.path});
  final String name;

  /// Полный путь к exe.
  final String path;
}

/// Установленные программы (только чтение, без прав администратора).
abstract class InstalledAppsApi {
  /// Уже отфильтрованный список; тяжёлая работа — в фоне.
  Future<List<InstalledApp>> scan();
}

/// Строка списка выбора: [running] = запущена сейчас.
class PickApp {
  const PickApp({required this.name, required this.path, this.running = false});
  final String name;
  final String path;
  final bool running;
}

final _badExe = RegExp(r'^(unins|uninstall|setup_uninstall)', caseSensitive: false);
final _badName = RegExp(
    r'(удалить|удаление|uninstall|деинсталл|справка|справочн|руководство|\bhelp\b|\breadme\b|\bmanual\b|документация)',
    caseSensitive: false);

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
    map[normPath(a.path)] = PickApp(name: a.name, path: a.path);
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
      if (q.isEmpty || a.name.toLowerCase().contains(q) || baseName(a.path).contains(q)) a,
  ];
  res.sort((a, b) {
    if (a.running != b.running) return a.running ? -1 : 1;
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return res;
}
