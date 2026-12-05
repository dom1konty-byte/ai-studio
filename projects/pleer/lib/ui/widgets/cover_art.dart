import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/library.dart';
import '../cover_colors.dart';

/// Обложка: картинка из тегов или градиент-заглушка по названию.
class CoverArt extends ConsumerWidget {
  const CoverArt({
    super.key,
    required this.albumId,
    required this.seed,
    required this.size,
    this.radius = 12,
    this.cacheWidth = 96,
    this.round = false,
  });

  final int? albumId;
  final String seed;
  final double size;
  final double radius;
  final int cacheWidth;
  final bool round;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final art = albumId == null ? null : ref.watch(artworkProvider(albumId!)).value;
    final (c1, c2) = placeholderColors(seed);
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c1, c2]),
      ),
      child: Center(child: Icon(Symbols.music_note_rounded, size: size * 0.45, color: Colors.white.withValues(alpha: 0.4))),
    );
    final child = art == null
        ? placeholder
        : Image.memory(art, fit: BoxFit.cover, cacheWidth: cacheWidth, gaplessPlayback: true, errorBuilder: (_, _, _) => placeholder);
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: ClipRRect(borderRadius: BorderRadius.circular(round ? size / 2 : radius), child: child),
      ),
    );
  }
}
