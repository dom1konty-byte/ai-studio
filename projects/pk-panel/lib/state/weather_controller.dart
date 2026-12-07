import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/weather.dart';
import '../services/weather.dart';

/// Погода для главной: обновление раз в 30 минут, при ошибке остаётся последнее значение («устарело» → серым).
class WeatherController extends ChangeNotifier {
  WeatherController({
    required this.service,
    required this.city,
    this.every = const Duration(minutes: 30),
  }) {
    weather = service.cached(city());
    stale = weather != null;
    refresh();
    _timer = Timer.periodic(every, (_) => refresh());
  }

  final WeatherService service;

  /// Текущий город из настроек.
  final String Function() city;
  final Duration every;

  Weather? weather;

  /// Последнее обновление не удалось (нет интернета и т.п.).
  bool stale = false;
  bool cityNotFound = false;
  late final Timer _timer;
  bool _disposed = false;
  int _gen = 0;

  Future<void> refresh() async {
    final name = city();
    final gen = ++_gen;
    try {
      final w = await service.fetch(name);
      if (_disposed || gen != _gen) return;
      weather = w;
      stale = false;
      cityNotFound = false;
    } catch (e) {
      if (_disposed || gen != _gen) return;
      stale = true;
      cityNotFound = e is CityNotFound;
      weather ??= service.cached(name);
    }
    notifyListeners();
  }

  /// Город сменили в настройках: старое значение больше не годится.
  void cityChanged() {
    weather = service.cached(city());
    stale = weather != null;
    cityNotFound = false;
    notifyListeners();
    refresh();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer.cancel();
    super.dispose();
  }
}
