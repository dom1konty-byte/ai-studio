import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../state/player.dart';
import '../screens/player_screen.dart';
import 'cover_art.dart';
import 'dot_progress.dart';
import 'dot_text.dart';
import 'play_pause_button.dart';
import 'press_scale.dart';

const coverHeroTag = 'player-cover';

/// Мини-плеер внизу: тап или свайп вверх открывает полный плеер.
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
      child: Container(
        height: 64,
        decoration: const BoxDecoration(
          color: WolnaColors.bg,
          border: Border(top: BorderSide(color: WolnaColors.line)),
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
              child: MiniDotProgress(total: item.duration),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(left: 16, right: 8),
                child: Row(
                  children: [
                    Hero(
                      tag: coverHeroTag,
                      child: CoverArt(albumId: albumId, seed: item.album ?? item.title, size: 44),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          DotMatrixText(item.title, pitch: 16 / 7, marquee: true),
                          const SizedBox(height: 4),
                          Text(
                            (item.artist ?? '').toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: mono(size: 11, color: WolnaColors.textDim, letterSpacing: 11 * 0.04),
                          ),
                        ],
                      ),
                    ),
                    PressScale(
                      heavy: true,
                      onTap: () => playing ? handler.pause() : handler.play(),
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: Center(child: PlayPauseIcon(playing: playing, size: 32)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
