import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Превью скрина из файла; если файла нет — заглушка.
class ScreenshotView extends StatelessWidget {
  const ScreenshotView({
    super.key,
    required this.path,
    this.fit = BoxFit.cover,
  });
  final String path;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return Image.file(
      File(path),
      fit: fit,
      errorBuilder: (_, __, ___) => Container(
        color: c.surface1,
        alignment: Alignment.center,
        child: Text(
          'Файл скрина не найден',
          style: TextStyle(color: c.textSecondary, fontSize: 12),
        ),
      ),
    );
  }
}
