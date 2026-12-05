import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Нажатие с лёгкой отдачей: сжатие до 0.94 и вибро.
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
          scale: _down ? 0.94 : 1,
          duration: Duration(milliseconds: _down ? 90 : 160),
          curve: _down ? Curves.easeOut : Curves.easeOutBack,
          child: widget.child,
        ),
      ),
    );
  }
}
