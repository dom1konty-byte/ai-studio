import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/collections.dart';
import '../../models/track.dart';
import '../format.dart';
import '../routes.dart';
import '../widgets/collection_header.dart';
import '../widgets/cover_art.dart';
import '../widgets/mini_player.dart';
import '../widgets/play_buttons.dart';
import '../widgets/track_list.dart';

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

/// Содержимое альбома, исполнителя или папки: шапка, «ИГРАТЬ», «ПЕРЕМЕШАТЬ», список.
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
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              children: [
                const BackBar(),
                CollectionHeader(
                  cover: (size) => CoverArt(albumId: albumId, seed: title, size: size, cacheWidth: 480),
                  title: title,
                  lines: [subtitle, '${tracksCount(tracks.length)} · ${formatDuration(sumDuration(tracks))}'],
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: PlayButtons(tracks: tracks),
                ),
                Expanded(child: TrackList(tracks: tracks)),
                const MiniPlayer(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
