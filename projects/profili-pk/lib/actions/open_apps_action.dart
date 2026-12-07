import 'dart:io' as io;

import 'package:path/path.dart' as p;

import '../models/action_config.dart';
import '../platform/apis.dart';
import '../platform/browser.dart';
import '../platform/proc_match.dart';
import '../platform/safe_paths.dart';
import 'action.dart';
import 'close_apps_action.dart' show isProtectedProc;

/// «Открыть программы»: exe (если ещё не запущена), приложения Store по AUMID и сайты.
/// С [OpenAppsConfig.closeAfter] при откате мягко (WM_CLOSE) закрывает все программы списка,
/// открытые в этот момент (и Store-приложения по префиксу пакета). Без принудительного завершения.
class OpenAppsAction implements ProfileAction {
  OpenAppsAction(this.cfg, this.proc, this.shell, this.sleep, {this.envOverride, this.ownPid, this.browser, this.windows});
  final OpenAppsConfig cfg;
  final ProcessApi proc;
  final ShellApi shell;
  final Sleeper sleep;
  final BrowserApi? browser;
  final WindowApi? windows;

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

  /// Ждём исчезновения окна сайтов: до 3 с; затем пауза, пока браузер сохранит сессию.
  static const goneSteps = 15;
  static const goneStep = Duration(milliseconds: 200);
  static const sessionPause = Duration(milliseconds: 1500);

  /// Ждём новое окно браузера: до 5 с (25 проверок по 0,2 с).
  static const winSteps = 25;
  static const winStep = Duration(milliseconds: 200);

  List<OpenEntry> get _entries {
    final seen = <String>{};
    return [
      for (final e in cfg.apps)
        if (seen.add('${e.kind.name}|${e.kind == OpenKind.exe ? normPath(e.target) : e.target}')) e,
    ];
  }

  /// Процесс принадлежит записи: по exe, а у записи с [OpenEntry.match] (Discord) — по имени
  /// реального процесса в папке запускающего файла.
  static bool entryMatches(ProcInfo r, OpenEntry e) {
    if (e.match.isEmpty) return procMatchesExe(r, e.target);
    if (r.name.toLowerCase() != e.match.toLowerCase()) return false;
    return procInFolder(r, p.windows.dirname(e.target));
  }

  @override
  Future<Snapshot> capture() async {
    final running = await proc.list();
    final already = <String>[
      for (final e in _entries)
        if (e.kind == OpenKind.exe && running.any((r) => entryMatches(r, e))) normPath(e.target),
    ];
    return {'already': already, 'started': <Map<String, dynamic>>[]};
  }

  @override
  Future<void> apply(Snapshot before) async {
    final already = {for (final a in (before['already'] as List?) ?? const []) '$a'};
    final errors = <String>[];
    final launched = <OpenEntry>[];
    final urls = <String>[];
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
        if (shell.open(e.target, args: e.args)) {
          launched.add(e);
        } else {
          errors.add('$label: не запустилась');
        }
      } else if (e.kind == OpenKind.url) {
        urls.add(e.target);
      } else if (!shell.open(shellTarget(e)!)) {
        errors.add('$label: не открылась');
      }
    }
    if (urls.isNotEmpty) {
      await _prepareBrowser(launched, already);
      await _openSites(urls, before, errors);
    }
    if (errors.isNotEmpty) throw StateError(errors.join('; '));
  }

  /// Окно сайтов не должно быть единственным окном браузера: сначала поднимаем сам браузер
  /// (из списка или без адресов, если он не запущен) и ждём его окно до 5 с.
  Future<void> _prepareBrowser(List<OpenEntry> launched, Set<String> already) async {
    final w = windows;
    if (w == null || browser == null) return;
    final b = detectBrowser(browser!, env: envOverride);
    if (b == null || browserArgs(b.kind, const ['https://x.example/']) == null) return;
    final inList = cfg.apps.any((e) => e.kind == OpenKind.exe && sameExe(e.target, b.path));
    if (inList) {
      // Запущен ли он нами сейчас — ждём окно; уже был запущен — ничего не нужно.
      if (!launched.any((e) => sameExe(e.target, b.path))) return;
    } else {
      if (w.topWindows().any((x) => sameExe(x.path, b.path))) return;
      if (!shell.open(b.path)) return;
    }
    for (var i = 0; i < winSteps; i++) {
      if (w.topWindows().any((x) => sameExe(x.path, b.path))) return;
      await sleep(winStep);
    }
  }

  /// Все сайты одним новым окном браузера по умолчанию; окно запоминаем в [before]['siteWindow'].
  Future<void> _openSites(List<String> urls, Snapshot before, List<String> errors) async {
    final env = envOverride;
    final b = browser == null ? null : detectBrowser(browser!, env: env);
    final args = b == null ? null : browserArgs(b.kind, urls);
    if (b == null || args == null || windows == null) {
      // Браузер неизвестен: открываем как раньше, закрыть вкладки не сможем.
      for (final u in urls) {
        if (!shell.open(u)) errors.add('$u: не открылась');
      }
      if (browser?.defaultProgId() != null) errors.add('сайты: этот браузер не умеет закрывать вкладки');
      return;
    }
    final w = windows!;
    final old = {for (final x in w.topWindows()) if (sameExe(x.path, b.path)) x.hwnd};
    if (!shell.open(b.path, args: args.join(' '))) {
      errors.add('сайты: браузер не запустился');
      return;
    }
    for (var i = 0; i < winSteps; i++) {
      await sleep(winStep);
      final now = w.topWindows().where((x) => sameExe(x.path, b.path) && !old.contains(x.hwnd));
      final found = now.firstOrNull;
      if (found != null) {
        before['siteWindow'] = {'hwnd': found.hwnd, 'pid': found.pid, 'path': found.path};
        return;
      }
    }
  }

  /// Наше окно сайтов из снимка, если оно ещё живо и принадлежит тому же процессу и exe. Иначе null.
  WinInfo? _siteWindow(Snapshot before) {
    final w = windows;
    final sw = before['siteWindow'];
    if (w == null || sw is! Map) return null;
    final hwnd = sw['hwnd'];
    final pid = sw['pid'];
    final path = sw['path'];
    if (hwnd is! int || pid is! int || path is! String) return null;
    if (relaunchPathError(path, env: envOverride) != null) return null;
    final cur = w.info(hwnd);
    if (cur == null || cur.pid != pid || !sameExe(cur.path, path)) return null;
    return cur;
  }

  /// Вывести окно сайтов вперёд (повторное нажатие активного профиля). true = окно есть.
  bool focusSites(Snapshot before) {
    final w = _siteWindow(before);
    if (w == null) return false;
    windows!.bringToFront(w.hwnd);
    return true;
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
  List<ProcInfo> _targets(List<ProcInfo> running, Set<String> keep, Set<int> tray) {
    final env = envOverride ?? io.Platform.environment;
    final res = <ProcInfo>[];
    for (final r in running) {
      if (r.path.isEmpty) continue;
      var match = false;
      var store = false;
      for (final e in cfg.apps) {
        if (e.kind == OpenKind.exe) {
          if (relaunchPathError(e.target) != null || keep.contains(normPath(e.target))) continue;
          if (entryMatches(r, e)) {
            match = true;
            if (e.match.isNotEmpty) tray.add(r.pid);
          }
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
    final site = _siteWindow(before);
    if (site != null) {
      // Всегда сначала наше окно сайтов: браузер сохранит сессию без этих вкладок.
      windows!.close(site.hwnd);
      for (var i = 0; i < goneSteps && windows!.info(site.hwnd) != null; i++) {
        await sleep(goneStep);
      }
      if (cfg.closeAfter) await sleep(sessionPause);
    }
    if (!cfg.closeAfter) return;
    // Общие с «закрыть» не трогаем. Программы с [OpenEntry.match] (Discord), уже работавшие до профиля,
    // открыла не программа: их не закрываем. Остальные программы списка закрываются как раньше.
    final already = {for (final k in (before['already'] as List?) ?? const []) '$k'};
    final keep = {
      for (final k in (before['keep'] as List?) ?? const []) normPath('$k'),
      for (final e in cfg.apps)
        if (e.kind == OpenKind.exe && e.match.isNotEmpty && already.contains(normPath(e.target))) normPath(e.target),
    };
    final tray = <int>{};
    final all = _targets(await proc.list(), keep, tray);
    if (all.isEmpty) return;
    proc.requestClose([for (final t in all) t.pid]);
    // Программы вроде Discord после мягкого закрытия остаются в трее: не ждём и не считаем ошибкой.
    final targets = [for (final t in all) if (!tray.contains(t.pid)) t];
    if (targets.isEmpty) return;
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
