import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:profili_pk/actions/open_apps_action.dart';
import 'package:profili_pk/engine/profile_runner.dart';
import 'package:profili_pk/engine/profile_store.dart';
import 'package:profili_pk/models/action_config.dart';
import 'package:profili_pk/models/profile.dart';
import 'package:profili_pk/models/templates.dart';
import 'package:profili_pk/platform/apis.dart';
import 'package:profili_pk/platform/fake/fakes.dart';
import 'package:profili_pk/platform/installed_apps.dart';
import 'package:profili_pk/platform/safe_paths.dart';
import 'package:profili_pk/ui/app.dart';
import 'package:profili_pk/ui/app_picker_dialog.dart';
import 'package:profili_pk/ui/profile_editor.dart';

import 'support.dart';

const chrome = r'C:\Program Files\Google\Chrome\Application\chrome.exe';
const notepad = r'C:\Tools\tool.exe';
const aumid = 'OpenAI.ChatGPT_2p2nqsd0c76g0!App';

OpenAppsConfig _cfg({bool closeAfter = false}) => OpenAppsConfig(closeAfter: closeAfter, apps: const [
      OpenEntry(name: 'Chrome', kind: OpenKind.exe, target: chrome),
      OpenEntry(name: 'ChatGPT', kind: OpenKind.store, target: aumid),
      OpenEntry(name: 'TradingView', kind: OpenKind.url, target: 'https://www.tradingview.com/'),
    ]);

OpenAppsAction _action(FakeWorld w, OpenAppsConfig c) => OpenAppsAction(c, w.process, w.shell, (_) async {});

void main() {
  group('проверки записей', () {
    test('AUMID', () {
      expect(aumidPattern.hasMatch(aumid), isTrue);
      expect(aumidPattern.hasMatch('Pkg!App'), isTrue);
      expect(aumidPattern.hasMatch('NoBang'), isFalse);
      expect(aumidPattern.hasMatch('a!b!c'), isFalse);
      expect(aumidPattern.hasMatch(r'a\b!c'), isFalse);
      expect(aumidPattern.hasMatch('a b!c'), isFalse);
      expect(aumidPattern.hasMatch('${'a' * 129}!c'), isFalse);
    });

    test('url: только https без логина, до 2048', () {
      expect(openUrlError('https://claude.ai/'), isNull);
      expect(openUrlError('http://claude.ai/'), isNotNull);
      expect(openUrlError('file:///C:/x.exe'), isNotNull);
      expect(openUrlError('javascript:alert(1)'), isNotNull);
      expect(openUrlError('https://user:pw@claude.ai/'), isNotNull);
      expect(openUrlError('https://a@evil.com'), isNotNull);
      expect(openUrlError('https://claude.ai/${'a' * 2100}'), isNotNull);
      expect(openUrlError('https://claude.ai/ x'), isNotNull);
      expect(openUrlError(''), isNotNull);
    });

    test('exe: правила relaunch', () {
      OpenEntry e(String t) => OpenEntry(name: 'x', kind: OpenKind.exe, target: t);
      expect(openEntryError(e(chrome)), isNull);
      expect(openEntryError(e('chrome.exe')), isNotNull);
      expect(openEntryError(e(r'C:\x\run.bat')), isNotNull);
      expect(openEntryError(e(r'C:\Windows\System32\cmd.exe'), env: {'SystemRoot': r'C:\Windows'}), isNotNull);
      expect(openEntryError(e(r'\\srv\x\a.exe')), isNotNull);
    });

    test('JSON туда и обратно', () {
      final c = _cfg(closeAfter: true);
      final back = ActionConfig.fromJson(jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>) as OpenAppsConfig;
      expect(back.apps, c.apps);
      expect(back.closeAfter, isTrue);
    });

    test('сайт из поля: без схемы -> https, http отклоняется', () {
      expect(normalizeSiteUrl('claude.ai').url, 'https://claude.ai');
      expect(normalizeSiteUrl('http://claude.ai').url, isNull);
      expect(normalizeSiteUrl('').error, isNotNull);
    });
  });

  group('AppsFolder и подбор', () {
    test('разбор AUMID и exe', () {
      expect(parseAppsFolderEntry('ChatGPT', aumid)?.aumid, aumid);
      expect(parseAppsFolderEntry('ChatGPT', 'shell:AppsFolder\\$aumid')?.aumid, aumid);
      expect(parseAppsFolderEntry('Chrome', chrome)?.path, chrome);
      expect(parseAppsFolderEntry('Chrome', chrome)?.isStore, isFalse);
      expect(parseAppsFolderEntry('Блокнот', 'Microsoft.Windows.Notepad'), isNull);
      expect(parseAppsFolderEntry('', aumid), isNull);
      expect(parseAppsFolderEntry('X', r'{GUID}\a\b.exe'), isNull);
      expect(parseAppsFolderEntry('X', r'C:\a\x.lnk'), isNull);
    });

    test('фильтр: Store попадает, служебные и дубли — нет', () {
      final res = filterInstalled(const [
        InstalledApp(name: 'ChatGPT', aumid: aumid),
        InstalledApp(name: 'ChatGPT', aumid: aumid),
        InstalledApp(name: 'Shell', aumid: 'Windows.ShellExperienceHost_cw5n1h2txyewy!App'),
        InstalledApp(name: 'Bad', aumid: 'bad id!x'),
        InstalledApp(name: 'Справка', aumid: 'Some.Help_abc!App'),
      ]);
      expect(res.map((a) => a.name), ['ChatGPT']);
    });

    test('подбор по имени и записи «Работы»', () {
      const apps = [
        InstalledApp(name: 'Google Chrome', path: chrome),
        InstalledApp(name: 'Chrome Remote Desktop', path: r'C:\x\crd.exe'),
        InstalledApp(name: 'ChatGPT', aumid: aumid),
        InstalledApp(name: 'Claude', aumid: 'Anthropic.Claude_x!App'),
      ];
      expect(findByName(apps, 'chatgpt')?.aumid, aumid);
      final e = workOpenEntries(apps);
      expect(e.map((x) => x.name), ['Google Chrome', 'Claude', 'ChatGPT', 'TradingView']);
      expect(e[0].kind, OpenKind.exe);
      expect(e[1].kind, OpenKind.store);
      expect(e[3].kind, OpenKind.url); // не найден -> сайт
      expect(e[3].target, 'https://www.tradingview.com/');
      // ничего не найдено: Chrome пропущен, остальное сайтами
      final none = workOpenEntries(const []);
      expect(none.map((x) => x.target),
          ['https://claude.ai/', 'https://chatgpt.com/', 'https://www.tradingview.com/']);
      for (final x in none) {
        expect(openEntryError(x), isNull);
      }
    });
  });

  group('действие', () {
    test('открывает exe, Store и сайт; уже запущенное не трогает', () async {
      final w = FakeWorld();
      w.shell.existing.add(chrome);
      final a = _action(w, _cfg());
      final snap = await a.capture();
      await a.apply(snap);
      expect(w.shell.opened, [chrome, 'shell:AppsFolder\\$aumid', 'https://www.tradingview.com/']);

      final w2 = FakeWorld();
      w2.shell.existing.add(chrome);
      w2.process.procs.add(const ProcInfo(pid: 5, name: 'chrome.exe', path: chrome));
      final a2 = _action(w2, _cfg());
      await a2.apply(await a2.capture());
      expect(w2.shell.opened, ['shell:AppsFolder\\$aumid', 'https://www.tradingview.com/']);
    });

    test('опасное отбраковывается, остальное открывается, ошибка сообщается', () async {
      final w = FakeWorld();
      const cfg = OpenAppsConfig(apps: [
        OpenEntry(name: 'cmd', kind: OpenKind.exe, target: r'C:\Windows\System32\cmd.exe'),
        OpenEntry(name: 'bat', kind: OpenKind.exe, target: r'C:\x\a.bat'),
        OpenEntry(name: 'http', kind: OpenKind.url, target: 'http://claude.ai'),
        OpenEntry(name: 'file', kind: OpenKind.url, target: 'file:///C:/a.exe'),
        OpenEntry(name: 'aumid', kind: OpenKind.store, target: r'..\..\evil!App'),
        OpenEntry(name: 'нет файла', kind: OpenKind.exe, target: notepad),
        OpenEntry(name: 'ok', kind: OpenKind.url, target: 'https://claude.ai/'),
      ]);
      final a = _action(w, cfg);
      await expectLater(a.apply(await a.capture()), throwsA(isA<StateError>()));
      expect(w.shell.opened, ['https://claude.ai/']);
    });

    test('откат по умолчанию ничего не закрывает', () async {
      final w = FakeWorld();
      w.shell.existing.add(chrome);
      w.shell.onOpen = (t) {
        if (t == chrome) w.process.procs.add(const ProcInfo(pid: 9, name: 'chrome.exe', path: chrome));
      };
      final a = _action(w, _cfg());
      final snap = await a.capture();
      await a.apply(snap);
      await a.revert(snap);
      expect(w.log.where((l) => l == 'proc.close'), isEmpty);
      expect(w.process.procs, hasLength(1));
    });

    test('откат с галочкой закрывает только запущенное нами, мягко', () async {
      final w = FakeWorld();
      w.shell.existing.addAll([chrome, notepad]);
      // tool.exe был запущен до профиля, chrome запустили мы
      w.process.procs.add(const ProcInfo(pid: 3, name: 'tool.exe', path: notepad));
      w.shell.onOpen = (t) {
        if (t == chrome) w.process.procs.add(const ProcInfo(pid: 9, name: 'chrome.exe', path: chrome));
      };
      const cfg = OpenAppsConfig(closeAfter: true, apps: [
        OpenEntry(name: 'Chrome', kind: OpenKind.exe, target: chrome),
        OpenEntry(name: 'Tool', kind: OpenKind.exe, target: notepad),
        OpenEntry(name: 'ChatGPT', kind: OpenKind.store, target: aumid),
      ]);
      final a = _action(w, cfg);
      final snap = await a.capture();
      await a.apply(snap);
      expect(snap['started'], hasLength(1));
      // снимок переживает журнал (JSON)
      final restored = Map<String, dynamic>.from(jsonDecode(jsonEncode(snap)) as Map);
      await a.revert(restored);
      expect(w.log.where((l) => l == 'proc.close'), hasLength(1));
      expect(w.process.procs.map((p) => p.pid), [3]);
    });

    test('через ProfileRunner: порядок и откат с галочкой из журнала', () async {
      final w = FakeWorld();
      w.shell.existing.add(chrome);
      w.shell.onOpen = (t) {
        if (t == chrome) w.process.procs.add(const ProcInfo(pid: 9, name: 'chrome.exe', path: chrome));
      };
      final dir = Directory.systemTemp.createTempSync('open_runner');
      addTearDown(() => dir.deleteSync(recursive: true));
      final r = ProfileRunner(platforms: w.platforms, dataDir: dir, sleep: (_) async {});
      final p = Profile(id: 'w', name: 'Работа', actions: [_cfg(closeAfter: true), const AudioConfig(volume: 20)]);
      final rep = await r.activate(p);
      expect(rep.ok, isTrue, reason: '${rep.errors}');
      expect(w.log.indexOf('audio.volume'), lessThan(w.log.indexOf('shell.open')));
      await r.revert();
      expect(w.process.procs, isEmpty);
    });
  });

  group('миграция и шаблон «Работа»', () {
    Future<Rig> prepared(Directory dir, List<Profile> profiles) async {
      await ProfileStore(dir).save(defaultGroups(withDefaults: false), profiles);
      final rig = Rig(dir: dir, migrate: true);
      rig.w.installed.apps = const [
        InstalledApp(name: 'Google Chrome', path: chrome),
        InstalledApp(name: 'ChatGPT', aumid: aumid),
      ];
      return rig;
    }

    test('Работа: экран не трогаем, программы добавлены, один раз; другие не тронуты', () async {
      final dir = Directory.systemTemp.createTempSync('open_mig');
      const work = Profile(id: 'w', name: ' работа ', actions: [
        DisplayConfig(width: 1280, height: 720, hz: 60),
        AudioConfig(volume: 30),
        DndHintConfig(),
      ]);
      const game = Profile(id: 'g', name: 'Игра', actions: [DisplayConfig(width: 2560, height: 1440, hz: 165)]);
      final rig = await prepared(dir, [work, game]);
      addTearDown(rig.close);
      await rig.c.init();
      await rig.c.migration;
      final w1 = rig.c.byId('w')!;
      expect(w1.actions.whereType<DisplayConfig>(), isEmpty); // экран в «Работе» убран
      expect(w1.actions.whereType<AudioConfig>(), hasLength(1));
      final open = w1.actions.whereType<OpenAppsConfig>().single;
      expect(open.apps.map((e) => e.name), ['Google Chrome', 'Claude', 'ChatGPT', 'TradingView']);
      expect(w1.actions.last, isA<DndHintConfig>());
      expect(rig.c.byId('g')!.actions.single, isA<DisplayConfig>());
      // записано в файл
      final saved = await ProfileStore(dir).load();
      expect(saved.profiles.firstWhere((p) => p.id == 'w').actions.whereType<OpenAppsConfig>(), hasLength(1));
      expect(rig.c.settings.workMigrated, isTrue);
      expect(rig.infos.single, 'Профиль «Работа» обновлён: экран не трогаем, добавлены программы: Google Chrome, Claude, ChatGPT, TradingView');

      // второй запуск: флаг в settings.json -> ничего не меняется
      await ProfileStore(dir).save(defaultGroups(withDefaults: false), [work, game]);
      final rig2 = Rig(dir: dir, migrate: true, listen: false);
      addTearDown(rig2.c.dispose);
      await rig2.c.init();
      await rig2.c.migration;
      expect(rig2.c.byId('w')!.actions.whereType<DisplayConfig>(), hasLength(1));
      expect(rig2.c.byId('w')!.actions.whereType<OpenAppsConfig>(), isEmpty);
    });

    test('уже есть «Открыть программы» — не заменяем', () async {
      final dir = Directory.systemTemp.createTempSync('open_mig2');
      final mine = Profile(id: 'w', name: 'Работа', actions: [
        const DisplayConfig(width: 1280, height: 720, hz: 60),
        const OpenAppsConfig(apps: [OpenEntry(name: 'Мой', kind: OpenKind.url, target: 'https://example.com/')]),
      ]);
      final rig = await prepared(dir, [mine]);
      addTearDown(rig.close);
      await rig.c.init();
      await rig.c.migration;
      final a = rig.c.byId('w')!.actions;
      expect(a.whereType<DisplayConfig>(), isEmpty);
      expect(a.whereType<OpenAppsConfig>().single.apps.single.name, 'Мой');
    });

    test('шаблон «Работа»: программы, звук текущего устройства, без экрана', () async {
      final rig = Rig(listen: false);
      addTearDown(rig.close);
      rig.w.installed.apps = const [InstalledApp(name: 'Google Chrome', path: chrome)];
      rig.w.audio.defaultId = 'headset';
      final tpl = profileTemplates().firstWhere((t) => t.id == 'tpl-work');
      expect(tpl.actions.whereType<DisplayConfig>(), isEmpty);
      await rig.c.addFromTemplate(tpl);
      final p = rig.c.profiles.last;
      expect(p.actions.whereType<DisplayConfig>(), isEmpty);
      expect(p.actions.whereType<AudioConfig>().single.deviceId, 'headset');
      expect(p.actions.whereType<OpenAppsConfig>().single.apps.first.name, 'Google Chrome');
    });
  });

  group('миграция: повторы и сбои', () {
    test('пустой список установленных: флаг не ставится, 3-я попытка применяет', () async {
      final dir = Directory.systemTemp.createTempSync('open_mig3');
      const work = Profile(id: 'w', name: 'Работа', actions: [AudioConfig(volume: 30)]);
      await ProfileStore(dir).save(defaultGroups(withDefaults: false), [work]);
      for (var run = 1; run <= 3; run++) {
        final rig = Rig(dir: dir, migrate: true, listen: false);
        addTearDown(rig.close);
        await rig.c.init();
        await rig.c.migration;
        if (run < 3) {
          expect(rig.c.settings.workMigrated, isFalse, reason: 'запуск $run');
          expect(rig.c.settings.workMigrateTries, run);
          expect(rig.c.byId('w')!.actions.whereType<OpenAppsConfig>(), isEmpty);
        } else {
          expect(rig.c.settings.workMigrated, isTrue);
          expect(rig.c.byId('w')!.actions.whereType<OpenAppsConfig>(), hasLength(1));
        }
      }
    });

    test('шаблон «Работа»: скан не удался — сообщение, сайты добавлены', () async {
      final rig = Rig();
      addTearDown(rig.close);
      rig.w.installed.fail = true;
      await rig.c.addFromTemplate(profileTemplates().firstWhere((t) => t.id == 'tpl-work'));
      expect(rig.infos.single, contains('Не удалось найти установленные программы'));
      expect(rig.c.scanning, isFalse);
      expect(rig.c.profiles.last.actions.whereType<OpenAppsConfig>().single.apps, isNotEmpty);
    });
  });

  group('{GUID}\\путь из «Все приложения»', () {
    const pf = '{905e63b6-c1bf-494e-b29c-65b732d3d21a}'; // ProgramFiles
    String? resolve(String g) => g == '905e63b6-c1bf-494e-b29c-65b732d3d21a' ? r'C:\Program Files' : null;

    test('разворачивается в абсолютный путь; чужое отбрасывается', () {
      final a = parseAppsFolderEntry('App', '$pf\\Dir\\app.exe', resolveKnown: resolve);
      expect(a?.path, r'C:\Program Files\Dir\app.exe');
      expect(parseAppsFolderEntry('App', '$pf\\Dir\\app.exe'), isNull); // резолвера нет
      expect(parseAppsFolderEntry('App', '{11111111-1111-1111-1111-111111111111}\\a.exe', resolveKnown: resolve), isNull);
      expect(parseAppsFolderEntry('App', '$pf\\Dir\\app.lnk', resolveKnown: resolve), isNull);
      expect(parseAppsFolderEntry('App', '$pf\\..\\Win\\app.exe', resolveKnown: resolve), isNull);
      expect(parseAppsFolderEntry('App', '{zzz}\\a.exe', resolveKnown: resolve), isNull);
    });
  });

  group('быстрый звук', () {
    test('переключение и громкость без профиля', () async {
      final rig = Rig(listen: false);
      addTearDown(rig.close);
      expect(rig.c.audioDevices().map((d) => d.name), ['Колонки', 'Наушники']);
      rig.c.switchAudioDevice('headset');
      expect(rig.w.audio.defaultId, 'headset');
      rig.c.setAudioVolume(55);
      expect(rig.w.audio.volume['headset'], 55);
      expect(rig.c.audioVolume(), 55);
      rig.c.switchAudioDevice('нет-такого');
      expect(rig.w.audio.defaultId, 'headset');
    });

    test('ручная смена при активном профиле: «Вернуть» возвращает исходное устройство', () async {
      final rig = Rig(listen: false);
      addTearDown(rig.close);
      await rig.c.init();
      final p = Profile(id: 'p', name: 'Муз', actions: const [AudioConfig(deviceId: 'headset', volume: 20)]);
      await rig.c.saveProfile(p);
      await rig.c.activate(p);
      await rig.settle();
      expect(rig.w.audio.defaultId, 'headset');
      rig.c.switchAudioDevice('speakers'); // вручную
      await rig.c.revert();
      await rig.settle();
      expect(rig.w.audio.defaultId, 'speakers'); // исходное из снимка
      expect(rig.w.audio.volume['headset'], 30);
    });
  });

  group('виджеты 900x600', () {
    Future<Rig> pumpApp(WidgetTester t) async {
      t.view.physicalSize = const Size(900, 600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final rig = Rig(listen: false);
      addTearDown(rig.close);
      rig.c.profiles = [powerProfile()];
      await t.pumpWidget(ProfiliApp(controller: rig.c));
      await t.pump();
      return rig;
    }

    testWidgets('главная: быстрый звук всегда виден, без overflow', (t) async {
      final rig = await pumpApp(t);
      expect(find.byKey(const Key('quick-device')), findsOneWidget);
      expect(find.text('Вернуть как было'), findsNothing);
      expect(find.text('🔊 Колонки'), findsOneWidget);
      expect(t.takeException(), isNull);
      // с активным профилем: и звук, и кнопка
      await t.runAsync(() => rig.c.activate(rig.c.profiles.first));
      await t.runAsync(() => rig.settle());
      await t.pump();
      expect(find.text('Вернуть как было'), findsOneWidget);
      expect(find.byKey(const Key('quick-volume')), findsOneWidget);
      expect(t.takeException(), isNull);
      // переключение через список
      await t.tap(find.byKey(const Key('quick-device')));
      await t.pumpAndSettle();
      await t.tap(find.text('🎧 Наушники').last);
      await t.pumpAndSettle();
      expect(rig.w.audio.defaultId, 'headset');
      expect(t.takeException(), isNull);
    });

    testWidgets('быстрый звук: громкость не читается — ползунок неактивен, без overflow', (t) async {
      final rig = await pumpApp(t);
      rig.w.audio.failVolume = true;
      rig.c.audioState(refresh: true);
      rig.c.notifyListeners();
      await t.pump();
      expect(rig.c.audioVolume(), isNull);
      expect(t.widget<Slider>(find.byKey(const Key('quick-volume'))).onChanged, isNull);
      expect(t.takeException(), isNull);
    });

    testWidgets('окно «открывать»: Store, сайт, выбор', (t) async {
      t.view.physicalSize = const Size(900, 600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final rig = Rig(listen: false);
      addTearDown(rig.close);
      rig.w.installed.apps = [
        const InstalledApp(name: 'Google Chrome', path: chrome),
        const InstalledApp(name: 'ChatGPT', aumid: aumid),
        for (var i = 0; i < 100; i++) InstalledApp(name: 'Prog $i', path: 'C:\\A\\p$i.exe'),
      ];
      PickResult? res;
      await t.pumpWidget(MaterialApp(
        home: Builder(
          builder: (ctx) => TextButton(
            onPressed: () async => res = await showAppPicker(ctx, rig.c, mode: PickMode.open),
            child: const Text('open'),
          ),
        ),
      ));
      await t.tap(find.text('open'));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Выбери, что открывать'), findsOneWidget);
      expect(find.text('ChatGPT'), findsOneWidget);
      expect(find.text('Store'), findsOneWidget);
      await t.tap(find.text('ChatGPT'));
      await t.tap(find.byKey(const Key('pick-site')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('site-name')), 'TV');
      await t.enterText(find.byKey(const Key('site-url')), 'http://tradingview.com');
      await t.tap(find.byKey(const Key('site-ok')));
      await t.pump();
      expect(find.textContaining('только https'), findsOneWidget);
      await t.enterText(find.byKey(const Key('site-url')), 'tradingview.com');
      await t.tap(find.byKey(const Key('site-ok')));
      await t.pumpAndSettle();
      expect(find.text('Готово (2)'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.tap(find.byKey(const Key('pick-done')));
      await t.pumpAndSettle();
      expect(res!.apps.single.aumid, aumid);
      expect(res!.sites.single.target, 'https://tradingview.com');
    });

    testWidgets('редактор: блок «Открыть программы», чипы, ✕, галочка', (t) async {
      t.view.physicalSize = const Size(900, 600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final rig = Rig(listen: false);
      addTearDown(rig.close);
      rig.c.groups = defaultGroups(withDefaults: false);
      final p = Profile(id: 'w', name: 'Работа', actions: [_cfg(), const AudioConfig()]);
      rig.c.profiles = [p];
      await t.pumpWidget(MaterialApp(home: ProfileEditor(controller: rig.c, profile: p)));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.text('Открыть программы'), 300, scrollable: find.byType(Scrollable).first);
      await t.tap(find.text('Открыть программы'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('open-chip-2')), findsOneWidget);
      await t.scrollUntilVisible(find.byKey(const Key('open-add')), 200, scrollable: find.byType(Scrollable).first);
      await t.tap(find.byKey(const Key('open-close-after')));
      await t.pump();
      t.widget<InputChip>(find.byKey(const ValueKey('open-chip-2'))).onDeleted!();
      await t.pump();
      expect(find.byKey(const ValueKey('open-chip-2')), findsNothing);
      expect(t.takeException(), isNull);
      // звук: крупные кнопки устройств
      await t.scrollUntilVisible(find.text('Звук'), -300, scrollable: find.byType(Scrollable).first);
      await t.tap(find.text('Звук'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('dev-btn-headset')), findsOneWidget);
      await t.ensureVisible(find.byKey(const ValueKey('dev-btn-headset')));
      await t.tap(find.byKey(const ValueKey('dev-btn-headset')));
      await t.pump();
      expect(t.takeException(), isNull);
      await t.scrollUntilVisible(find.text('Сохранить'), 300, scrollable: find.byType(Scrollable).first);
      await t.runAsync(() => t.tap(find.text('Сохранить')));
      await t.runAsync(() => until(() => rig.c.byId('w')!.actions.whereType<AudioConfig>().single.deviceId == 'headset'));
      final o = rig.c.byId('w')!.actions.whereType<OpenAppsConfig>().single;
      expect(o.apps, hasLength(2));
      expect(o.closeAfter, isTrue);
    });
  });
}
