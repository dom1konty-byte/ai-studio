import 'package:material_ui/material_ui.dart';

class Weather {
  const Weather({required this.temp, required this.code, this.tomorrowMin, this.tomorrowMax, required this.fetchedAt});

  final double temp;

  /// Код погоды WMO.
  final int code;
  final double? tomorrowMin;
  final double? tomorrowMax;
  final DateTime fetchedAt;

  Map<String, Object?> toJson() => {
        'temp': temp,
        'code': code,
        'min': tomorrowMin,
        'max': tomorrowMax,
        'at': fetchedAt.toIso8601String(),
      };

  static Weather? fromJson(Object? j) {
    if (j is! Map) return null;
    final temp = j['temp'];
    final code = j['code'];
    final at = DateTime.tryParse('${j['at']}');
    if (temp is! num || code is! num || at == null) return null;
    return Weather(
      temp: temp.toDouble(),
      code: code.toInt(),
      tomorrowMin: j['min'] is num ? (j['min'] as num).toDouble() : null,
      tomorrowMax: j['max'] is num ? (j['max'] as num).toDouble() : null,
      fetchedAt: at,
    );
  }
}

/// Русское описание кода WMO (Open-Meteo).
String wmoText(int code) => switch (code) {
      0 => 'Ясно',
      1 => 'Малооблачно',
      2 => 'Переменная облачность',
      3 => 'Пасмурно',
      45 || 48 => 'Туман',
      51 || 53 || 55 => 'Морось',
      56 || 57 => 'Ледяная морось',
      61 => 'Слабый дождь',
      63 => 'Дождь',
      65 => 'Сильный дождь',
      66 || 67 => 'Ледяной дождь',
      71 => 'Слабый снег',
      73 => 'Снег',
      75 => 'Сильный снег',
      77 => 'Снежная крупа',
      80 || 81 || 82 => 'Ливень',
      85 || 86 => 'Снегопад',
      95 => 'Гроза',
      96 || 99 => 'Гроза с градом',
      _ => 'Погода',
    };

IconData wmoIcon(int code) => switch (code) {
      0 || 1 => Icons.wb_sunny_outlined,
      2 => Icons.wb_cloudy_outlined,
      3 => Icons.cloud_outlined,
      45 || 48 => Icons.foggy,
      51 || 53 || 55 || 56 || 57 || 61 || 63 || 65 || 66 || 67 || 80 || 81 || 82 => Icons.water_drop_outlined,
      71 || 73 || 75 || 77 || 85 || 86 => Icons.ac_unit,
      95 || 96 || 99 => Icons.thunderstorm_outlined,
      _ => Icons.cloud_outlined,
    };

/// −4°, 0°, 12°. Настоящий минус (U+2212).
String formatTemp(double v) {
  final r = v.round();
  return r < 0 ? '−${-r}°' : '$r°';
}
