import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/track.dart';
import '../../state/player.dart';
import 'glass_panel.dart';
import 'states.dart';

/// Кнопки «Играть» и «Перемешать» над списком.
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
          child: GlassButton(
            label: 'Играть',
            expand: true,
            onPressed: enabled ? () => handler.playTracks(tracks, index: 0, shuffle: false) : null,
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
              onPressed: enabled ? () => handler.playTracks(tracks, index: math.Random().nextInt(tracks.length), shuffle: true) : null,
              icon: const Icon(Symbols.shuffle_rounded, weight: 300),
            ),
          ),
        ),
      ],
    );
  }
}
