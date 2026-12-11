import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:damir_trade/app.dart';
import 'package:damir_trade/ui/journal/trade_form_screen.dart';

import '../helpers.dart';

void main() {
  testWidgets(
    'форма сделки: подстановка из калькулятора, ошибки, выход с диалогом',
    (tester) async {
      phoneSize(tester, h: 2400);
      final deps = (await tester.runAsync(makeDeps))!;
      await pumpApp(
        tester,
        Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(ctx).push(
                  MaterialPageRoute<void>(
                    builder: (_) => TradeFormScreen(
                      deps: deps,
                      prefill: const TradePrefill(
                        symbol: 'XAUUSD',
                        isBuy: false,
                        lot: 0.2,
                        riskUsd: 100,
                      ),
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
        textScale: 1.5,
      );
      await tester.tap(find.text('open'));
      await settleFonts(tester);

      expect(find.text('Новая сделка'), findsOneWidget);
      expect(find.text('0.2'), findsOneWidget);
      expect(find.text('100.00'), findsOneWidget);
      expect(find.textContaining('авто'), findsOneWidget);

      // сохранить без обязательных полей
      await tester.tap(find.text('Сохранить'));
      await tester.pump();
      expect(find.text('Выберите зону'), findsOneWidget);
      expect(find.text('Выберите результат'), findsOneWidget);

      // правка -> закрытие -> диалог
      await tester.tap(find.text('FVG'));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(find.text('Выйти без сохранения?'), findsOneWidget);
      await tester.tap(find.text('Остаться'));
      await tester.pumpAndSettle();
      expect(find.text('Новая сделка'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Выйти'));
      await tester.pumpAndSettle();
      expect(find.text('Новая сделка'), findsNothing);
      await settleFonts(tester);
    },
  );

  testWidgets('приложение: 4 вкладки и настройки на 360 dp', (tester) async {
    phoneSize(tester);
    final deps = (await tester.runAsync(makeDeps))!;
    await tester.pumpWidget(DisciploApp(deps: deps));
    await settleFonts(tester);
    for (final name in ['Калькулятор', 'Дневник', 'Статистика', 'Чек-лист']) {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(name),
        ),
      );
      await settleFonts(tester);
    }
    await tester.tap(find.byTooltip('Настройки').first);
    await settleFonts(tester);
    expect(find.text('Редактор чек-листа'), findsOneWidget);
    for (final n in [
      'Инструменты',
      'Редактор чек-листа',
      'Границы сессий',
      'Экспорт CSV',
    ]) {
      await tester.tap(find.text(n));
      await settleFonts(tester);
      await tester.pageBack();
      await settleFonts(tester);
    }
  });
}
