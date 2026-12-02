import 'dart:ui';

import 'package:flutter/widgets.dart' show Scrollable;

import 'package:flutter_test/flutter_test.dart';
import 'package:profili_pk/models/action_config.dart';
import 'package:profili_pk/models/profile.dart';
import 'package:profili_pk/state/app_controller.dart';
import 'package:profili_pk/ui/app.dart';

import 'support.dart';

class _FakeWindow implements WindowPresenter {
  int shown = 0;
  @override
  Future<void> bringToFront() async => shown++;
}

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

/// Ждём условие: даём асинхронным операциям (запись файлов) закончиться и перерисовываем.
Future<void> _until(WidgetTester t, bool Function() cond) async {
  for (var i = 0; i < 400 && !cond(); i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await t.pump();
  }
  expect(cond(), isTrue, reason: 'условие не выполнилось');
}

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
      await t.scrollUntilVisible(find.text('Добавить игру'), 300, scrollable: find.byType(Scrollable).last);
      expect(find.text('Добавить игру'), findsOneWidget);
      expect(find.text('Игры'), findsOneWidget);
      expect(find.text('Работа'), findsOneWidget);
      expect(find.text('Кино'), findsOneWidget);
      expect(find.text('+'), findsOneWidget);
      expect(find.text('Вкладка «Игры»: 5 игр'), findsOneWidget);
      expect(find.text('Общие для «Игры»'), findsOneWidget);
      expect(find.text('Настройки'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('полоса статуса появляется при активном профиле и исчезает после возврата', (t) async {
    final rig = await _pump(t, const Size(900, 600), [powerProfile()]);
    expect(find.text('Вернуть как было'), findsNothing);
    expect(find.text('АКТИВЕН'), findsNothing);
    await t.runAsync(() => rig.c.activate(powerProfile()));
    await _until(t, () => find.text('АКТИВЕН').evaluate().isNotEmpty);
    expect(find.text('Вернуть как было'), findsOneWidget);
    expect(find.text('АКТИВЕН'), findsOneWidget);
    expect(find.textContaining('Активен:'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.runAsync(() async {
      await t.tap(find.text('Вернуть как было'));
      await until(() => !rig.c.isActive);
    });
    await _until(t, () => find.text('Вернуть как было').evaluate().isEmpty);
    expect(find.text('Вернуть как было'), findsNothing);
  });

  testWidgets('пустая вкладка «Игры»: только «Добавить игру»', (t) async {
    await _pump(t, const Size(900, 600), []);
    expect(find.text('Вкладка «Игры»: 0 игр'), findsOneWidget);
    expect(find.text('Добавить игру'), findsOneWidget);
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

  testWidgets('R3: перед диалогом окно показывается; R2: ранний запрос не теряется', (t) async {
    t.view.physicalSize = const Size(900, 600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final rig = Rig(listen: false);
    addTearDown(rig.close);
    final win = _FakeWindow();
    final early = RecoverRequest('Работа');
    rig.c.emit(early); // до того, как навигатор построен
    await t.pumpWidget(ProfiliApp(controller: rig.c, window: win));
    for (var i = 0; i < 5; i++) {
      await t.pump();
    }
    expect(win.shown, 1);
    expect(find.textContaining('не был отменён. Вернуть как было?'), findsOneWidget);
    await t.tap(find.text('Вернуть'));
    await t.pump();
    expect(await early.answer.future, isTrue);
  });
}
