import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../state/player.dart';
import '../screens/player_screen.dart';
import 'cover_art.dart';
import 'play_pause_button.dart';
import 'press_scale.dart';

const coverHeroTag = 'player-cover';

/// Мини-плеер внизу, без фона: обложка 34, название, исполнитель, ❚❚.
/// Тап или свайп вверх открывает полный плеер.
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(mediaItemProvider).value;
    if (item == null) return const SizedBox.shrink();
    final handler = ref.read(audioHandlerProvider);
    final playing = ref.watch(isPlayingProvider);
    final albumId = item.extras?['albumId'] as int?;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => openPlayer(context),
      onVerticalDragEnd: (d) {
        if ((d.primaryVelocity ?? 0) < -300) openPlayer(context);
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.only(left: 16, right: 4, top: 4, bottom: 4),
          child: Row(
            children: [
              Hero(tag: coverHeroTag, child: CoverArt(albumId: albumId, size: 34)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: rowTitleStyle),
                    Text(item.artist ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: dimStyle),
                  ],
                ),
              ),
              PressScale(
                heavy: true,
                onTap: () => playing ? handler.pause() : handler.play(),
                child: SizedBox(width: 48, height: 48, child: Center(child: PlayPauseIcon(playing: playing, size: 28))),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
