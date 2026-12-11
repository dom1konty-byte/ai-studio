import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:damir_trade/ui/checklist/checklist_screen.dart';

import '../helpers.dart';

FilledButton gate(WidgetTester tester, String label) =>
    tester.widget<FilledButton>(
      find.ancestor(of: find.text(label), matching: find.byType(FilledButton)),
    );

Future<void> tapItem(WidgetTester tester, String text) async {
  final f = find.widgetWithText(CheckboxListTile, text);
  await tester.fling(
    find.byType(Scrollable).first,
    const Offset(0, 3000),
    5000,
  );
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    f,
    100,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pump();
}

void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets('чек-лист: затвор и нарушения (360 dp, шрифт x$scale)', (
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

      // 0 из 8: кнопка неактивна, виден красный блок
      expect(find.text('0 / 8'), findsOneWidget);
      expect(gate(tester, 'Вход запрещён').onPressed, isNull);
      expect(
        find.textContaining('Не входить. Нарушены пункты:'),
        findsOneWidget,
      );
      expect(find.textContaining('Зона отмечена'), findsWidgets);

      // отметили один пункт: он пропал из списка нарушений
      await tapItem(tester, 'Вход по тренду');
      expect(find.text('1 / 8'), findsOneWidget);
      expect(
        find.textContaining('Не входить. Нарушены пункты:'),
        findsOneWidget,
      );
      final block = tester.widget<Text>(find.textContaining('Не входить'));
      expect(block.data!.contains('Вход по тренду'), isFalse);
      expect(block.data!.contains('Зона отмечена'), isTrue);

      // отмечаем все
      for (final it in deps.checklist.items) {
        if (deps.checklist.isChecked(it)) continue;
        await tapItem(tester, it.text);
      }
      expect(find.text('8 / 8'), findsOneWidget);
      expect(find.textContaining('Не входить'), findsNothing);
      expect(gate(tester, 'Вход разрешён').onPressed, isNotNull);

      // нажали «Вход разрешён»: галочки сброшены, переход в калькулятор
      await tester.tap(find.text('Вход разрешён'));
      await tester.pump();
      expect(wentToCalc, 1);
      expect(find.text('0 / 8'), findsOneWidget);
      expect(gate(tester, 'Вход запрещён').onPressed, isNull);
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
    expect(find.textContaining('Чек-лист пуст'), findsOneWidget);
    expect(gate(tester, 'Вход запрещён').onPressed, isNull);
  });
}
