import 'package:flutter/foundation.dart';

import 'direct.dart';
import 'models.dart';
import 'winget.dart';

abstract class Executor {
  /// Ставит программу. Бросает [InstallException] при ошибке.
  Future<InstallOutcome> install(Program p);
}

class RealExecutor implements Executor {
  RealExecutor(this.winget, this.direct);
  final Winget winget;
  final DirectInstaller direct;

  @override
  Future<InstallOutcome> install(Program p) =>
      p.source == Source.winget ? winget.install(p.wingetId!) : direct.install(p);
}

enum Phase { waiting, running, done, already, failed }

class Status {
  const Status(this.phase, [this.error]);
  final Phase phase;
  final String? error;
}

class Summary {
  const Summary({this.installed = 0, this.failed = 0, this.already = 0, this.skipped = 0});
  final int installed, failed, already, skipped;
}

/// Очередь: программы ставятся по одной, ошибка одной не останавливает остальные.
class InstallQueue extends ChangeNotifier {
  InstallQueue(this._exec, [this._log]);

  final Executor _exec;
  final void Function(String)? _log;

  final Map<String, Status> status = {};
  bool running = false;
  bool cancelling = false;
  int total = 0;
  int finished = 0;
  Summary? summary;

  void cancel() {
    if (!running) return;
    cancelling = true;
    notifyListeners();
  }

  void forget(String key) {
    if (status.remove(key) != null) notifyListeners();
  }

  void dismissSummary() {
    summary = null;
    notifyListeners();
  }

  Future<void> run(List<Program> items) async {
    if (running || items.isEmpty) return;
    running = true;
    cancelling = false;
    summary = null;
    total = items.length;
    finished = 0;
    for (final p in items) {
      status[p.key] = const Status(Phase.waiting);
    }
    notifyListeners();
    var installed = 0, failed = 0, already = 0;
    for (final p in items) {
      if (cancelling) break;
      status[p.key] = const Status(Phase.running);
      notifyListeners();
      _log?.call('Ставлю: ${p.name} (${p.key})');
      try {
        final r = await _exec.install(p);
        if (r == InstallOutcome.installed) {
          installed++;
          status[p.key] = const Status(Phase.done);
        } else {
          already++;
          status[p.key] = const Status(Phase.already);
        }
        _log?.call('OK: ${p.name} ($r)');
      } on InstallException catch (e) {
        failed++;
        status[p.key] = Status(Phase.failed, e.message);
        _log?.call('ОШИБКА: ${p.name}: ${e.message}');
      } catch (e) {
        failed++;
        status[p.key] = Status(Phase.failed, 'Неожиданная ошибка: $e');
        _log?.call('ОШИБКА: ${p.name}: $e');
      }
      finished++;
      notifyListeners();
    }
    var skipped = 0;
    for (final p in items) {
      if (status[p.key]?.phase == Phase.waiting) {
        status.remove(p.key);
        skipped++;
      }
    }
    running = false;
    cancelling = false;
    summary = Summary(installed: installed, failed: failed, already: already, skipped: skipped);
    _log?.call('Итог: поставлено $installed, ошибок $failed, уже стояло $already, не поставлено $skipped');
    notifyListeners();
  }
}
