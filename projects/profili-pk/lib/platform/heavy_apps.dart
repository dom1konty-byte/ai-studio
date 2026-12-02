import '../actions/close_apps_action.dart' show isProtectedProc;
import '../models/action_config.dart';
import 'apis.dart';
import 'installed_apps.dart' show isLauncherPath;
import 'proc_match.dart';
import 'safe_paths.dart';

// «Что съедает компьютер»: группировка замеров по программам и выбор топ-5.

const heavyMemBytes = 500 * 1024 * 1024;
const heavyCpuPercent = 10.0;
const heavyTop = 5;

/// Одна программа (все её процессы вместе, как Chrome).
class HeavyApp {
  const HeavyApp({
    required this.name,
    required this.path,
    required this.pids,
    required this.memBytes,
    required this.cpuPercent,
  });
  final String name;

  /// Полный путь к exe — по нему программа перезапускается.
  final String path;
  final List<int> pids;
  final int memBytes;
  final double cpuPercent;

  /// Отмечена по умолчанию: больше 500 МБ или больше 10% процессора.
  bool get heavy => memBytes > heavyMemBytes || cpuPercent > heavyCpuPercent;

  /// «≈ 1,8 ГБ · 12%».
  String get usageText => '≈ ${formatBytes(memBytes)} · ${cpuPercent.round()}%';

  AppEntry get entry => AppEntry(exe: path);
}

/// «1,8 ГБ», «350 МБ». Запятая как десятичный знак.
String formatBytes(int bytes) {
  const gb = 1024 * 1024 * 1024;
  const mb = 1024 * 1024;
  if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(1).replaceAll('.', ',')} ГБ';
  return '${(bytes / mb).round()} МБ';
}

/// Топ-5 тяжёлых программ с окнами. Без системных, защищённых, самой программы, лаунчеров игр и самой игры.
/// [game] — проверка «это игра» (процесс не показываем). [env]/[ownPid] подменяют тесты.
List<HeavyApp> buildHeavyList(
  List<ProcUsage> usage,
  Set<int> windowPids, {
  bool Function(ProcInfo p)? game,
  Map<String, String>? env,
  int? ownPid,
  int top = heavyTop,
}) {
  final groups = <String, List<ProcUsage>>{};
  for (final u in usage) {
    if (u.path.isEmpty) continue; // без пути не перезапустить и не понять, чьё это
    final info = ProcInfo(pid: u.pid, name: u.name, path: u.path);
    if (isProtectedProc(info, env: env, ownPid: ownPid)) continue;
    if (relaunchPathError(u.path, env: env) != null) continue;
    if (isLauncherPath(u.path)) continue;
    if (game != null && game(info)) continue;
    groups.putIfAbsent(normPath(u.path), () => []).add(u);
  }
  final res = <HeavyApp>[];
  for (final g in groups.values) {
    if (!g.any((u) => windowPids.contains(u.pid))) continue; // фоновые программы без окон не трогаем
    res.add(HeavyApp(
      name: g.first.name,
      path: g.first.path,
      pids: [for (final u in g) u.pid],
      memBytes: g.fold(0, (s, u) => s + u.memBytes),
      cpuPercent: g.fold(0.0, (s, u) => s + u.cpuPercent),
    ));
  }
  double score(HeavyApp a) {
    final m = a.memBytes / heavyMemBytes;
    final c = a.cpuPercent / heavyCpuPercent;
    return m > c ? m : c;
  }

  res.sort((a, b) {
    final d = score(b).compareTo(score(a));
    return d != 0 ? d : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return res.take(top).toList();
}
