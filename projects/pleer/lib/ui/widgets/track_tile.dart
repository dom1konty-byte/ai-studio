import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../models/track.dart';
import '../../state/player.dart';
import '../format.dart';
import 'blink.dart';
import 'cover_art.dart';
import 'stagger.dart';
import 'track_menu.dart';

class TrackTile extends ConsumerWidget {
  const TrackTile({
    super.key,
    required this.track,
    required this.onTap,
    this.selected = false,
    this.showMenu = true,
    this.index,
    this.trailing,
    this.subtitle,
  });

  final Track track;
  final VoidCallback onTap;
  final bool selected;

  /// Кнопка «⋮» справа (и долгое нажатие).
  final bool showMenu;

  /// Номер строки для ступенчатого проявления (первые 8).
  final int? index;

  /// Свой виджет справа вместо времени и «⋮».
  final Widget? trailing;

  /// Своя подпись вместо «ИСПОЛНИТЕЛЬ · АЛЬБОМ».
  final String? subtitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playing = selected && ref.watch(isPlayingProvider);
    final row = Semantics(
      selected: selected,
      child: Material(
        color: selected ? WolnaColors.surface : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          onLongPress: showMenu ? () => showTrackMenu(context, track) : null,
          splashFactory: NoSplash.splashFactory,
          highlightColor: WolnaColors.surface,
          child: SizedBox(
            height: 64,
            child: Stack(
              children: [
                if (selected) const Positioned(left: 5, top: 29, child: BlinkDot()),
                Padding(
                  padding: EdgeInsets.only(left: 16, right: trailing != null || showMenu ? 0 : 16),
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
                              style: mono(size: 15, weight: 500, color: selected ? WolnaColors.accent : WolnaColors.text),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitle ?? '${track.artist} · ${track.album}'.toUpperCase(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: captionStyle,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (trailing != null)
                        trailing!
                      else ...[
                        if (selected) DotEqualizer(playing: playing) else Text(formatDuration(track.duration), style: timeStyle),
                        if (showMenu)
                          IconButton(
                            tooltip: 'Меню трека',
                            onPressed: () => showTrackMenu(context, track),
                            icon: const Icon(Symbols.more_vert_sharp, size: 24, weight: 300),
                          )
                        else
                          const SizedBox(width: 4),
                      ],
                    ],
                  ),
                ),
                const Positioned(left: 76, right: 0, bottom: 0, child: SizedBox(height: 1, child: ColoredBox(color: WolnaColors.line))),
              ],
            ),
          ),
        ),
      ),
    );
    return index == null ? row : Stagger(index: index!, child: row);
  }
}
