import 'package:material_ui/material_ui.dart';

import '../models/catalog.dart';
import '../theme.dart';

Color tileColor(TileKind k) => switch (k) {
  TileKind.steam => C.game,
  TileKind.app => C.program,
  TileKind.url => C.site,
  TileKind.folder => C.folder,
  TileKind.other => C.muted,
};

IconData tileIcon(TileKind k) => switch (k) {
  TileKind.steam => Icons.sports_esports_outlined,
  TileKind.app => Icons.web_asset_outlined,
  TileKind.url => Icons.public,
  TileKind.folder => Icons.folder_open_outlined,
  TileKind.other => Icons.apps,
};

String tileSubtitle(TileKind k) => switch (k) {
  TileKind.steam => 'Steam',
  TileKind.app => 'программа',
  TileKind.url => 'сайт',
  TileKind.folder => 'папка',
  TileKind.other => '',
};

/// Кнопка (вариант Y): слева цветной блок 38% со значком, справа название и тип.
class TileCard extends StatelessWidget {
  const TileCard({
    super.key,
    required this.tile,
    required this.pressed,
    required this.enabled,
    required this.onTap,
  });

  final Tile tile;
  final bool pressed;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = tileColor(tile.kind);
    final dim = !tile.available;
    final type = tileSubtitle(tile.kind);
    final sub = dim
        ? 'нет на ПК'
        : (pressed ? '${type.isEmpty ? '' : '$type · '}запуск…' : type);
    return Opacity(
      opacity: dim ? 0.4 : 1,
      child: Semantics(
        button: true,
        enabled: enabled && !dim,
        label: tile.name,
        child: Material(
          color: pressed ? C.tilePressed : C.tile,
          borderRadius: BorderRadius.circular(22),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled && !dim ? onTap : null,
            child: Row(
              children: [
                Expanded(
                  flex: 38,
                  child: ColoredBox(
                    color: color,
                    child: Center(
                      child: tile.icon != null
                          ? Image.memory(
                              tile.icon!,
                              width: 48,
                              height: 48,
                              fit: BoxFit.contain,
                              gaplessPlayback: true,
                              errorBuilder: (_, __, ___) => Icon(
                                tileIcon(tile.kind),
                                size: 48,
                                color: C.icon,
                              ),
                            )
                          : Icon(tileIcon(tile.kind), size: 48, color: C.icon),
                    ),
                  ),
                ),
                Expanded(
                  flex: 62,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tile.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 17,
                            height: 1.15,
                            color: C.text,
                          ),
                        ),
                        if (sub.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              sub,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10,
                                color: C.muted,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Подсказка, когда в агенте ещё нет кнопок.
class EmptyTiles extends StatelessWidget {
  const EmptyTiles({super.key});

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Text(
        'Кнопок пока нет. Добавьте их в агенте на ПК: значок у часов → «Настройки плиток»',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 14, color: C.muted),
      ),
    );
  }
}
