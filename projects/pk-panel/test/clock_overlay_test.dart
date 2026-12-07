import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pk_panel/main.dart';
import 'package:pk_panel/services/app_services.dart';
import 'package:pk_panel/widgets/clock_overlay.dart';

import 'support/fakes.dart';
import 'support/fonts.dart';

Future<(FakeNet, FakeTransport, FakeScreenAwake, AppServices)> _open(
  WidgetTester tester, {
  Map<String, Object> prefs = const {},
}) async {
  tester.view.physicalSize = const Size(740, 360);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final net = FakeNet();
  final awake = FakeScreenAwake();
  final services = await makeServices(net: net, prefs: prefs, awake: awake);
  await tester.pumpWidget(App(services: services));
  await tester.pump();
  await tester.pump();
  final t = net.last;
  t.say(helloMsg());
  t.say({'t': 'authed'});
  t.say(catalogMsg());
  t.say(statsMsg());
  t.say(mediaMsg());
  t.say(studioMsg());
  await tester.pump();
  await tester.pump();
  return (net, t, awake, services);
}

Finder _in(Finder f) =>
    find.descendant(of: find.byType(ClockOverlay), matching: f);

void main() {
  setUpAll(loadFonts);

  testWidgets(
    'луна открывает часы без overflow, wakelock включён; касание закрывает и выключает',
    (tester) async {
      final (_, _, awake, _) = await _open(tester);
      expect(find.byType(ClockOverlay), findsNothing);
      await tester.tap(find.byIcon(Icons.bedtime_outlined));
      await tester.pump();
      expect(find.byType(ClockOverlay), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(_in(find.text('23:41')), findsOneWidget);
      expect(_in(find.textContaining('CPU')), findsOneWidget);
      expect(_in(find.textContaining('GPU')), findsOneWidget);
      expect(_in(find.text('♪ The Weeknd — Blinding Lights')), findsOneWidget);
      expect(_in(find.text('−4°')), findsOneWidget);
      expect(awake.calls, ['enable', 'enable', 'dim']);
      await tester.tap(find.byType(ClockOverlay));
      await tester.pump();
      expect(find.byType(ClockOverlay), findsNothing);
      expect(awake.calls, ['enable', 'enable', 'dim', 'undim']);
    },
  );

  testWidgets('текст часов без подчёркивания (есть Material-предок)', (
    tester,
  ) async {
    await _open(tester);
    await tester.tap(find.byIcon(Icons.bedtime_outlined));
    await tester.pump();
    for (final e in _in(find.byType(Text)).evaluate()) {
      final style = DefaultTextStyle.of(e).style
          .merge((e.widget as Text).style);
      expect(
        style.decoration,
        isNot(TextDecoration.underline),
        reason: (e.widget as Text).data,
      );
    }
  });

  testWidgets('касание не доходит до кнопок под оверлеем', (tester) async {
    final (_, t, _, _) = await _open(tester);
    final block = tester.getCenter(find.text('Блок'));
    await tester.tap(find.byIcon(Icons.bedtime_outlined));
    await tester.pump();
    final n = t.sent.length;
    await tester.tapAt(block);
    await tester.pump();
    expect(find.byType(ClockOverlay), findsNothing);
    expect(t.sent.length, n);
  });

  testWidgets(
    'без трека, без связи и без погоды: нет трека, нет CPU/GPU, нет overflow',
    (tester) async {
      final (net, t, _, _) = await _open(tester);
      t.say({'t': 'media', 'media': null});
      await tester.pump();
      t.drop();
      await tester.pump();
      await tester.tap(find.byIcon(Icons.bedtime_outlined));
      await tester.pump();
      expect(find.byType(ClockOverlay), findsOneWidget);
      expect(_in(find.textContaining('♪')), findsNothing);
      expect(_in(find.textContaining('CPU')), findsNothing);
      expect(_in(find.textContaining('GPU')), findsNothing);
      expect(tester.takeException(), isNull);
      expect(net, isNotNull);
    },
  );

  testWidgets('авто-включение через 1 минуту по умолчанию', (tester) async {
    final (_, _, awake, _) = await _open(tester);
    await tester.pump(const Duration(seconds: 59));
    expect(find.byType(ClockOverlay), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(find.byType(ClockOverlay), findsOneWidget);
    expect(awake.calls.last, 'dim');
    await tester.tap(find.byType(ClockOverlay));
    await tester.pump();
    expect(awake.calls, ['enable', 'enable', 'dim', 'undim']);
  });

  testWidgets('настройка 0 — часы сами не включаются; 1 минута — включаются', (
    tester,
  ) async {
    await _open(
      tester,
      prefs: {'idleMinutes': 0, 'clockInsteadOfSleep': false},
    );
    await tester.pump(const Duration(minutes: 20));
    expect(find.byType(ClockOverlay), findsNothing);
  });

  testWidgets('1 минута', (tester) async {
    await _open(tester, prefs: {'idleMinutes': 1});
    await tester.pump(const Duration(seconds: 61));
    expect(find.byType(ClockOverlay), findsOneWidget);
  });

  testWidgets('касание сбрасывает таймер бездействия', (tester) async {
    await _open(tester, prefs: {'idleMinutes': 1});
    await tester.pump(const Duration(seconds: 50));
    await tester.tapAt(const Offset(5, 340));
    await tester.pump(const Duration(seconds: 50));
    expect(find.byType(ClockOverlay), findsNothing);
    await tester.pump(const Duration(seconds: 11));
    expect(find.byType(ClockOverlay), findsOneWidget);
  });

  testWidgets(
    'открытый экран настроек (не текущий маршрут) — часы не включаются',
    (tester) async {
      await _open(tester, prefs: {'idleMinutes': 1});
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 3));
      expect(find.byType(ClockOverlay), findsNothing);
    },
  );
  testWidgets(
    'вместо сна: wakelock держится на переднем плане, снимается в фоне, возвращается',
    (tester) async {
      final (_, _, awake, _) = await _open(tester);
      expect(awake.calls, ['enable']);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      expect(awake.calls.last, 'disable');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(awake.calls.last, 'enable');
    },
  );

  testWidgets('настройка выкл: wakelock не включается на старте', (
    tester,
  ) async {
    final (_, _, awake, _) = await _open(
      tester,
      prefs: {'clockInsteadOfSleep': false},
    );
    expect(awake.calls, isNot(contains('enable')));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(awake.calls, isNot(contains('enable')));
  });

  testWidgets('часы приглушают яркость и возвращают; wakelock остаётся', (
    tester,
  ) async {
    final (_, _, awake, _) = await _open(tester);
    awake.calls.clear();
    await tester.tap(find.byIcon(Icons.bedtime_outlined));
    await tester.pump();
    expect(awake.calls, ['enable', 'dim']);
    await tester.tap(find.byType(ClockOverlay));
    await tester.pump();
    expect(awake.calls, ['enable', 'dim', 'undim']);
  });

  testWidgets(
    'настройки на 740×360 без overflow, «Выкл» только без режима «вместо сна»',
    (tester) async {
      await _open(tester);
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();
      expect(
        find.text('Вместо сна экрана — часы', skipOffstage: false),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(SegmentedButton<int>),
          matching: find.text('Выкл'),
          skipOffstage: false,
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.byKey(const Key('sw-clock-sleep')),
        100,
      );
      await tester.tap(find.byKey(const Key('sw-clock-sleep')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(SegmentedButton<int>),
          matching: find.text('Выкл'),
          skipOffstage: false,
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
