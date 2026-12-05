import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../models/track.dart';
import '../../state/player.dart';
import 'track_tile.dart';

/// Список треков в стеклянной панели: тап играет весь список с этого трека.
class TrackList extends ConsumerWidget {
  const TrackList({super.key, required this.tracks, this.bottomPadding = 8});

  final List<Track> tracks;
  final double bottomPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentId = ref.watch(mediaItemProvider.select((m) => m.value?.extras?['trackId'] as int?));
    final handler = ref.read(audioHandlerProvider);
    return ClipRRect(
      borderRadius: BorderRadius.circular(WolnaRadius.panel),
      child: ListView.builder(
        padding: EdgeInsets.only(top: 8, bottom: bottomPadding),
        itemCount: tracks.length,
        itemExtent: 64,
        itemBuilder: (context, i) => TrackTile(
          track: tracks[i],
          selected: tracks[i].id == currentId,
          onTap: () => handler.playTracks(tracks, index: i),
        ),
      ),
    );
  }
}
