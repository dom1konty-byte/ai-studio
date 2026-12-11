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

  int shownTab(WidgetTester tester) => tester
      .widget<IndexedStack>(
        find.descendant(
          of: find.byType(HomeShell),
          matching: find.byType(IndexedStack),
        ),
      )
      .index!;

  Future<void> tapTab(WidgetTester tester, String name) async {
    await tester.tap(
      find.descendant(of: find.byType(TopTabs), matching: find.text(name)),
    );
    await settleFonts(tester);
  }

  testWidgets(
    'приложение: переключатель сверху меняет экран, нижней панели нет',
    (tester) async {
      phoneSize(tester);
      final deps = (await tester.runAsync(makeDeps))!;
      await tester.pumpWidget(DisciploApp(deps: deps));
      await settleFonts(tester);
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.text('Disciplo'), findsOneWidget);
      expect(shownTab(tester), 0);
      expect(find.text('Вход запрещён'), findsOneWidget);

      var k = 1;
      for (final name in ['Лот', 'Дневник', 'Стат.', 'Чек-лист']) {
        await tapTab(tester, name);
        expect(shownTab(tester), k % 4, reason: name);
        k++;
      }
      await tapTab(tester, 'Лот');
      expect(find.byKey(const Key('f_balance')), findsOneWidget);
      await tapTab(tester, 'Дневник');
      expect(find.text('Сделок пока нет'), findsOneWidget);
      await tapTab(tester, 'Стат.');
      expect(find.text('BE не считается'), findsOneWidget);
    },
  );

  testWidgets('приложение: «Вход разрешён» ведёт на вкладку «Лот»', (
    tester,
  ) async {
    phoneSize(tester, h: 1600);
    final deps = (await tester.runAsync(makeDeps))!;
    await tester.pumpWidget(DisciploApp(deps: deps));
    await settleFonts(tester);
    for (final it in deps.checklist.items) {
      deps.checklist.toggle(it, true);
    }
    await tester.pumpAndSettle();
    await tester.tap(find.text('Вход разрешён'));
    await settleFonts(tester);
    expect(shownTab(tester), 1);
    expect(find.text('Заполните вход и стоп'), findsOneWidget);
  });

  for (final scale in [1.0, 1.5]) {
    testWidgets('приложение: 4 вкладки и настройки, 360 dp, шрифт x$scale, '
        'без переполнений', (tester) async {
      phoneSize(tester);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final deps = (await tester.runAsync(makeDeps))!;
      await tester.pumpWidget(DisciploApp(deps: deps));
      await settleFonts(tester);
      for (final name in ['Лот', 'Дневник', 'Стат.', 'Чек-лист']) {
        await tapTab(tester, name);
        expect(tester.takeException(), isNull, reason: name);
      }
      // с данными: калькулятор с результатом и ошибкой, дневник со сделками
      await tapTab(tester, 'Лот');
      for (final e in {
        'f_balance': '10000',
        'f_entry': '2650',
        'f_stop': '2645',
        'f_tp2': '2690',
      }.entries) {
        await tester.enterText(find.byKey(Key(e.key)), e.value);
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.enterText(find.byKey(const Key('f_stop')), '2655');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip('Настройки'));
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
        expect(tester.takeException(), isNull, reason: n);
        await tester.pageBack();
        await settleFonts(tester);
      }
    });
  }
}
