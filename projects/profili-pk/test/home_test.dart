import 'dart:ui';

import 'package:flutter/widgets.dart' show Scrollable;

import 'package:flutter_test/flutter_test.dart';
import 'package:profili_pk/models/action_config.dart';
import 'package:profili_pk/models/profile.dart';
import 'package:profili_pk/state/app_controller.dart';
import 'package:profili_pk/ui/app.dart';

import 'support.dart';

List<Profile> _many() => [
      for (var i = 0; i < 5; i++)
        Profile(
          id: 'p$i',
          name: 'Cyberpunk 2077 длинное название $i',
          icon: '🎮',
          color: 0xFFFF6A00,
          hotkey: 'Ctrl+Alt+$i',
          actions: const [
            DisplayConfig(width: 2560, height: 1440, hz: 165),
            AudioConfig(deviceId: 'headset', volume: 40),
            PowerConfig(guid: highPower),
          ],
        ),
    ];

Future<Rig> _pump(WidgetTester t, Size size, List<Profile> profiles) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final rig = Rig(listen: false);
  addTearDown(rig.close);
  rig.c.profiles = profiles;
  await t.pumpWidget(ProfiliApp(controller: rig.c));
  await t.pump();
  return rig;
}

void main() {
  for (final size in const [Size(900, 600), Size(1280, 800)]) {
    testWidgets('главная ${size.width.toInt()}x${size.height.toInt()}: плитки без переполнения', (t) async {
      await _pump(t, size, _many());
      expect(find.text('Библиотека профилей'), findsOneWidget);
      expect(find.textContaining('Cyberpunk'), findsWidgets);
      expect(find.text('Ctrl+Alt+0'), findsOneWidget);
      // Плиток много: до «Новый профиль» доезжаем горизонтальной прокруткой.
      await t.scrollUntilVisible(find.text('Новый профиль'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.text('Новый профиль'), findsOneWidget);
      expect(find.text('Настройки'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('полоса статуса появляется при активном профиле и исчезает после возврата', (t) async {
    final rig = await _pump(t, const Size(900, 600), [powerProfile()]);
    expect(find.text('Вернуть как было'), findsNothing);
    expect(find.text('АКТИВЕН'), findsNothing);
    await t.runAsync(() => rig.c.activate(powerProfile()));
    await t.pump();
    expect(find.text('Вернуть как было'), findsOneWidget);
    expect(find.text('АКТИВЕН'), findsOneWidget);
    expect(find.textContaining('Активен:'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.runAsync(() async {
      await t.tap(find.text('Вернуть как было'));
      await until(() => !rig.c.isActive);
    });
    await t.pump();
    expect(find.text('Вернуть как было'), findsNothing);
  });

  testWidgets('пусто: три шаблона и «Новый профиль»', (t) async {
    await _pump(t, const Size(900, 600), []);
    expect(find.text('Игра'), findsOneWidget);
    expect(find.text('Работа'), findsOneWidget);
    expect(find.text('Кино'), findsOneWidget);
    expect(find.text('Новый профиль'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('плитка с ошибкой: красная строка вместо сводки', (t) async {
    final rig = await _pump(t, const Size(900, 600), [gameProfile()]);
    rig.c.profiles = [gameProfile()];
    rig.c.problems = {'g1': 'Не найден exe игры'};
    rig.c.notifyListeners();
    await t.pump();
    expect(find.text('Не найден exe игры'), findsOneWidget);
  });

  testWidgets('запрос восстановления показывает диалог', (t) async {
    final rig = await _pump(t, const Size(900, 600), [powerProfile()]);
    final req = RecoverRequest('Работа');
    rig.c.emit(req);
    await t.pump();
    await t.pump();
    expect(find.textContaining('не был отменён. Вернуть как было?'), findsOneWidget);
    await t.tap(find.text('Вернуть'));
    await t.pump();
    expect(await req.answer.future, isTrue);
  });
}
