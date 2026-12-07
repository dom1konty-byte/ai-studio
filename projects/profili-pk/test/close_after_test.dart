import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:profili_pk/actions/open_apps_action.dart';
import 'package:profili_pk/engine/game_watcher.dart';
import 'package:profili_pk/engine/profile_runner.dart';
import 'package:profili_pk/engine/profile_store.dart';
import 'package:profili_pk/models/action_config.dart';
import 'package:profili_pk/models/profile.dart';
import 'package:profili_pk/models/templates.dart';
import 'package:profili_pk/platform/apis.dart';
import 'package:profili_pk/platform/fake/fakes.dart';
import 'package:profili_pk/ui/profile_editor.dart';

import 'support.dart';

const chrome = r'C:\Program Files\Google\Chrome\Application\chrome.exe';
const tool = r'C:\Tools\tool.exe';
const aumid = 'OpenAI.ChatGPT_2p2nqsd0c76g0!App';
const env = {'ProgramFiles': r'C:\Program Files', 'SystemRoot': r'C:\Windows'};
const store = r'C:\Program Files\WindowsApps\OpenAI.ChatGPT_1.2.3.0_x64__2p2nqsd0c76g0\ChatGPT.exe';
const foreignStore = r'C:\Program Files\WindowsApps\OpenAI.ChatGPTEvil_1.0_x64__abc\evil.exe';
const lookalike = r'C:\Program Files\WindowsApps\Other\OpenAI.ChatGPT_1.0\x.exe';

const cfg = OpenAppsConfig(apps: [
  OpenEntry(name: 'Chrome', kind: OpenKind.exe, target: chrome),
  OpenEntry(name: 'Tool', kind: OpenKind.exe, target: tool),
  OpenEntry(name: 'ChatGPT', kind: OpenKind.store, target: aumid),
  OpenEntry(name: 'Сайт', kind: OpenKind.url, target: 'https://claude.ai/'),
]);

OpenAppsAction _act(FakeWorld w, OpenAppsConfig c, {int ownPid = 1}) =>
    OpenAppsAction(c, w.process, w.shell, (_) async {}, envOverride: env, ownPid: ownPid);

void main() {
  test('по умолчанию галочка включена (и без поля в JSON)', () {
    expect(const OpenAppsConfig().closeAfter, isTrue);
    expect(OpenAppsConfig.fromJson({'type': 'openApps', 'apps': []}).closeAfter, isTrue);
    expect(OpenAppsConfig.fromJson({'type': 'openApps', 'apps': [], 'closeAfter': false}).closeAfter, isFalse);
  });

  test('закрываются все из списка, включая открытые до профиля; чужое не трогаем', () async {
    final w = FakeWorld();
    w.process.procs.addAll(const [
      ProcInfo(pid: 10, name: 'chrome.exe', path: chrome),
      ProcInfo(pid: 11, name: 'tool.exe', path: tool),
      ProcInfo(pid: 12, name: 'other.exe', path: r'C:\X\other.exe'),
    ]);
    final a = _act(w, cfg);
    await a.revert({});
    expect(w.process.procs.map((p) => p.pid), [12]);
    expect(w.log.where((l) => l == 'proc.terminate'), isEmpty);
  });

  test('галочка выключена: ничего не закрывает', () async {
    final w = FakeWorld();
    w.process.procs.add(const ProcInfo(pid: 10, name: 'chrome.exe', path: chrome));
    await _act(w, const OpenAppsConfig(closeAfter: false, apps: [OpenEntry(name: 'c', kind: OpenKind.exe, target: chrome)]))
        .revert({});
    expect(w.process.procs, hasLength(1));
  });

  test('не закрылась за 10 с: ошибка в отчёте, без принудительного завершения', () async {
    final w = FakeWorld();
    w.process.procs.add(const ProcInfo(pid: 10, name: 'chrome.exe', path: chrome));
    w.process.stubborn.add(10);
    var sleeps = 0;
    final a = OpenAppsAction(cfg, w.process, w.shell, (_) async => sleeps++, envOverride: env, ownPid: 1);
    await expectLater(a.revert({}), throwsA(isA<StateError>()));
    expect(sleeps, 20);
    expect(w.log.where((l) => l == 'proc.terminate'), isEmpty);
    expect(w.process.procs, hasLength(1));
  });

  test('Store: только свой пакет по префиксу, чужой и «двойник» не трогаем', () async {
    final w = FakeWorld();
    w.process.procs.addAll(const [
      ProcInfo(pid: 20, name: 'ChatGPT.exe', path: store),
      ProcInfo(pid: 21, name: 'evil.exe', path: foreignStore),
      ProcInfo(pid: 22, name: 'x.exe', path: lookalike),
      ProcInfo(pid: 23, name: 'n.exe', path: ''),
    ]);
    await _act(w, cfg).revert({});
    expect(w.process.procs.map((p) => p.pid), [21, 22, 23]);
    expect(OpenAppsAction.storePrefix(aumid), 'OpenAI.ChatGPT');
    expect(OpenAppsAction.storePrefix('NoUnderscore!App'), isNull);
  });

  test('WindowsApps без записи Store в профиле — защищено; своя программа и системные тоже', () async {
    final w = FakeWorld();
    w.process.procs.addAll(const [
      ProcInfo(pid: 20, name: 'ChatGPT.exe', path: store),
      ProcInfo(pid: 1, name: 'tool.exe', path: tool), // «сама программа»
      ProcInfo(pid: 30, name: 'explorer.exe', path: r'C:\Windows\explorer.exe'),
    ]);
    const only = OpenAppsConfig(apps: [
      OpenEntry(name: 'Tool', kind: OpenKind.exe, target: tool),
      OpenEntry(name: 'Explorer', kind: OpenKind.exe, target: r'C:\Windows\explorer.exe'),
    ]);
    await _act(w, only).revert({});
    expect(w.process.procs.map((p) => p.pid), [20, 1, 30]);
  });

  test('конфликт двух списков: программа из «закрыть» не закрывается и не перезапускается', () async {
    final w = FakeWorld();
    w.shell.existing.addAll([chrome, tool]);
    w.process.procs.addAll(const [
      ProcInfo(pid: 10, name: 'chrome.exe', path: chrome), // была открыта до профиля, в обоих списках
      ProcInfo(pid: 11, name: 'tool.exe', path: tool), // была открыта, только в «закрыть»
    ]);
    w.shell.onOpen = (t) {
      if (t == tool) w.process.procs.add(const ProcInfo(pid: 99, name: 'tool.exe', path: tool));
      if (t == chrome) w.process.procs.add(const ProcInfo(pid: 98, name: 'chrome.exe', path: chrome));
    };
    final dir = Directory.systemTemp.createTempSync('close_conflict');
    addTearDown(() => dir.deleteSync(recursive: true));
    final r = ProfileRunner(platforms: w.platforms, dataDir: dir, sleep: (_) async {});
    const p = Profile(id: 'p', name: 'П', actions: [
      CloseAppsConfig(apps: [AppEntry(exe: chrome), AppEntry(exe: tool)]),
      OpenAppsConfig(apps: [OpenEntry(name: 'Chrome', kind: OpenKind.exe, target: chrome)]),
    ]);
    final rep = await r.activate(p);
    expect(rep.ok, isTrue, reason: '${rep.errors}');
    // профиль закрыл chrome, tool, потом открыл chrome заново
    expect(w.process.procs.where((x) => x.name == 'chrome.exe'), hasLength(1));
    final rep2 = await r.revert();
    expect(rep2.ok, isTrue, reason: '${rep2.errors}');
    // chrome остался открытым (как до профиля), tool перезапущен
    expect(w.process.procs.where((x) => x.name == 'chrome.exe'), hasLength(1));
    expect(w.process.procs.where((x) => x.name == 'tool.exe'), hasLength(1));
    expect(w.shell.opened.where((o) => o == tool), hasLength(1));
  });

  test('порядок отката: сначала закрыть открытое профилем, потом перезапустить закрытое', () async {
    final w = FakeWorld();
    w.shell.existing.addAll([chrome, tool]);
    w.process.procs.add(const ProcInfo(pid: 11, name: 'tool.exe', path: tool));
    w.shell.onOpen = (t) {
      if (t == chrome) w.process.procs.add(const ProcInfo(pid: 10, name: 'chrome.exe', path: chrome));
      if (t == tool) w.process.procs.add(const ProcInfo(pid: 12, name: 'tool.exe', path: tool));
    };
    final dir = Directory.systemTemp.createTempSync('close_order');
    addTearDown(() => dir.deleteSync(recursive: true));
    final r = ProfileRunner(platforms: w.platforms, dataDir: dir, sleep: (_) async {});
    const p = Profile(id: 'p', name: 'П', actions: [
      CloseAppsConfig(apps: [AppEntry(exe: tool)]),
      OpenAppsConfig(apps: [OpenEntry(name: 'Chrome', kind: OpenKind.exe, target: chrome)]),
    ]);
    await r.activate(p);
    w.log.clear();
    await r.revert();
    expect(w.log.indexOf('proc.close'), lessThan(w.log.lastIndexOf('shell.open')));
    expect(w.process.procs.map((x) => x.name), ['tool.exe']);
  });

  group('миграция галочки', () {
    test('включается у существующих профилей один раз', () async {
      final dir = Directory.systemTemp.createTempSync('close_mig');
      const old = OpenAppsConfig(closeAfter: false, apps: [OpenEntry(name: 'T', kind: OpenKind.exe, target: tool)]);
      const prof = Profile(id: 'a', name: 'Старый', actions: [old]);
      await ProfileStore(dir).save(defaultGroups(withDefaults: false), [prof]);
      final rig = Rig(dir: dir, migrate: true, listen: false);
      addTearDown(rig.close);
      await rig.c.init();
      await rig.c.migration;
      expect(rig.c.byId('a')!.actions.whereType<OpenAppsConfig>().single.closeAfter, isTrue);
      expect(rig.c.settings.closeMigrated, isTrue);
      final saved = await ProfileStore(dir).load();
      expect(saved.profiles.single.actions.whereType<OpenAppsConfig>().single.closeAfter, isTrue);
      final j = jsonDecode(File('${dir.path}/settings.json').readAsStringSync()) as Map;
      expect(j['closeMigrated'], isTrue);

      // пользователь выключил галочку; следующий запуск её не трогает
      await ProfileStore(dir).save(defaultGroups(withDefaults: false), [prof]);
      final rig2 = Rig(dir: dir, migrate: true, listen: false);
      addTearDown(rig2.c.dispose);
      await rig2.c.init();
      await rig2.c.migration;
      expect(rig2.c.byId('a')!.actions.whereType<OpenAppsConfig>().single.closeAfter, isFalse);
    });
  });

  test('игра: после выхода автоматический откат закрывает программы «Открыть программы»', () async {
    final rig = Rig();
    addTearDown(rig.close);
    rig.w.process.procs.addAll(const [
      ProcInfo(pid: 5, name: 'game.exe', path: gameExe),
      ProcInfo(pid: 10, name: 'chrome.exe', path: chrome),
    ]);
    await rig.c.init();
    const p = Profile(id: 'g1', name: 'Игра', actions: [
      OpenAppsConfig(apps: [OpenEntry(name: 'Chrome', kind: OpenKind.exe, target: chrome)]),
      LaunchConfig(kind: LaunchKind.exe, target: gameExe),
    ]);
    await rig.c.saveProfile(p);
    await rig.c.activate(rig.c.byId('g1')!);
    expect(rig.c.activeAutoRevert, isTrue);
    final wt = rig.c.watcher!;
    await wt.tick();
    rig.w.process.procs.removeWhere((x) => x.name == 'game.exe');
    for (var i = 0; i < GameWatcher.missLimit; i++) {
      await wt.tick();
    }
    await until(() => !rig.c.isActive);
    await rig.settle();
    expect(rig.w.process.procs, isEmpty);
  });

  testWidgets('редактор: галочка «Закрыть их» включена по умолчанию', (t) async {
    t.view.physicalSize = const Size(900, 600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final rig = Rig(listen: false);
    addTearDown(rig.close);
    rig.c.groups = defaultGroups(withDefaults: false);
    const p = Profile(id: 'w', name: 'Р', actions: [AudioConfig(), OpenAppsConfig()]);
    rig.c.profiles = [p];
    await t.pumpWidget(MaterialApp(home: ProfileEditor(controller: rig.c, profile: p)));
    for (var i = 0; i < 20; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump();
    }
    await t.scrollUntilVisible(find.text('Открыть программы'), 300, scrollable: find.byType(Scrollable).first);
    await t.tap(find.text('Открыть программы'));
    for (var i = 0; i < 20 && find.byKey(const Key('open-close-after')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.scrollUntilVisible(find.byKey(const Key('open-close-after')), 200, scrollable: find.byType(Scrollable).first);
    expect(t.widget<CheckboxListTile>(find.byKey(const Key('open-close-after'))).value, isTrue);
  });
}
