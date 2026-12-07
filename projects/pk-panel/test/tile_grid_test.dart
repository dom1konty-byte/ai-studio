import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pk_panel/models/catalog.dart';
import 'package:pk_panel/screens/buttons_page.dart';
import 'package:pk_panel/widgets/tile_card.dart';

const _table = {
  1: (1, 1),
  2: (2, 1),
  3: (3, 1),
  4: (2, 2),
  6: (3, 2),
  8: (4, 2),
  9: (3, 3),
  12: (4, 3),
  15: (5, 3),
  20: (5, 4),
  25: (5, 4),
};

Future<void> _pump(WidgetTester tester, int n, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final kinds = TileKind.values;
  final tiles = [
    for (var i = 0; i < n; i++)
      Tile(
        id: 't$i',
        name: i.isEven ? 'Очень длинное название программы $i' : 'Игра $i',
        kind: kinds[i % kinds.length],
      ),
  ];
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: TileGrid(
            tiles: tiles,
            builder: (t) =>
                TileCard(tile: t, pressed: false, enabled: true, onTap: () {}),
          ),
        ),
      ),
    ),
  );
}

void main() {
  for (final size in const [Size(740, 360), Size(640, 360)]) {
    for (final e in _table.entries) {
      testWidgets(
        '${e.key} плиток на ${size.width.toInt()}×${size.height.toInt()}',
        (tester) async {
          await _pump(tester, e.key, size);
          expect(tester.takeException(), isNull);
          final (cols, rows) = tileGridFor(e.key);
          expect((cols, rows), e.value);
          final grid = tester.widget<GridView>(find.byType(GridView));
          final d =
              grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
          expect(d.crossAxisCount, cols);
          final scrollable = tester.state<ScrollableState>(
            find.byType(Scrollable),
          );
          if (e.key > 20) {
            expect(scrollable.position.maxScrollExtent, greaterThan(0));
          } else {
            expect(scrollable.position.maxScrollExtent, closeTo(0, 0.01));
            // Ряды: у первой колонки ровно rows плиток по вертикали.
            final ys = {
              for (final c in find.byType(TileCard).evaluate())
                tester.getTopLeft(find.byWidget(c.widget)).dy.round(),
            };
            expect(ys.length, rows);
          }
        },
      );
    }
  }
}
