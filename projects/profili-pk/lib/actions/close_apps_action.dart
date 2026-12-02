import 'dart:io' as io;

import '../models/action_config.dart';
import '../platform/apis.dart';
import '../platform/proc_match.dart';
import 'action.dart';

const _protectedNames = {
  'system', 'smss.exe', 'csrss.exe', 'wininit.exe', 'winlogon.exe', 'services.exe', 'lsass.exe',
  'svchost.exe', 'dwm.exe', 'explorer.exe', 'fontdrvhost.exe', 'sihost.exe', 'taskhostw.exe',
  'registry', 'memcompression', 'audiodg.exe',
};

bool isProtectedProc(ProcInfo p) {
  if (p.pid == io.pid) return true;
  if (_protectedNames.contains(p.name.toLowerCase())) return true;
  final root = io.Platform.environment['SystemRoot'];
  if (root != null && root.isNotEmpty && p.path.isNotEmpty) {
    if (normPath(p.path).startsWith('${normPath(root)}\\')) return true;
  }
  return false;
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
    for (final app in cfg.apps) {
      for (final pr in running) {
        if (isProtectedProc(pr) || !procMatchesExe(pr, app.exe)) continue;
        res.add({
          'pid': pr.pid,
          'name': pr.name,
          'exe': pr.path.isNotEmpty ? pr.path : app.exe,
          'args': app.args,
          'force': app.force,
        });
      }
    }
    return {'apps': res};
  }

  List<Map<String, dynamic>> _apps(Snapshot s) =>
      ((s['apps'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

  @override
  Future<void> apply(Snapshot before) async {
    final apps = _apps(before);
    for (final a in apps) {
      proc.requestClose(a['pid'] as int);
    }
    final errors = <String>[];
    var alive = await _alive(apps);
    for (var i = 0; i < waitSteps && alive.isNotEmpty; i++) {
      await sleep(waitStep);
      alive = await _alive(apps);
    }
    for (final a in alive) {
      if (a['force'] == true) {
        if (!proc.terminate(a['pid'] as int)) errors.add('${a['name']}: не удалось завершить');
      } else {
        errors.add('${a['name']} не закрылась (возможно, ждёт сохранения)');
      }
    }
    if (errors.isNotEmpty) throw StateError(errors.join('; '));
  }

  Future<List<Map<String, dynamic>>> _alive(List<Map<String, dynamic>> apps) async {
    final running = await proc.list();
    return apps.where((a) => running.any((r) => r.pid == a['pid'] && r.name == a['name'])).toList();
  }

  @override
  Future<void> revert(Snapshot before) async {
    final running = await proc.list();
    final errors = <String>[];
    for (final a in _apps(before)) {
      final exe = a['exe'] as String;
      if (running.any((r) => procMatchesExe(r, exe))) continue;
      if (!shell.fileExists(exe)) {
        errors.add('${a['name']}: файл не найден');
        continue;
      }
      if (!shell.open(exe, args: (a['args'] as String?) ?? '')) errors.add('${a['name']}: не запустилась');
    }
    if (errors.isNotEmpty) throw StateError(errors.join('; '));
  }
}
