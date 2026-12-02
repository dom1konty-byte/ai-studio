import 'dart:io' as io;

import '../models/action_config.dart';
import '../platform/apis.dart';
import '../platform/proc_match.dart';
import '../platform/safe_paths.dart';
import 'action.dart';
import 'close_apps_action.dart' show isProtectedProc;

/// «Открыть программы»: exe (если ещё не запущена), приложения Store по AUMID и сайты.
/// С [OpenAppsConfig.closeAfter] при откате мягко (WM_CLOSE) закрывает все программы списка,
/// открытые в этот момент (и Store-приложения по префиксу пакета). Без принудительного завершения.
class OpenAppsAction implements ProfileAction {
  OpenAppsAction(this.cfg, this.proc, this.shell, this.sleep, {this.envOverride, this.ownPid});
  final OpenAppsConfig cfg;
  final ProcessApi proc;
  final ShellApi shell;
  final Sleeper sleep;

  /// Подмена окружения и своего pid для тестов.
  final Map<String, String>? envOverride;
  final int? ownPid;

  /// Ждём закрытия: до 10 с (20 проверок по 0,5 с).
  static const closeSteps = 20;
  static const closeStep = Duration(milliseconds: 500);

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
    if (errors.isNotEmpty) throw StateError(errors.join('; '));
  }

  /// Префикс имени пакета из AUMID («Name_hash!App» -> «Name») или null.
  static String? storePrefix(String aumid) {
    final pkg = aumid.split('!').first;
    final i = pkg.indexOf('_');
    if (i <= 0) return null;
    return pkg.substring(0, i);
  }

  /// Процесс лежит в %ProgramFiles%\WindowsApps\<prefix>_* (строго: первая папка после WindowsApps).
  static bool inStorePackage(ProcInfo r, String prefix, Map<String, String> env) {
    if (r.path.isEmpty || prefix.isEmpty) return false;
    final pf = env['ProgramFiles'];
    if (pf == null || pf.isEmpty) return false;
    final root = '${normPath(pf)}\\windowsapps\\';
    final path = normPath(r.path);
    if (!path.startsWith(root)) return false;
    final rest = path.substring(root.length);
    final sep = rest.indexOf('\\');
    if (sep <= 0) return false;
    return rest.substring(0, sep).startsWith('${prefix.toLowerCase()}_');
  }

  /// Процессы, которые нужно закрыть сейчас: все из списка, что открыты (не защищённые).
  List<ProcInfo> _targets(List<ProcInfo> running, Set<String> keep) {
    final env = envOverride ?? io.Platform.environment;
    final res = <ProcInfo>[];
    for (final r in running) {
      if (r.path.isEmpty) continue;
      var match = false;
      var store = false;
      for (final e in cfg.apps) {
        if (e.kind == OpenKind.exe) {
          if (relaunchPathError(e.target) != null || keep.contains(normPath(e.target))) continue;
          if (procMatchesExe(r, e.target)) match = true;
        } else if (e.kind == OpenKind.store) {
          final pre = storePrefix(e.target);
          if (pre != null && openEntryError(e) == null && inStorePackage(r, pre, env)) {
            match = true;
            store = true;
          }
        }
      }
      if (!match) continue;
      if (isProtectedProc(r, env: envOverride, ownPid: ownPid, allowWindowsApps: store)) continue;
      res.add(r);
    }
    return res;
  }

  @override
  Future<void> revert(Snapshot before) async {
    if (!cfg.closeAfter) return;
    final keep = {for (final k in (before['keep'] as List?) ?? const []) normPath('$k')};
    final targets = _targets(await proc.list(), keep);
    if (targets.isEmpty) return;
    proc.requestClose([for (final t in targets) t.pid]);
    var alive = await _alive(targets);
    for (var i = 0; i < closeSteps && alive.isNotEmpty; i++) {
      await sleep(closeStep);
      alive = await _alive(targets);
    }
    if (alive.isNotEmpty) {
      final names = {for (final a in alive) a.name};
      throw StateError('${names.join(', ')}: не закрылась сама — закрой вручную');
    }
  }

  Future<List<ProcInfo>> _alive(List<ProcInfo> targets) async {
    final running = await proc.list();
    return [for (final t in targets) if (running.any((r) => r.pid == t.pid && r.name == t.name)) t];
  }
}
