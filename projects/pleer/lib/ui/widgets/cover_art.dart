import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../state/library.dart';
import '../../state/settings.dart';
import '../../state/player.dart';

/// Обложка: ч/б картинка из тегов (цветная при выключателе) или тёмно-серый квадрат со значком ноты.
///
/// Ч/б без saveLayer: цвет-фильтр «saturation» применяется прямо при рисовании картинки
/// (`Image.color` + `colorBlendMode`), без ColorFiltered на каждую строку.
/// Картинка декодируется сразу в нужный размер экрана (`size * devicePixelRatio`).
class CoverArt extends ConsumerWidget {
  const CoverArt({
    super.key,
    required this.albumId,
    required this.size,
    this.radius = WolnaRadius.cover,
  });

  final int? albumId;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final art = albumId == null ? null : ref.watch(artworkProvider(albumId!)).value;
    final color = ref.watch(colorCoversProvider);
    final animations = ref.watch(animationsEnabledProvider);
    final cacheWidth = (size * MediaQuery.devicePixelRatioOf(context)).round().clamp(16, 2048);
    final placeholder = CoverPlaceholder(size: size);
    Widget child = placeholder;
    if (art != null) {
      child = Image.memory(
        art,
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: cacheWidth,
        gaplessPlayback: true,
        color: color ? null : const Color(0xFF808080),
        colorBlendMode: color ? null : BlendMode.saturation,
        errorBuilder: (_, _, _) => placeholder,
        frameBuilder: (context, img, frame, sync) {
          if (sync || !animations) return img;
          return AnimatedOpacity(opacity: frame == null ? 0 : 1, duration: Motion.fade, curve: Curves.easeOut, child: img);
        },
      );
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

/// Заглушка: квадрат #1A1A1A и тонкий значок ноты #444.
class CoverPlaceholder extends StatelessWidget {
  const CoverPlaceholder({super.key, required this.size, this.icon = Symbols.music_note_sharp});

  final double size;
  final IconData icon;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: ColoredBox(
      color: WolnaColors.cover,
      child: Center(child: Icon(icon, size: size * 0.45, weight: 200, color: WolnaColors.coverIcon)),
    ),
  );
}
