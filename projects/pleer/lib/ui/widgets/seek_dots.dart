import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../state/player.dart';
import '../format.dart';

/// Полоса времени — тонкая линия: пройдено белым, остальное #333, при перемотке — белая ручка.
/// (Раньше были точки — Дамир попросил убрать.)
///
/// Время считается непрерывно от `dx / width`, поэтому перемотка точная.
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
    if (_lastDot < 0) {
      _lastDot = 0;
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
        final frac = d ?? (total <= Duration.zero ? 0.0 : (pos.inMilliseconds / totalMs).clamp(0.0, 1.0));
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
              child: CustomPaint(painter: _LinePainter(frac, d != null)),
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

class _LinePainter extends CustomPainter {
  _LinePainter(this.frac, this.dragging);

  final double frac;
  final bool dragging;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final x = size.width * frac;
    final h = dragging ? 3.0 : 2.0;
    final off = Paint()..color = WolnaColors.dotOff;
    final played = Paint()..color = WolnaColors.text;
    final track = RRect.fromLTRBR(0, cy - h / 2, size.width, cy + h / 2, Radius.circular(h));
    canvas.drawRRect(track, off);
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(0, 0, x, size.height));
    canvas.drawRRect(track, played);
    canvas.restore();
    if (dragging) canvas.drawCircle(Offset(x, cy), 6, played);
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.frac != frac || old.dragging != dragging;
}
