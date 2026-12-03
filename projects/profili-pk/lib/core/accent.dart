import 'dart:math' as math;
import 'dart:typed_data';

/// Акцент встроенных фонов (цвет подобран под картинку фона).
const builtinAccents = <String, int>{
  'desk-night': 0xFF4C8DFF,
  'cinema': 0xFFE0463C,
  'city-neon': 0xFFFF3DCB,
  'mountains': 0xFFFF9A4D,
  'space': 0xFF9A5CFF,
  'minimal': 0xFF8FA3C4,
};

/// Акцент встроенного фона `builtin:<id>` или 0.
int builtinAccentOf(String background) =>
    background.startsWith('builtin:') ? (builtinAccents[background.substring(8)] ?? 0) : 0;

const _bins = 12;

/// Доминирующий цвет картинки (RGBA, обычно ~32×32): ищем самый «весомый» оттенок
/// (вес = насыщенность × яркость), усредняем пиксели этого оттенка и поднимаем яркость,
/// чтобы цвет читался на тёмном фоне. Серая или пустая картинка — null.
int? dominantAccent(Uint8List rgba, int w, int h) {
  final n = math.min(w * h, rgba.length ~/ 4);
  if (n <= 0) return null;
  final weight = List<double>.filled(_bins, 0);
  final sr = List<double>.filled(_bins, 0);
  final sg = List<double>.filled(_bins, 0);
  final sb = List<double>.filled(_bins, 0);
  for (var i = 0; i < n; i++) {
    final a = rgba[i * 4 + 3];
    if (a < 128) continue;
    final r = rgba[i * 4] / 255, g = rgba[i * 4 + 1] / 255, b = rgba[i * 4 + 2] / 255;
    final mx = math.max(r, math.max(g, b)), mn = math.min(r, math.min(g, b));
    final v = mx;
    final d = mx - mn;
    final s = mx == 0 ? 0.0 : d / mx;
    if (s < 0.25 || v < 0.2) continue;
    double hue;
    if (mx == r) {
      hue = ((g - b) / d) % 6;
    } else if (mx == g) {
      hue = (b - r) / d + 2;
    } else {
      hue = (r - g) / d + 4;
    }
    final bin = (hue / 6 * _bins).floor() % _bins;
    final wt = s * v;
    weight[bin] += wt;
    sr[bin] += r * wt;
    sg[bin] += g * wt;
    sb[bin] += b * wt;
  }
  var best = 0;
  for (var k = 1; k < _bins; k++) {
    if (weight[k] > weight[best]) best = k;
  }
  // Меньше ~3% насыщенных пикселей — картинка по сути серая.
  if (weight[best] < n * 0.03) return null;
  var r = sr[best] / weight[best], g = sg[best] / weight[best], b = sb[best] / weight[best];
  // Подъём яркости: максимум канала не ниже 0.78.
  final mx = math.max(r, math.max(g, b));
  if (mx < 0.78 && mx > 0) {
    final k = 0.78 / mx;
    r = math.min(1, r * k);
    g = math.min(1, g * k);
    b = math.min(1, b * k);
  }
  int c(double x) => (x * 255).round().clamp(0, 255);
  return 0xFF000000 | (c(r) << 16) | (c(g) << 8) | c(b);
}

double _lin(int v) {
  final s = v / 255;
  return s <= 0.03928 ? s / 12.92 : math.pow((s + 0.055) / 1.055, 2.4).toDouble();
}

/// Относительная яркость ARGB (WCAG).
double luminanceOf(int argb) =>
    0.2126 * _lin((argb >> 16) & 255) + 0.7152 * _lin((argb >> 8) & 255) + 0.0722 * _lin(argb & 255);

/// Контраст двух цветов (WCAG), от 1 до 21.
double contrastRatio(int a, int b) {
  final la = luminanceOf(a), lb = luminanceOf(b);
  final hi = math.max(la, lb), lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

const _black = 0xFF000000;
const _white = 0xFFFFFFFF;

/// Цвет текста на акценте: тёмный или светлый, смотря что контрастнее (всегда ≥ 4.5).
int onAccent(int accent) =>
    contrastRatio(accent, _black) >= contrastRatio(accent, _white) ? _black : _white;
