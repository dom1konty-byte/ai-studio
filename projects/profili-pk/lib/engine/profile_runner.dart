import 'dart:async';
import 'dart:io';

import '../actions/action.dart';
import '../actions/open_apps_action.dart';
import '../actions/close_apps_action.dart' show mergeCloseApps;
import '../models/action_config.dart';
import '../models/profile.dart';
import '../platform/apis.dart';
import '../platform/proc_match.dart';
import 'game_watcher.dart';
import 'journal.dart';
import 'launcher_close.dart';

class ActionError {
  const ActionError(this.kind, this.message);
  final String kind;
  final String message;

  @override
  String toString() => '$kind: $message';
}

class RunReport {
  final errors = <ActionError>[];
  bool get ok => errors.isEmpty;
}

/// Применяет профиль, ведёт журнал и откатывает в обратном порядке.
class ProfileRunner {
  ProfileRunner({
    required this.platforms,
    required Directory dataDir,
    Sleeper? sleep,
    this.profileLookup,
  })  : journal = Journal(dataDir),
        _sleep = sleep ?? ((d) => Future.delayed(d));

  final Platforms platforms;
  final Journal journal;
  final Sleeper _sleep;

  /// Текущий профиль по id: откат «закрытых программ» берёт путь и аргументы отсюда, а не из журнала.
  Profile? Function(String id)? profileLookup;

  /// Общий список «закрывать при запуске любого профиля» (из настроек).
  List<AppEntry> Function()? sharedClose;

  Session? _session;
  Profile? _profile;
  Future<void> _lock = Future.value();

  /// Имя активного профиля или null.
  String? get activeName => _session?.profileName;
  String? get activeId => _session?.profileId;
  bool get isActive => _session != null;

  /// Профиль с игрой откатывается сам после выхода из игры.
  bool get autoRevert => _session?.autoRevert ?? false;

  /// Что отслеживать для активного профиля (null — нечего).
  GameTarget? get gameTarget {
    return gameTargetOf(_profile);
  }

  GameTarget? gameTargetOf(Profile? p) {
    final l = p?.launch;
    if (l == null || !l.hasGame) return null;
    final t = GameTarget.fromLaunch(l, platforms.steam);
    return t.isEmpty ? null : t;
  }

  /// Закрытие программ профиля вместе с общим списком (если у профиля включено).
  /// [snapshot] — общий список, записанный в журнал при применении (при откате берётся он).
  CloseAppsConfig? effectiveClose(Profile p, {List<AppEntry>? snapshot}) {
    final own = p.actions.whereType<CloseAppsConfig>().firstOrNull;
    final shared = snapshot ?? (p.closeShared ? (sharedClose?.call() ?? const <AppEntry>[]) : const <AppEntry>[]);
    if (shared.isEmpty) return own;
    return CloseAppsConfig(apps: mergeCloseApps(own?.apps ?? const [], shared));
  }

  // Операции выполняются строго по очереди.
  Future<T> _locked<T>(Future<T> Function() body) {
    final run = _lock.then((_) => body());
    _lock = run.then((_) {}, onError: (_) {});
    return run;
  }

  /// Дождаться конца уже начатых операций.
  Future<void> idle() => _lock;

  /// Был ли найден (и убран) повреждённый журнал.
  bool takeJournalCorrupt() => journal.takeCorrupt();

  /// Журнал, оставшийся после сбоя (при старте программы).
  Future<Session?> pendingSession() async => _session ?? await journal.load();

  /// [extraClose] — программы, которые пользователь выбрал в окне «Что съедает компьютер»:
  /// закрываются мягко и перезапускаются после игры (через общий список в журнале сессии).
  Future<RunReport> activate(Profile profile, {List<AppEntry> extraClose = const []}) {
    _activating++;
    return _locked(() => _activate(profile, extraClose)).whenComplete(() => _activating--);
  }

  /// Число начатых, но не завершённых активаций (в том числе ждущих очереди).
  int _activating = 0;

  Future<RunReport> _activate(Profile profile, List<AppEntry> extraClose) async {
        final report = RunReport();
        Session? prev;
        if (_session != null || await journal.file.exists()) {
          final old = RunReport();
          prev = await _currentSession();
          await _revertSession(prev, old);
          if (!old.ok) {
            report.errors.add(ActionError('revert',
                'Прежний профиль вернулся не полностью: ${old.errors.map((e) => e.message).join('; ')}'));
          }
        }
        final session = Session(
            profileId: profile.id, profileName: profile.name, autoRevert: profile.autoRevert);
        // Был ли лаунчер запущен до профиля (запоминаем в журнале).
        final lc = profile.launch;
        final ln = (lc != null && lc.closeLauncher && lc.canCloseLauncher) ? launcherNameOf(lc.kind) : null;
        if (ln != null) {
          session.launcher = ln;
          final t = gameTargetOf(profile);
          session.gameExe = t?.exe ?? '';
          session.gameFolder = t?.folder ?? '';
          try {
            if (prev != null && prev.launcher == ln && !prev.launcherWasRunning) {
              // A -> B без «Вернуть»: лаунчер открыли мы для A — он по-прежнему наш.
              session.launcherWasRunning = false;
            } else {
              session.launcherWasRunning = launcherRunning(await platforms.process.list(), ln);
            }
          } catch (_) {
            session.launcherWasRunning = true; // не знаем — не трогаем
          }
        }
        _session = session;
        _profile = profile;
        final shared = profile.closeShared ? List.of(sharedClose?.call() ?? const <AppEntry>[]) : <AppEntry>[];
        session.sharedClose = extraClose.isEmpty ? shared : mergeCloseApps(shared, extraClose);
        await journal.save(session);

        final close = effectiveClose(profile, snapshot: session.sharedClose);
        final configs = <ActionConfig>[
          ...profile.actions.where((c) => c is! CloseAppsConfig && actionOrder(c) != null),
          ?close,
        ]..sort((a, b) => actionOrder(a)!.compareTo(actionOrder(b)!));
        for (final cfg in configs) {
          final action = buildAction(cfg, platforms, _sleep);
          if (action == null) continue;
          Snapshot before;
          try {
            before = await action.capture();
          } catch (e) {
            report.errors.add(ActionError(cfg.type, '$e'));
            continue;
          }
          final entry = JournalEntry(config: cfg, before: before);
          session.entries.add(entry);
          await journal.save(session);
          try {
            await action.apply(before);
            entry.status = EntryStatus.applied;
          } catch (e) {
            entry.status = EntryStatus.failed;
            report.errors.add(ActionError(cfg.type, '$e'));
          }
          await journal.save(session);
        }
        return report;
  }

  /// Повторное нажатие активного профиля: окно сайтов вперёд. true = окно найдено.
  Future<bool> focusSites() => _locked(() async {
        final s = _session;
        if (s == null) return false;
        for (final e in s.entries) {
          final c = e.config;
          if (c is! OpenAppsConfig) continue;
          final a = buildAction(c, platforms, _sleep);
          if (a is OpenAppsAction && a.focusSites(e.before)) return true;
        }
        return false;
      });

  /// Приоритет «Высокий» для процесса игры (когда он появился).
  Future<RunReport> applyPriority(int pid) => _locked(() async {
        final report = RunReport();
        final session = _session;
        final cfg = _profile?.actions.whereType<PriorityConfig>().firstOrNull;
        if (session == null || cfg == null || !cfg.high) return report;
        final info = (await platforms.process.list()).where((p) => p.pid == pid).firstOrNull;
        if (info == null) {
          report.errors.add(const ActionError('priority', 'Процесс игры не найден'));
          return report;
        }
        final old = session.entries.where((e) => e.config is PriorityConfig).firstOrNull;
        final data = {'pid': pid, 'name': info.name, 'path': info.path};
        final entry = old ?? JournalEntry(config: cfg, before: data);
        if (old == null) {
          session.entries.add(entry);
        } else {
          entry.before
            ..clear()
            ..addAll(data);
        }
        entry.status = EntryStatus.applying;
        await journal.save(session);
        try {
          if (!platforms.process.setPriority(pid, high: true)) {
            throw StateError('Нет доступа к процессу игры (возможно, защита от читов)');
          }
          entry.status = EntryStatus.applied;
        } catch (e) {
          entry.status = EntryStatus.failed;
          report.errors.add(ActionError(cfg.type, '$e'));
        }
        await journal.save(session);
        return report;
      });

  /// Вернуть как было. Повторный вызов ничего не делает.
  Future<RunReport> revert() async {
    Session? closed;
    final report = await _locked(() async {
      final report = RunReport();
      final s = await _currentSession();
      if (s != null) {
        await _revertSession(s, report);
        closed = s;
      }
      return report;
    });
    final s = closed;
    if (s != null && s.launcher != null && !s.launcherWasRunning) {
      _launcherTask = _closeLauncherAfter(s);
    }
    return report;
  }

  Future<void> _launcherTask = Future.value();

  /// Дождаться закрытия Steam/Epic после «Вернуть» (идёт в фоне).
  Future<void> launcherDone() => _launcherTask;

  Future<void> _closeLauncherAfter(Session s) async {
    try {
      // Уже начат (или начинается) новый профиль — лаунчер может быть нужен ему.
      bool cancelled() => _session != null || _activating > 0;
      final game = GameTarget(exe: s.gameExe, folder: s.gameFolder);
      await closeLauncherGently(s.launcher!, platforms, _sleep, cancelled: cancelled, game: game);
    } catch (_) {}
  }

  /// Откат по журналу после сбоя (то же, что revert, но читает файл).
  Future<RunReport> recover() => revert();

  /// «Нет» в диалоге восстановления: забыть журнал, ничего не откатывая.
  /// Стирает журнал, только если он тот самый, о котором спросили (профиль и время старта).
  Future<bool> discardPending(Session expected) => _locked(() async {
        final cur = _session ?? await journal.load();
        if (cur == null ||
            cur.profileId != expected.profileId ||
            !cur.startedAt.isAtSameMomentAs(expected.startedAt)) {
          return false;
        }
        _session = null;
        _profile = null;
        await journal.clear();
        return true;
      });

  Future<Session?> _currentSession() async => _session ?? await journal.load();

  Future<void> _revertSession(Session? s, RunReport report) async {
    if (s == null) {
      await journal.clear();
      return;
    }
    for (final entry in s.entries.reversed) {
      if (entry.status == EntryStatus.reverted) continue;
      try {
        await _revertEntry(entry, s);
      } catch (e) {
        report.errors.add(ActionError(entry.config.type, '$e'));
      }
      // Повторных попыток нет: откат делается один раз, ошибки показываем.
      entry.status = EntryStatus.reverted;
      await journal.save(s);
    }
    _session = null;
    _profile = null;
    await journal.clear();
  }

  Future<void> _revertEntry(JournalEntry e, Session s) async {
    final cfg = e.config;
    if (cfg is PriorityConfig) {
      final pid = e.before['pid'] as int?;
      if (pid == null) return;
      final name = e.before['name'] as String?;
      final path = (e.before['path'] as String?) ?? '';
      final p = (await platforms.process.list()).where((p) => p.pid == pid).firstOrNull;
      // Тот ли это процесс: имя и путь должны совпасть с записанными.
      if (p == null || name == null || p.name != name) return;
      if (path.isNotEmpty && p.path.isNotEmpty && normPath(p.path) != normPath(path)) return;
      platforms.process.setPriority(pid, high: false);
      return;
    }
    if (cfg is CloseAppsConfig) {
      // Данные для перезапуска берём из профиля; в журнале им не доверяем.
      final live = (_session != null && _session!.profileId == s.profileId) ? _profile : null;
      final prof = live ?? profileLookup?.call(s.profileId);
      final trusted = prof == null ? null : effectiveClose(prof, snapshot: s.sharedClose);
      if (trusted == null) {
        if (e.before['apps'] is List && (e.before['apps'] as List).isNotEmpty) {
          throw StateError('Профиль «${s.profileName}» не найден: закрытые программы не перезапущены');
        }
        return;
      }
      await buildAction(trusted, platforms, _sleep)?.revert(e.before);
      return;
    }
    if (cfg is OpenAppsConfig) {
      // Программа есть и в «закрыть», и в «открыть», и была запущена до профиля: не закрываем.
      final closeEntry = s.entries.where((x) => x.config is CloseAppsConfig).firstOrNull;
      final keep = [
        for (final a in ((closeEntry?.before['apps'] as List?) ?? const []))
          if (a is Map && a['path'] is String && '${a['path']}'.isNotEmpty) normPath('${a['path']}'),
      ];
      await buildAction(cfg, platforms, _sleep)?.revert({...e.before, 'keep': keep});
      return;
    }
    final action = buildAction(cfg, platforms, _sleep);
    await action?.revert(e.before);
  }
}
