import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:damir_trade/logic/sessions.dart';
import 'package:damir_trade/logic/trade.dart';
import 'package:damir_trade/ui/journal/journal_screen.dart';
import 'package:damir_trade/ui/stats/stats_screen.dart';

import '../helpers.dart';

void main() {
  testWidgets('дневник: пустое состояние', (tester) async {
    phoneSize(tester);
    final deps = (await tester.runAsync(makeDeps))!;
    await pumpApp(tester, JournalScreen(deps: deps));
    await tester.pumpAndSettle();
    expect(find.text('Сделок пока нет'), findsOneWidget);
    expect(
      find.text('Закрыли сделку — запишите её и оцените исполнение'),
      findsOneWidget,
    );
    expect(find.text('Добавить сделку'), findsOneWidget);
  });

  Future<void> seed(WidgetTester tester, deps) async {
    await tester.runAsync(() async {
      for (var k = 0; k < 3; k++) {
        await deps.journal.save(
          Trade(
            openedAt: DateTime.now().toUtc().subtract(Duration(hours: k)),
            symbol: k == 2 ? 'EURUSD' : 'XAUUSD',
            direction: k.isEven ? Direction.buy : Direction.sell,
            zone: Zone.ob,
            rr: k == 1 ? -1 : 5,
            result: k == 1 ? TradeResult.sl : TradeResult.tp1,
            planFollowed: k != 1,
            violations: k == 1 ? const ['emotions', 'moved_stop'] : const [],
            session: detectSession(DateTime.now()),
          ),
        );
      }
    });
  }

  testWidgets('дневник: список, фильтр «Нарушения», пустой результат фильтра', (
    tester,
  ) async {
    phoneSize(tester);
    final deps = (await tester.runAsync(makeDeps))!;
    await seed(tester, deps);
    await pumpApp(tester, JournalScreen(deps: deps));
    await tester.pumpAndSettle();
    expect(find.text('XAUUSD'), findsNothing); // символ в Text.rich
    expect(find.textContaining('нарушено', findRichText: true), findsOneWidget);
    expect(
      find.textContaining('нарушено: 2', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('Сделка'), findsNothing); // «+» теперь на панели навигации
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.text('+5.0'), findsNWidgets(2));

    // шапка: сумма RR и «Строго по плану»
    expect(find.text('+9.0 RR', findRichText: true), findsOneWidget);
    expect(find.text('2 из 3 сделок без нарушений'), findsOneWidget);
    expect(find.text('67%'), findsOneWidget);
    expect(find.text('Итог за всё время'), findsOneWidget);
    // таблетка-выбор периода
    await tester.tap(find.text('Всё ›'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Неделя'));
    await tester.pumpAndSettle();
    expect(find.text('Итог за неделю'), findsOneWidget);
    expect(find.text('Неделя ›'), findsOneWidget);

    final chip = find.text('Нарушения');
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    await tester.tap(chip);
    await tester.pump();
    expect(find.text('+5.0'), findsNothing);
    expect(find.text('−1.0'), findsOneWidget);

    deps.journal.setSymbol('EURUSD');
    await tester.pump();
    expect(find.text('Ничего не найдено'), findsOneWidget);
    await tester.tap(find.text('Сбросить фильтры'));
    await tester.pump();
    expect(find.text('Ничего не найдено'), findsNothing);
  });

  testWidgets('статистика: пусто и с данными (360 dp)', (tester) async {
    phoneSize(tester);
    final deps = (await tester.runAsync(makeDeps))!;
    await pumpApp(tester, StatsScreen(deps: deps), textScale: 1.5);
    await tester.pumpAndSettle();
    expect(find.text('Нужно минимум 2 сделки'), findsNWidgets(2));
    expect(find.textContaining('BE не считается'), findsOneWidget);

    await seed(tester, deps);
    await tester.pumpAndSettle();
    expect(find.text('Нужно минимум 2 сделки'), findsNothing);
    expect(find.textContaining('3 сделки · средний RR +3.0'), findsOneWidget);
    expect(find.text('67%'), findsNWidgets(2)); // винрейт и «по плану»
    for (final name in ['Месяц', 'Инструмент', 'Зона', 'Сессия', 'Неделя']) {
      await tester.scrollUntilVisible(
        find.text(name),
        200,
        scrollable: find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
    }
  });
}
