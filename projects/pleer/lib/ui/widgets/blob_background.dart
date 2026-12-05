import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';

/// Фон приложения: три размытых плывущих пятна. Один на всё приложение.
class BlobBackground extends StatefulWidget {
  const BlobBackground({super.key, required this.colors, this.animate = true});

  /// Ровно 3 цвета пятен.
  final List<Color> colors;
  final bool animate;

  @override
  State<BlobBackground> createState() => _BlobBackgroundState();
}

class _BlobBackgroundState extends State<BlobBackground> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  // Период обхода траектории у каждого пятна: 24 / 31 / 38 с. Контроллер один (общий),
  // он просто отсчитывает время; фазу каждого пятна считаем из него.
  static const _periods = [24.0, 31.0, 38.0];
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1 << 20),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sync();
  }

  @override
  void didUpdateWidget(BlobBackground old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.animate) {
      if (!_controller.isAnimating) _controller.forward();
    } else {
      _controller.stop();
    }
  }

  // Свёрнутое приложение: пятна стоят, кадры не тратятся.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _sync();
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    return RepaintBoundary(
      child: ColoredBox(
        color: WolnaColors.bg,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Мягкие пятна без ImageFilter.blur на весь экран: радиальный градиент даёт тот же вид и почти ничего не стоит.
            LayoutBuilder(
              builder: (context, c) {
                final size = c.biggest;
                final d = size.width * 0.6;
                return AnimatedBuilder(
                  animation: _controller,
                  builder: (context, _) {
                    final t = _controller.value * (1 << 20);
                    return Stack(
                      children: [for (var i = 0; i < 3; i++) _blob(i, size, d, t, colors[i % colors.length])],
                    );
                  },
                );
              },
            ),
            const ColoredBox(color: Color(0x59000000)), // чёрный 35%: текст читается
          ],
        ),
      ),
    );
  }

  Widget _blob(int i, Size size, double d, double seconds, Color color) {
    final phase = seconds / _periods[i] * 2 * math.pi + i * 2.1;
    final cx = size.width * (0.2 + 0.3 * i) + math.cos(phase) * size.width * 0.22;
    final cy = size.height * (0.2 + 0.25 * i) + math.sin(phase * (i.isEven ? 1 : -1)) * size.height * 0.14;
    final r = d * 0.95; // шире круга: край «растекается» как после размытия
    return Positioned(
      left: cx - r,
      top: cy - r,
      width: r * 2,
      height: r * 2,
      child: TweenAnimationBuilder<Color?>(
        tween: ColorTween(end: color),
        duration: Motion.color,
        curve: Curves.easeInOutCubic,
        builder: (context, c, _) => DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [
                (c ?? color).withValues(alpha: 0.7),
                (c ?? color).withValues(alpha: 0.5),
                (c ?? color).withValues(alpha: 0.0),
              ],
              stops: const [0.0, 0.5, 1.0],
            ),
          ),
        ),
      ),
    );
  }
}
