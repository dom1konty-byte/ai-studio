import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../state/player.dart';
import '../format.dart';

/// Прогресс трека из точек (диаметр 4, шаг 10). Тап и перетаскивание перематывают с точностью до точки.
class DotProgress extends ConsumerStatefulWidget {
  const DotProgress({super.key, required this.total, required this.onSeek});

  final Duration total;
  final Future<void> Function(Duration) onSeek;

  @override
  ConsumerState<DotProgress> createState() => _DotProgressState();
}

class _DotProgressState extends ConsumerState<DotProgress> {
  int? _dragDot;

  int _dotAt(double dx, int count) => (dx / 10).floor().clamp(0, count - 1);

  Duration _timeOf(int dot, int count) =>
      Duration(milliseconds: count <= 1 ? 0 : (widget.total.inMilliseconds * dot / (count - 1)).round());

  void _move(double dx, int count) {
    final d = _dotAt(dx, count);
    if (d != _dragDot) {
      HapticFeedback.selectionClick();
      setState(() => _dragDot = d);
    }
  }

  Future<void> _end(int count) async {
    final d = _dragDot;
    if (d == null) return;
    await widget.onSeek(_timeOf(d, count));
    if (mounted) setState(() => _dragDot = null);
  }

  @override
  Widget build(BuildContext context) {
    final totalMs = math.max(1, widget.total.inMilliseconds);
    final pos = ref.watch(positionProvider).value ?? Duration.zero;
    return LayoutBuilder(
      builder: (context, c) {
        final count = math.max(2, (c.maxWidth / 10).floor());
        final current = _dragDot ?? ((pos.inMilliseconds / totalMs).clamp(0.0, 1.0) * (count - 1)).round();
        final shown = _timeOf(current, count);
        return Column(
          children: [
            Semantics(
              slider: true,
              label: 'Перемотка',
              value: '${formatDuration(pos)} из ${formatDuration(widget.total)}',
              increasedValue: formatDuration(pos + const Duration(seconds: 10)),
              decreasedValue: formatDuration(pos - const Duration(seconds: 10)),
              onIncrease: () => widget.onSeek(pos + const Duration(seconds: 10)),
              onDecrease: () => widget.onSeek(pos - const Duration(seconds: 10)),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => setState(() => _dragDot = _dotAt(d.localPosition.dx, count)),
                onTapUp: (_) => _end(count),
                onTapCancel: () => setState(() => _dragDot = null),
                onHorizontalDragStart: (d) => _move(d.localPosition.dx, count),
                onHorizontalDragUpdate: (d) => _move(d.localPosition.dx, count),
                onHorizontalDragEnd: (_) => _end(count),
                onHorizontalDragCancel: () => setState(() => _dragDot = null),
                child: SizedBox(
                  height: 48,
                  width: double.infinity,
                  child: RepaintBoundary(
                    child: CustomPaint(painter: _DotsPainter(count, current, _dragDot != null)),
                  ),
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(formatDuration(shown), style: timeStyle),
                Text(formatDuration(widget.total), style: timeStyle),
              ],
            ),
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
    final played = Paint()..color = WolnaColors.text;
    final off = Paint()..color = WolnaColors.dotOff;
    final red = Paint()..color = WolnaColors.accent;
    for (var i = 0; i < count; i++) {
      final p = Offset(i * 10 + 2, cy);
      if (i == current) {
        canvas.drawCircle(p, dragging ? 3.5 : 2.5, red);
      } else {
        canvas.drawCircle(p, 2, i < current ? played : off);
      }
    }
  }

  @override
  bool shouldRepaint(_DotsPainter old) => old.count != count || old.current != current || old.dragging != dragging;
}

/// Тонкий неинтерактивный прогресс для мини-плеера (диаметр 2, шаг 5).
class MiniDotProgress extends ConsumerWidget {
  const MiniDotProgress({super.key, required this.total});

  final Duration? total;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pos = ref.watch(positionProvider).value ?? Duration.zero;
    final t = total?.inMilliseconds ?? 0;
    final v = t <= 0 ? 0.0 : (pos.inMilliseconds / t).clamp(0.0, 1.0);
    return LayoutBuilder(
      builder: (context, c) {
        final count = math.max(2, (c.maxWidth / 5).floor());
        return RepaintBoundary(
          child: CustomPaint(
            size: Size(c.maxWidth, 4),
            painter: _MiniPainter(count, (v * (count - 1)).round()),
          ),
        );
      },
    );
  }
}

class _MiniPainter extends CustomPainter {
  _MiniPainter(this.count, this.current);

  final int count;
  final int current;

  @override
  void paint(Canvas canvas, Size size) {
    final on = Paint()..color = WolnaColors.text;
    final off = Paint()..color = WolnaColors.dotOff;
    final red = Paint()..color = WolnaColors.accent;
    for (var i = 0; i < count; i++) {
      canvas.drawCircle(Offset(i * 5 + 1.5, size.height / 2), i == current ? 1.5 : 1, i == current ? red : (i < current ? on : off));
    }
  }

  @override
  bool shouldRepaint(_MiniPainter old) => old.count != count || old.current != current;
}
