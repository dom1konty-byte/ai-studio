import 'dart:async';
import 'dart:io';

import '../actions/action.dart';
import '../models/action_config.dart';
import '../models/profile.dart';
import '../platform/apis.dart';
import 'game_watcher.dart';
import 'journal.dart';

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
  })  : journal = Journal(dataDir),
        _sleep = sleep ?? ((d) => Future.delayed(d));

  final Platforms platforms;
  final Journal journal;
  final Sleeper _sleep;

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
    final l = _profile?.launch;
    if (l == null || !l.hasGame) return null;
    final t = GameTarget.fromLaunch(l, platforms.steam);
    return t.isEmpty ? null : t;
  }

  // Операции выполняются строго по очереди.
  Future<T> _locked<T>(Future<T> Function() body) {
    final run = _lock.then((_) => body());
    _lock = run.then((_) {}, onError: (_) {});
    return run;
  }

  /// Журнал, оставшийся после сбоя (при старте программы).
  Future<Session?> pendingSession() async => _session ?? await journal.load();

  Future<RunReport> activate(Profile profile) => _locked(() async {
        final report = RunReport();
        if (_session != null || await journal.file.exists()) {
          await _revertSession(await _currentSession(), report);
        }
        final session = Session(
            profileId: profile.id, profileName: profile.name, autoRevert: profile.autoRevert);
        _session = session;
        _profile = profile;
        await journal.save(session);

        final configs = profile.actions.where((c) => actionOrder(c) != null).toList()
          ..sort((a, b) => actionOrder(a)!.compareTo(actionOrder(b)!));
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
      });

  /// Приоритет «Высокий» для процесса игры (когда он появился).
  Future<RunReport> applyPriority(int pid) => _locked(() async {
        final report = RunReport();
        final session = _session;
        final cfg = _profile?.actions.whereType<PriorityConfig>().firstOrNull;
        if (session == null || cfg == null || !cfg.high) return report;
        final old = session.entries.where((e) => e.config is PriorityConfig).firstOrNull;
        final entry = old ?? JournalEntry(config: cfg, before: {'pid': pid});
        if (old == null) {
          session.entries.add(entry);
        } else {
          entry.before['pid'] = pid;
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
  Future<RunReport> revert() => _locked(() async {
        final report = RunReport();
        final s = await _currentSession();
        if (s != null) await _revertSession(s, report);
        return report;
      });

  /// Откат по журналу после сбоя (то же, что revert, но читает файл).
  Future<RunReport> recover() => revert();

  /// «Нет» в диалоге восстановления: забыть журнал, ничего не откатывая.
  Future<void> discardPending() => _locked(() async {
        _session = null;
        _profile = null;
        await journal.clear();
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
        await _revertEntry(entry);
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

  Future<void> _revertEntry(JournalEntry e) async {
    final cfg = e.config;
    if (cfg is PriorityConfig) {
      final pid = e.before['pid'] as int?;
      if (pid == null) return;
      final running = await platforms.process.list();
      if (running.any((p) => p.pid == pid)) platforms.process.setPriority(pid, high: false);
      return;
    }
    final action = buildAction(cfg, platforms, _sleep);
    await action?.revert(e.before);
  }
}
