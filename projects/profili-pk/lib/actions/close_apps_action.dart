import 'dart:io' as io;

import 'package:path/path.dart' as p;

import '../models/action_config.dart';
import '../platform/apis.dart';
import '../platform/proc_match.dart';
import '../platform/safe_paths.dart';
import 'action.dart';

// Имена без «.exe», в нижнем регистре.
const _protectedNames = {
  'system', 'smss', 'csrss', 'wininit', 'winlogon', 'services', 'lsass', 'lsm', 'svchost', 'dwm', 'explorer',
  'fontdrvhost', 'sihost', 'taskhostw', 'registry', 'memcompression', 'audiodg', 'profili_pk', 'spoolsv',
  'searchindexer', 'ctfmon', 'runtimebroker', 'shellexperiencehost', 'startmenuexperiencehost', 'searchhost',
  'securityhealthservice', 'msmpeng',
};

/// Защищённый процесс: его не закрываем и не завершаем. [env] подменяют тесты.
bool isProtectedProc(ProcInfo p, {Map<String, String>? env, int? ownPid, bool allowWindowsApps = false}) {
  if (p.pid == (ownPid ?? io.pid)) return true;
  var n = p.name.toLowerCase();
  if (n.endsWith('.exe')) n = n.substring(0, n.length - 4);
  if (_protectedNames.contains(n)) return true;
  if (p.path.isEmpty) return false;
  final e = env ?? io.Platform.environment;
  final path = normPath(p.path);
  if (inSystemRoot(p.path, env: e)) return true;
  for (final k in const ['ProgramFiles', 'ProgramFiles(x86)', 'ProgramW6432']) {
    final v = e[k];
    if (v != null && v.isNotEmpty && path.startsWith('${normPath(v)}\\windows defender\\')) return true;
  }
  final pd = e['ProgramData'];
  if (pd != null && pd.isNotEmpty && path.startsWith('${normPath(pd)}\\microsoft\\windows defender\\')) return true;
  if (!allowWindowsApps && path.contains('\\windowsapps\\')) return true;
  return false;
}

/// Список профиля + общий список без дублей (по пути, у профиля приоритет).
/// Запись только с именем exe не берётся, если есть запись с полным путём к тому же имени.
List<AppEntry> mergeCloseApps(List<AppEntry> own, List<AppEntry> shared) {
  bool bare(AppEntry a) => p.windows.dirname(a.exe) == '.';
  final all = [...own, ...shared];
  final fullNames = {for (final a in all) if (!bare(a)) baseName(a.exe)};
  final seen = <String>{};
  return [
    for (final a in all)
      if (!(bare(a) && fullNames.contains(baseName(a.exe))) && seen.add(bare(a) ? baseName(a.exe) : normPath(a.exe))) a,
  ];
}

class CloseAppsAction implements ProfileAction {
  CloseAppsAction(this.cfg, this.proc, this.shell, this.sleep);
  final CloseAppsConfig cfg;
  final ProcessApi proc;
  final ShellApi shell;
  final Sleeper sleep;

  /// 20 проверок по 0,5 с = ждём до 10 с.
  static const waitSteps = 20;
  static const waitStep = Duration(milliseconds: 500);

  @override
  Future<Snapshot> capture() async {
    final running = await proc.list();
    final res = <Map<String, dynamic>>[];
    final protectedNames = <String>[];
    for (final app in cfg.apps) {
      for (final pr in running) {
        if (!procMatchesExe(pr, app.exe)) continue;
        if (isProtectedProc(pr)) {
          if (!protectedNames.contains(pr.name)) protectedNames.add(pr.name);
          continue;
        }
        if (res.any((r) => r['pid'] == pr.pid)) continue;
        // Аргументы в журнал не пишем: при откате берём их из профиля.
        res.add({
          'pid': pr.pid,
          'name': pr.name,
          'path': pr.path,
          'exe': pr.path.isNotEmpty ? pr.path : app.exe,
          'force': app.force,
        });
      }
    }
    return {'apps': res, if (protectedNames.isNotEmpty) 'protected': protectedNames};
  }

  List<Map<String, dynamic>> _apps(Snapshot s) =>
      ((s['apps'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

  @override
  Future<void> apply(Snapshot before) async {
    final apps = _apps(before);
    proc.requestClose([for (final a in apps) a['pid'] as int]);
    final errors = <String>[
      for (final n in ((before['protected'] as List?) ?? const [])) '$n: защищённый процесс — не закрываем',
    ];
    var alive = await _alive(apps);
    for (var i = 0; i < waitSteps && alive.isNotEmpty; i++) {
      await sleep(waitStep);
      alive = await _alive(apps);
    }
    final notClosed = <String>{};
    for (final a in alive) {
      final name = '${a['name']}';
      if (a['force'] == true) {
        final err = await _forceKill(a);
        if (err != null) errors.add('$name: $err');
      } else if (notClosed.add(name.toLowerCase())) {
        errors.add('$name не закрылась (живёт в трее) — включи «принудительно» или закрой сам');
      }
    }
    if (errors.isNotEmpty) throw StateError(errors.join('; '));
  }

  /// Завершение только после повторной проверки: тот же pid, тот же путь, не защищённый.
  Future<String?> _forceKill(Map<String, dynamic> a) async {
    final saved = (a['path'] as String?) ?? '';
    if (saved.isEmpty) return 'нет доступа к пути процесса, принудительно не завершаю';
    final now = (await proc.list()).where((r) => r.pid == a['pid']).firstOrNull;
    if (now == null) return null; // уже закрылся
    if (now.path.isEmpty || normPath(now.path) != normPath(saved) || now.name != a['name']) {
      return 'процесс изменился, принудительно не завершаю';
    }
    if (isProtectedProc(now)) return 'защищённый процесс';
    return proc.terminate(now.pid) ? null : 'не удалось завершить';
  }

  Future<List<Map<String, dynamic>>> _alive(List<Map<String, dynamic>> apps) async {
    final running = await proc.list();
    return apps.where((a) => running.any((r) => r.pid == a['pid'] && r.name == a['name'])).toList();
  }

  @override
  Future<void> revert(Snapshot before) async {
    final running = await proc.list();
    final errors = <String>[];
    final done = <String>{}; // Chrome и подобные: перезапуск каждого exe один раз
    for (final a in _apps(before)) {
      final snapExe = (a['exe'] as String?) ?? '';
      final name = '${a['name']}';
      // Путь и аргументы только из текущего профиля, не из журнала.
      final matches =
          cfg.apps.where((e) => procMatchesExe(ProcInfo(pid: 0, name: name, path: snapExe), e.exe)).toList();
      // При совпадении имени exe предпочитаем запись с полным путём.
      final entry = matches.where((e) => p.windows.dirname(e.exe) != '.').firstOrNull ?? matches.firstOrNull;
      if (entry == null) {
        errors.add('$name: нет в профиле, не перезапущена');
        continue;
      }
      if (p.windows.dirname(entry.exe) == '.') {
        errors.add('$name: не перезапущена — укажи полный путь к программе в профиле');
        continue;
      }
      final exe = entry.exe;
      final key = normPath(exe);
      if (!done.add(key)) continue;
      final bad = relaunchPathError(exe);
      if (bad != null) {
        errors.add('$name: не перезапущена ($bad)');
        continue;
      }
      if (running.any((r) => procMatchesExe(r, exe))) continue;
      if (!shell.fileExists(exe)) {
        errors.add('$name: файл не найден');
        continue;
      }
      if (!shell.open(exe, args: entry.args)) errors.add('$name: не запустилась');
    }
    if (errors.isNotEmpty) throw StateError(errors.join('; '));
  }
}
