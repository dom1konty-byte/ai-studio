import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:damir_trade/ui/calculator/calculator_screen.dart';

import '../helpers.dart';

Future<void> enter(WidgetTester t, String label, String text) async {
  final f = find.widgetWithText(TextField, label);
  await t.ensureVisible(f);
  await t.enterText(f, text);
  await t.pump();
}

void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'калькулятор: XAUUSD 10000/1%/2650/2645 -> 0.20 (360 dp, x$scale)',
      (tester) async {
        phoneSize(tester, h: 3200);
        final deps = (await tester.runAsync(makeDeps))!;
        await pumpApp(tester, CalculatorScreen(deps: deps), textScale: scale);
        await tester.pumpAndSettle();

        expect(find.text('XAUUSD'), findsOneWidget);
        expect(find.text('Заполните вход и стоп'), findsOneWidget);

        await enter(tester, r'Баланс, $', '10000');
        await enter(tester, 'Цена входа', '2650');
        await enter(tester, 'Stop Loss', '2645');

        expect(find.text('1 п. = 0.01 (как MT5)'), findsOneWidget);
        expect(find.byKey(const Key('lot_value')), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(const Key('lot_value'))).data,
          '0.20',
        );
        expect(find.textContaining('100.00 \$'), findsWidgets);
        expect(find.textContaining('2675.00'), findsOneWidget);
        expect(find.text('На TP1 закрыть 50% и стоп в БУ'), findsOneWidget);
      },
    );
  }

  testWidgets('калькулятор: суммы в \$ видны, без переполнения (360, x1.5)', (
    tester,
  ) async {
    phoneSize(tester, h: 3200);
    final deps = (await tester.runAsync(makeDeps))!;
    await pumpApp(tester, CalculatorScreen(deps: deps), textScale: 1.5);
    await tester.pumpAndSettle();
    await enter(tester, r'Баланс, $', '10000');
    await enter(tester, 'Цена входа', '2650');
    await enter(tester, 'Stop Loss', '2645');
    await enter(tester, 'TP2 по структуре (необязательно)', '2690');

    String t(String k) => tester.widget<Text>(find.byKey(Key(k))).data!;
    expect(t('usd_sl'), '\u2212100.00 \$');
    expect(t('usd_tp1_full'), '+500.00 \$');
    expect(t('usd_tp2_full'), '+800.00 \$');
    expect(t('usd_plan_half'), '+250.00 \$ (0.10 лот)');
    expect(t('usd_plan_be'), '+250.00 \$');
    expect(t('usd_plan_tp2'), '+650.00 \$');
    expect(find.text('По плану (50% на TP1 + БУ)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('калькулятор: лот 0.01 — 50% закрыть нельзя', (tester) async {
    phoneSize(tester, h: 3200);
    final deps = (await tester.runAsync(makeDeps))!;
    await pumpApp(tester, CalculatorScreen(deps: deps), textScale: 1.5);
    await tester.pumpAndSettle();
    await enter(tester, r'Баланс, $', '500');
    await enter(tester, 'Цена входа', '2650');
    await enter(tester, 'Stop Loss', '2645');
    expect(find.text('Лот 0.01 \u2014 50% закрыть нельзя'), findsOneWidget);
    expect(find.byKey(const Key('usd_plan_half')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('калькулятор: SL выше входа для Buy — ошибка у поля, лота нет', (
    tester,
  ) async {
    phoneSize(tester, h: 3200);
    final deps = (await tester.runAsync(makeDeps))!;
    await pumpApp(tester, CalculatorScreen(deps: deps));
    await tester.pumpAndSettle();
    await enter(tester, r'Баланс, $', '10000');
    await enter(tester, 'Цена входа', '2650');
    await enter(tester, 'Stop Loss', '2655');
    expect(find.text('SL должен быть ниже входа'), findsOneWidget);
    expect(find.byKey(const Key('lot_value')), findsNothing);
  });

  testWidgets('калькулятор: лот меньше минимального — предупреждение, лот 0', (
    tester,
  ) async {
    phoneSize(tester, h: 3200);
    final deps = (await tester.runAsync(makeDeps))!;
    await tester.runAsync(() async {
      deps.calculator.setInstrument(deps.instruments.bySymbol('EURUSD')!);
    });
    await pumpApp(tester, CalculatorScreen(deps: deps));
    await tester.pumpAndSettle();
    await enter(tester, r'Баланс, $', '500');
    await enter(tester, 'Цена входа', '1.085');
    await enter(tester, 'Stop Loss', '1.079');
    await tester.ensureVisible(find.byKey(const Key('lot_value')));
    expect(
      tester.widget<Text>(find.byKey(const Key('lot_value'))).data,
      '0.00',
    );
    expect(find.textContaining('Лот меньше минимального 0.01'), findsOneWidget);
  });

  testWidgets('калькулятор: «Копировать всё» кладёт строку в буфер', (
    tester,
  ) async {
    String? clip;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clip = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    phoneSize(tester, h: 3200);
    final deps = (await tester.runAsync(makeDeps))!;
    await pumpApp(tester, CalculatorScreen(deps: deps));
    await tester.pumpAndSettle();
    await enter(tester, r'Баланс, $', '10000');
    await enter(tester, 'Цена входа', '2650');
    await enter(tester, 'Stop Loss', '2645');

    await tester.tap(find.text('Копировать всё'));
    await tester.pump();
    expect(clip, 'XAUUSD Buy 0.20 | Вход 2650.00 | SL 2645.00 | TP1 2675.00');
    expect(
      find.text('Скопировано: лот 0.20, SL 2645.00, TP1 2675.00'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('copy_SL')));
    await tester.pump();
    expect(clip, '2645.00');
    expect(find.text('SL 2645.00 скопирован'), findsOneWidget);
  });
}
