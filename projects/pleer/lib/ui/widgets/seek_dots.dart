import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../state/player.dart';
import '../format.dart';

/// Полоса времени из маленьких точек: белые пройдено, текущая красная, остальные #333.
///
/// Точки только для показа. Время считается непрерывно от `dx / width`, поэтому перемотка точная.
/// Верх зажат на `total - 1 с` (чтобы не перескочить на следующий трек), низ — 0.
/// Позицию из потока слушает маленький [Consumer], остальной виджет не пересобирается.
class SeekDots extends StatefulWidget {
  const SeekDots({super.key, required this.total, required this.onSeek});

  final Duration total;
  final Future<void> Function(Duration) onSeek;

  @override
  State<SeekDots> createState() => _SeekDotsState();
}

class _SeekDotsState extends State<SeekDots> {
  /// Доля 0..1 при перетаскивании; null — ползунок следует за воспроизведением.
  final _drag = ValueNotifier<double?>(null);
  int _lastDot = -1;

  @override
  void dispose() {
    _drag.dispose();
    super.dispose();
  }

  Duration _timeAt(double frac) {
    final totalMs = widget.total.inMilliseconds;
    final maxMs = math.max(0, totalMs - 1000);
    return Duration(milliseconds: (totalMs * frac).round().clamp(0, maxMs));
  }

  double _fracOf(double dx, double width) => width <= 0 ? 0 : (dx / width).clamp(0.0, 1.0);

  void _move(double dx, double width, int count) {
    final f = _fracOf(dx, width);
    final dot = (f * (count - 1)).round();
    if (dot != _lastDot) {
      _lastDot = dot;
      HapticFeedback.selectionClick();
    }
    _drag.value = f;
  }

  Future<void> _end() async {
    final f = _drag.value;
    _lastDot = -1;
    if (f == null) return;
    await widget.onSeek(_timeAt(f));
    if (mounted) _drag.value = null;
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.total;
    return LayoutBuilder(
      builder: (context, c) {
        final width = c.maxWidth;
        final count = math.max(2, (width / 10).floor());
        return Column(
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              onTapDown: (d) => _move(d.localPosition.dx, width, count),
              onTapUp: (_) => _end(),
              onTapCancel: () => _drag.value = null,
              onHorizontalDragStart: (d) => _move(d.localPosition.dx, width, count),
              onHorizontalDragUpdate: (d) => _move(d.localPosition.dx, width, count),
              onHorizontalDragEnd: (_) => _end(),
              onHorizontalDragCancel: () => _drag.value = null,
              child: SizedBox(
                height: 32,
                width: double.infinity,
                child: _SeekBody(total: total, drag: _drag, count: count, onSeek: widget.onSeek, timeAt: _timeAt, part: _Part.dots),
              ),
            ),
            _SeekBody(total: total, drag: _drag, count: count, onSeek: widget.onSeek, timeAt: _timeAt, part: _Part.times),
          ],
        );
      },
    );
  }
}

enum _Part { dots, times }

class _SeekBody extends ConsumerWidget {
  const _SeekBody({required this.total, required this.drag, required this.count, required this.onSeek, required this.timeAt, required this.part});

  final Duration total;
  final ValueNotifier<double?> drag;
  final int count;
  final Future<void> Function(Duration) onSeek;
  final Duration Function(double) timeAt;
  final _Part part;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pos = ref.watch(positionProvider).value ?? Duration.zero;
    final totalMs = math.max(1, total.inMilliseconds);
    return ValueListenableBuilder<double?>(
      valueListenable: drag,
      builder: (context, d, _) {
        final frac = d ?? (pos.inMilliseconds / totalMs).clamp(0.0, 1.0);
        if (part == _Part.dots) {
          final inc = pos + const Duration(seconds: 10);
          final dec = pos - const Duration(seconds: 10);
          return Semantics(
            slider: true,
            label: 'Перемотка',
            value: '${formatDuration(pos)} из ${formatDuration(total)}',
            increasedValue: formatDuration(inc),
            decreasedValue: formatDuration(dec),
            onIncrease: () => onSeek(inc),
            onDecrease: () => onSeek(dec),
            child: RepaintBoundary(
              child: CustomPaint(painter: _DotsPainter(count, (frac * (count - 1)).round(), d != null)),
            ),
          );
        }
        final shown = d == null ? pos : timeAt(d);
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(formatDuration(shown), style: timeStyle),
            Text(formatDuration(total), style: timeStyle),
          ],
        );
      },
    );
  }
}

class _DotsPainter extends CustomPainter {
  _DotsPainter(this.count, this.current, this.dragging);

  final int count;
  final int current;
  final bool dragging;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    const r = 2.0;
    final step = (size.width - 2 * r - 2) / (count - 1);
    final played = Paint()..color = WolnaColors.text;
    final off = Paint()..color = WolnaColors.dotOff;
    final red = Paint()..color = WolnaColors.accent;
    for (var i = 0; i < count; i++) {
      final p = Offset(r + 1 + i * step, cy);
      if (i == current) {
        canvas.drawCircle(p, dragging ? 4 : 3, red);
      } else {
        canvas.drawCircle(p, r, i < current ? played : off);
      }
    }
  }

  @override
  bool shouldRepaint(_DotsPainter old) => old.count != count || old.current != current || old.dragging != dragging;
}
