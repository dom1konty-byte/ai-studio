import 'dart:math' as math;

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

/// Кнопка (вариант Y): цветной блок со значком + название и тип.
/// Размеры значка и шрифта считаются от размера плитки; на узкой
/// (< [narrowWidth]) блок сверху, текст снизу.
class TileCard extends StatelessWidget {
  const TileCard({
    super.key,
    required this.tile,
    required this.pressed,
    required this.enabled,
    required this.onTap,
  });

  static const narrowWidth = 150.0;

  final Tile tile;
  final bool pressed;
  final bool enabled;
  final VoidCallback onTap;

  Widget _icon(Color color, double size, double blockW, double blockH) {
    final fallback = Icon(tileIcon(tile.kind), size: size, color: C.icon);
    final data = tile.icon;
    if (data == null) return fallback;
    final cover = tile.kind == TileKind.steam;
    return Image.memory(
      data,
      width: cover ? blockW : size,
      height: cover ? blockH : size,
      fit: cover ? BoxFit.cover : BoxFit.contain,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => fallback,
    );
  }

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
            child: LayoutBuilder(
              builder: (context, box) {
                final w = box.maxWidth;
                final h = box.maxHeight;
                final vertical = w < narrowWidth;
                final blockW = vertical ? w : w * 0.38;
                final blockH = vertical ? h * 0.55 : h;
                final iconSize = math.max(
                  24.0,
                  math.min(
                    vertical ? blockH * 0.6 : math.max(48.0, h * 0.45),
                    blockW * 0.6,
                  ),
                );
                final textW = vertical ? w : w - blockW;
                final textH = vertical ? h - blockH : h;
                final fontSize = vertical
                    ? (h * 0.17).clamp(12.0, 30.0)
                    : (h * 0.17).clamp(15.0, 30.0);
                final subSize = math.max(10.0, fontSize * 0.6);
                final showSub =
                    sub.isNotEmpty &&
                    textH >= fontSize * 1.15 * 2 + subSize * 1.3 + 12;
                final padV = vertical ? 4.0 : 6.0;
                final nameH =
                    textH - 2 * padV - (showSub ? subSize * 1.3 + 3 : 0);
                final lines = (nameH / (fontSize * 1.15)).floor().clamp(1, 2);
                final block = SizedBox(
                  width: blockW,
                  height: blockH,
                  child: ColoredBox(
                    color: color,
                    child: Center(
                      child: _icon(color, iconSize, blockW, blockH),
                    ),
                  ),
                );
                final text = Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: vertical ? 8 : math.min(14.0, textW * 0.1),
                    vertical: padV,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: vertical
                        ? CrossAxisAlignment.center
                        : CrossAxisAlignment.start,
                    children: [
                      Text(
                        tile.name,
                        maxLines: lines,
                        overflow: TextOverflow.ellipsis,
                        textAlign: vertical
                            ? TextAlign.center
                            : TextAlign.start,
                        style: TextStyle(
                          fontSize: fontSize,
                          height: 1.15,
                          color: C.text,
                        ),
                      ),
                      if (showSub)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            sub,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: subSize, color: C.muted),
                          ),
                        ),
                    ],
                  ),
                );
                return vertical
                    ? Column(
                        children: [
                          block,
                          Expanded(child: text),
                        ],
                      )
                    : Row(
                        children: [
                          block,
                          Expanded(child: text),
                        ],
                      );
              },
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
