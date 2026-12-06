import 'package:material_ui/material_ui.dart';

import '../models/catalog.dart';
import '../state/panel_controller.dart';
import '../widgets/control_row.dart';
import '../widgets/metrics_column.dart';
import '../widgets/tile_card.dart';

/// Страница «Панель» (C2): колонка показателей, плитки 4×2, ряд звука и питания.
class PanelPage extends StatelessWidget {
  const PanelPage({super.key, required this.controller, required this.onPower});

  final PanelController controller;

  /// 'shutdown' или 'sleep' — экран-хозяин ведёт двухшаговое подтверждение.
  final void Function(String action) onPower;

  static const slots = 8;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final tiles = c.tiles;
    final shown = tiles.take(slots).toList();
    final empty = c.catalog != null && tiles.isEmpty;
    return Row(
      children: [
        MetricsColumn(stats: c.stats),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
            child: Column(
              children: [
                Expanded(
                  child: Column(
                    children: [
                      for (var r = 0; r < 2; r++) ...[
                        if (r > 0) const SizedBox(height: 6),
                        Expanded(
                          child: Row(
                            children: [
                              for (var k = 0; k < 4; k++) ...[
                                if (k > 0) const SizedBox(width: 6),
                                Expanded(child: _slot(context, r * 4 + k, shown, empty)),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                ControlRow(
                  audio: c.audio,
                  enabled: c.online,
                  onVolume: c.setVolume,
                  onMute: c.toggleMute,
                  onNextDevice: c.nextAudioDevice,
                  onLock: c.lock,
                  onSleep: () => onPower('sleep'),
                  onShutdown: () => onPower('shutdown'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _slot(BuildContext context, int i, List<Tile> shown, bool empty) {
    final c = controller;
    if (i < shown.length) {
      return TileCard(tile: shown[i], pressed: c.isPressed(shown[i].id), enabled: c.online, onTap: () => c.openTile(shown[i]));
    }
    if (i == shown.length && c.catalog != null) return AddTileCard(empty: empty, onTap: () => _hint(context));
    return const SizedBox.shrink();
  }

  static void _hint(BuildContext context) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Плитки добавляются в агенте на ПК: значок у часов → «Настройки плиток»'), duration: Duration(seconds: 3)));
  }
}
