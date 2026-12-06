import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../state/player.dart';

/// Один общий «тикер» для всех мягко мигающих точек.
/// Остановлен, когда выключен выключатель «Анимации» или приложение свёрнуто.
class BlinkScope extends ConsumerStatefulWidget {
  const BlinkScope({super.key, required this.child});

  final Widget child;

  /// Значение 0..1 за цикл. Без [BlinkScope] (например, в тесте виджета) стоит на нуле.
  static Animation<double> of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_BlinkInherited>()?.animation ?? kAlwaysDismissedAnimation;

  @override
  ConsumerState<BlinkScope> createState() => _BlinkScopeState();
}

class _BlinkScopeState extends ConsumerState<BlinkScope> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _c = AnimationController(vsync: this, duration: Motion.blink);
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _sync(ref.read(animationsEnabledProvider));
  }

  void _sync(bool on) {
    if (on && _foreground) {
      if (!_c.isAnimating) _c.repeat();
    } else {
      _c.stop();
      _c.value = 0;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _sync(ref.watch(animationsEnabledProvider));
    return _BlinkInherited(animation: _c, child: widget.child);
  }
}

class _BlinkInherited extends InheritedWidget {
  const _BlinkInherited({required this.animation, required super.child});

  final Animation<double> animation;

  @override
  bool updateShouldNotify(_BlinkInherited old) => animation != old.animation;
}

/// Красная точка: мягко «дышит» (прозрачность 100% → 35% → 100%).
/// На паузе ([pulse] = false) просто горит.
class BlinkDot extends StatelessWidget {
  const BlinkDot({super.key, this.size = 6, this.color = WolnaColors.accent, this.pulse = true});

  final double size;
  final Color color;
  final bool pulse;

  @override
  Widget build(BuildContext context) {
    final t = BlinkScope.of(context);
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: t,
          builder: (context, _) {
            final k = pulse ? 0.5 + 0.5 * math.cos(t.value * 2 * math.pi) : 1.0;
            return SizedBox(
              width: size,
              height: size,
              child: DecoratedBox(
                decoration: BoxDecoration(shape: BoxShape.circle, color: color.withValues(alpha: 0.35 + 0.65 * k)),
              ),
            );
          },
        ),
      ),
    );
  }
}
