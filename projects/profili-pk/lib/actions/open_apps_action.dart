import '../models/action_config.dart';
import '../platform/apis.dart';
import '../platform/proc_match.dart';
import '../platform/safe_paths.dart';
import 'action.dart';
import 'close_apps_action.dart' show isProtectedProc;

/// «Открыть программы»: exe (если ещё не запущена), приложения Store по AUMID и сайты.
/// Откат по умолчанию ничего не закрывает; с [OpenAppsConfig.closeAfter] мягко (WM_CLOSE)
/// закрывает только те exe, которые запустили мы.
class OpenAppsAction implements ProfileAction {
  OpenAppsAction(this.cfg, this.proc, this.shell, this.sleep);
  final OpenAppsConfig cfg;
  final ProcessApi proc;
  final ShellApi shell;
  final Sleeper sleep;

  /// Ждём появления процессов запущенных программ: не дольше 2 с (4 раза по 0,5 с).
  static const waitSteps = 4;
  static const waitStep = Duration(milliseconds: 500);

  /// Запись открывается как адрес Windows (не файл).
  static String? shellTarget(OpenEntry e) => switch (e.kind) {
        OpenKind.store => 'shell:AppsFolder\\${e.target}',
        OpenKind.url => e.target,
        OpenKind.exe => e.target,
      };

  List<OpenEntry> get _entries {
    final seen = <String>{};
    return [
      for (final e in cfg.apps)
        if (seen.add('${e.kind.name}|${e.kind == OpenKind.exe ? normPath(e.target) : e.target}')) e,
    ];
  }

  @override
  Future<Snapshot> capture() async {
    final running = await proc.list();
    final already = <String>[
      for (final e in _entries)
        if (e.kind == OpenKind.exe && running.any((r) => procMatchesExe(r, e.target))) normPath(e.target),
    ];
    return {'already': already, 'started': <Map<String, dynamic>>[]};
  }

  @override
  Future<void> apply(Snapshot before) async {
    final already = {for (final a in (before['already'] as List?) ?? const []) '$a'};
    final errors = <String>[];
    final launched = <OpenEntry>[];
    for (final e in _entries) {
      final label = e.name.isEmpty ? e.target : e.name;
      final bad = openEntryError(e);
      if (bad != null) {
        errors.add('$label: не открыта ($bad)');
        continue;
      }
      if (e.kind == OpenKind.exe) {
        if (already.contains(normPath(e.target))) continue; // уже запущена
        if (!shell.fileExists(e.target)) {
          errors.add('$label: файл не найден');
          continue;
        }
        if (shell.open(e.target)) {
          launched.add(e);
        } else {
          errors.add('$label: не запустилась');
        }
      } else if (!shell.open(shellTarget(e)!)) {
        errors.add('$label: не открылась');
      }
    }
    if (launched.isNotEmpty && cfg.closeAfter) await _recordStarted(before, launched);
    if (errors.isNotEmpty) throw StateError(errors.join('; '));
  }

  /// Какие процессы появились после запуска (для мягкого закрытия при откате). Пишем прямо в снимок.
  Future<void> _recordStarted(Snapshot before, List<OpenEntry> launched) async {
    final found = <int, Map<String, dynamic>>{};
    for (var i = 0; i < waitSteps; i++) {
      await sleep(waitStep);
      final running = await proc.list();
      for (final e in launched) {
        for (final r in running) {
          if (r.path.isNotEmpty && procMatchesExe(r, e.target)) {
            found[r.pid] = {'pid': r.pid, 'name': r.name, 'path': r.path};
          }
        }
      }
      final all = launched.every((e) => found.values.any((f) => normPath(f['path'] as String) == normPath(e.target)));
      if (all) break;
    }
    before['started'] = found.values.toList();
  }

  @override
  Future<void> revert(Snapshot before) async {
    if (!cfg.closeAfter) return;
    final started = [
      for (final s in (before['started'] as List?) ?? const [])
        if (s is Map) Map<String, dynamic>.from(s),
    ];
    if (started.isEmpty) return;
    final mine = {for (final e in cfg.apps) if (e.kind == OpenKind.exe) normPath(e.target)};
    final running = await proc.list();
    final pids = <int>[];
    for (final s in started) {
      final path = '${s['path']}';
      final now = running.where((r) => r.pid == s['pid'] && r.name == s['name']).firstOrNull;
      if (now == null || now.path.isEmpty || normPath(now.path) != normPath(path)) continue; // закрылась или pid занят другой
      if (!mine.contains(normPath(path)) || relaunchPathError(path) != null || isProtectedProc(now)) continue;
      pids.add(now.pid);
    }
    if (pids.isNotEmpty) proc.requestClose(pids);
  }
}
