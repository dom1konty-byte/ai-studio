import 'package:material_ui/material_ui.dart';

/// Стабильный хеш строки (String.hashCode не гарантирует одно значение между запусками).
int stableHash(String s) {
  var h = 17;
  for (final u in s.codeUnits) {
    h = (h * 31 + u) & 0x7fffffff;
  }
  return h;
}

/// Цвета градиента-заглушки обложки: hue = hash % 360, S 45%, L 38 -> 22.
(Color, Color) placeholderColors(String seed) {
  final hue = (stableHash(seed) % 360).toDouble();
  return (
    HSLColor.fromAHSL(1, hue, 0.55, 0.50).toColor(),
    HSLColor.fromAHSL(1, (hue + 50) % 360, 0.50, 0.24).toColor(),
  );
}

/// Три цвета пятен фона для трека (насыщенность не выше 70%).
List<Color> blobColorsFor(String? seed) {
  final hue = seed == null ? 250.0 : (stableHash(seed) % 360).toDouble();
  return [
    for (final shift in const [0.0, 45.0, 95.0]) HSLColor.fromAHSL(1, (hue + shift) % 360, 0.55, 0.42).toColor(),
  ];
}

/// Приглушает цвет для пятна: насыщенность не выше 70%, светлота 30-60%.
Color softenBlob(Color c) {
  final hsl = HSLColor.fromColor(c);
  return hsl.withSaturation(hsl.saturation.clamp(0.0, 0.7)).withLightness(hsl.lightness.clamp(0.3, 0.6)).toColor();
}
