import '../actions/action.dart';
import '../models/action_config.dart';
import 'game_watcher.dart';
import '../platform/apis.dart';
import '../platform/proc_match.dart';
import '../platform/safe_paths.dart';

// «Закрыть Steam/Epic после игры»: мягко, без принудительного завершения.

/// Сколько секунд ждём, пока лаунчер закроется сам (шаг 1 с).
const steamCloseWaitSeconds = 20;
const epicCloseWaitSeconds = 15;

/// Имя лаунчера для журнала: 'steam' / 'epic' или null.
String? launcherNameOf(LaunchKind k) => k == LaunchKind.steam
    ? 'steam'
    : k == LaunchKind.epic
        ? 'epic'
        : null;

String launcherExe(String launcher) => launcher == 'steam' ? 'steam.exe' : 'EpicGamesLauncher.exe';

bool isLauncherProc(ProcInfo p, String launcher) => p.name.toLowerCase() == launcherExe(launcher).toLowerCase();

/// Процесс другой игры этого лаунчера (по папке установки). Сам лаунчер и его помощники не считаются.
bool isLauncherGameProc(ProcInfo p, String launcher) {
  if (p.path.isEmpty) return false;
  final path = normPath(p.path);
  if (launcher == 'steam') return path.contains(r'\steamapps\');
  return path.contains(r'\epic games\') && !path.contains(r'\epic games\launcher\');
}

/// Запущен ли лаунчер (по списку процессов).
bool launcherRunning(List<ProcInfo> procs, String launcher) => procs.any((p) => isLauncherProc(p, launcher));

/// Мягко закрыть лаунчер после игры. true = закрылся; false = оставили как есть.
/// [cancelled] — проверяется перед отправкой команды закрытия и на каждом шаге ожидания
/// (например, начался новый профиль): отменено — не закрываем.
/// [game] — процесс игры самого профиля: ещё идёт — не закрываем.
Future<bool> closeLauncherGently(String launcher, Platforms pl, Sleeper sleep,
    {bool Function()? cancelled, GameTarget? game}) async {
  bool stop() => cancelled?.call() ?? false;
  if (stop()) return false;
  var procs = await pl.process.list();
  if (stop()) return false;
  final mine = procs.where((p) => isLauncherProc(p, launcher)).toList();
  if (mine.isEmpty) return true;
  // Другая игра этого же лаунчера ещё идёт — не трогаем.
  if (procs.any((p) => isLauncherGameProc(p, launcher))) return false;
  if (game != null && !game.isEmpty && procs.any(game.matches)) return false;

  final int seconds;
  if (launcher == 'steam') {
    final exe = pl.steam.exePath();
    if (exe == null ||
        relaunchPathError(exe) != null ||
        exe.split(RegExp(r'[\\/]')).last.toLowerCase() != 'steam.exe' ||
        !pl.shell.fileExists(exe)) {
      return false;
    }
    if (stop()) return false;
    if (!pl.shell.open(exe, args: '-shutdown')) return false;
    seconds = steamCloseWaitSeconds;
  } else {
    if (stop()) return false;
    pl.process.requestClose(mine.map((p) => p.pid));
    seconds = epicCloseWaitSeconds;
  }
  for (var i = 0; i < seconds; i++) {
    await sleep(const Duration(seconds: 1));
    if (stop()) return false;
    procs = await pl.process.list();
    if (!launcherRunning(procs, launcher)) return true;
  }
  return false;
}
