import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../state/player.dart';

/// Один общий «тикер» для всех мигающих точек (красная точка вкладки, эквалайзер, скан).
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

/// Красная точка: мигает ступенчато (видна 75% цикла).
class BlinkDot extends StatelessWidget {
  const BlinkDot({super.key, this.size = 6, this.color = WolnaColors.accent});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = BlinkScope.of(context);
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: t,
        builder: (context, _) => SizedBox(
          width: size,
          height: size,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: t.value < 0.75 ? color : color.withValues(alpha: 0.2),
            ),
          ),
        ),
      ),
    );
  }
}

/// Играющий трек: три красные точки мигают по очереди, на паузе три серые.
class DotEqualizer extends StatelessWidget {
  const DotEqualizer({super.key, required this.playing});

  final bool playing;

  @override
  Widget build(BuildContext context) {
    final t = BlinkScope.of(context);
    return Semantics(
      label: playing ? 'Играет' : 'Пауза',
      excludeSemantics: true,
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: t,
          builder: (context, _) => CustomPaint(
            size: const Size(16, 4),
            painter: _EqPainter(playing ? (t.value * 3).floor().clamp(0, 2) : -1),
          ),
        ),
      ),
    );
  }
}

class _EqPainter extends CustomPainter {
  _EqPainter(this.active);

  final int active;

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < 3; i++) {
      final Color c = active < 0
          ? WolnaColors.dotOff
          : i == active
              ? WolnaColors.accent
              : WolnaColors.accent.withValues(alpha: 0.3);
      canvas.drawCircle(Offset(2 + i * 6.0, 2), 2, Paint()..color = c);
    }
  }

  @override
  bool shouldRepaint(_EqPainter old) => old.active != active;
}
