import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:profili_pk/engine/journal.dart';
import 'package:profili_pk/engine/profile_runner.dart';
import 'package:profili_pk/engine/profile_store.dart';
import 'package:profili_pk/models/action_config.dart';
import 'package:profili_pk/models/profile.dart';
import 'package:profili_pk/platform/apis.dart';
import 'package:profili_pk/platform/fake/fakes.dart';

const _high = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c';
const _game = r'C:\G\game.exe';

Profile _full({bool force = false}) => Profile(
      id: 'p1',
      name: 'Игра',
      actions: [
        // порядок в списке намеренно «неправильный»
        const LaunchConfig(kind: LaunchKind.exe, target: _game),
        const AudioConfig(deviceId: 'headset', volume: 90, mute: false),
        const DisplayConfig(width: 1280, height: 720, hz: 60),
        CloseAppsConfig(apps: [AppEntry(exe: r'C:\Apps\chat.exe', args: '--min', force: force)]),
        const PowerConfig(guid: _high),
        const PriorityConfig(high: true),
        const DndHintConfig(),
      ],
    );

void main() {
  late Directory dir;
  late FakeWorld w;

  ProfileRunner runner({Directory? d}) =>
      ProfileRunner(platforms: w.platforms, dataDir: d ?? dir, sleep: (_) async {});

  setUp(() {
    dir = Directory.systemTemp.createTempSync('profili_test');
    w = FakeWorld();
    w.shell.existing.addAll([_game, r'C:\Apps\chat.exe']);
    w.process.procs.addAll(const [
      ProcInfo(pid: 10, name: 'chat.exe', path: r'C:\Apps\chat.exe'),
      ProcInfo(pid: 11, name: 'other.exe', path: r'C:\Apps\other.exe'),
    ]);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('полный порядок: питание, программы, экран, звук, запуск, приоритет', () async {
    final r = ProfileRunner(platforms: w.platforms, dataDir: dir, sleep: (_) async {});
    final rep = await r.activate(_full());
    expect(rep.ok, isTrue, reason: '${rep.errors}');
    expect(w.log, [
      'power.set',
      'proc.close',
      'display.apply',
      'audio.default',
      'audio.volume',
      'audio.mute',
      'shell.open',
    ]);
    expect(w.display.currentMode, const DisplayMode(1280, 720, 60));
    expect(w.audio.defaultId, 'headset');
    expect(r.activeName, 'Игра');

    w.process.procs.add(const ProcInfo(pid: 777, name: 'game.exe', path: _game));
    await r.applyPriority(777);
    expect(w.process.priorities[777], isTrue);

    w.log.clear();
    final back = await r.revert();
    expect(back.ok, isTrue, reason: '${back.errors}');
    expect(w.log, [
      'proc.priority.normal',
      'audio.volume',
      'audio.default',
      'display.restore',
      'shell.open', // программа запущена заново
      'power.set',
    ]);
    expect(w.display.currentMode, const DisplayMode(1920, 1080, 60));
    expect(w.audio.defaultId, 'speakers');
    expect(w.audio.volume['headset'], 30);
    expect(w.power.active, '381b4222-f694-41f0-9685-ff5bb260df2e');
    expect(w.shell.opened.last, r'C:\Apps\chat.exe --min');
    expect(File('${dir.path}/session.json').existsSync(), isFalse);
  });

  test('повторный откат ничего не делает', () async {
    final r = ProfileRunner(platforms: w.platforms, dataDir: dir, sleep: (_) async {});
    await r.activate(_full());
    await r.revert();
    w.log.clear();
    final again = await r.revert();
    expect(again.ok, isTrue);
    expect(w.log, isEmpty);
    expect(r.isActive, isFalse);
  });

  test('ошибка одного действия не ломает остальные', () async {
    w.failOn.add('display.apply');
    final r = ProfileRunner(platforms: w.platforms, dataDir: dir, sleep: (_) async {});
    final rep = await r.activate(_full());
    expect(rep.errors.map((e) => e.kind), ['display']);
    expect(w.audio.defaultId, 'headset');
    expect(w.shell.opened, contains(_game));
    expect(w.power.active, _high);
    w.failOn.clear();
    await r.revert();
    expect(w.power.active, '381b4222-f694-41f0-9685-ff5bb260df2e');
    expect(w.audio.defaultId, 'speakers');
  });

  test('программа не закрылась без force: ошибка, при force — завершена', () async {
    w.process.stubborn.add(10);
    var r = ProfileRunner(platforms: w.platforms, dataDir: dir, sleep: (_) async {});
    var rep = await r.activate(_full());
    expect(rep.errors.single.kind, 'closeApps');
    expect(w.log.contains('proc.terminate'), isFalse);
    await r.revert();

    w.log.clear();
    r = ProfileRunner(platforms: w.platforms, dataDir: dir, sleep: (_) async {});
    rep = await r.activate(_full(force: true));
    expect(rep.ok, isTrue, reason: '${rep.errors}');
    expect(w.log.contains('proc.terminate'), isTrue);
  });

  test('один активный профиль: новый сначала откатывает старый', () async {
    final r = ProfileRunner(platforms: w.platforms, dataDir: dir, sleep: (_) async {});
    await r.activate(_full());
    await r.activate(const Profile(id: 'p2', name: 'Кино', actions: [AudioConfig(volume: 20)]));
    expect(r.activeName, 'Кино');
    expect(w.display.currentMode, const DisplayMode(1920, 1080, 60));
    expect(w.audio.defaultId, 'speakers');
    expect(w.audio.volume['speakers'], 20);
  });

  test('журнал и восстановление после «падения»', () async {
    await ProfileRunner(platforms: w.platforms, dataDir: dir, sleep: (_) async {}).activate(_full());
    // программа «упала»: новый запуск с той же папкой
    final r2 = ProfileRunner(
        platforms: w.platforms,
        dataDir: dir,
        sleep: (_) async {},
        profileLookup: (id) => id == 'p1' ? _full() : null);
    final pending = await r2.pendingSession();
    expect(pending, isNotNull);
    expect(pending!.profileName, 'Игра');
    expect(pending.entries.map((e) => e.status).toSet(), {EntryStatus.applied});
    final rep = await r2.recover();
    expect(rep.ok, isTrue, reason: '${rep.errors}');
    expect(w.display.currentMode, const DisplayMode(1920, 1080, 60));
    expect(w.audio.defaultId, 'speakers');
    expect(w.power.active, '381b4222-f694-41f0-9685-ff5bb260df2e');
    expect(await r2.pendingSession(), isNull);
    expect(File('${dir.path}/session.json').existsSync(), isFalse);
  });

  test('падение посреди применения: статус applying откатывается', () async {
    // журнал вручную: экран уже изменён, статус applying
    w.display.currentMode = const DisplayMode(1280, 720, 60);
    final s = Session(profileId: 'p', profileName: 'X', autoRevert: true);
    s.entries.add(JournalEntry(
      config: const DisplayConfig(width: 1280, height: 720, hz: 60),
      before: {'device': r'\\.\DISPLAY1', 'width': 1920, 'height': 1080, 'hz': 60},
    ));
    await Journal(dir).save(s);
    expect(jsonDecode(File('${dir.path}/session.json').readAsStringSync())['entries'][0]['status'], 'applying');
    final r = runner();
    await r.recover();
    expect(w.display.currentMode, const DisplayMode(1920, 1080, 60));
    expect(File('${dir.path}/session.json.tmp').existsSync(), isFalse);
  });

  test('«Нет» в диалоге восстановления: журнал забыт, ничего не откатывается', () async {
    await ProfileRunner(platforms: w.platforms, dataDir: dir, sleep: (_) async {}).activate(_full());
    final r2 = ProfileRunner(platforms: w.platforms, dataDir: dir, sleep: (_) async {});
    w.log.clear();
    final pending = (await r2.pendingSession())!;
    expect(await r2.discardPending(pending), isTrue);
    expect(w.log, isEmpty);
    expect(await r2.pendingSession(), isNull);
  });

  test('ProfileStore: сохранение, шаблоны по умолчанию, битый файл', () async {
    final store = ProfileStore(dir);
    final fresh = await store.load();
    expect(fresh.groups.map((g) => g.name), ['Игры', 'Работа', 'Кино']);
    expect(fresh.profiles.map((p) => p.name), ['Работа', 'Кино']);
    await store.save(fresh.groups, [_full()]);
    final loaded = await store.load();
    expect(loaded.profiles.single.actions.length, 7);
    File('${dir.path}/profiles.json').writeAsStringSync('{ битый');
    expect((await store.load()).groups.length, 3);
    expect(dir.listSync().any((e) => e.path.contains('profiles.json.bad-')), isTrue);
  });
}
