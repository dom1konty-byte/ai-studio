import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppSettings extends ChangeNotifier {
  AppSettings(this._prefs);

  final SharedPreferences _prefs;

  /// Частота обновления показателей на экране: 1 или 2 секунды.
  int get refreshSeconds => _prefs.getInt('refresh') == 2 ? 2 : 1;

  /// Последняя открытая страница: 0 — Панель, 1 — Кнопки.
  int get lastPage => _prefs.getInt('page') == 1 ? 1 : 0;

  Future<void> setRefreshSeconds(int v) async {
    await _prefs.setInt('refresh', v == 2 ? 2 : 1);
    notifyListeners();
  }

  Future<void> setLastPage(int v) => _prefs.setInt('page', v);
}
