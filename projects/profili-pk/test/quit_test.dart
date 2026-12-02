import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:profili_pk/engine/profile_runner.dart';
import 'package:profili_pk/engine/quit_command.dart';
import 'package:profili_pk/models/action_config.dart';
import 'package:profili_pk/models/profile.dart';
import 'package:profili_pk/platform/apis.dart';
import 'package:profili_pk/platform/fake/fakes.dart';
import 'package:profili_pk/platform/safe_paths.dart';
import 'package:profili_pk/state/app_controller.dart';
import 'package:profili_pk/ui/app.dart';

import 'support.dart';

const _balanced = '381b4222-f694-41f0-9685-ff5bb260df2e';

class _ThrowOnce extends QuitRequest {
  _ThrowOnce() : super('X');
  var _n = 0;
  @override
  Completer<bool> get answer {
    if (_n++ == 0) throw StateError('boom');
    return super.answer;
  }
}

void main() {
  group('--quit: разбор и ожидание', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('profili_quit'));
    tearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } on FileSystemException {
        // папку уберёт система
      }
    });

    test('разбор аргументов', () {
      expect(isQuitCommand(['--quit']), isTrue);
      expect(isQuitCommand(['--tray']), isFalse);
      expect(isQuitCommand([]), isFalse);
    });

    test('первого экземпляра нет: файл не пишем, сразу готово', () async {
      expect(await runQuitCommand(dataDir: dir, mutexExists: () => false), isTrue);
      expect(quitRequestFile(dir).existsSync(), isFalse);
    });

    test('экземпляр есть: пишем quit.request и ждём освобождения мьютекса', () async {
      var polls = 0;
      final ok = await runQuitCommand(
        dataDir: dir,
        mutexExists: () => ++polls < 4,
        poll: const Duration(milliseconds: 1),
      );
      expect(ok, isTrue);
      expect(quitRequestFile(dir).existsSync(), isTrue);
      expect(polls, 4);
    });

    test('мьютекс не освободился за таймаут: false', () async {
      final ok = await runQuitCommand(
        dataDir: dir,
        mutexExists: () => true,
        timeout: const Duration(milliseconds: 20),
        poll: const Duration(milliseconds: 5),
      );
      expect(ok, isFalse);
    });
  });

  group('--quit: контроллер', () {
    late Rig r;
    setUp(() => r = Rig());
    tearDown(() async {
      await r.settle();
      r.close();
    });

    test('quit.request: активный профиль откатывается без вопросов, onExit вызван, файл удалён', () async {
      var exited = 0;
      r.c.onExit = () async => exited++;
      await r.c.init();
      await r.c.saveProfile(powerProfile());
      await r.c.activate(r.c.byId('p1')!);
      quitRequestFile(r.dir).writeAsStringSync('quit');
      expect(await r.c.pollQuitRequest(), isTrue);
      expect(exited, 1);
      expect(r.w.power.active, _balanced);
      expect(r.requests.whereType<QuitRequest>(), isEmpty);
      expect(r.requests.whereType<ErrorsRequest>(), isEmpty);
      expect(quitRequestFile(r.dir).existsSync(), isFalse);
      expect(await r.c.pollQuitRequest(), isFalse);
    });

    test('startQuitWatch удаляет старый quit.request', () async {
      quitRequestFile(r.dir).writeAsStringSync('old');
      r.c.startQuitWatch(interval: const Duration(days: 1));
      expect(quitRequestFile(r.dir).existsSync(), isFalse);
    });

    test('тихий выход: ошибка отката пишется в last_errors.txt, окон нет, onExit вызван', () async {
      var exited = false;
      r.c.onExit = () async => exited = true;
      await r.c.init();
      await r.c.saveProfile(powerProfile());
      await r.c.activate(r.c.byId('p1')!);
      r.w.failOn.add("power.set");
      await r.c.quit(silent: true);
      expect(exited, isTrue);
      expect(r.requests.whereType<ErrorsRequest>(), isEmpty);
      expect(r.requests.whereType<QuitRequest>(), isEmpty);
      expect(lastErrorsFile(r.dir).existsSync(), isTrue);
    });

    test('тихий выход, пока открыт обычный вопрос «вернуть?»: отвечает «да»', () async {
      var exited = false;
      r.c.onExit = () async => exited = true;
      await r.c.init();
      await r.c.saveProfile(powerProfile());
      await r.c.activate(r.c.byId('p1')!);
      final q = r.c.quit();
      await until(() => r.requests.whereType<QuitRequest>().isNotEmpty);
      await r.c.quit(silent: true);
      await q;
      expect(exited, isTrue);
      expect(r.w.power.active, _balanced);
    });

    test('выход при открытом вопросе восстановления: «нет», журнал остаётся, recover не идёт', () async {
      final r1 = Rig(dir: r.dir, world: r.w);
      await r1.c.init();
      await r1.c.saveProfile(powerProfile());
      await r1.c.activate(r1.c.byId('p1')!);
      r1.c.dispose(); // «падение»: журнал остался
      final r2 = Rig(dir: r.dir, world: r.w);
      addTearDown(() => r2.c.dispose());
      var exited = false;
      r2.c.onExit = () async => exited = true;
      await r2.c.init();
      await until(() => r2.requests.whereType<RecoverRequest>().isNotEmpty);
      final req = r2.requests.whereType<RecoverRequest>().single;
      await r2.c.quit();
      expect(req.answer.isCompleted, isTrue);
      expect(await req.answer.future, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(exited, isTrue);
      expect(r2.w.power.active, highPower, reason: 'откат не должен выполняться');
      expect(r2.c.runner.journal.file.existsSync(), isTrue, reason: 'журнал остаётся');
    });
  });

  testWidgets('_enqueue: сбой обработки запроса даёт ответ «нет», очередь живёт дальше', (t) async {
    final rig = Rig(listen: false);
    addTearDown(rig.close);
    await t.pumpWidget(ProfiliApp(controller: rig.c));
    await t.pump();
    final bad = _ThrowOnce();
    rig.c.emit(bad);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pump();
    expect(bad.answer.isCompleted, isTrue);
    expect(await bad.answer.future, isFalse);
    final next = RecoverRequest('Работа');
    rig.c.emit(next);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Профиль «Работа» не был отменён. Вернуть как было?'), findsOneWidget);
  });

  group('close_apps: сообщения', () {
    late Directory dir;
    late FakeWorld w;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('profili_q2');
      w = FakeWorld();
    });
    tearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } on FileSystemException {
        // папку уберёт система
      }
    });

    ProfileRunner runner(Profile p) => ProfileRunner(
      platforms: w.platforms,
      dataDir: dir,
      sleep: (_) async {},
      profileLookup: (id) => id == p.id ? p : null,
    );

    test('bare-имя в профиле: откат не перезапускает, просит полный путь', () async {
      const chrome = r'C:\Apps\Chrome\chrome.exe';
      w.shell.existing.add(chrome);
      w.process.procs.add(const ProcInfo(pid: 5, name: 'chrome.exe', path: chrome));
      const prof = Profile(
        id: 'p1',
        name: 'T',
        actions: [
          CloseAppsConfig(apps: [AppEntry(exe: 'chrome.exe')]),
        ],
      );
      final run = runner(prof);
      expect((await run.activate(prof)).ok, isTrue);
      final back = await run.revert();
      expect(w.shell.opened, isEmpty);
      expect(back.errors.single.message, contains('укажи полный путь к программе в профиле'));
    });

    test('защищённый процесс: сообщение вместо молчания', () async {
      w.process.procs.add(const ProcInfo(pid: 9, name: 'explorer.exe', path: r'C:\Windows\explorer.exe'));
      const prof = Profile(
        id: 'p1',
        name: 'T',
        actions: [
          CloseAppsConfig(apps: [AppEntry(exe: 'explorer.exe')]),
        ],
      );
      final rep = await runner(prof).activate(prof);
      expect(rep.errors.single.message, contains('защищённый процесс — не закрываем'));
      expect(w.process.procs, isNotEmpty);
    });
  });

  test('safe_paths: хвостовые точки и пробелы не обходят запрет', () {
    expect(isInterpreter(r'C:\Windows\System32\cmd.exe.'), isTrue);
    expect(isInterpreter(r'C:\Windows\System32\cmd.exe '), isTrue);
    expect(isInterpreter(r'C:\x\PowerShell.exe. .'), isTrue);
    expect(launchPathError(r'C:\Windows\System32\cmd.exe.'), isNotNull);
    expect(launchPathError(r'C:\Games\game.exe '), isNull);
    expect(relaunchPathError(r'C:\Apps\a.exe.'), isNull);
    expect(relaunchPathError(r'C:\Apps\cmd.exe '), isNotNull);
  });
}
