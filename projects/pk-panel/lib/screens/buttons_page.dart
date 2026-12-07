import 'package:material_ui/material_ui.dart';

import '../models/catalog.dart';
import '../state/panel_controller.dart';
import '../widgets/tile_card.dart';

/// Число колонок и рядов сетки для [n] плиток (больше 20 — 5×4 и прокрутка).
(int, int) tileGridFor(int n) {
  if (n <= 1) return (1, 1);
  if (n == 2) return (2, 1);
  if (n == 3) return (3, 1);
  if (n == 4) return (2, 2);
  if (n <= 6) return (3, 2);
  if (n <= 8) return (4, 2);
  if (n == 9) return (3, 3);
  if (n <= 12) return (4, 3);
  if (n <= 15) return (5, 3);
  return (5, 4);
}

/// Страница «Кнопки» (вариант Y): сетка подстраивается под число плиток
/// и занимает всю страницу; больше 20 плиток — 5×4 с прокруткой вниз.
class ButtonsPage extends StatelessWidget {
  const ButtonsPage({super.key, required this.controller});

  final PanelController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final tiles = c.tiles;
    if (c.catalog != null && tiles.isEmpty) return const EmptyTiles();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      child: TileGrid(
        tiles: tiles,
        builder: (t) => TileCard(
          tile: t,
          pressed: c.isPressed(t.id),
          enabled: c.online,
          onTap: () => c.openTile(t),
        ),
      ),
    );
  }
}

/// Сетка плиток, растянутая на всю доступную площадь.
class TileGrid extends StatelessWidget {
  const TileGrid({super.key, required this.tiles, required this.builder});

  static const gap = 12.0;

  final List<Tile> tiles;
  final Widget Function(Tile) builder;

  @override
  Widget build(BuildContext context) {
    final (columns, rows) = tileGridFor(tiles.length);
    final scroll = tiles.length > columns * rows;
    return LayoutBuilder(
      builder: (context, box) {
        final w = (box.maxWidth - gap * (columns - 1)) / columns;
        final h = (box.maxHeight - gap * (rows - 1)) / rows;
        return GridView.builder(
          physics: scroll ? null : const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: gap,
            crossAxisSpacing: gap,
            childAspectRatio: w / h,
          ),
          itemCount: tiles.length,
          itemBuilder: (context, i) => builder(tiles[i]),
        );
      },
    );
  }
}
