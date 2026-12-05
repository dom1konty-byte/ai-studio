import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';

/// Стеклянная панель. По умолчанию без размытия (дёшево); `blur: true` — только для мини-плеера, навигации и шторок.
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.blur = false,
    this.radius = WolnaRadius.panel,
    this.padding,
    this.color = WolnaColors.glass,
  });

  final Widget child;
  final bool blur;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    Widget content = DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: r,
        border: Border.all(color: WolnaColors.glassBorder),
      ),
      // Прозрачный Material: ListTile и InkWell внутри панели рисуют нажатие поверх стекла.
      child: Material(
        type: MaterialType.transparency,
        child: padding == null ? child : Padding(padding: padding!, child: child),
      ),
    );
    if (blur) {
      content = BackdropFilter(filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20), child: content);
    }
    return ClipRRect(borderRadius: r, child: content);
  }
}
