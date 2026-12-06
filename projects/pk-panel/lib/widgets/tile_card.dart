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

class TileCard extends StatelessWidget {
  const TileCard({super.key, required this.tile, required this.pressed, required this.enabled, required this.onTap});

  final Tile tile;
  final bool pressed;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = tileColor(tile.kind);
    final dim = !tile.available;
    final sub = dim
        ? 'нет на ПК'
        : pressed
            ? '${tileSubtitle(tile.kind)}${tileSubtitle(tile.kind).isEmpty ? '' : ' · '}запуск…'
            : tileSubtitle(tile.kind);
    return Opacity(
      opacity: dim ? 0.4 : 1,
      child: Semantics(
        button: true,
        enabled: enabled && !dim,
        label: tile.name,
        child: Material(
          color: pressed ? C.tilePressed : C.tile,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: pressed ? BorderSide(color: color, width: 2) : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled && !dim ? onTap : null,
            child: Stack(
              children: [
                Positioned(left: 0, top: 0, bottom: 0, child: Container(width: 4, color: color)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.topLeft,
                          child: tile.icon != null
                              ? Image.memory(
                                  tile.icon!,
                                  width: 32,
                                  height: 32,
                                  fit: BoxFit.contain,
                                  gaplessPlayback: true,
                                  errorBuilder: (_, __, ___) => Icon(tileIcon(tile.kind), size: 30, color: color),
                                )
                              : Icon(tileIcon(tile.kind), size: 30, color: color),
                        ),
                      ),
                      Text(tile.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, color: C.text)),
                      if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: C.muted)),
                    ],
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

/// Пунктирная плитка «+». Пустой каталог — с подписью.
class AddTileCard extends StatelessWidget {
  const AddTileCard({super.key, required this.empty, required this.onTap});

  final bool empty;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Добавьте плитки в агенте на ПК',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: CustomPaint(
          painter: _DashedBorder(),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: empty
                  ? const Text('+ Добавьте плитки в агенте на ПК', textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: C.muted))
                  : const Icon(Icons.add, size: 32, color: C.muted),
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedBorder extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = C.muted.withValues(alpha: 0.5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(12)));
    for (final m in path.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        canvas.drawPath(m.extractPath(d, d + 5), paint);
        d += 9;
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
