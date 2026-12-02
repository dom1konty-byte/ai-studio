import 'dart:async';

import '../models/action_config.dart';
import '../platform/apis.dart';
import '../platform/proc_match.dart';

/// Что считать процессом игры: точный exe и/или папка игры.
class GameTarget {
  const GameTarget({this.exe = '', this.folder = ''});
  final String exe;
  final String folder;

  bool get isEmpty => exe.isEmpty && folder.isEmpty;

  bool matches(ProcInfo p) => procMatchesExe(p, exe) || procInFolder(p, folder);

  /// Для Steam папку ищем по appid, если не задана вручную.
  static GameTarget fromLaunch(LaunchConfig c, SteamApi steam) {
    var exe = c.gameExe;
    var folder = c.gameFolder;
    if (c.kind == LaunchKind.exe && exe.isEmpty) exe = c.target;
    if (c.kind == LaunchKind.steam && folder.isEmpty && exe.isEmpty) {
      folder = steam.gameFolder(c.target) ?? '';
    }
    return GameTarget(exe: exe, folder: folder);
  }
}

enum WatchState { waiting, running, exited, timedOut, stopped }

typedef PeriodicFactory = Timer Function(Duration period, void Function() tick);

Timer _realPeriodic(Duration d, void Function() f) => Timer.periodic(d, (_) => f());

/// Опрос процессов: ждём старта (3 мин) -> игра идёт -> 8 пропусков подряд (~16 с)
/// и повторный опрос без процесса = выход.
class GameWatcher {
  GameWatcher({
    required this.target,
    required this.listProcesses,
    DateTime Function()? now,
    PeriodicFactory? periodic,
    this.onStarted,
    this.onExited,
    this.onTimeout,
  })  : _now = now ?? DateTime.now,
        _periodic = periodic ?? _realPeriodic;

  static const pollInterval = Duration(seconds: 2);
  static const startTimeout = Duration(minutes: 3);
  static const missLimit = 8;

  final GameTarget target;
  final Future<List<ProcInfo>> Function() listProcesses;
  final DateTime Function() _now;
  final PeriodicFactory _periodic;

  /// pid вызывается при первом появлении и когда процесс сменился (перезапуск лаунчером).
  final void Function(int pid)? onStarted;
  final void Function()? onExited;
  final void Function()? onTimeout;

  WatchState state = WatchState.stopped;
  Timer? _timer;
  late DateTime _startedAt;
  var _misses = 0;
  var _pid = 0;
  var _busy = false;

  void start() {
    stop();
    state = WatchState.waiting;
    _startedAt = _now();
    _misses = 0;
    _pid = 0;
    _timer = _periodic(pollInterval, () => tick());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    if (state == WatchState.waiting || state == WatchState.running) state = WatchState.stopped;
  }

  bool get _active => state == WatchState.waiting || state == WatchState.running;

  /// Один опрос (вызывается таймером; в тестах — напрямую).
  Future<void> tick() async {
    if (!_active || _busy) return;
    _busy = true;
    try {
      List<ProcInfo> procs;
      try {
        procs = await listProcesses();
      } catch (_) {
        return; // сбой опроса не считаем пропуском
      }
      if (!_active) return;
      final found = procs.where(target.matches).toList();
      final hit = found.where((p) => p.pid == _pid).firstOrNull ?? found.firstOrNull;
      if (hit != null) {
        _misses = 0;
        if (hit.pid != _pid || state == WatchState.waiting) {
          _pid = hit.pid;
          state = WatchState.running;
          onStarted?.call(hit.pid);
        }
        return;
      }
      if (state == WatchState.waiting) {
        if (_now().difference(_startedAt) >= startTimeout) {
          _finish(WatchState.timedOut);
          onTimeout?.call();
        }
        return;
      }
      _misses++;
      if (_misses >= missLimit) {
        // Последняя проверка перед откатом: процесс мог вернуться.
        try {
          final again = (await listProcesses()).where(target.matches).firstOrNull;
          if (!_active) return;
          if (again != null) {
            _misses = 0;
            return;
          }
        } catch (_) {
          _misses = missLimit - 1;
          return;
        }
        _finish(WatchState.exited);
        onExited?.call();
      }
    } finally {
      _busy = false;
    }
  }

  void _finish(WatchState s) {
    state = s;
    _timer?.cancel();
    _timer = null;
  }
}
