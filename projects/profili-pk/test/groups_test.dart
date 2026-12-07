import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:profili_pk/engine/profile_store.dart';
import 'package:profili_pk/models/action_config.dart';
import 'package:profili_pk/models/group.dart';
import 'package:profili_pk/models/profile.dart';
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:profili_pk/ui/app.dart';

import 'support.dart';

/// Файл profiles.json из версии 1.0.0.
const _oldJson = {
  'version': 1,
  'profiles': [
    {
      'id': 'a',
      'name': 'Cyberpunk',
      'icon': '🎮',
      'color': 4294923776,
      'hotkey': 'Ctrl+Alt+1',
      'actions': [
        {'type': 'launch', 'kind': 'steam', 'target': '1091500', 'gameExe': '', 'gameFolder': '', 'waitExit': true},
        {'type': 'display', 'device': '', 'width': 2560, 'height': 1440, 'hz': 165},
        {'type': 'power', 'guid': '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'},
      ],
    },
    {
      'id': 'b',
      'name': 'Работа',
      'icon': '💼',
      'color': 4278190335,
      'hotkey': '',
      'actions': [
        {'type': 'priority', 'high': true},
      ],
    },
    {
      'id': 'c',
      'name': 'кино ',
      'actions': [
        {'type': 'audio', 'deviceId': 'd', 'volume': 30, 'mute': false},
      ],
    },
    {
      'id': 'd',
      'name': 'Проводник',
      'actions': [
        {'type': 'launch', 'kind': 'exe', 'target': r'C:\x.exe', 'waitExit': false},
      ],
    },
  ],
};

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('profili_grp'));
  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('миграция profiles.json из 1.0.0: ничего не теряется', () async {
    final f = File('${dir.path}/profiles.json')..writeAsStringSync(jsonEncode(_oldJson));
    final lib = await ProfileStore(dir).load();
    expect(lib.groups.map((g) => g.name), ['Игры', 'Работа', 'Кино']);
    expect(lib.profiles.map((p) => p.id), ['a', 'b', 'c', 'd']);
    expect(lib.profiles.map((p) => p.groupId), [gamesGroupId, workGroupId, movieGroupId, gamesGroupId]);
    // Всё остальное в профилях идентично старому файлу.
    final old = (_oldJson['profiles']! as List).cast<Map<String, dynamic>>();
    for (var i = 0; i < old.length; i++) {
      final back = lib.profiles[i].toJson()..remove('groupId');
      final orig = Profile.fromJson(old[i]).toJson()..remove('groupId');
      expect(jsonEncode(back), jsonEncode(orig));
    }
    expect(lib.profiles[0].hotkey, 'Ctrl+Alt+1');
    expect(lib.profiles[0].actions, hasLength(3));
    // Сохранение в новом формате и повторная загрузка.
    await ProfileStore(dir).save(lib.groups, lib.profiles);
    final j = jsonDecode(f.readAsStringSync()) as Map;
    expect(j['version'], 2);
    final again = await ProfileStore(dir).load();
    expect(again.profiles.map((p) => p.groupId), lib.profiles.map((p) => p.groupId));
  });

  test('миграция: старый файл-список и профиль с неизвестной вкладкой', () async {
    File('${dir.path}/profiles.json').writeAsStringSync(jsonEncode(_oldJson['profiles']));
    expect((await ProfileStore(dir).load()).profiles, hasLength(4));
    File('${dir.path}/profiles.json').writeAsStringSync(jsonEncode({
      'version': 2,
      'groups': [
        {'id': 'x', 'name': 'Икс'},
        {'id': 'y', 'name': 'Игрек'},
      ],
      'profiles': [
        {'id': 'p', 'name': 'P', 'groupId': 'zzz'},
        {'id': 'q', 'name': 'Q', 'groupId': 'y'},
      ],
    }));
    final lib = await ProfileStore(dir).load();
    expect(lib.profiles.map((p) => p.groupId), ['x', 'y']);
  });

  test('вкладки: создание, переименование, удаление, перенос, запоминание', () async {
    final r = Rig(dir: dir);
    await r.c.init();
    final n0 = r.c.groups.length;
    final g = await r.c.addGroup('Учёба', '📚', 0xFF00E5FF);
    expect(r.c.groups, hasLength(n0 + 1));
    await r.c.updateGroup(g.id, name: 'Университет');
    expect(r.c.groupById(g.id)!.name, 'Университет');
    await r.c.saveProfile(powerProfile(id: 'u1', name: 'Лекция').copyWith(groupId: g.id));
    expect(await r.c.deleteGroup(g.id), isFalse); // не пустая, без переноса
    await r.c.selectGroup(g.id);
    expect(await r.c.deleteGroup(g.id, moveTo: workGroupId), isTrue);
    expect(r.c.byId('u1')!.groupId, workGroupId);
    // Перезапуск: вкладки и последняя вкладка сохранились.
    await r.c.selectGroup(movieGroupId);
    final r2 = Rig(dir: dir, world: r.w);
    await r2.c.init();
    expect(r2.c.groups, hasLength(n0));
    expect(r2.c.currentGroup.id, movieGroupId);
    expect(r2.c.byId('u1')!.groupId, workGroupId);
    r2.c.dispose();
    r.c.dispose();
  });

  test('нельзя удалить последнюю вкладку', () async {
    final r = Rig(dir: dir);
    await r.c.init();
    final first = r.c.groups.first.id;
    for (final g in [...r.c.groups.skip(1)]) {
      expect(await r.c.deleteGroup(g.id, moveTo: first), isTrue);
    }
    expect(await r.c.deleteGroup(r.c.groups.single.id), isFalse);
    r.c.dispose();
  });

  test('«применить к N»: заменяет действия тех же типов, запуск и прочее не трогает', () async {
    final r = Rig(dir: dir);
    await r.c.init();
    const game = Profile(id: 'g', name: 'G', groupId: gamesGroupId, actions: [
      LaunchConfig(kind: LaunchKind.steam, target: '1'),
      PowerConfig(guid: 'old'),
      AudioConfig(deviceId: 'd', volume: 10),
    ]);
    await r.c.saveProfile(game);
    await r.c.saveProfile(const Profile(id: 'w', name: 'W', groupId: workGroupId, actions: [PowerConfig(guid: 'old')]));
    const defs = [PowerConfig(guid: 'new'), PriorityConfig(high: true)];
    await r.c.saveGroupDefaults(gamesGroupId, defs, applyToProfiles: false);
    expect((r.c.byId('g')!.actions.whereType<PowerConfig>().single).guid, 'old');
    await r.c.saveGroupDefaults(gamesGroupId, defs, applyToProfiles: true);
    final a = r.c.byId('g')!.actions;
    expect(a.map((e) => e.type), ['launch', 'power', 'priority', 'audio']);
    expect(a.whereType<PowerConfig>().single.guid, 'new');
    expect((a.whereType<AudioConfig>().single).volume, 10);
    expect(r.c.byId('w')!.actions.whereType<PowerConfig>().single.guid, 'old'); // другая вкладка
    r.c.dispose();
  });

  Future<Rig> pump(WidgetTester t, Size size, {void Function(Rig)? setup}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final rig = Rig(listen: false);
    addTearDown(rig.close);
    setup?.call(rig);
    await t.pumpWidget(ProfiliApp(controller: rig.c));
    await t.pump();
    return rig;
  }

  Future<void> settleIo(WidgetTester t, bool Function() cond) async {
    for (var i = 0; i < 400 && !cond(); i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump();
    }
    expect(cond(), isTrue);
  }

  testWidgets('переключение вкладок меняет плитки и подпись', (t) async {
    final rig = await pump(t, const Size(900, 600), setup: (r) {
      r.c.profiles = [
        const Profile(id: 'g1', name: 'Doom', groupId: gamesGroupId, actions: [PowerConfig(guid: highPower)]),
        const Profile(id: 'w1', name: 'Офис', groupId: workGroupId, actions: [PowerConfig(guid: highPower)]),
        const Profile(id: 'w2', name: 'Почта', groupId: workGroupId, actions: [PowerConfig(guid: highPower)]),
      ];
    });
    expect(find.byKey(const ValueKey('card-g1')), findsOneWidget);
    expect(find.byKey(const ValueKey('card-w1')), findsNothing);
    await t.tap(find.byKey(const ValueKey('tab-$workGroupId')));
    await t.pump();
    expect(find.byKey(const ValueKey('card-g1')), findsNothing);
    expect(find.byKey(const ValueKey('card-w1')), findsOneWidget);
    expect(find.byKey(const ValueKey('card-w2')), findsOneWidget);
    expect(t.widget<Text>(find.byKey(const Key('hero-title'))).data, 'Офис');
    expect(find.byKey(const Key('add-tile')), findsOneWidget);
    expect(t.widget<Text>(find.byKey(const Key('tile-name'))).data, 'Офис');
    expect(rig.c.currentGroup.id, workGroupId);
    // Вернулись в «Игры»: выбран Doom.
    await t.tap(find.byKey(const ValueKey('tab-$gamesGroupId')));
    await t.pump();
    expect(t.widget<Text>(find.byKey(const Key('hero-title'))).data, 'Doom');
    expect(t.takeException(), isNull);
  });

  testWidgets('точка на вкладке, если активный профиль в другой вкладке', (t) async {
    final rig = await pump(t, const Size(900, 600), setup: (r) {
      r.c.profiles = [
        powerProfile(id: 'w1', name: 'Офис').copyWith(groupId: workGroupId),
      ];
    });
    expect(find.byKey(const Key('tab-dot')), findsNothing);
    await t.runAsync(() => rig.c.activate(rig.c.profiles.single));
    await settleIo(t, () => find.byKey(const Key('tab-dot')).evaluate().isNotEmpty);
    expect(find.byKey(const Key('tab-dot')), findsOneWidget);
  });

  testWidgets('«+»: новая вкладка; правый клик: переименовать и удалить', (t) async {
    final rig = await pump(t, const Size(1280, 800), setup: (r) {
      r.c.profiles = [powerProfile(id: 'w1', name: 'Офис').copyWith(groupId: workGroupId)];
    });
    await t.tap(find.byKey(const Key('tab-add')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('group-name')), 'Учёба');
    await t.pump();
    await t.runAsync(() => t.tap(find.text('Сохранить')));
    await settleIo(t, () => rig.c.groups.length == 4 && rig.c.currentGroup.name == 'Учёба');
    await t.pumpAndSettle();
    expect(rig.c.currentGroup.name, 'Учёба');
    expect(find.byKey(const Key('hero-empty')), findsOneWidget);
    expect(find.text('Учёба'), findsOneWidget);
    // Правый клик -> «Переименовать».
    await t.tap(find.text('Учёба').first, buttons: kSecondaryButton);
    await t.pumpAndSettle();
    await t.tap(find.text('Переименовать'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('group-name')), 'ВУЗ');
    await t.pump();
    await t.runAsync(() => t.tap(find.text('Сохранить')));
    await settleIo(t, () => rig.c.currentGroup.name == 'ВУЗ');
    await t.pumpAndSettle();
    await settleIo(t, () => find.text('ВУЗ').evaluate().isNotEmpty);
    await t.pumpAndSettle();
    // Пустую вкладку удаляем сразу.
    await t.tap(find.text('ВУЗ').first, buttons: kSecondaryButton);
    await t.pumpAndSettle();
    await t.tap(find.text('Удалить'));
    await settleIo(t, () => find.text('ВУЗ').evaluate().isEmpty);
    await t.pumpAndSettle();
    expect(find.text('ВУЗ'), findsNothing);
    // Не пустую — через перенос.
    await t.tap(find.byKey(const ValueKey('tab-$workGroupId')));
    await t.pumpAndSettle();
    await t.tap(find.text('Работа').first, buttons: kSecondaryButton);
    await t.pumpAndSettle();
    await t.tap(find.text('Удалить'));
    await t.pumpAndSettle();
    expect(find.textContaining('не пустая'), findsOneWidget);
    await t.runAsync(() => t.tap(find.text('Перенести и удалить')));
    await settleIo(t, () => find.text('Работа').evaluate().isEmpty);
    await t.pumpAndSettle();
    expect(rig.c.profiles.every((p) => rig.c.groupById(p.groupId) != null), isTrue);
    expect(t.takeException(), isNull);
  });

  testWidgets('«Общие для вкладки»: сохранение с вопросом «Применить к N»', (t) async {
    final rig = await pump(t, const Size(1280, 800), setup: (r) {
      r.c.profiles = [
        const Profile(id: 'g1', name: 'A', groupId: gamesGroupId, actions: [PowerConfig(guid: 'old')]),
        const Profile(id: 'g2', name: 'B', groupId: gamesGroupId, actions: [PowerConfig(guid: 'old')]),
      ];
    });
    await t.tap(find.text('Игры').first, buttons: kSecondaryButton);
    await t.pumpAndSettle();
    await t.tap(find.text('Общие для «Игры»'));
    await t.pumpAndSettle();
    expect(find.text('Общие для «Игры»'), findsWidgets);
    expect(find.text('Запуск'), findsNothing);
    await t.runAsync(() => t.tap(find.text('Сохранить')));
    await t.pumpAndSettle();
    expect(find.textContaining('Применить к 2 профилям вкладки?'), findsOneWidget);
    await t.runAsync(() => t.tap(find.text('Да')));
    await settleIo(t, () => find.byKey(const Key('hero')).evaluate().isNotEmpty);
    await t.pumpAndSettle();
    expect(rig.c.byId('g2')!.actions.whereType<PowerConfig>().single.guid, highPower);
    expect(find.byKey(const Key('hero')), findsOneWidget);
  });

  testWidgets('новый профиль во вкладке получает копию общих действий', (t) async {
    final rig = await pump(t, const Size(1280, 2400));
    await t.tap(find.byKey(const Key('add-tile')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(find.text('Нет в списке? Указать вручную')); // старый путь
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'Новая');
    await t.runAsync(() => t.tap(find.text('Сохранить')));
    await settleIo(t, () => find.byKey(const Key('hero')).evaluate().isNotEmpty);
    await t.pumpAndSettle();
    final p = rig.c.profiles.firstWhere((e) => e.name == 'Новая');
    expect(p.groupId, gamesGroupId);
    expect(p.actions.map((a) => a.type), ['power', 'closeApps', 'dnd']);
    expect(t.takeException(), isNull);
  });
}
