import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../models/track.dart';
import '../../state/player.dart';
import 'blink.dart';
import 'cover_art.dart';
import 'stagger.dart';
import 'track_menu.dart';

/// Строка трека: обложка 40, название, исполнитель. У играющего справа красная точка.
/// Меню трека — по долгому нажатию.
class TrackTile extends ConsumerWidget {
  const TrackTile({
    super.key,
    required this.track,
    required this.onTap,
    this.selected = false,
    this.showMenu = true,
    this.index,
    this.subtitle,
  });

  final Track track;
  final VoidCallback onTap;
  final bool selected;

  /// Меню по долгому нажатию.
  final bool showMenu;

  /// Номер строки для плавного проявления (первые 8).
  final int? index;

  /// Своя подпись вместо исполнителя.
  final String? subtitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playing = selected && ref.watch(isPlayingProvider);
    final row = Semantics(
      selected: selected,
      child: InkWell(
        onTap: onTap,
        onLongPress: showMenu ? () => showTrackMenu(context, track) : null,
        splashFactory: NoSplash.splashFactory,
        highlightColor: WolnaColors.surface,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                CoverArt(albumId: track.albumId, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: rowTitleStyle),
                      const SizedBox(height: 2),
                      Text(subtitle ?? track.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: dimStyle),
                    ],
                  ),
                ),
                if (selected) ...[
                  const SizedBox(width: 12),
                  Semantics(label: playing ? 'Играет' : 'Пауза', child: BlinkDot(pulse: playing)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    return index == null ? row : Stagger(index: index!, child: row);
  }
}
