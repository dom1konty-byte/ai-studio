import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/cover_colors.dart';
import 'library.dart';
import 'player.dart';

/// Три цвета пятен из обложки альбома (ColorScheme.fromImageProvider). Кеш по albumId.
/// Нет обложки или не разобралась: null, тогда берём цвет по хешу названия.
final coverColorsProvider = FutureProvider.family<List<Color>?, int>((ref, albumId) async {
  ref.keepAlive();
  final art = await ref.watch(artworkProvider(albumId).future);
  if (art == null) return null;
  try {
    final scheme = await ColorScheme.fromImageProvider(provider: MemoryImage(art), brightness: Brightness.dark)
        .timeout(const Duration(seconds: 3));
    return [for (final c in [scheme.primary, scheme.tertiary, scheme.secondaryContainer]) softenBlob(c)];
  } catch (_) {
    return null;
  }
});

/// Цвета пятен фона: от обложки играющего трека, пока не готово или нет обложки — по хешу, без трека — фирменные.
final blobColorsProvider = Provider<List<Color>>((ref) {
  final item = ref.watch(mediaItemProvider).value;
  final fallback = blobColorsFor(item?.album ?? item?.title);
  final albumId = item?.extras?['albumId'] as int?;
  if (albumId == null) return fallback;
  return ref.watch(coverColorsProvider(albumId)).value ?? fallback;
});
