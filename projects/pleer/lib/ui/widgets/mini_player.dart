import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../state/player.dart';
import '../screens/player_screen.dart';
import 'cover_art.dart';
import 'glass_panel.dart';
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
      onTap: () => openPlayer(context),
      onVerticalDragEnd: (d) {
        if ((d.primaryVelocity ?? 0) < -300) openPlayer(context);
      },
      child: SizedBox(
        height: 64,
        child: GlassPanel(
          blur: true,
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 4, 0),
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
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                          ),
                          Text(item.artist ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: dimStyle),
                        ],
                      ),
                    ),
                    PressScale(
                      heavy: true,
                      onTap: () => playing ? handler.pause() : handler.play(),
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: Center(child: PlayPauseIcon(playing: playing, size: 28)),
                      ),
                    ),
                    IconTapButton(icon: Symbols.skip_next_rounded, tooltip: 'Следующий', onTap: handler.skipToNext),
                  ],
                ),
              ),
              Positioned(left: 0, right: 0, bottom: 0, child: _ProgressLine(total: item.duration)),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProgressLine extends ConsumerWidget {
  const _ProgressLine({required this.total});

  final Duration? total;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pos = ref.watch(positionProvider).value ?? Duration.zero;
    final t = total?.inMilliseconds ?? 0;
    final v = t <= 0 ? 0.0 : (pos.inMilliseconds / t).clamp(0.0, 1.0);
    return LinearProgressIndicator(
      value: v,
      minHeight: 2,
      backgroundColor: Colors.white.withValues(alpha: 0.12),
      color: Colors.white,
    );
  }
}
