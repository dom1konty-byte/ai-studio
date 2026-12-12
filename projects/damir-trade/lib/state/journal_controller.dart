import 'package:flutter/foundation.dart';

import '../data/repos.dart';
import '../data/screenshot_store.dart';
import '../logic/stats.dart';
import '../logic/trade.dart';

enum Period {
  all('Всё'),
  week('Неделя'),
  month('Месяц');

  const Period(this.label);
  final String label;
}

class JournalController extends ChangeNotifier {
  JournalController(this._repo, this._screens, {DateTime Function()? now})
    : _now = now ?? DateTime.now;
  final TradeRepo _repo;
  final ScreenshotStore _screens;
  final DateTime Function() _now;

  List<Trade> trades = const [];
  bool loading = true;
  bool failed = false;

  Period period = Period.all;
  String? symbol;
  TradeResult? result;
  bool onlyViolations = false;

  Future<void> load() async {
    loading = true;
    failed = false;
    notifyListeners();
    try {
      trades = await _repo.all();
    } catch (_) {
      failed = true;
    }
    loading = false;
    notifyListeners();
  }

  bool get hasFilters =>
      period != Period.all ||
      symbol != null ||
      result != null ||
      onlyViolations;

  void resetFilters() {
    period = Period.all;
    symbol = null;
    result = null;
    onlyViolations = false;
    notifyListeners();
  }

  void setPeriod(Period p) {
    period = p;
    notifyListeners();
  }

  void setSymbol(String? s) {
    symbol = s;
    notifyListeners();
  }

  void setResult(TradeResult? r) {
    result = r;
    notifyListeners();
  }

  void setOnlyViolations(bool v) {
    onlyViolations = v;
    notifyListeners();
  }

  List<String> get symbols =>
      {for (final t in trades) t.symbol}.toList()..sort();

  List<Trade> get filtered {
    final now = _now();
    final wk = weekKey(now), mk = monthKey(now);
    return trades.where((t) {
      if (period == Period.week && weekKey(t.openedAt) != wk) return false;
      if (period == Period.month && monthKey(t.openedAt) != mk) return false;
      if (symbol != null && t.symbol != symbol) return false;
      if (result != null && t.result != result) return false;
      if (onlyViolations && t.planFollowed) return false;
      return true;
    }).toList();
  }

  Future<void> save(Trade t) async {
    if (t.id == null) {
      await _repo.insert(t);
    } else {
      await _repo.update(t);
    }
    await load();
  }

  /// Удаляет сделку из БД; файл скрина остаётся до [purge].
  Future<void> delete(Trade t) async {
    trades = trades.where((e) => e.id != t.id).toList();
    notifyListeners();
    await _repo.delete(t.id!);
  }

  /// Отмена удаления: возвращаем с прежним id.
  Future<void> restore(Trade t) async {
    await _repo.insert(t);
    await load();
  }

  Future<void> purge(Trade t) => _screens.delete(t.screenshot);
}
