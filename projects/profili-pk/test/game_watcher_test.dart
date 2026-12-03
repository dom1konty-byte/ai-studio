import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:profili_pk/engine/game_watcher.dart';
import 'package:profili_pk/models/action_config.dart';
import 'package:profili_pk/platform/apis.dart';
import 'package:profili_pk/platform/fake/fakes.dart';

const _game = ProcInfo(pid: 100, name: 'game.exe', path: r'C:\Games\X\game.exe');

void main() {
  late List<ProcInfo> procs;
  late DateTime now;
  late List<String> events;
  late GameWatcher watcher;
  Duration? period;

  GameWatcher make(GameTarget t) => GameWatcher(
        target: t,
        listProcesses: () async => List.of(procs),
        now: () => now,
        periodic: (d, _) {
          period = d;
          return Timer(const Duration(days: 1), () {}); // тики вручную
        },
        onStarted: (pid) => events.add('start:$pid'),
        onExited: () => events.add('exit'),
        onTimeout: () => events.add('timeout'),
      );

  Future<void> tick([int sec = 2]) async {
    now = now.add(Duration(seconds: sec));
    await watcher.tick();
  }

  setUp(() {
    procs = [const ProcInfo(pid: 1, name: 'explorer.exe', path: r'C:\Windows\explorer.exe')];
    now = DateTime(2026, 1, 1);
    events = [];
    watcher = make(const GameTarget(exe: r'C:\Games\X\game.exe'))..start();
    expect(period, const Duration(seconds: 2));
  });

  tearDown(() => watcher.stop());

  test('старт игры, затем выход после 8 пропусков подряд (~16 с)', () async {
    await tick();
    expect(events, isEmpty);
    procs.add(_game);
    await tick();
    expect(events, ['start:100']);
    expect(watcher.state, WatchState.running);
    await tick();
    expect(events, ['start:100']); // повторно не сообщает
    procs.remove(_game);
    for (var i = 0; i < GameWatcher.missLimit - 1; i++) {
      await tick();
    }
    expect(events, ['start:100']); // меньше лимита — не выход
    await tick();
    expect(events, ['start:100', 'exit']);
    expect(watcher.state, WatchState.exited);
  });

  test('перед откатом повторный опрос: процесс вернулся -> не выход', () async {
    var n = 0;
    watcher = GameWatcher(
      target: const GameTarget(exe: r'C:\Games\X\game.exe'),
      listProcesses: () async {
        n++;
        // 1 — игра запущена; затем 7 пустых опросов; на 8-м пропуске повторный опрос (вызов 9) видит игру.
        return (n == 1 || n == GameWatcher.missLimit + 2) ? [_game] : [];
      },
      now: () => now,
      onExited: () => events.add('exit'),
    )..start();
    for (var i = 0; i < GameWatcher.missLimit + 1; i++) {
      await tick();
    }
    expect(n, GameWatcher.missLimit + 2);
    expect(events, isEmpty);
    expect(watcher.state, WatchState.running);
  });

  test('тайм-аут ожидания старта 3 минуты', () async {
    await tick(170);
    expect(events, isEmpty);
    await tick(20);
    expect(events, ['timeout']);
    expect(watcher.state, WatchState.timedOut);
  });

  test('перезапуск через лаунчер: один пропуск, потом процесс вернулся', () async {
    procs.add(_game);
    await tick();
    procs.remove(_game);
    await tick();
    procs.add(const ProcInfo(pid: 200, name: 'game.exe', path: r'C:\Games\X\game.exe'));
    await tick();
    expect(events, ['start:100', 'start:200']);
    expect(watcher.state, WatchState.running);
    await tick();
    expect(events.contains('exit'), isFalse);
  });

  test('игра по папке (Steam) и неподходящие процессы', () async {
    watcher = make(const GameTarget(folder: r'C:\Steam\steamapps\common\CS'));
    watcher.start();
    procs.add(const ProcInfo(pid: 5, name: 'x.exe', path: r'C:\Steam\steamapps\common\CS2\x.exe'));
    await tick();
    expect(events, isEmpty); // CS2 — другая папка
    procs.add(const ProcInfo(pid: 6, name: 'cs.exe', path: r'c:\steam\steamapps\common\cs\bin\cs.exe'));
    await tick();
    expect(events, ['start:6']);
  });

  test('процесс без доступного пути находится по имени exe', () async {
    procs.add(const ProcInfo(pid: 9, name: 'GAME.EXE'));
    await tick();
    expect(events, ['start:9']);
  });

  test('сбой опроса не считается пропуском', () async {
    var fail = false;
    watcher = GameWatcher(
      target: const GameTarget(exe: r'C:\Games\X\game.exe'),
      listProcesses: () async => fail ? throw StateError('x') : List.of(procs),
      now: () => now,
      onExited: () => events.add('exit'),
    );
    watcher.start();
    procs.add(_game);
    await tick();
    fail = true;
    await tick();
    await tick();
    await tick();
    expect(events, isEmpty);
  });

  test('цель Steam: папка находится по appid', () {
    final steam = FakeSteam()..folders['730'] = r'C:\S\common\CS';
    final t = GameTarget.fromLaunch(const LaunchConfig(kind: LaunchKind.steam, target: '730'), steam);
    expect(t.folder, r'C:\S\common\CS');
    final t2 = GameTarget.fromLaunch(
        const LaunchConfig(kind: LaunchKind.steam, target: '730', gameExe: r'C:\a\b.exe'), steam);
    expect(t2.exe, r'C:\a\b.exe');
    expect(t2.folder, isEmpty);
  });
}
