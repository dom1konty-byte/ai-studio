import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:material_ui/material_ui.dart' show Text, Key, ValueKey, Image, AnimatedScale, KeyedSubtree, IconButton, OutlinedButton, FilledButton;
import 'package:flutter/services.dart' show LogicalKeyboardKey;

import 'package:flutter_test/flutter_test.dart';
import 'package:profili_pk/models/action_config.dart';
import 'package:profili_pk/models/profile.dart';
import 'package:profili_pk/state/app_controller.dart';
import 'package:profili_pk/ui/app.dart';
import 'package:profili_pk/ui/profile_editor.dart';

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
final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

List<Profile> _trio() => [
      for (final (i, n) in ['Альфа', 'Бета', 'Гамма'].indexed)
        Profile(
          id: 'p$i',
          name: n,
          icon: '🎮',
          color: 0xFF3D7BFF,
          actions: const [PowerConfig(guid: highPower)],
        ),
    ];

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
    testWidgets('главная ${size.width.toInt()}x${size.height.toInt()}: герой, карусель и вкладки слева без переполнения', (t) async {
      await _pump(t, size, _many());
      expect(find.byKey(const Key('hero')), findsOneWidget);
      expect(find.byKey(const Key('hero-title')), findsOneWidget);
      expect(find.byKey(const Key('hero-play')), findsOneWidget);
      expect(find.text('▶ Включить'), findsOneWidget);
      expect(find.textContaining('Cyberpunk'), findsWidgets);
      expect(find.text('Ctrl+Alt+0'), findsOneWidget); // кейкап
      expect(find.byKey(const Key('add-tile')), findsOneWidget);
      // Группы текстом сверху слева, ряд иконок под ними.
      expect(t.getTopLeft(find.text('Игры')).dx, lessThan(200));
      expect(t.getTopLeft(find.text('Работа')).dx, greaterThan(t.getTopLeft(find.text('Игры')).dx));
      expect(t.getTopLeft(find.text('Работа')).dy, t.getTopLeft(find.text('Игры')).dy);
      expect(find.text('Кино'), findsOneWidget);
      expect(find.byKey(const Key('tab-add')), findsOneWidget);
      expect(t.getTopLeft(find.byKey(const ValueKey('card-p0'))).dy, greaterThan(t.getBottomLeft(find.text('Игры')).dy));
      // Фон на весь экран окна.
      expect(t.getSize(find.byKey(const Key('hero'))).width, size.width);
      expect(t.getSize(find.byKey(const Key('hero'))).height, size.height);
      expect(find.byKey(const Key('home-heavy')), findsOneWidget);
      expect(find.byKey(const Key('open-settings')), findsOneWidget);
      expect(find.byKey(const Key('home-revert')), findsOneWidget); // видна всегда, но неактивна
      expect(find.byWidgetPredicate((w) => w is OutlinedButton && w.key == const Key('home-revert') && w.onPressed == null).evaluate().length + find.byWidgetPredicate((w) => w is IconButton && w.key == const Key('home-revert') && w.onPressed == null).evaluate().length, 1);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('900x600: активный профиль с логотипом, длинным названием и тремя устройствами звука', (t) async {
    final rig = await _pump(t, const Size(900, 600), _many());
    rig.c.covers.dir.createSync(recursive: true);
    File('${rig.c.covers.dir.path}/p0.logo.png').writeAsBytesSync(_png);
    File('${rig.c.covers.dir.path}/p0.hero.jpg').writeAsBytesSync(_png);
    rig.c.coverRev++;
    rig.c.notifyListeners();
    await t.pump();
    await t.runAsync(() => rig.c.activate(rig.c.profiles.first));
    await _until(t, () => rig.c.isActive && !rig.c.busy);
    await t.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const Key('hero-revert')), findsOneWidget);
    expect(find.text('АКТИВЕН'), findsOneWidget);
    expect(find.byKey(const Key('card-active')), findsOneWidget);
    await t.pump();
  });

  testWidgets('герой меняется при наведении на карточку и возвращается при уходе курсора', (t) async {
    await _pump(t, const Size(1280, 800), _trio());
    String title() => t.widget<Text>(find.byKey(const Key('hero-title'))).data!;
    expect(title(), 'Альфа');
    final g = await t.createGesture(kind: PointerDeviceKind.mouse);
    await g.addPointer(location: Offset.zero);
    addTearDown(g.removePointer);
    await g.moveTo(t.getCenter(find.byKey(const ValueKey('card-p2'))));
    await t.pump();
    expect(title(), 'Гамма');
    await g.moveTo(t.getCenter(find.byKey(const ValueKey('card-p1'))));
    await t.pump();
    expect(title(), 'Бета');
    await g.moveTo(const Offset(5, 5));
    await t.pump(const Duration(milliseconds: 200));
    expect(title(), 'Альфа');
    expect(t.takeException(), isNull);
  });

  testWidgets('зазор между карточками: герой не мерцает, сброс только при выходе из карусели', (t) async {
    await _pump(t, const Size(1280, 800), _trio());
    String title() => t.widget<Text>(find.byKey(const Key('hero-title'))).data!;
    final g = await t.createGesture(kind: PointerDeviceKind.mouse);
    await g.addPointer(location: Offset.zero);
    addTearDown(g.removePointer);
    await g.moveTo(t.getCenter(find.byKey(const ValueKey('card-p2'))));
    await t.pump();
    expect(title(), 'Гамма');
    // Зазор справа от карточки: всё ещё внутри карусели.
    final r = t.getRect(find.byKey(const ValueKey('card-p2')));
    await g.moveTo(Offset(r.right + 6, r.center.dy));
    await t.pump();
    expect(title(), 'Гамма');
    await g.moveTo(const Offset(5, 5));
    await t.pump(const Duration(milliseconds: 200));
    expect(title(), 'Альфа');
    expect(t.takeException(), isNull);
  });

  testWidgets('клик выбирает карточку (герой остаётся), двойной клик включает профиль', (t) async {
    final rig = await _pump(t, const Size(1280, 800), _trio());
    String title() => t.widget<Text>(find.byKey(const Key('hero-title'))).data!;
    await t.tap(find.byKey(const ValueKey('card-p1')));
    await t.pump();
    expect(title(), 'Бета');
    expect(rig.c.isActive, isFalse);
    await t.tap(find.byKey(const ValueKey('card-p2')));
    await t.tap(find.byKey(const ValueKey('card-p2')));
    await _until(t, () => rig.c.activeId == 'p2' && !rig.c.busy);
    expect(title(), 'Гамма');
    expect(find.text('АКТИВЕН'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Enter на выбранной карточке включает профиль', (t) async {
    final rig = await _pump(t, const Size(1280, 800), _trio());
    await t.tap(find.byKey(const ValueKey('card-p1')));
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await _until(t, () => rig.c.activeId == 'p1' && !rig.c.busy);
    expect(t.takeException(), isNull);
  });

  testWidgets('стрелки ←/→ переключают выбор: подпись под иконкой и название меняются; на краях стоп', (t) async {
    final rig = await _pump(t, const Size(1280, 800), _trio());
    String title() => t.widget<Text>(find.byKey(const Key('hero-title'))).data!;
    String label() => t.widget<Text>(find.byKey(const Key('tile-name'))).data!;
    expect(label(), 'Альфа');
    expect(find.byKey(const Key('tile-name')), findsOneWidget); // подпись только у выбранной
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pump(const Duration(milliseconds: 200));
    expect(title(), 'Бета');
    expect(label(), 'Бета');
    expect(t.widget<AnimatedScale>(find.descendant(of: find.byKey(const ValueKey('card-p1')), matching: find.byKey(const Key('card-scale')))).scale, greaterThan(1));
    expect(t.widget<AnimatedScale>(find.descendant(of: find.byKey(const ValueKey('card-p0')), matching: find.byKey(const Key('card-scale')))).scale, 1);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pump(const Duration(milliseconds: 200));
    expect(title(), 'Гамма');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pump(const Duration(milliseconds: 200));
    expect(title(), 'Бета');
    expect(rig.c.isActive, isFalse);
    // Enter включает выбранный стрелками.
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await _until(t, () => rig.c.activeId == 'p1' && !rig.c.busy);
    expect(t.takeException(), isNull);
  });

  testWidgets('выбор меняет фон героя: у каждого профиля свой ключ фона', (t) async {
    await _pump(t, const Size(1280, 800), _trio());
    Key? bgKey() => t.widget<KeyedSubtree>(find.descendant(of: find.byKey(const Key('hero')), matching: find.byType(KeyedSubtree)).first).key;
    final first = bgKey();
    await t.tap(find.byKey(const ValueKey('card-p2')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(bgKey(), isNot(first));
    expect(bgKey().toString(), contains('p2'));
  });

  testWidgets('«…»: Изменить, Сменить фон, Закрепить/Открепить, Удалить', (t) async {
    final rig = await _pump(t, const Size(1280, 800), _trio());
    Future<void> open() async {
      await t.tap(find.byKey(const Key('hero-more')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
    }

    await open();
    for (final x in ['Изменить', '🖼 Сменить фон', '📌 Закрепить первой', 'Удалить']) {
      expect(find.text(x), findsOneWidget);
    }
    // Сменить фон.
    await t.tap(find.text('🖼 Сменить фон'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Фон профиля'), findsOneWidget);
    await t.tap(find.byKey(const Key('bg-cancel')));
    await t.pump(const Duration(milliseconds: 300));
    // Закрепить -> Открепить.
    await t.tap(find.byKey(const ValueKey('card-p2')));
    await t.pump();
    await open();
    await t.tap(find.text('📌 Закрепить первой'));
    await _until(t, () => rig.c.byId('p2')!.pinned && find.byKey(const Key('card-pin')).evaluate().isNotEmpty);
    expect(find.byKey(const Key('card-pin')), findsOneWidget);
    await open();
    expect(find.text('📌 Открепить'), findsOneWidget);
    await t.tap(find.text('📌 Открепить'));
    await _until(t, () => !rig.c.byId('p2')!.pinned && find.byKey(const Key('card-pin')).evaluate().isEmpty);
    await t.pump(const Duration(milliseconds: 400));
    // Изменить открывает редактор.
    await open();
    await t.tap(find.text('Изменить'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byType(ProfileEditor), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.byType(ProfileEditor), findsNothing);
    // Удалить: подтверждение.
    await open();
    await t.tap(find.text('Удалить'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Удалить профиль?'), findsOneWidget);
    await t.runAsync(() => t.tap(find.widgetWithText(FilledButton, 'Удалить')));
    await _until(t, () => rig.c.byId('p2') == null);
    expect(rig.c.profiles.length, 2);
    expect(t.takeException(), isNull);
  });

  testWidgets('кнопка героя: «Играть» для игры, «Включить» для профиля, «Вернуть как было» для активного', (t) async {
    final rig = await _pump(t, const Size(1280, 800), [gameProfile(), powerProfile()]);
    expect(find.text('▶ Играть'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('card-p1')));
    await t.pump();
    expect(find.text('▶ Включить'), findsOneWidget);
    await t.tap(find.byKey(const Key('hero-play')));
    await _until(t, () => rig.c.activeId == 'p1' && !rig.c.busy);
    expect(find.text('■ Вернуть как было'), findsOneWidget);
    expect(t.widget<OutlinedButton>(find.byKey(const Key('home-revert'))).onPressed, isNotNull);
    await t.tap(find.byKey(const Key('hero-revert')));
    await _until(t, () => !rig.c.isActive && find.byKey(const Key('hero-play')).evaluate().isNotEmpty);
    expect(find.text('▶ Включить'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('фон героя: hero.jpg, иначе размытая обложка, иначе градиент с эмодзи', (t) async {
    final rig = await _pump(t, const Size(1280, 800), _trio());
    final dir = rig.c.covers.dir..createSync(recursive: true);
    expect(find.byWidgetPredicate((w) => w is Image && w.key.toString().contains('hero-img')), findsNothing);
    expect(find.byWidgetPredicate((w) => w is Image && w.key.toString().contains('hero-cover')), findsNothing);
    // Только обложка.
    File('${dir.path}/p0.jpg').writeAsBytesSync(_png);
    rig.c.profiles = [rig.c.profiles.first.copyWith(cover: 'p0.jpg'), ...rig.c.profiles.skip(1)];
    rig.c.coverRev++;
    rig.c.notifyListeners();
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    await t.pump(const Duration(milliseconds: 200));
    expect(find.byWidgetPredicate((w) => w is Image && w.key.toString().contains('hero-cover')), findsOneWidget);
    // Появился фон и логотип.
    File('${dir.path}/p0.hero.jpg').writeAsBytesSync(_png);
    File('${dir.path}/p0.logo.png').writeAsBytesSync(_png);
    rig.c.coverRev++;
    rig.c.notifyListeners();
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    await t.pump(const Duration(milliseconds: 200));
    expect(find.byWidgetPredicate((w) => w is Image && w.key.toString().contains('hero-img')), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is Image && w.key.toString().contains('hero-cover')), findsNothing);
    expect(find.byWidgetPredicate((w) => w is Image && w.key.toString().contains('hero-logo')), findsOneWidget);
    expect(find.byKey(const Key('hero-title')), findsNothing); // вместо текста — логотип
    expect(t.takeException(), isNull);
  });

  testWidgets('активный профиль: бейдж, «Вернуть как было» справа сверху оживает и возвращает', (t) async {
    final rig = await _pump(t, const Size(900, 600), [powerProfile()]);
    expect(find.text('АКТИВЕН'), findsNothing);
    expect(t.widget<IconButton>(find.byKey(const Key('home-revert'))).onPressed, isNull); // узкое окно: значок
    await t.runAsync(() => rig.c.activate(powerProfile()));
    await _until(t, () => find.text('АКТИВЕН').evaluate().isNotEmpty);
    expect(t.widget<IconButton>(find.byKey(const Key('home-revert'))).onPressed, isNotNull);
    expect(t.takeException(), isNull);
    await t.runAsync(() async {
      await t.tap(find.byKey(const Key('home-revert')));
      await until(() => !rig.c.isActive);
    });
    await _until(t, () => find.text('АКТИВЕН').evaluate().isEmpty);
    expect(t.widget<IconButton>(find.byKey(const Key('home-revert'))).onPressed, isNull);
  });

  testWidgets('пустая группа «Игры»: только плитка «+»', (t) async {
    await _pump(t, const Size(900, 600), []);
    expect(find.byKey(const Key('hero-empty')), findsOneWidget);
    expect(find.byKey(const Key('add-tile')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('плитка с ошибкой: красная строка вместо сводки', (t) async {
    final rig = await _pump(t, const Size(900, 600), [gameProfile()]);
    rig.c.profiles = [gameProfile()];
    rig.c.problems = {'g1': 'Не найден exe игры'};
    rig.c.notifyListeners();
    await t.pump();
    expect(find.text('Не найден exe игры'), findsOneWidget); // в герое
    expect(find.text('Исправить'), findsOneWidget);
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
