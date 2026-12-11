import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:damir_trade/app.dart';
import 'package:damir_trade/state/app_deps.dart';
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

  Future<void> tapTab(WidgetTester tester, int k) async {
    await tester.tap(find.byKey(Key('tab_$k')));
    await settleFonts(tester);
  }

  Future<void> checkAll(WidgetTester tester, AppDeps deps) async {
    for (final it in deps.checklist.items) {
      deps.checklist.toggle(it, true);
    }
    await tester.pumpAndSettle();
  }

  testWidgets('приложение: таблетка навигации меняет вкладку, сверху нет '
      'переключателя', (tester) async {
    phoneSize(tester);
    final deps = (await tester.runAsync(makeDeps))!;
    await tester.pumpWidget(DisciploApp(deps: deps));
    await settleFonts(tester);
    expect(find.byType(NavPill), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byType(AppBar), findsNothing);
    expect(shownTab(tester), 0);
    // активная вкладка показывает подпись, остальные только иконки
    Finder label(String t) =>
        find.descendant(of: find.byType(NavPill), matching: find.text(t));
    expect(label('План'), findsOneWidget);
    expect(label('Лот'), findsNothing);

    var k = 1;
    for (final name in ['Лот', 'Дневник', 'Стат.', 'План']) {
      await tapTab(tester, k % 4);
      expect(shownTab(tester), k % 4, reason: name);
      expect(label(name), findsOneWidget, reason: name);
      k++;
    }
    await tapTab(tester, 1);
    expect(find.byKey(const Key('f_balance')), findsOneWidget);
    await tapTab(tester, 2);
    expect(find.text('Сделок пока нет'), findsOneWidget);
    await tapTab(tester, 3);
    expect(find.textContaining('BE не считается'), findsOneWidget);
    // состояние вкладок сохраняется
    await tapTab(tester, 1);
    await tester.enterText(find.byKey(const Key('f_balance')), '777');
    await tapTab(tester, 3);
    await tapTab(tester, 1);
    expect(find.text('777'), findsOneWidget);
  });

  testWidgets('приложение: фиолетовая кнопка на чек-листе заперта при неполном '
      'списке', (tester) async {
    phoneSize(tester, h: 1600);
    final deps = (await tester.runAsync(makeDeps))!;
    await tester.pumpWidget(DisciploApp(deps: deps));
    await settleFonts(tester);
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
    expect(find.byIcon(Icons.lock_open), findsNothing);

    await tester.tap(find.byKey(const Key('main_fab')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Вход запрещён. Не хватает:'), findsOneWidget);
    expect(shownTab(tester), 0);

    deps.checklist.toggle(deps.checklist.items.first, true);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
  });

  testWidgets('приложение: при полном списке кнопка = «Вход разрешён»', (
    tester,
  ) async {
    phoneSize(tester, h: 1600);
    final deps = (await tester.runAsync(makeDeps))!;
    await tester.pumpWidget(DisciploApp(deps: deps));
    await settleFonts(tester);
    await checkAll(tester, deps);
    expect(find.byIcon(Icons.lock_open), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline), findsNothing);

    await tester.tap(find.byKey(const Key('main_fab')));
    await settleFonts(tester);
    expect(shownTab(tester), 1);
    expect(find.text('Заполните вход и стоп'), findsOneWidget);
    // галочки сброшены, на других вкладках кнопка «+»
    expect(deps.checklist.checkedCount, 0);
    expect(find.byIcon(Icons.add), findsOneWidget);
  });

  testWidgets('приложение: «+» на других вкладках открывает форму сделки', (
    tester,
  ) async {
    phoneSize(tester, h: 2400);
    final deps = (await tester.runAsync(makeDeps))!;
    await tester.pumpWidget(DisciploApp(deps: deps));
    await settleFonts(tester);
    await tapTab(tester, 2);
    await tester.tap(find.byKey(const Key('main_fab')));
    await settleFonts(tester);
    expect(find.text('Новая сделка'), findsOneWidget);
  });

  testWidgets('приложение: без анимаций (disableAnimations) переключает '
      'мгновенно', (tester) async {
    phoneSize(tester);
    final deps = (await tester.runAsync(makeDeps))!;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: DisciploApp(deps: deps),
      ),
    );
    await settleFonts(tester);
    await tester.tap(find.byKey(const Key('tab_2')));
    await tester.pump();
    expect(shownTab(tester), 2);
    expect(
      find.descendant(of: find.byType(NavPill), matching: find.text('Дневник')),
      findsOneWidget,
    );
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
      expect(tester.takeException(), isNull);
      for (final k in [1, 2, 3, 0]) {
        await tapTab(tester, k);
        expect(tester.takeException(), isNull, reason: 'tab $k');
      }
      // с данными: калькулятор с результатом и ошибкой
      await tapTab(tester, 1);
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

      // чек-лист с частично отмеченными пунктами и полным списком
      await tapTab(tester, 0);
      deps.checklist.toggle(deps.checklist.items.first, true);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await checkAll(tester, deps);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip('Настройки'));
      await settleFonts(tester);
      expect(find.text('Редактор чек-листа'), findsOneWidget);
      expect(tester.takeException(), isNull);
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
