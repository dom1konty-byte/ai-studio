import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Нажатие: сжатие до 0.96 за 80 мс и вибро-тик. Неактивно: прозрачность 0.38.
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.child, required this.onTap, this.heavy = false, this.enabled = true});

  final Widget child;
  final VoidCallback? onTap;
  final bool heavy;
  final bool enabled;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.enabled && widget.onTap != null;
    return Opacity(
      opacity: active ? 1 : 0.38,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: active ? (_) => _set(true) : null,
        onTapCancel: () => _set(false),
        onTapUp: (_) => _set(false),
        onTap: active
            ? () {
                widget.heavy ? HapticFeedback.lightImpact() : HapticFeedback.selectionClick();
                widget.onTap!();
              }
            : null,
        child: AnimatedScale(
          scale: _down ? 0.96 : 1,
          duration: const Duration(milliseconds: 80),
          child: widget.child,
        ),
      ),
    );
  }
}
