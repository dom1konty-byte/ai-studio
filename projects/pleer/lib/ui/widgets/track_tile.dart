import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../models/track.dart';
import '../format.dart';
import 'cover_art.dart';
import 'track_menu.dart';

class TrackTile extends ConsumerWidget {
  const TrackTile({super.key, required this.track, required this.onTap, this.selected = false, this.showMenu = true});

  final Track track;
  final VoidCallback onTap;
  final bool selected;

  /// Кнопка «⋮» справа (и долгое нажатие).
  final bool showMenu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accent = Theme.of(context).colorScheme.primary;
    return Semantics(
      selected: selected,
      child: Material(
        color: selected ? WolnaColors.glassSel : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          onLongPress: showMenu ? () => showTrackMenu(context, track) : null,
          child: SizedBox(
            height: 64,
            child: Padding(
              padding: EdgeInsets.only(left: 12, right: showMenu ? 0 : 12),
              child: Row(
                children: [
                  CoverArt(albumId: track.albumId, seed: track.album, size: 48),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: selected ? accent : WolnaColors.text),
                        ),
                        Text('${track.artist} · ${track.album}', maxLines: 1, overflow: TextOverflow.ellipsis, style: dimStyle),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (selected)
                    Icon(Symbols.graphic_eq_rounded, size: 20, color: accent, weight: 300)
                  else
                    Text(formatDuration(track.duration), style: timeStyle),
                  if (showMenu)
                    IconButton(
                      tooltip: 'Меню трека',
                      onPressed: () => showTrackMenu(context, track),
                      icon: const Icon(Symbols.more_vert_rounded, size: 22, weight: 300, color: WolnaColors.textDim),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
