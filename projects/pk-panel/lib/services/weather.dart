import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/weather.dart';

const defaultCity = 'Конаев';

/// Погода Open-Meteo (без ключа): город → координаты → текущая и завтрашняя. Последний ответ лежит в кеше.
class WeatherService {
  WeatherService({
    required this.client,
    required this.prefs,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final http.Client client;
  final SharedPreferences prefs;
  final DateTime Function() _now;

  static const _timeout = Duration(seconds: 10);

  /// Последнее сохранённое значение для города (null — не было или город другой).
  Weather? cached(String city) {
    final raw = prefs.getString('weather');
    if (raw == null) return null;
    try {
      final j = jsonDecode(raw);
      if (j is! Map || j['city'] != city) return null;
      return Weather.fromJson(j['data']);
    } on FormatException {
      return null;
    }
  }

  /// Идёт в сеть. Ошибка (нет интернета, город не найден, мусор в ответе) — исключение; кеш не трогаем.
  Future<Weather> fetch(String city) async {
    final (lat, lon) = await _coords(city);
    final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': '$lat',
      'longitude': '$lon',
      'current': 'temperature_2m,weather_code',
      'daily': 'temperature_2m_max,temperature_2m_min',
      'timezone': 'auto',
    });
    final j = await _getJson(uri);
    final cur = j['current'];
    if (cur is! Map ||
        cur['temperature_2m'] is! num ||
        cur['weather_code'] is! num) {
      throw const FormatException('нет current');
    }
    double? tomorrow(String key) {
      final d = j['daily'];
      if (d is! Map) return null;
      final list = d[key];
      return list is List && list.length > 1 && list[1] is num
          ? (list[1] as num).toDouble()
          : null;
    }

    final w = Weather(
      temp: (cur['temperature_2m'] as num).toDouble(),
      code: (cur['weather_code'] as num).toInt(),
      tomorrowMin: tomorrow('temperature_2m_min'),
      tomorrowMax: tomorrow('temperature_2m_max'),
      fetchedAt: _now(),
    );
    await prefs.setString(
      'weather',
      jsonEncode({'city': city, 'data': w.toJson()}),
    );
    return w;
  }

  Future<(double, double)> _coords(String city) async {
    final key = 'geo:${city.toLowerCase()}';
    final saved = prefs.getStringList(key);
    if (saved != null && saved.length == 2) {
      final a = double.tryParse(saved[0]);
      final b = double.tryParse(saved[1]);
      if (a != null && b != null) return (a, b);
    }
    final uri = Uri.https('geocoding-api.open-meteo.com', '/v1/search', {
      'name': city,
      'language': 'ru',
      'count': '1',
    });
    final j = await _getJson(uri);
    final r = j['results'];
    if (r is! List || r.isEmpty || r.first is! Map) throw const CityNotFound();
    final first = r.first as Map;
    final lat = first['latitude'];
    final lon = first['longitude'];
    if (lat is! num || lon is! num) throw const CityNotFound();
    await prefs.setStringList(key, ['$lat', '$lon']);
    return (lat.toDouble(), lon.toDouble());
  }

  Future<Map<String, Object?>> _getJson(Uri uri) async {
    final r = await client.get(uri).timeout(_timeout);
    if (r.statusCode != 200) {
      throw http.ClientException('HTTP ${r.statusCode}', uri);
    }
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    if (j is! Map) throw const FormatException('не объект');
    return j.cast<String, Object?>();
  }
}

class CityNotFound implements Exception {
  const CityNotFound();
  @override
  String toString() => 'CityNotFound';
}
