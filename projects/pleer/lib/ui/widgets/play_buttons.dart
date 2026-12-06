import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/track.dart';
import '../../state/player.dart';

/// Кнопки «ИГРАТЬ» и «ПЕРЕМЕШАТЬ» над списком.
class PlayButtons extends ConsumerWidget {
  const PlayButtons({super.key, required this.tracks});

  final List<Track> tracks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final handler = ref.read(audioHandlerProvider);
    final enabled = tracks.isNotEmpty;
    return Row(
      children: [
        Expanded(
          child: FilledButton(
            onPressed: enabled ? () => handler.playTracks(tracks, index: 0, shuffle: false) : null,
            child: const Text('ИГРАТЬ'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: OutlinedButton(
            onPressed: enabled ? () => handler.playTracks(tracks, index: math.Random().nextInt(tracks.length), shuffle: true) : null,
            child: const FittedBox(fit: BoxFit.scaleDown, child: Text('ПЕРЕМЕШАТЬ')),
          ),
        ),
      ],
    );
  }
}
