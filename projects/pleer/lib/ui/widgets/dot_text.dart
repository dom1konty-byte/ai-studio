import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../state/player.dart';
import 'dot_font.dart';

/// Текст из точек (шрифт 5x7, кириллица и латиница). [pitch] - шаг сетки в dp: высота строки 7*pitch.
/// Перенос по словам, лишнее обрезается «…». С [marquee] одна строка бежит туда-обратно,
/// с [typewriter] текст «печатается» (30 мс на символ, не дольше 600 мс). Оба режима стоят при выключенных «Анимациях».
class DotMatrixText extends ConsumerStatefulWidget {
  const DotMatrixText(
    this.text, {
    super.key,
    this.pitch = 4,
    this.color = WolnaColors.text,
    this.maxLines = 1,
    this.typewriter = false,
    this.marquee = false,
    this.textAlign = TextAlign.start,
  });

  final String text;
  final double pitch;
  final Color color;
  final int maxLines;
  final bool typewriter;
  final bool marquee;
  final TextAlign textAlign;

  @override
  ConsumerState<DotMatrixText> createState() => _DotMatrixTextState();
}

class _DotMatrixTextState extends ConsumerState<DotMatrixText> with TickerProviderStateMixin {
  AnimationController? _reveal;
  AnimationController? _scroll;

  @override
  void initState() {
    super.initState();
    _startReveal();
  }

  void _startReveal() {
    _reveal?.dispose();
    _reveal = null;
    if (!widget.typewriter || !ref.read(animationsEnabledProvider) || widget.text.isEmpty) return;
    final ms = (widget.text.length * 30).clamp(30, 600);
    _reveal = AnimationController(vsync: this, duration: Duration(milliseconds: ms))..forward();
  }

  @override
  void didUpdateWidget(DotMatrixText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _startReveal();
  }

  @override
  void dispose() {
    _reveal?.dispose();
    _scroll?.dispose();
    super.dispose();
  }

  // Бегущая строка: запускается, когда render-объект сообщил, сколько не влезло.
  void _onOverflow(double overflowDp) {
    final animate = widget.marquee && ref.read(animationsEnabledProvider) && overflowDp > 0;
    if (!animate) {
      if (_scroll != null) {
        _scroll!.dispose();
        _scroll = null;
        if (mounted) setState(() {});
      }
      return;
    }
    final ms = (overflowDp * 25).round().clamp(1500, 12000) + 1200;
    if (_scroll == null) {
      _scroll = AnimationController(vsync: this, duration: Duration(milliseconds: ms))..repeat(reverse: true);
      setState(() {});
    } else if (_scroll!.duration!.inMilliseconds != ms) {
      _scroll!.duration = Duration(milliseconds: ms);
    }
  }

  @override
  Widget build(BuildContext context) {
    final on = ref.watch(animationsEnabledProvider);
    if (!on && (_scroll != null || _reveal != null)) {
      _scroll?.dispose();
      _scroll = null;
      _reveal?.dispose();
      _reveal = null;
    }
    return Semantics(
      label: widget.text,
      excludeSemantics: true,
      child: _DotTextLeaf(
        text: widget.text,
        pitch: widget.pitch,
        color: widget.color,
        maxLines: widget.maxLines,
        marquee: widget.marquee && on,
        align: widget.textAlign,
        reveal: _reveal,
        scroll: on ? _scroll : null,
        onOverflow: widget.marquee && on ? (v) => WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _onOverflow(v);
            }) : null,
      ),
    );
  }
}

class _DotTextLeaf extends LeafRenderObjectWidget {
  const _DotTextLeaf({
    required this.text,
    required this.pitch,
    required this.color,
    required this.maxLines,
    required this.marquee,
    required this.align,
    required this.reveal,
    required this.scroll,
    required this.onOverflow,
  });

  final String text;
  final double pitch;
  final Color color;
  final int maxLines;
  final bool marquee;
  final TextAlign align;
  final Animation<double>? reveal;
  final Animation<double>? scroll;
  final ValueChanged<double>? onOverflow;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderDotText()
    ..text = text
    ..pitch = pitch
    ..color = color
    ..maxLines = maxLines
    ..marquee = marquee
    ..align = align
    ..reveal = reveal
    ..scroll = scroll
    ..onOverflow = onOverflow;

  @override
  void updateRenderObject(BuildContext context, _RenderDotText r) {
    r
      ..text = text
      ..pitch = pitch
      ..color = color
      ..maxLines = maxLines
      ..marquee = marquee
      ..align = align
      ..reveal = reveal
      ..scroll = scroll
      ..onOverflow = onOverflow;
  }
}

/// Разложенный текст: точки (col,row,символ) и ширина строк в колонках.
class _Layout {
  _Layout(this.cols, this.rows, this.chars, this.lineCols, this.lines, this.charCount);

  final Int32List cols;
  final Int32List rows;
  final Int32List chars;
  final List<int> lineCols;
  final int lines;
  final int charCount;

  int get maxCols => lineCols.fold(0, (a, b) => a > b ? a : b);
}

const _lineRows = dotGlyphHeight + 2;
final _cache = <String, _Layout>{};

int _colsOf(String s) {
  var n = 0;
  for (final r in s.runes) {
    n += dotGlyphFor(String.fromCharCode(r)).width + 1;
  }
  return n == 0 ? 0 : n - 1;
}

List<String> _wrap(String text, int maxCols, int maxLines, {required bool single}) {
  if (single) {
    var s = text.replaceAll('\n', ' ');
    if (maxCols <= 0 || _colsOf(s) <= maxCols) return [s];
    return [_ellipsize(s, maxCols)];
  }
  final lines = <String>[];
  var line = '';
  for (final word in text.split(RegExp(r'\s+'))) {
    if (word.isEmpty) continue;
    final trial = line.isEmpty ? word : '$line $word';
    if (_colsOf(trial) <= maxCols) {
      line = trial;
      continue;
    }
    if (line.isNotEmpty) {
      lines.add(line);
      line = '';
    }
    var rest = word;
    while (_colsOf(rest) > maxCols) {
      var cut = rest.length;
      while (cut > 1 && _colsOf(rest.substring(0, cut)) > maxCols) {
        cut--;
      }
      lines.add(rest.substring(0, cut));
      rest = rest.substring(cut);
    }
    line = rest;
  }
  if (line.isNotEmpty) lines.add(line);
  if (lines.isEmpty) lines.add('');
  if (lines.length > maxLines) {
    final kept = lines.sublist(0, maxLines);
    kept[maxLines - 1] = _ellipsize('${kept[maxLines - 1]} ${lines[maxLines]}', maxCols);
    return kept;
  }
  return lines;
}

String _ellipsize(String s, int maxCols) {
  var t = s;
  while (t.isNotEmpty && _colsOf('$t…') > maxCols) {
    t = t.substring(0, t.length - 1);
  }
  return '${t.trimRight()}…';
}

_Layout _layout(String text, int maxCols, int maxLines, bool marquee) {
  final key = '$maxCols|$maxLines|$marquee|$text';
  final hit = _cache.remove(key);
  if (hit != null) {
    _cache[key] = hit;
    return hit;
  }
  final lines = marquee
      ? [text.replaceAll('\n', ' ')]
      : _wrap(text, maxCols, maxLines, single: maxLines == 1);
  final cols = <int>[];
  final rows = <int>[];
  final chars = <int>[];
  final lineCols = <int>[];
  var charIdx = 0;
  for (var l = 0; l < lines.length; l++) {
    var x = 0;
    for (final r in lines[l].runes) {
      final g = dotGlyphFor(String.fromCharCode(r));
      for (var row = 0; row < dotGlyphHeight; row++) {
        for (var c = 0; c < g.width; c++) {
          if (g.on(c, row)) {
            cols.add(x + c);
            rows.add(l * _lineRows + row);
            chars.add(charIdx);
          }
        }
      }
      x += g.width + 1;
      charIdx++;
    }
    lineCols.add(x == 0 ? 0 : x - 1);
  }
  final result = _Layout(Int32List.fromList(cols), Int32List.fromList(rows), Int32List.fromList(chars), lineCols, lines.length, charIdx);
  _cache[key] = result;
  if (_cache.length > 300) _cache.remove(_cache.keys.first);
  return result;
}

class _RenderDotText extends RenderBox {
  String _text = '';
  double _pitch = 4;
  Color _color = WolnaColors.text;
  int _maxLines = 1;
  bool _marquee = false;
  TextAlign _align = TextAlign.start;
  Animation<double>? _reveal;
  Animation<double>? _scroll;
  ValueChanged<double>? onOverflow;
  _Layout? _lay;
  double _overflow = 0;

  set text(String v) {
    if (v == _text) return;
    _text = v;
    markNeedsLayout();
  }

  set pitch(double v) {
    if (v == _pitch) return;
    _pitch = v;
    markNeedsLayout();
  }

  set color(Color v) {
    if (v == _color) return;
    _color = v;
    markNeedsPaint();
  }

  set maxLines(int v) {
    if (v == _maxLines) return;
    _maxLines = v;
    markNeedsLayout();
  }

  set marquee(bool v) {
    if (v == _marquee) return;
    _marquee = v;
    markNeedsLayout();
  }

  set align(TextAlign v) {
    if (v == _align) return;
    _align = v;
    markNeedsPaint();
  }

  set reveal(Animation<double>? v) {
    if (v == _reveal) return;
    if (attached) _reveal?.removeListener(markNeedsPaint);
    _reveal = v;
    if (attached) v?.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  set scroll(Animation<double>? v) {
    if (v == _scroll) return;
    if (attached) _scroll?.removeListener(markNeedsPaint);
    _scroll = v;
    if (attached) v?.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _reveal?.addListener(markNeedsPaint);
    _scroll?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _reveal?.removeListener(markNeedsPaint);
    _scroll?.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  bool get sizedByParent => false;

  @override
  void performLayout() {
    final maxW = constraints.maxWidth;
    final maxCols = maxW.isFinite ? (maxW / _pitch).floor() : 100000;
    final lay = _layout(_text, maxCols, _maxLines, _marquee);
    _lay = lay;
    final naturalW = lay.maxCols * _pitch;
    final w = (_marquee || _align != TextAlign.start) && maxW.isFinite ? maxW : naturalW.clamp(0.0, maxW);
    final h = (lay.lines * _lineRows - 2) * _pitch;
    size = constraints.constrain(Size(w, h));
    final over = _marquee ? naturalW - size.width : 0.0;
    if (over != _overflow) {
      _overflow = over;
      onOverflow?.call(over > 0 ? over : 0);
    } else if (_marquee && over > 0 && _scroll == null) {
      onOverflow?.call(over);
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final lay = _lay;
    if (lay == null || lay.cols.isEmpty) return;
    final visible = _reveal == null ? lay.charCount : (_reveal!.value * lay.charCount).ceil();
    final pts = Float32List(lay.cols.length * 2);
    var n = 0;
    final shift = _marquee && _overflow > 0 ? -(_scroll?.value ?? 0) * _overflow : 0.0;
    for (var i = 0; i < lay.cols.length; i++) {
      if (lay.chars[i] >= visible) continue;
      final line = lay.rows[i] ~/ _lineRows;
      var dx = 0.0;
      if (_align != TextAlign.start && !_marquee) {
        final free = size.width - lay.lineCols[line] * _pitch;
        dx = _align == TextAlign.center ? free / 2 : free;
        if (_align == TextAlign.center) dx = (dx / _pitch).floor() * _pitch;
      }
      pts[n++] = offset.dx + shift + dx + (lay.cols[i] + 0.5) * _pitch;
      pts[n++] = offset.dy + (lay.rows[i] + 0.5) * _pitch;
    }
    final paint = Paint()
      ..color = _color
      ..strokeWidth = _pitch * 0.74
      ..strokeCap = StrokeCap.round;
    final canvas = context.canvas;
    canvas.save();
    canvas.clipRect(offset & size);
    canvas.drawRawPoints(ui.PointMode.points, Float32List.sublistView(pts, 0, n), paint);
    canvas.restore();
  }
}
