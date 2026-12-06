import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pleer/state/player.dart';
import 'package:pleer/ui/widgets/dot_font.dart';
import 'package:pleer/ui/widgets/dot_grid.dart';
import 'package:pleer/ui/widgets/dot_progress.dart';
import 'package:pleer/ui/widgets/dot_text.dart';

void main() {
  test('точечный шрифт: есть вся кириллица, латиница и цифры', () {
    final unknown = dotGlyphFor('№').rows;
    final chars = 'АБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    for (final c in chars.split('')) {
      expect(dotGlyphFor(c).rows, isNot(unknown), reason: 'нет глифа $c');
    }
    expect(dotGlyphFor('ж').rows, dotGlyphFor('Ж').rows, reason: 'строчные рисуются заглавными');
  });

  test('инициалы для заглушки обложки', () {
    expect(initialsOf('Night Drive'), 'ND');
    expect(initialsOf('Море'), 'МО');
    expect(initialsOf('X'), 'X');
    expect(initialsOf('  '), '?');
  });

  testWidgets('DotMatrixText переносит длинный текст на строки и не выходит за ширину', (tester) async {
    Future<Size> sizeFor(String text, double width, {int maxLines = 3}) async {
      final key = GlobalKey();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [animationsEnabledProvider.overrideWithValue(false)],
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: width, child: DotMatrixText(text, key: key, pitch: 4, maxLines: maxLines)),
            ),
          ),
        ),
      );
      return tester.getSize(find.byKey(key));
    }

    final one = await sizeFor('ВОЛНА', 300);
    final two = await sizeFor('НОЧНОЙ ГОРОД И ЕЩЁ ОДНО СЛОВО', 200);
    expect(one.height, 7 * 4);
    expect(two.height, greaterThan(one.height));
    expect(two.width, lessThanOrEqualTo(200));
    // Три строки максимум: 3*9-2 рядов.
    final clipped = await sizeFor('ОЧЕНЬ ДЛИННОЕ НАЗВАНИЕ ТРЕКА КОТОРОЕ НЕ ВЛЕЗЕТ НИ В ДВЕ НИ В ТРИ СТРОКИ', 120);
    expect(clipped.height, 25 * 4);
  });

  testWidgets('DotProgress: тап по точке перематывает на её долю трека', (tester) async {
    Duration? seeked;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [positionProvider.overrideWith((ref) => Stream.value(Duration.zero))],
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox(
              width: 400,
              child: DotProgress(
                total: const Duration(seconds: 200),
                onSeek: (d) async => seeked = d,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final box = tester.getRect(find.byType(DotProgress));
    // 40 точек: тап по 21-й (индекс 20) = 20/39 трека.
    await tester.tapAt(Offset(box.left + 205, box.top + 24));
    await tester.pump();
    expect(seeked, isNotNull);
    expect(seeked!.inMilliseconds, (200000 * 20 / 39).round());

    await tester.tapAt(Offset(box.left + 399, box.top + 24));
    await tester.pump();
    expect(seeked, const Duration(seconds: 200), reason: 'последняя точка = конец');
  });
}
