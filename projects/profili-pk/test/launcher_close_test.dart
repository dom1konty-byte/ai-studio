import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:profili_pk/engine/journal.dart';
import 'package:profili_pk/engine/profile_runner.dart';
import 'package:profili_pk/models/action_config.dart';
import 'package:profili_pk/models/profile.dart';
import 'package:profili_pk/platform/apis.dart';
import 'package:profili_pk/platform/fake/fakes.dart';

const _steamExe = r'C:\Program Files (x86)\Steam\steam.exe';
const _epicExe = r'C:\Program Files (x86)\Epic Games\Launcher\Portal\Binaries\Win32\EpicGamesLauncher.exe';
const _steamProc = ProcInfo(pid: 50, name: 'steam.exe', path: _steamExe);
const _epicProc = ProcInfo(pid: 60, name: 'EpicGamesLauncher.exe', path: _epicExe);
const _otherSteamGame =
    ProcInfo(pid: 70, name: 'other.exe', path: r'D:\SteamLibrary\steamapps\common\Other\other.exe');

Profile _profile(LaunchKind k, {bool close = true}) => Profile(
      id: 'p1',
      name: 'Игра',
      actions: [LaunchConfig(kind: k, target: k == LaunchKind.steam ? '730' : 'abc', gameExe: r'C:\G\g.exe', closeLauncher: close)],
    );

void main() {
  var started = false;
  late ProfileRunner r2;
  late Directory dir;
  late FakeWorld w;
  var steamStubborn = false;

  ProfileRunner runner() => ProfileRunner(platforms: w.platforms, dataDir: dir, sleep: (_) async {});

  setUp(() {
    dir = Directory.systemTemp.createTempSync('profili_lc');
    w = FakeWorld();
    steamStubborn = false;
    started = false;
    w.shell.existing.add(_steamExe);
    w.shell.onOpen = (t) {
      if (t.startsWith('steam://') && !w.process.procs.any((p) => p.name == 'steam.exe')) {
        w.process.procs.add(_steamProc);
      }
      if (t.startsWith('com.epicgames') && !w.process.procs.any((p) => p.name == 'EpicGamesLauncher.exe')) {
        w.process.procs.add(_epicProc);
      }
      if (t == _steamExe && !steamStubborn) w.process.procs.removeWhere((p) => p.name == 'steam.exe');
    };
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('миграция: у старого профиля флаг включён', () {
    final c = LaunchConfig.fromJson({'type': 'launch', 'kind': 'steam', 'target': '730'});
    expect(c.closeLauncher, isTrue);
    expect(LaunchConfig.fromJson(c.toJson()).closeLauncher, isTrue);
    expect(LaunchConfig.fromJson({...c.toJson(), 'closeLauncher': false}).closeLauncher, isFalse);
  });

  test('Steam не был запущен: после «Вернуть» закрывается через -shutdown', () async {
    final r = runner();
    await r.activate(_profile(LaunchKind.steam));
    expect(w.process.procs.any((p) => p.name == 'steam.exe'), isTrue);
    await r.revert();
    await r.launcherDone();
    expect(w.shell.opened, contains('$_steamExe -shutdown'));
    expect(w.process.procs.any((p) => p.name == 'steam.exe'), isFalse);
  });

  test('Steam уже был запущен до профиля: не трогаем', () async {
    w.process.procs.add(_steamProc);
    final r = runner();
    await r.activate(_profile(LaunchKind.steam));
    await r.revert();
    await r.launcherDone();
    expect(w.shell.opened.where((s) => s.contains('-shutdown')), isEmpty);
    expect(w.process.procs.any((p) => p.name == 'steam.exe'), isTrue);
  });

  test('галочка выключена: не трогаем', () async {
    final r = runner();
    await r.activate(_profile(LaunchKind.steam, close: false));
    await r.revert();
    await r.launcherDone();
    expect(w.shell.opened.where((s) => s.contains('-shutdown')), isEmpty);
  });

  test('запущена другая игра Steam: не закрываем', () async {
    final r = runner();
    await r.activate(_profile(LaunchKind.steam));
    w.process.procs.add(_otherSteamGame);
    await r.revert();
    await r.launcherDone();
    expect(w.shell.opened.where((s) => s.contains('-shutdown')), isEmpty);
    expect(w.process.procs.any((p) => p.name == 'steam.exe'), isTrue);
  });

  test('Steam не закрылся за 20 с: оставляем, без terminate', () async {
    final r = runner();
    await r.activate(_profile(LaunchKind.steam));
    steamStubborn = true;
    await r.revert();
    await r.launcherDone();
    expect(w.process.procs.any((p) => p.name == 'steam.exe'), isTrue);
    expect(w.log, isNot(contains('proc.terminate')));
  });

  test('Epic: WM_CLOSE и процесс ушёл', () async {
    final r = runner();
    await r.activate(_profile(LaunchKind.epic));
    await r.revert();
    await r.launcherDone();
    expect(w.log, contains('proc.close'));
    expect(w.process.procs.any((p) => p.name == 'EpicGamesLauncher.exe'), isFalse);
  });

  test('Epic не закрылся за 15 с: оставляем, без terminate', () async {
    final r = runner();
    await r.activate(_profile(LaunchKind.epic));
    w.process.stubborn.add(60);
    await r.revert();
    await r.launcherDone();
    expect(w.process.procs.any((p) => p.name == 'EpicGamesLauncher.exe'), isTrue);
    expect(w.log, isNot(contains('proc.terminate')));
  });

  test('после сбоя: флаг берётся из журнала', () async {
    final r1 = runner();
    await r1.activate(_profile(LaunchKind.epic));
    final saved = await Journal(dir).load();
    expect(saved!.launcher, 'epic');
    expect(saved.launcherWasRunning, isFalse);
    final r2 = runner(); // «новый запуск программы»
    await r2.recover();
    await r2.launcherDone();
    expect(w.process.procs.any((p) => p.name == 'EpicGamesLauncher.exe'), isFalse);
  });

  test('новый профиль стартовал во время ожидания: лаунчер не закрыт', () async {
    final r = ProfileRunner(
        platforms: w.platforms,
        dataDir: dir,
        sleep: (_) async {
          if (w.process.procs.isNotEmpty) {
            // имитация: пока ждём, пользователь запускает новый профиль
            if (!started) {
              started = true;
              unawaited(r2.activate(_profile(LaunchKind.steam)));
            }
          }
        });
    r2 = r;
    steamStubborn = true;
    await r.activate(_profile(LaunchKind.steam));
    await r.revert();
    await r.launcherDone();
    expect(started, isTrue);
    expect(w.process.procs.any((p) => p.name == 'steam.exe'), isTrue);
  });

  test('профиль уже в очереди активации: лаунчер не закрывается', () async {
    final r = runner();
    await r.activate(_profile(LaunchKind.epic));
    final rev = r.revert();
    final act = r.activate(_profile(LaunchKind.epic));
    await rev;
    await r.launcherDone();
    await act;
    expect(w.log, isNot(contains('proc.close')));
  });

  test('A -> B без «Вернуть»: флаг лаунчера наследуется', () async {
    final r = runner();
    await r.activate(_profile(LaunchKind.steam));
    await r.activate(_profile(LaunchKind.steam));
    final saved = await Journal(dir).load();
    expect(saved!.launcherWasRunning, isFalse);
    await r.revert();
    await r.launcherDone();
    expect(w.shell.opened, contains('$_steamExe -shutdown'));
  });

  test('игра этого профиля ещё идёт: лаунчер не закрываем', () async {
    final r = runner();
    await r.activate(_profile(LaunchKind.epic));
    w.process.procs.add(const ProcInfo(pid: 90, name: 'g.exe', path: r'C:\G\g.exe'));
    await r.revert();
    await r.launcherDone();
    expect(w.log, isNot(contains('proc.close')));
    expect(w.process.procs.any((p) => p.name == 'EpicGamesLauncher.exe'), isTrue);
  });

  test('журнал старого формата читается: лаунчер не закрываем', () async {
    final s = Session.fromJson({'profileId': 'x', 'entries': []});
    expect(s.launcher, isNull);
    expect(s.launcherWasRunning, isTrue);
  });
}
