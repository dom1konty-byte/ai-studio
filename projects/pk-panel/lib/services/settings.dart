import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'weather.dart';

class AppSettings extends ChangeNotifier {
  AppSettings(this._prefs);

  final SharedPreferences _prefs;

  /// Частота обновления показателей на экране: 1 или 2 секунды.
  int get refreshSeconds => _prefs.getInt('refresh') == 2 ? 2 : 1;

  /// Последняя открытая страница: 0 — Главная, 1 — Кнопки, 2 — Студия.
  int get lastPage => (_prefs.getInt('page') ?? 0).clamp(0, 2);

  /// Город для погоды.
  String get city {
    final c = _prefs.getString('city')?.trim();
    return c == null || c.isEmpty ? defaultCity : c;
  }

  Future<void> setRefreshSeconds(int v) async {
    await _prefs.setInt('refresh', v == 2 ? 2 : 1);
    notifyListeners();
  }

  Future<void> setLastPage(int v) => _prefs.setInt('page', v.clamp(0, 2));

  Future<void> setCity(String v) async {
    final c = v.trim();
    if (c.isEmpty || c == city) return;
    await _prefs.setString('city', c);
    notifyListeners();
  }

  /// Кнопки «−20 / +20» в плеере. По умолчанию включены.
  bool get showSeek => _prefs.getBool('showSeek') ?? true;

  /// Кнопки «предыдущее / следующее» в плеере. По умолчанию включены.
  bool get showSkip => _prefs.getBool('showSkip') ?? true;

  Future<void> setShowSeek(bool v) async {
    await _prefs.setBool('showSeek', v);
    notifyListeners();
  }

  Future<void> setShowSkip(bool v) async {
    await _prefs.setBool('showSkip', v);
    notifyListeners();
  }

  /// Вместо сна экрана — часы: пока приложение открыто, экран не гаснет. По умолчанию включено.
  bool get clockInsteadOfSleep => _prefs.getBool('clockInsteadOfSleep') ?? true;

  Future<void> setClockInsteadOfSleep(bool v) async {
    await _prefs.setBool('clockInsteadOfSleep', v);
    notifyListeners();
  }

  /// Через сколько минут без касаний включать часы: 1, 2, 5, 10; 0 — выкл (только если «вместо сна» выключено).
  /// По умолчанию 1.
  int get idleMinutes {
    final v = _prefs.getInt('idleMinutes') ?? 1;
    if (v == 0) return clockInsteadOfSleep ? 1 : 0;
    return const [1, 2, 5, 10].contains(v) ? v : 1;
  }

  Future<void> setIdleMinutes(int v) async {
    await _prefs.setInt(
      'idleMinutes',
      const [0, 1, 2, 5, 10].contains(v) ? v : 1,
    );
    notifyListeners();
  }
}
