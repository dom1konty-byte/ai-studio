import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../state/player.dart';

/// Ступенчатое проявление строки: задержка 20 мс на строку, только первые 8, шаг-кривая.
class Stagger extends ConsumerStatefulWidget {
  const Stagger({super.key, required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  ConsumerState<Stagger> createState() => _StaggerState();
}

class _StaggerState extends ConsumerState<Stagger> with SingleTickerProviderStateMixin {
  AnimationController? _c;

  @override
  void initState() {
    super.initState();
    if (widget.index < 8 && ref.read(animationsEnabledProvider)) {
      final delay = widget.index * 20;
      _c = AnimationController(vsync: this, duration: Duration(milliseconds: delay + 120))..forward();
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (c == null) return widget.child;
    final delay = widget.index * 20;
    final total = delay + 120;
    return FadeTransition(
      opacity: CurvedAnimation(parent: c, curve: Interval(delay / total, 1, curve: const StepCurve(3))),
      child: widget.child,
    );
  }
}
