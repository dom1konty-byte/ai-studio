import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:profili_pk/models/action_config.dart';
import 'package:profili_pk/models/profile.dart';
import 'package:profili_pk/platform/apis.dart';
import 'package:profili_pk/platform/heavy_apps.dart';
import 'package:profili_pk/state/app_controller.dart';
import 'package:profili_pk/ui/app.dart';

import 'support.dart';

const mb = 1024 * 1024;
const chrome = r'C:\Program Files\Google\Chrome\Application\chrome.exe';
const editor = r'C:\Tools\editor.exe';
const small = r'C:\Tools\small.exe';
const env = {'SystemRoot': r'C:\Windows'};

ProcUsage u(int pid, String path, int mem, [double cpu = 0]) =>
    ProcUsage(pid: pid, name: path.split(r'\').last, path: path, memBytes: mem, cpuPercent: cpu);

Profile heavyProfile() => const Profile(
      id: 'g1',
      name: 'Игра',
      actions: [
        PowerConfig(guid: highPower),
        LaunchConfig(kind: LaunchKind.exe, target: gameExe),
        HeavyCloseConfig(),
      ],
    );

/// Профиль, процессы и замеры в «мире».
void seed(Rig r) {
  r.w.shell.existing.addAll([chrome, editor]);
  final procs = [
    ProcInfo(pid: 10, name: 'chrome.exe', path: chrome),
    ProcInfo(pid: 11, name: 'chrome.exe', path: chrome),
    ProcInfo(pid: 12, name: 'editor.exe', path: editor),
    ProcInfo(pid: 5, name: 'game.exe', path: gameExe),
  ];
  r.w.process.procs.addAll(procs);
  r.w.process.windowed.addAll([10, 12]);
  r.w.process.usages = [
    u(10, chrome, 900 * mb, 5),
    u(11, chrome, 900 * mb, 8),
    u(12, editor, 200 * mb, 2),
    u(5, gameExe, 3000 * mb, 40),
  ];
}

Future<HeavyAppsRequest> nextHeavy(Rig r) async {
  await until(() => r.requests.any((q) => q is HeavyAppsRequest));
  return r.requests.whereType<HeavyAppsRequest>().first;
}

void main() {
  group('группировка и топ-5', () {
    test('Chrome — сумма процессов, окно есть хотя бы у одного', () {
      final res = buildHeavyList([u(1, chrome, 900 * mb, 5), u(2, chrome, 900 * mb, 8)], {1}, env: env, ownPid: 99);
      expect(res, hasLength(1));
      expect(res.single.name, 'chrome.exe');
      expect(res.single.pids, [1, 2]);
      expect(res.single.memBytes, 1800 * mb);
      expect(res.single.cpuPercent, 13);
      expect(res.single.usageText, '≈ 1,8 ГБ · 13%');
    });

    test('не больше 5, самые тяжёлые первыми', () {
      final all = [for (var i = 1; i <= 8; i++) u(i, 'C:\\Apps\\a$i.exe', i * 100 * mb)];
      final res = buildHeavyList(all, {for (var i = 1; i <= 8; i++) i}, env: env, ownPid: 99);
      expect(res.map((a) => a.name), ['a8.exe', 'a7.exe', 'a6.exe', 'a5.exe', 'a4.exe']);
    });

    test('процессор тоже влияет на порядок', () {
      final res = buildHeavyList(
          [u(1, r'C:\A\mem.exe', 600 * mb), u(2, r'C:\A\cpu.exe', 10 * mb, 40)], {1, 2}, env: env, ownPid: 99);
      expect(res.first.name, 'cpu.exe');
    });

    test('без системных, защищённых, лаунчеров, самой программы, игры и программ без окон', () {
      final usage = [
        u(1, r'C:\Windows\System32\svchost.exe', 900 * mb),
        u(2, r'C:\Windows\notepad.exe', 900 * mb),
        u(3, r'C:\Apps\explorer.exe', 900 * mb),
        u(4, r'C:\Program Files (x86)\Steam\steam.exe', 900 * mb),
        u(5, r'C:\App\profili_pk.exe', 900 * mb),
        u(6, r'C:\Other\me.exe', 900 * mb),
        u(7, gameExe, 900 * mb),
        u(8, r'C:\Apps\service.exe', 900 * mb),
        u(9, '', 900 * mb),
        u(10, r'C:\Apps\good.exe', 100 * mb),
      ];
      final res = buildHeavyList(usage, {1, 2, 3, 4, 5, 6, 7, 9, 10},
          env: env, ownPid: 6, game: (p) => p.path == gameExe);
      expect(res.map((a) => a.name), ['good.exe']);
    });

    test('галочки по умолчанию: больше 500 МБ или больше 10% процессора', () {
      HeavyApp a(int mem, double cpu) => HeavyApp(name: 'x', path: 'p', pids: [1], memBytes: mem, cpuPercent: cpu);
      expect(a(600 * mb, 0).heavy, isTrue);
      expect(a(100 * mb, 12).heavy, isTrue);
      expect(a(400 * mb, 9).heavy, isFalse);
      expect(a(500 * mb, 10).heavy, isFalse);
    });

    test('формат размера: запятая, МБ и ГБ', () {
      expect(formatBytes(350 * mb), '350 МБ');
      expect(formatBytes(1843 * mb), '1,8 ГБ');
    });
  });

  group('перед игрой', () {
    late Rig r;
    setUp(() => r = Rig());
    tearDown(() async {
      await r.settle();
      r.close();
    });

    test('действие выключено (нет в профиле): окна нет, замера нет', () async {
      seed(r);
      await r.c.init();
      await r.c.saveProfile(gameProfile());
      await r.c.activate(r.c.byId('g1')!);
      expect(r.requests.whereType<HeavyAppsRequest>(), isEmpty);
      expect(r.w.process.measures, 0);
    });

    test('«Закрыть и играть»: закрыто только выбранное, игра в списке не показана, окно показано из трея', () async {
      seed(r);
      var shown = 0;
      r.c.showWindow = () async => shown++;
      await r.c.init();
      await r.c.saveProfile(heavyProfile());
      final done = r.c.activate(r.c.byId('g1')!);
      final req = await nextHeavy(r);
      expect(shown, greaterThan(0));
      expect(req.apps.map((a) => a.name), ['chrome.exe', 'editor.exe']);
      expect(req.apps.first.heavy, isTrue);
      expect(req.apps.last.heavy, isFalse);
      req.answer.complete([req.apps.first]);
      await done;
      expect(r.w.process.procs.map((p) => p.pid), [12, 5]); // chrome закрыт, редактор и игра на месте
      // порядок: закрытие раньше запуска игры
      expect(r.w.log.indexOf('proc.close'), lessThan(r.w.log.indexOf('shell.open')));
      final s = await r.c.runner.journal.load();
      final close = s!.entries.firstWhere((e) => e.config is CloseAppsConfig);
      expect((close.before['apps'] as List).map((a) => (a as Map)['path']), [chrome, chrome]);
    });

    test('после игры закрытое запускается снова (по пути, с проверкой), без повторов для Chrome', () async {
      seed(r);
      await r.c.init();
      await r.c.saveProfile(heavyProfile());
      final done = r.c.activate(r.c.byId('g1')!);
      final req = await nextHeavy(r);
      req.answer.complete([req.apps.first]);
      await done;
      r.w.shell.opened.clear();
      await r.c.revert();
      expect(r.w.shell.opened.where((o) => o == chrome), hasLength(1));
    });

    test('путь с запретом перезапуска не попадает в список', () {
      final res = buildHeavyList([u(1, r'\\srv\share\x.exe', 900 * mb), u(2, r'C:\Windows\x.exe', 900 * mb)], {1, 2},
          env: env, ownPid: 99);
      expect(res, isEmpty);
    });

    test('«Играть так»: ничего не закрыто, профиль применён', () async {
      seed(r);
      await r.c.init();
      await r.c.saveProfile(heavyProfile());
      final done = r.c.activate(r.c.byId('g1')!);
      final req = await nextHeavy(r);
      req.answer.complete(null);
      await done;
      expect(r.w.log.where((l) => l == 'proc.close'), isEmpty);
      expect(r.c.isActive, isTrue);
      expect(r.w.power.active, highPower);
    });

    test('тайм-аут 30 с (здесь короткий) = «Играть так»', () async {
      seed(r);
      r.c.heavyTimeout = const Duration(milliseconds: 40);
      await r.c.init();
      await r.c.saveProfile(heavyProfile());
      await r.c.activate(r.c.byId('g1')!);
      final req = r.requests.whereType<HeavyAppsRequest>().single;
      expect(req.answer.isCompleted, isTrue);
      expect(await req.answer.future, isNull);
      expect(r.w.log.where((l) => l == 'proc.close'), isEmpty);
      expect(r.c.isActive, isTrue);
    });

    test('тайм-аут по умолчанию 30 секунд', () {
      expect(r.c.heavyTimeout, const Duration(seconds: 30));
    });

    test('вручную: закрывает выбранные, без перезапуска и без журнала', () async {
      seed(r);
      await r.c.init();
      final apps = await r.c.measureHeavy();
      expect(apps.map((a) => a.name), ['chrome.exe', 'editor.exe']);
      await r.c.closeHeavyNow([apps.first]);
      expect(r.w.process.procs.map((p) => p.pid), [12, 5]);
      expect(r.w.shell.opened, isEmpty);
      expect(r.c.isActive, isFalse);
    });

    test('конфиг: JSON туда и обратно, профиль без него — выключено', () {
      final j = const HeavyCloseConfig().toJson();
      expect(ActionConfig.fromJson(j), isA<HeavyCloseConfig>());
      expect(gameProfile().actions.any((a) => a is HeavyCloseConfig), isFalse);
      final p = Profile.fromJson(heavyProfile().toJson());
      expect(p.actions.whereType<HeavyCloseConfig>(), hasLength(1));
    });
  });

  group('окно', () {
    Future<Rig> pumpApp(WidgetTester t) async {
      t.view.physicalSize = const Size(900, 600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final rig = Rig(listen: false);
      addTearDown(rig.close);
      await t.pumpWidget(ProfiliApp(controller: rig.c));
      await t.pump();
      return rig;
    }

    Future<void> settle(WidgetTester t, bool Function() cond) async {
      for (var i = 0; i < 300 && !cond(); i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await t.pump();
      }
      expect(cond(), isTrue);
    }

    List<HeavyApp> five() => [
          for (var i = 1; i <= 5; i++)
            HeavyApp(
                name: 'Очень длинное название программы номер $i.exe',
                path: 'C:\\Apps\\a$i.exe',
                pids: [i],
                memBytes: (i == 1 ? 1800 : 100) * mb,
                cpuPercent: i == 2 ? 12 : 1),
        ];

    testWidgets('галочки по умолчанию, 5 строк без переполнения 900×600, «Закрыть и играть» отдаёт отмеченные',
        (t) async {
      final rig = await pumpApp(t);
      final req = HeavyAppsRequest(five());
      rig.c.emit(req);
      await settle(t, () => find.byType(Checkbox).evaluate().length == 5);
      final boxes = t.widgetList<Checkbox>(find.byType(Checkbox)).map((c) => c.value).toList();
      expect(boxes, [true, true, false, false, false]);
      expect(find.text('≈ 1,8 ГБ · 1%'), findsOneWidget);
      expect(find.text('≈ 100 МБ · 12%'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.tap(find.byKey(const Key('heavy-yes')));
      await settle(t, () => req.answer.isCompleted);
      expect((await req.answer.future)!.map((a) => a.pids.single), [1, 2]);
    });

    testWidgets('«Играть так» = null; снятая галочка не попадает в ответ', (t) async {
      final rig = await pumpApp(t);
      final req = HeavyAppsRequest(five());
      rig.c.emit(req);
      await settle(t, () => find.byKey(const Key('heavy-no')).evaluate().isNotEmpty);
      await t.tap(find.byKey(const Key('heavy-no')));
      await settle(t, () => req.answer.isCompleted);
      expect(await req.answer.future, isNull);
    });

    testWidgets('тайм-аут закрывает окно само', (t) async {
      final rig = await pumpApp(t);
      final req = HeavyAppsRequest(five());
      rig.c.emit(req);
      await settle(t, () => find.byKey(const Key('heavy-yes')).evaluate().isNotEmpty);
      req.answer.complete(null);
      await settle(t, () => find.byKey(const Key('heavy-yes')).evaluate().isEmpty);
      expect(t.takeException(), isNull);
    });

    testWidgets('вручную из Настроек: замер, закрыть выбранные', (t) async {
      final rig = await pumpApp(t);
      seed(rig);
      await t.tap(find.byKey(const Key('home-heavy')));
      await settle(t, () => find.byKey(const Key('heavy-yes')).evaluate().isNotEmpty);
      await settle(t, () => find.byType(Checkbox).evaluate().isNotEmpty);
      expect(t.takeException(), isNull);
      await t.tap(find.byKey(const Key('heavy-yes')));
      await settle(t, () => rig.w.process.procs.length == 2);
      expect(rig.w.process.procs.map((p) => p.pid), [12, 5]);
    });
  });
}
