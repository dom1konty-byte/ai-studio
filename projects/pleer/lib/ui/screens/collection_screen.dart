import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../models/collections.dart';
import '../../models/track.dart';
import '../../state/player.dart';
import '../format.dart';
import '../routes.dart';
import '../widgets/cover_art.dart';
import '../widgets/glass_panel.dart';
import '../widgets/mini_player.dart';
import '../widgets/states.dart';
import '../widgets/track_tile.dart';

Future<void> openCollection(
  BuildContext context, {
  required String title,
  required String subtitle,
  required List<Track> tracks,
  required int? albumId,
}) {
  return pushScreen<void>(
    context,
    CollectionScreen(title: title, subtitle: subtitle, tracks: tracks, albumId: albumId),
  );
}

/// Содержимое альбома, исполнителя или папки: шапка, «Играть», «Перемешать», список.
class CollectionScreen extends ConsumerWidget {
  const CollectionScreen({
    super.key,
    required this.title,
    required this.subtitle,
    required this.tracks,
    required this.albumId,
  });

  final String title;
  final String subtitle;
  final List<Track> tracks;
  final int? albumId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final handler = ref.read(audioHandlerProvider);
    final currentId = ref.watch(mediaItemProvider.select((m) => m.value?.extras?['trackId'] as int?));
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Назад',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Symbols.arrow_back_rounded, weight: 300),
                      ),
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      CoverArt(albumId: albumId, seed: title, size: 96, radius: WolnaRadius.panel, cacheWidth: 288),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: dimStyle),
                            const SizedBox(height: 4),
                            Text(
                              '${tracksCount(tracks.length)} · ${formatDuration(sumDuration(tracks))}',
                              style: dimStyle,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: GlassButton(
                          label: 'Играть',
                          expand: true,
                          onPressed: () => handler.playTracks(tracks, index: 0, shuffle: false),
                        ),
                      ),
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 48,
                        height: 48,
                        child: GlassPanel(
                          blur: false,
                          radius: 24,
                          child: IconButton(
                            tooltip: 'Перемешать',
                            onPressed: () => handler.playTracks(
                              tracks,
                              index: DateTime.now().microsecondsSinceEpoch % tracks.length,
                              shuffle: true,
                            ),
                            icon: const Icon(Symbols.shuffle_rounded, weight: 300),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Expanded(
                    child: GlassPanel(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(WolnaRadius.panel),
                        child: ListView.builder(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          itemCount: tracks.length,
                          itemExtent: 64,
                          itemBuilder: (context, i) => TrackTile(
                            track: tracks[i],
                            selected: tracks[i].id == currentId,
                            onTap: () => handler.playTracks(tracks, index: i),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const MiniPlayer(),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
