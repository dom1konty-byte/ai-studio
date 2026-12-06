import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pleer/state/player.dart';
import 'package:pleer/ui/widgets/seek_dots.dart';

void main() {
  Future<List<Duration>> pump(WidgetTester tester) async {
    final seeks = <Duration>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [positionProvider.overrideWith((ref) => Stream.value(Duration.zero))],
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox(
              width: 400,
              child: SeekDots(
                total: const Duration(seconds: 200),
                onSeek: (d) async => seeks.add(d),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return seeks;
  }

  testWidgets('тап: время считается от положения пальца, а не от номера точки', (tester) async {
    final seeks = await pump(tester);
    final box = tester.getRect(find.byType(SeekDots));
    await tester.tapAt(Offset(box.left + 100, box.top + 16));
    await tester.pump();
    expect(seeks.single, const Duration(seconds: 50));
  });

  testWidgets('тап у правого края не выходит за total - 1 с, у левого — 0', (tester) async {
    final seeks = await pump(tester);
    final box = tester.getRect(find.byType(SeekDots));
    await tester.tapAt(Offset(box.right - 0.5, box.top + 16));
    await tester.pump();
    expect(seeks.last, const Duration(seconds: 199));
    await tester.tapAt(Offset(box.left + 0.5, box.top + 16));
    await tester.pump();
    expect(seeks.last.inMilliseconds, lessThan(1000));
  });

  testWidgets('перетаскивание: время идёт непрерывно, перемотка в конце жеста', (tester) async {
    final seeks = await pump(tester);
    final box = tester.getRect(find.byType(SeekDots));
    final g = await tester.startGesture(Offset(box.left + 40, box.top + 16));
    await g.moveTo(Offset(box.left + 203, box.top + 16));
    await tester.pump();
    expect(seeks, isEmpty, reason: 'во время жеста не перематываем');
    expect(find.text('1:41'), findsOneWidget, reason: '203/400 * 200 c = 101,5 с');
    await g.moveTo(Offset(box.left + 900, box.top + 16));
    await g.up();
    await tester.pump();
    expect(seeks.single, const Duration(seconds: 199));
  });
}
