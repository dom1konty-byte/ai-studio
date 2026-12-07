import 'package:material_ui/material_ui.dart';

import '../state/panel_controller.dart';
import '../widgets/tile_card.dart';

/// Страница «Кнопки» (вариант Y): 3×2 на экран, больше — прокрутка вниз.
class ButtonsPage extends StatelessWidget {
  const ButtonsPage({super.key, required this.controller});

  final PanelController controller;

  static const columns = 3;
  static const rows = 2;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final tiles = c.tiles;
    if (c.catalog != null && tiles.isEmpty) return const EmptyTiles();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      child: LayoutBuilder(
        builder: (context, box) {
          const gap = 10.0;
          final w = (box.maxWidth - gap * (columns - 1)) / columns;
          final h = (box.maxHeight - gap * (rows - 1)) / rows;
          return GridView.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: gap,
              crossAxisSpacing: gap,
              childAspectRatio: w / h,
            ),
            itemCount: tiles.length,
            itemBuilder: (context, i) {
              final t = tiles[i];
              return TileCard(
                tile: t,
                pressed: c.isPressed(t.id),
                enabled: c.online,
                onTap: () => c.openTile(t),
              );
            },
          );
        },
      ),
    );
  }
}
