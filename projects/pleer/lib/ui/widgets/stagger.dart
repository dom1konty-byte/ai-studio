import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/player.dart';

/// Плавное проявление строки: задержка 20 мс на строку, только первые 8, всего ≤ 250 мс.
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
      _c = AnimationController(vsync: this, duration: Duration(milliseconds: widget.index * 20 + 90))..forward();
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
    final total = widget.index * 20 + 90;
    return FadeTransition(
      opacity: CurvedAnimation(parent: c, curve: Interval(widget.index * 20 / total, 1, curve: Curves.easeOut)),
      child: widget.child,
    );
  }
}
