import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ui/cover_colors.dart';
import 'player.dart';

/// Цвета пятен фона: от играющего трека, без трека — фирменные.
final blobColorsProvider = Provider<List<Color>>((ref) {
  final item = ref.watch(mediaItemProvider).value;
  return blobColorsFor(item?.album ?? item?.title);
});
