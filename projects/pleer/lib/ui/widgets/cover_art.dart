import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../state/library.dart';
import '../../state/player.dart';
import '../../state/settings.dart';
import 'dot_grid.dart';

/// Матрица: серый (яркость) и контраст x1.2 вокруг середины.
const _grayContrast = ColorFilter.matrix(<double>[
  0.2551, 0.8582, 0.0866, 0, -25.6, //
  0.2551, 0.8582, 0.0866, 0, -25.6,
  0.2551, 0.8582, 0.0866, 0, -25.6,
  0, 0, 0, 1, 0,
]);

/// Обложка: чёрно-белая картинка из тегов (цветная при выключателе) или точечная заглушка с инициалами.
class CoverArt extends ConsumerWidget {
  const CoverArt({
    super.key,
    required this.albumId,
    required this.seed,
    required this.size,
    this.radius = WolnaRadius.small,
    this.cacheWidth = 96,
  });

  final int? albumId;
  final String seed;
  final double size;
  final double radius;
  final int cacheWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final art = albumId == null ? null : ref.watch(artworkProvider(albumId!)).value;
    final color = ref.watch(colorCoversProvider);
    final animations = ref.watch(animationsEnabledProvider);
    final placeholder = DotCoverPlaceholder(seed: seed, size: size);
    Widget child = placeholder;
    if (art != null) {
      child = Image.memory(
        art,
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: cacheWidth,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => placeholder,
        frameBuilder: (context, img, frame, sync) {
          if (sync || !animations) return img;
          // «Проявление точками»: 4 ступени яркости за 120 мс.
          return AnimatedOpacity(
            opacity: frame == null ? 0 : 1,
            duration: const Duration(milliseconds: 120),
            curve: const StepCurve(4),
            child: img,
          );
        },
      );
      if (!color) child = ColorFiltered(colorFilter: _grayContrast, child: child);
    }
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: ClipRRect(borderRadius: BorderRadius.circular(radius), child: child),
      ),
    );
  }
}
