import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:profili_pk/models/action_config.dart';
import 'package:profili_pk/models/profile.dart';
import 'package:profili_pk/engine/game_watcher.dart';
import 'package:profili_pk/platform/apis.dart';
import 'package:profili_pk/state/app_controller.dart';

import 'support.dart';

const _balanced = '381b4222-f694-41f0-9685-ff5bb260df2e';

void main() {
  late Rig r;
  setUp(() => r = Rig());
  tearDown(() async {
    await r.settle();
    r.close();
  });

  test('применить: профиль активен, питание сменилось; вернуть: как было', () async {
    await r.c.init();
    await r.c.saveProfile(powerProfile());
    await r.c.activate(r.c.byId('p1')!);
    expect(r.c.activeId, 'p1');
    expect(r.w.power.active, highPower);
    await r.c.revert();
    expect(r.c.isActive, isFalse);
    expect(r.w.power.active, _balanced);
  });

  test('игра: вышла из игры -> настройки вернулись сами', () async {
    r.w.process.procs.add(const ProcInfo(pid: 5, name: 'game.exe', path: gameExe));
    await r.c.init();
    await r.c.saveProfile(gameProfile());
    await r.c.activate(r.c.byId('g1')!);
    expect(r.c.isActive, isTrue);
    expect(r.c.activeAutoRevert, isTrue);
    final wt = r.c.watcher!;
    await wt.tick(); // игра найдена
    r.w.process.procs.clear();
    for (var i = 0; i < GameWatcher.missLimit; i++) {
      await wt.tick(); // пропуски подряд = выход
    }
    await until(() => !r.c.isActive);
    expect(r.w.power.active, _balanced);
  });

  test('настройка «спросить»: вернётся после «да»', () async {
    r.w.process.procs.add(const ProcInfo(pid: 5, name: 'game.exe', path: gameExe));
    await r.c.init();
    await r.c.setAskOnGameExit(true);
    await r.c.saveProfile(gameProfile());
    await r.c.activate(r.c.byId('g1')!);
    final wt = r.c.watcher!;
    await wt.tick();
    r.w.process.procs.clear();
    for (var i = 0; i < GameWatcher.missLimit; i++) {
      await wt.tick();
    }
    await until(() => r.requests.whereType<GameExitRequest>().isNotEmpty);
    expect(r.c.isActive, isTrue); // пока не отвечено — активен
    r.requests.whereType<GameExitRequest>().first.answer.complete(true);
    await until(() => !r.c.isActive);
    expect(r.w.power.active, _balanced);
  });

  test('ошибка действия попадает в список «что не получилось»', () async {
    r.w.failOn.add('power.set');
    await r.c.init();
    await r.c.saveProfile(powerProfile());
    await r.c.activate(r.c.byId('p1')!);
    await until(() => r.requests.whereType<ErrorsRequest>().isNotEmpty);
    final e = r.requests.whereType<ErrorsRequest>().single;
    expect(e.errors.single.kind, 'power');
    expect(r.c.isActive, isTrue);
  });

  test('восстановление при старте: спросили, «да» -> вернули', () async {
    await r.c.init();
    await r.c.saveProfile(powerProfile());
    await r.c.activate(r.c.byId('p1')!);
    expect(r.w.power.active, highPower);
    // «Сбой»: программа закрылась без отката, мир остался как есть.
    final r2 = Rig(dir: r.dir, world: r.w);
    await r2.c.init();
    await until(() => r2.requests.whereType<RecoverRequest>().isNotEmpty);
    final q = r2.requests.whereType<RecoverRequest>().single;
    expect(q.profileName, 'Работа');
    q.answer.complete(true);
    await until(() => r2.w.power.active == _balanced);
    expect(r2.c.isActive, isFalse);
    r2.c.dispose();
  });

  test('восстановление: «нет» -> журнал забыт, ничего не менялось', () async {
    await r.c.init();
    await r.c.saveProfile(powerProfile());
    await r.c.activate(r.c.byId('p1')!);
    final r2 = Rig(dir: r.dir, world: r.w);
    await r2.c.init();
    await until(() => r2.requests.whereType<RecoverRequest>().isNotEmpty);
    r2.requests.whereType<RecoverRequest>().single.answer.complete(false);
    await until(() => !r.c.runner.journal.file.existsSync());
    expect(r2.w.power.active, highPower);
    r2.c.dispose();
  });

  test('выход из программы сначала откатывает профиль', () async {
    var exited = false;
    r.c.onExit = () async => exited = true;
    await r.c.init();
    await r.c.saveProfile(powerProfile());
    await r.c.activate(r.c.byId('p1')!);
    final q = r.c.quit();
    await until(() => r.requests.whereType<QuitRequest>().isNotEmpty);
    r.requests.whereType<QuitRequest>().single.answer.complete(true);
    await q;
    expect(exited, isTrue);
    expect(r.w.power.active, _balanced);
  });

  test('горячая клавиша запускает профиль, «Вернуть» откатывает', () async {
    await r.c.init();
    await r.c.saveProfile(powerProfile(hotkey: 'Ctrl+Alt+1'));
    await r.c.setRevertHotkey('Ctrl+Alt+0');
    expect(r.hotkeys.bound.values, containsAll(['Ctrl+Alt+1', 'Ctrl+Alt+0']));
    final id = r.hotkeys.bound.entries.firstWhere((e) => e.value == 'Ctrl+Alt+1').key;
    r.hotkeys.press(id);
    await until(() => r.c.isActive);
    final rid = r.hotkeys.bound.entries.firstWhere((e) => e.value == 'Ctrl+Alt+0').key;
    r.hotkeys.press(rid);
    await until(() => !r.c.isActive);
  });

  test('занятое сочетание: ошибка; повтор внутри программы отклоняется', () async {
    r.hotkeys.busy.add('Ctrl+Alt+9');
    await r.c.init();
    await r.c.saveProfile(powerProfile(hotkey: 'Ctrl+Alt+9'));
    expect(r.c.hotkeyErrors['p1'], contains('занято'));
    expect(await r.c.setRevertHotkey('Ctrl+Alt+9'), contains('Работа'));
  });

  test('профили и настройки сохраняются между запусками', () async {
    await r.c.init();
    await r.c.saveProfile(powerProfile());
    await r.c.setAskOnGameExit(true);
    final r2 = Rig(dir: r.dir, world: r.w);
    await r2.c.init();
    expect(r2.c.profiles.map((p) => p.name), contains('Работа'));
    expect(r2.c.settings.askOnGameExit, isTrue);
    r2.c.dispose();
  });

  test('автозапуск пишет путь в API', () async {
    r.c.setAutostart(true);
    expect(r.autostart.enabled, isTrue);
    expect(r.autostart.path, r'C:\App\profili_pk.exe');
  });

  test('R1: «Вернуть» во время применения — откат сразу после него, watcher не живёт', () async {
    r.w.process.procs.add(const ProcInfo(pid: 5, name: 'game.exe', path: gameExe));
    await r.c.init();
    final p = const Profile(id: 'g2', name: 'Игра', actions: [
      CloseAppsConfig(apps: [AppEntry(exe: 'nothing.exe')]),
      PowerConfig(guid: highPower),
      LaunchConfig(kind: LaunchKind.exe, target: gameExe),
    ]);
    final gate = Completer<void>();
    r.w.process.gate = gate; // применение «зависло» на чтении списка процессов
    final act = r.c.activate(p);
    await until(() => r.c.busyId != null);
    await r.c.revert(); // встал в очередь
    expect(r.c.isActive, isFalse); // применение ещё не дошло до сессии
    gate.complete();
    await act;
    await r.settle();
    expect(r.c.isActive, isFalse);
    expect(r.c.watcher, isNull);
    expect(r.w.power.active, _balanced);
  });

  test('R7: выход, «Нет» — профиль остаётся, журнал остаётся, горячие клавиши отключены, activate игнорируется',
      () async {
    var exited = false;
    r.c.onExit = () async => exited = true;
    await r.c.init();
    await r.c.saveProfile(powerProfile());
    await r.c.saveProfile(powerProfile(id: 'p2', name: 'Другой'));
    await r.c.activate(r.c.byId('p1')!);
    final q = r.c.quit();
    await until(() => r.requests.whereType<QuitRequest>().isNotEmpty);
    expect(r.hotkeys.disposed, isTrue); // клавиши отключены до вопроса
    await r.c.activate(r.c.byId('p2')!); // игнорируется
    expect(r.c.activeId, 'p1');
    r.requests.whereType<QuitRequest>().single.answer.complete(false);
    await q;
    expect(exited, isTrue);
    expect(r.w.power.active, highPower);
    expect(r.c.runner.journal.file.existsSync(), isTrue);
  });

  test('R7: ошибка отката при выходе показывается', () async {
    r.c.onExit = () async {};
    await r.c.init();
    await r.c.saveProfile(powerProfile());
    await r.c.activate(r.c.byId('p1')!);
    r.w.failOn.add('power.set');
    final q = r.c.quit();
    await until(() => r.requests.whereType<QuitRequest>().isNotEmpty);
    r.requests.whereType<QuitRequest>().single.answer.complete(true);
    await until(() => r.requests.whereType<ErrorsRequest>().isNotEmpty);
    r.requests.whereType<ErrorsRequest>().single.done.complete();
    await q;
  });

  test('R8: пока висит вопрос про восстановление, профили неактивны; «нет» стирает только свой журнал', () async {
    await r.c.init();
    await r.c.saveProfile(powerProfile());
    await r.c.saveProfile(powerProfile(id: 'p2', name: 'Другой'));
    await r.c.activate(r.c.byId('p1')!);
    final r2 = Rig(dir: r.dir, world: r.w);
    await r2.c.init();
    await until(() => r2.requests.whereType<RecoverRequest>().isNotEmpty);
    expect(r2.c.busy, isTrue);
    await r2.c.activate(r2.c.byId('p2')!); // заблокировано
    expect(r2.c.isActive, isFalse);
    expect(r2.c.runner.journal.file.existsSync(), isTrue);
    await r2.c.revert(); // тоже заблокировано
    expect(r.w.power.active, highPower);
    r2.requests.whereType<RecoverRequest>().single.answer.complete(false);
    await until(() => !r2.c.busy);
    expect(r2.c.runner.journal.file.existsSync(), isFalse);
    r2.c.dispose();
  });

  test('R13: dispose отвечает «нет» на висящие вопросы и отключает клавиши', () async {
    final r3 = Rig(world: r.w);
    await r3.c.init();
    final req = GameExitRequest('X');
    r3.c.emit(req);
    r3.c.dispose();
    expect(await req.answer.future, isFalse);
    expect(r3.hotkeys.disposed, isTrue);
    r3.c.emit(RecoverRequest('Y')); // после dispose не падает
  });
}
