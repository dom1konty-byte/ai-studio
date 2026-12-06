import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/track.dart';
import '../../state/player.dart';

/// «Играть» (белая заливка) и «Перемешать» (текст) над списком.
class PlayButtons extends ConsumerWidget {
  const PlayButtons({super.key, required this.tracks});

  final List<Track> tracks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final handler = ref.read(audioHandlerProvider);
    final enabled = tracks.isNotEmpty;
    return Align(
      alignment: Alignment.centerLeft,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          FilledButton(
            onPressed: enabled
                ? () => handler.playTracks(tracks, index: 0, shuffle: false)
                : null,
            child: const Text('Играть'),
          ),
          TextButton(
            onPressed: enabled
                ? () => handler.playTracks(
                    tracks,
                    index: math.Random().nextInt(tracks.length),
                    shuffle: true,
                  )
                : null,
            child: const Text('Перемешать'),
          ),
        ],
      ),
    );
  }
}
