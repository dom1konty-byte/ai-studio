import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import 'dot_font.dart';

/// Инициалы для заглушки обложки: первые буквы двух первых слов, иначе две первые буквы.
String initialsOf(String seed) {
  final words = seed.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return '?';
  final letters = words.map((w) => String.fromCharCode(w.runes.first)).where((c) => RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(c)).toList();
  if (letters.isEmpty) return '?';
  if (letters.length >= 2) return (letters[0] + letters[1]).toUpperCase();
  final w = words.first.replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
  return (w.length >= 2 ? w.substring(0, 2) : w).toUpperCase();
}

const gridCols = 13;
const gridRows = 13;

final _cache = <String, Uint8List>{};

/// Маска 13x13 с инициалами (5x7 точек на букву), кэш по инициалам.
Uint8List _mask(String initials) => _cache.putIfAbsent(initials, () {
  final m = Uint8List(gridCols * gridRows);
  final glyphs = [for (final r in initials.runes.take(2)) dotGlyphFor(String.fromCharCode(r))];
  final total = glyphs.fold<int>(0, (a, g) => a + g.width) + (glyphs.length - 1);
  var x = (gridCols - total) ~/ 2;
  final y0 = (gridRows - dotGlyphHeight) ~/ 2;
  for (final g in glyphs) {
    for (var r = 0; r < dotGlyphHeight; r++) {
      for (var c = 0; c < g.width; c++) {
        if (g.on(c, r)) m[(y0 + r) * gridCols + x + c] = 1;
      }
    }
    x += g.width + 1;
  }
  return m;
});

/// Заглушка обложки: рамка 1px, сетка точек, инициалы белыми точками на серых.
class DotCoverPlaceholder extends StatelessWidget {
  const DotCoverPlaceholder({super.key, required this.seed, required this.size});

  final String seed;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _PlaceholderPainter(initialsOf(seed)),
  );
}

class _PlaceholderPainter extends CustomPainter {
  _PlaceholderPainter(this.initials);

  final String initials;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = WolnaColors.bg);
    final inner = size.width - 2;
    final cell = inner / gridCols;
    final mask = _mask(initials);
    final on = Paint()..color = WolnaColors.text;
    final off = Paint()..color = WolnaColors.dotOff;
    final r = cell * 0.3;
    for (var y = 0; y < gridRows; y++) {
      for (var x = 0; x < gridCols; x++) {
        canvas.drawCircle(Offset(1 + (x + 0.5) * cell, 1 + (y + 0.5) * cell), r, mask[y * gridCols + x] == 1 ? on : off);
      }
    }
    canvas.drawRect(
      Rect.fromLTWH(0.5, 0.5, size.width - 1, size.height - 1),
      Paint()
        ..color = WolnaColors.line
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_PlaceholderPainter old) => old.initials != initials;
}

/// Сетка точек-иллюстрация для пустых состояний (cols x rows) в рамке.
class DotFrame extends StatelessWidget {
  const DotFrame({super.key, this.cols = 6, this.rows = 6, this.pitch = 10, this.lit = const {}});

  final int cols;
  final int rows;
  final double pitch;

  /// Белые точки: индекс y*cols+x.
  final Set<int> lit;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size(cols * pitch + 12, rows * pitch + 12),
      painter: _FramePainter(cols, rows, pitch, lit),
    ),
  );
}

class _FramePainter extends CustomPainter {
  _FramePainter(this.cols, this.rows, this.pitch, this.lit);

  final int cols;
  final int rows;
  final double pitch;
  final Set<int> lit;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Rect.fromLTWH(0.5, 0.5, size.width - 1, size.height - 1),
      Paint()
        ..color = WolnaColors.line
        ..style = PaintingStyle.stroke,
    );
    for (var y = 0; y < rows; y++) {
      for (var x = 0; x < cols; x++) {
        canvas.drawCircle(
          Offset(6 + (x + 0.5) * pitch, 6 + (y + 0.5) * pitch),
          pitch * 0.2,
          Paint()..color = lit.contains(y * cols + x) ? WolnaColors.text : WolnaColors.dotOff,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_FramePainter old) => old.cols != cols || old.rows != rows || old.lit != lit;
}
