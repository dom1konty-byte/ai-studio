import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:damir_trade/ui/checklist/checklist_screen.dart';

import '../helpers.dart';

String missingText(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('missing_text'))).data!;

Future<void> tapItem(WidgetTester tester, String text) async {
  final f = find.widgetWithText(CheckboxListTile, text);
  final sheet = find
      .descendant(
        of: find.byType(CustomScrollView),
        matching: find.byType(Scrollable),
      )
      .first;
  await tester.fling(sheet, const Offset(0, 3000), 5000);
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(f, 100, scrollable: sheet);
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets('чек-лист: прогресс и нарушения (360 dp, шрифт x$scale)', (
      tester,
    ) async {
      phoneSize(tester);
      final deps = (await tester.runAsync(makeDeps))!;
      var wentToCalc = 0;
      await pumpApp(
        tester,
        ChecklistScreen(deps: deps, onGoCalculator: () => wentToCalc++),
        textScale: scale,
      );

      // 0 из 8: карточка «вход запрещён», список недостающих пунктов
      expect(find.text('0 / 8', findRichText: true), findsOneWidget);
      expect(
        find.textContaining('вход запрещён', findRichText: true),
        findsOneWidget,
      );
      expect(missingText(tester), startsWith('Не хватает: '));
      expect(missingText(tester), contains('Зона отмечена'));

      // отметили один пункт: он пропал из списка недостающих
      await tapItem(tester, 'Вход по тренду');
      expect(find.text('1 / 8', findRichText: true), findsOneWidget);
      expect(missingText(tester).contains('Вход по тренду'), isFalse);
      expect(missingText(tester).contains('Зона отмечена'), isTrue);

      // отмечаем все
      for (final it in deps.checklist.items) {
        if (deps.checklist.isChecked(it)) continue;
        await tapItem(tester, it.text);
      }
      expect(find.text('8 / 8', findRichText: true), findsOneWidget);
      expect(deps.checklist.state.canEnter, isTrue);
      expect(missingText(tester), 'Все пункты отмечены');
      expect(
        find.textContaining('вход разрешён', findRichText: true),
        findsOneWidget,
      );

      // «Сбросить» (8 отмечено — с подтверждением)
      await tester.tap(find.text('Сбросить'));
      await tester.pumpAndSettle();
      expect(find.text('Сбросить отметки?'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Сбросить'));
      await tester.pumpAndSettle();
      expect(find.text('0 / 8', findRichText: true), findsOneWidget);
      expect(deps.checklist.state.canEnter, isFalse);

      // «Рассчитать лот →»
      await tester.ensureVisible(find.text('Рассчитать лот →'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Рассчитать лот →'));
      expect(wentToCalc, 1);
    });
  }

  testWidgets('чек-лист: пустой список', (tester) async {
    phoneSize(tester);
    final deps = (await tester.runAsync(makeDeps))!;
    await tester.runAsync(() async {
      while (deps.checklist.items.isNotEmpty) {
        await deps.checklist.remove(deps.checklist.items.first);
      }
    });
    await pumpApp(tester, ChecklistScreen(deps: deps, onGoCalculator: () {}));
    await tester.pumpAndSettle();
    expect(find.textContaining('Чек-лист пуст'), findsWidgets);
    expect(find.text('Открыть чек-лист'), findsOneWidget);
    expect(deps.checklist.state.canEnter, isFalse);
  });
}
