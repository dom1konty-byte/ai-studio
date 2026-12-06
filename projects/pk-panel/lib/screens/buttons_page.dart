import 'package:material_ui/material_ui.dart';

import '../state/panel_controller.dart';
import '../widgets/tile_card.dart';

/// Страница «Кнопки»: только плитки, сетка 5×3, дальше листается вниз.
class ButtonsPage extends StatelessWidget {
  const ButtonsPage({super.key, required this.controller});

  final PanelController controller;

  static const columns = 5;
  static const rows = 3;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final tiles = c.tiles;
    final empty = c.catalog != null && tiles.isEmpty;
    final showAdd = c.catalog != null && tiles.length < columns * rows;
    final count = tiles.length + (showAdd ? 1 : 0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: LayoutBuilder(
        builder: (context, box) {
          const gap = 6.0;
          final w = (box.maxWidth - gap * (columns - 1)) / columns;
          final h = (box.maxHeight - gap * (rows - 1)) / rows;
          return GridView.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: gap,
              crossAxisSpacing: gap,
              childAspectRatio: w / h,
            ),
            itemCount: count,
            itemBuilder: (context, i) {
              if (i < tiles.length) {
                final t = tiles[i];
                return TileCard(tile: t, pressed: c.isPressed(t.id), enabled: c.online, onTap: () => c.openTile(t));
              }
              return AddTileCard(
                empty: empty,
                onTap: () => ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(const SnackBar(content: Text('Плитки добавляются в агенте на ПК: значок у часов → «Настройки плиток»'), duration: Duration(seconds: 3))),
              );
            },
          );
        },
      ),
    );
  }
}
