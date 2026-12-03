import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:profili_pk/actions/open_apps_action.dart';
import 'package:profili_pk/engine/profile_store.dart';
import 'package:profili_pk/models/action_config.dart';
import 'package:profili_pk/models/group.dart';
import 'package:profili_pk/models/profile.dart';
import 'package:profili_pk/models/templates.dart';
import 'package:profili_pk/platform/apis.dart';
import 'package:profili_pk/platform/fake/fakes.dart';
import 'package:profili_pk/platform/game_scan.dart';
import 'package:profili_pk/platform/installed_apps.dart';
import 'package:profili_pk/platform/proc_match.dart';
import 'package:profili_pk/platform/safe_paths.dart';
import 'package:profili_pk/ui/profile_editor.dart';

import 'support.dart';

const update = r'C:\Users\Me\AppData\Local\Discord\Update.exe';
const discordProc = r'C:\Users\Me\AppData\Local\Discord\app-1.0.9\Discord.exe';
const discordApp = InstalledApp(name: 'Discord', path: update);
const entry = OpenEntry(
    name: 'Discord', kind: OpenKind.exe, target: update, args: '--processStart Discord.exe', match: 'Discord.exe');

const game = Profile(id: 'g', name: 'Игра', actions: [
  LaunchConfig(kind: LaunchKind.steam, target: '730', waitExit: true),
  DisplayConfig(width: 1920, height: 1080, hz: 144),
]);
const plain = Profile(id: 'w', name: 'Кино', actions: [PowerConfig(guid: '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c')]);

bool hasDiscord(Profile p) =>
    p.actions.whereType<OpenAppsConfig>().any((o) => o.apps.any((e) => e.name == 'Discord'));

Future<Rig> _rig(Directory dir, List<Profile> profiles, {bool withDiscord = true}) async {
  await ProfileStore(dir).save(defaultGroups(withDefaults: false), profiles);
  final rig = Rig(dir: dir, migrate: true);
  rig.w.installed.apps = [
    const InstalledApp(name: 'Google Chrome', path: r'C:\Chrome\chrome.exe'),
    if (withDiscord) discordApp,
  ];
  return rig;
}

void main() {
  group('поиск Discord', () {
    test('ярлык на Update.exe: запуск с параметрами, процесс Discord.exe', () {
      expect(discordOpenEntry([discordApp]), entry);
      expect(openEntryError(entry), isNull);
    });
    test('нет Discord или чужое имя — null', () {
      expect(discordOpenEntry(const [InstalledApp(name: 'Google Chrome', path: r'C:\c\chrome.exe')]), isNull);
      expect(discordOpenEntry(const [InstalledApp(name: 'Discord PTB', path: update)]), isNull);
    });
    test('параметры запуска проверяются', () {
      const bad = OpenEntry(name: 'x', kind: OpenKind.exe, target: update, args: '--processStart a.exe & calc');
      expect(openEntryError(bad), isNotNull);
      expect(OpenEntry.fromJson(entry.toJson()), entry);
    });
  });

  group('миграция', () {
    test('игровым профилям добавлен Discord один раз; не игровым нет; удалённый не возвращается', () async {
      final dir = Directory.systemTemp.createTempSync('dc_mig');
      final rig = await _rig(dir, [game, plain]);
      addTearDown(rig.close);
      await rig.c.init();
      await rig.c.migration;
      final g = rig.c.byId('g')!;
      expect(g.actions.whereType<OpenAppsConfig>().single.apps.single, entry);
      expect(g.actions.first, isA<LaunchConfig>());
      expect(hasDiscord(rig.c.byId('w')!), isFalse);
      expect(rig.c.settings.discordMigrated, isTrue);

      // пользователь убрал Discord -> после перезапуска не возвращается
      await ProfileStore(dir).save(defaultGroups(withDefaults: false), [game, plain]);
      final rig2 = Rig(dir: dir, migrate: true, listen: false);
      addTearDown(rig2.c.dispose);
      rig2.w.installed.apps = const [discordApp];
      await rig2.c.init();
      await rig2.c.migration;
      expect(hasDiscord(rig2.c.byId('g')!), isFalse);
    });

    test('exe-профиль: в группе «Игры» получает Discord, в «Работе» нет', () async {
      final dir = Directory.systemTemp.createTempSync('dc_mig4');
      const exeGame = LaunchConfig(kind: LaunchKind.exe, target: r'C:\G\g.exe', waitExit: true);
      const inGames = Profile(id: 'a', name: 'А', groupId: gamesGroupId, actions: [exeGame]);
      const inWork = Profile(id: 'b', name: 'Б', groupId: workGroupId, actions: [exeGame]);
      final rig = Rig(dir: dir, migrate: true);
      await ProfileStore(dir).save(defaultGroups(withDefaults: false), [inGames, inWork]);
      rig.w.installed.apps = const [discordApp];
      addTearDown(rig.close);
      await rig.c.init();
      await rig.c.migration;
      expect(hasDiscord(rig.c.byId('a')!), isTrue);
      expect(hasDiscord(rig.c.byId('b')!), isFalse);
    });

    test('Discord не установлен — ничего не добавлено, без сообщений', () async {
      final dir = Directory.systemTemp.createTempSync('dc_mig2');
      final rig = await _rig(dir, [game], withDiscord: false);
      addTearDown(rig.close);
      await rig.c.init();
      await rig.c.migration;
      expect(rig.c.byId('g')!.actions.whereType<OpenAppsConfig>(), isEmpty);
      expect(rig.infos, isEmpty);
    });

    test('уже есть свой список: Discord дописан, остальное цело, closeAfter сохранён', () async {
      final dir = Directory.systemTemp.createTempSync('dc_mig3');
      const mine = OpenEntry(name: 'Мой', kind: OpenKind.url, target: 'https://example.com/');
      final p = game.copyWith(actions: [...game.actions, const OpenAppsConfig(apps: [mine])]);
      final rig = await _rig(dir, [p]);
      addTearDown(rig.close);
      await rig.c.init();
      await rig.c.migration;
      final o = rig.c.byId('g')!.actions.whereType<OpenAppsConfig>().single;
      expect(o.apps, [mine, entry]);
      expect(o.closeAfter, isTrue);
    });
  });

  group('новая игра', () {
    test('найденная Steam-игра получает Discord', () async {
      final rig = Rig();
      addTearDown(rig.close);
      rig.w.installed.apps = const [discordApp];
      await rig.c.init();
      final res = await rig.c.addFoundGames(
          [const FoundGame(source: GameSource.steam, id: '730', name: 'CS2', folder: r'C:\Steam\cs2')]);
      expect(res.single.actions.whereType<OpenAppsConfig>().single.apps.single, entry);
      expect(rig.c.byId(res.single.id)!.launch, isNotNull);
    });

    test('Discord не найден — игра добавляется без него', () async {
      final rig = Rig();
      addTearDown(rig.close);
      await rig.c.init();
      final res = await rig.c.addFoundGames(
          [const FoundGame(source: GameSource.steam, id: '730', name: 'CS2', folder: r'C:\Steam\cs2')]);
      expect(res.single.actions.whereType<OpenAppsConfig>(), isEmpty);
    });

    testWidgets('редактор новой игры: Discord в списке и его можно убрать', (t) async {
      t.view.physicalSize = const Size(1000, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final rig = Rig(listen: false);
      addTearDown(rig.close);
      rig.w.installed.apps = const [discordApp];
      rig.c.groups = defaultGroups(withDefaults: false);
      await t.pumpWidget(MaterialApp(
          home: ProfileEditor(controller: rig.c, groupId: gamesGroupId)));
      for (var i = 0; i < 100 && find.widgetWithText(InputChip, 'Discord').evaluate().isEmpty; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await t.pump();
      }
      expect(find.widgetWithText(InputChip, 'Discord'), findsOneWidget);
      final chip = t.widget<InputChip>(find.widgetWithText(InputChip, 'Discord'));
      expect(chip.onDeleted, isNotNull);
      chip.onDeleted!();
      await t.pump();
      expect(find.widgetWithText(InputChip, 'Discord'), findsNothing);
    });
  });

  group('запуск и «Вернуть»', () {
    OpenAppsAction action(FakeWorld w) => OpenAppsAction(const OpenAppsConfig(apps: [entry]), w.process, w.shell, (_) async {});

    test('не был запущен: открыт с параметрами; «Вернуть» закрывает мягко; остался в трее — не ошибка', () async {
      final w = FakeWorld();
      w.shell.existing.add(update);
      w.shell.onOpen = (_) => w.process.procs.add(const ProcInfo(pid: 5, name: 'Discord.exe', path: discordProc));
      final a = action(w);
      final snap = await a.capture();
      await a.apply(snap);
      expect(w.shell.opened, ['$update --processStart Discord.exe']);
      w.process.stubborn.add(5); // как Discord, свернувшийся в трей
      await a.revert(snap);
      expect(w.log.where((l) => l == 'proc.close'), hasLength(1));
      expect(w.log, isNot(contains('proc.terminate')));
    });

    test('уже запущен: не открывается второй раз и при «Вернуть» не трогается', () async {
      final w = FakeWorld();
      w.shell.existing.add(update);
      w.process.procs.add(const ProcInfo(pid: 5, name: 'Discord.exe', path: discordProc));
      final a = action(w);
      final snap = await a.capture();
      expect(snap['already'], [normPathOf(update)]);
      await a.apply(snap);
      expect(w.shell.opened, isEmpty);
      await a.revert(snap);
      expect(w.log, isNot(contains('proc.close')));
      expect(w.process.procs, hasLength(1));
    });
  });
}

String normPathOf(String p) => normPath(p);
