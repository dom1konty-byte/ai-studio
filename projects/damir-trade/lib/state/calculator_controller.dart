import 'package:flutter/foundation.dart';

import '../data/prefs.dart';
import '../logic/instrument.dart';
import '../logic/lot_calculator.dart';
import '../logic/order_text.dart';
import 'instruments_controller.dart';

/// Число из поля: пробелы убираем, запятая = точка. Пусто/мусор -> null.
double? parseNum(String s) {
  final t = s.replaceAll(RegExp(r'\s'), '').replaceAll(',', '.');
  if (t.isEmpty) return null;
  final v = double.tryParse(t);
  return (v == null || !v.isFinite) ? null : v;
}

String fmtNum(double v, int digits) => v.toStringAsFixed(digits);

/// Подпись пункта: FX — пип, золото — как в MT5.
String pointLabel(Instrument i) {
  final v = fmtNum(i.pointSize, decimalsOf(i.pointSize));
  final isJpy =
      i.quoteCurrency == 'JPY' || i.symbol.toUpperCase().endsWith('JPY');
  if (isJpy && (i.pointSize - 0.01).abs() < 1e-12) {
    return '1 п. = 1 пип (0.01)';
  }
  if ((i.pointSize - 0.0001).abs() < 1e-12) return '1 п. = 1 пип (0.0001)';
  if (i.symbol.toUpperCase().startsWith('XAU')) {
    return '1 п. = $v (как MT5)';
  }
  return '1 п. = $v';
}

enum CalcField { balance, risk, entry, stop, rate, general }

class CalculatorController extends ChangeNotifier {
  CalculatorController(this._instruments, this._prefs) {
    final s = _prefs?.symbol;
    _symbol = s;
    if (_prefs != null) {
      balance = _prefs.balance;
      risk = _prefs.risk;
      riskMode = _prefs.riskPercent ? RiskMode.percent : RiskMode.amount;
      isBuy = _prefs.isBuy;
    }
    _instruments.addListener(_onInstruments);
    _syncRate();
  }

  final InstrumentsController _instruments;
  final CalcPrefs? _prefs;

  String? _symbol;
  String balance = '';
  String risk = '1';
  RiskMode riskMode = RiskMode.percent;
  bool isBuy = true;
  String entry = '';
  StopMode stopMode = StopMode.price;
  String sl = '';
  String points = '';
  String rate = '';
  bool rateManual = false;
  String tp2 = '';

  /// Курс подставлен из памяти (не вводился в этой сессии).
  bool rateFromMemory = false;

  @override
  void dispose() {
    _instruments.removeListener(_onInstruments);
    super.dispose();
  }

  void _onInstruments() {
    _syncRate();
    notifyListeners();
  }

  Instrument? get instrument {
    final v = _instruments.visible;
    if (v.isEmpty) return null;
    for (final i in v) {
      if (i.symbol == _symbol) return i;
    }
    return v.first;
  }

  bool get needsRate =>
      (instrument?.rateMode ?? RateMode.none) != RateMode.none;

  /// Для USDxxx курс = цена входа, пока пользователь не правил вручную.
  bool get rateFromEntry =>
      instrument?.rateMode == RateMode.divide && !rateManual;

  void _syncRate() {
    final i = instrument;
    if (i == null || i.rateMode == RateMode.none) {
      rate = '';
      rateFromMemory = false;
      return;
    }
    if (rateManual) return;
    if (i.rateMode == RateMode.divide) {
      rate = entry;
      rateFromMemory = false;
    } else if (rate.isEmpty && i.lastRate != null) {
      rate = i.lastRate.toString();
      rateFromMemory = true;
    }
  }

  void setInstrument(Instrument i) {
    _symbol = i.symbol;
    _prefs?.saveSymbol(i.symbol);
    rateManual = false;
    rateFromMemory = false;
    rate = '';
    _syncRate();
    notifyListeners();
  }

  void setBalance(String v) {
    balance = v;
    _prefs?.saveBalance(v);
    notifyListeners();
  }

  void setRisk(String v) {
    risk = v;
    _prefs?.saveRisk(v);
    notifyListeners();
  }

  void setRiskMode(RiskMode m) {
    riskMode = m;
    _prefs?.saveRiskPercent(m == RiskMode.percent);
    notifyListeners();
  }

  void setBuy(bool v) {
    isBuy = v;
    _prefs?.saveIsBuy(v);
    notifyListeners();
  }

  void setEntry(String v) {
    entry = v;
    _syncRate();
    notifyListeners();
  }

  void setStopMode(StopMode m) {
    stopMode = m;
    notifyListeners();
  }

  void setSl(String v) {
    sl = v;
    notifyListeners();
  }

  void setPoints(String v) {
    points = v;
    notifyListeners();
  }

  void setRate(String v) {
    rate = v;
    rateFromMemory = false;
    final i = instrument;
    if (i != null && i.rateMode == RateMode.divide && v.trim().isEmpty) {
      // Очистили курс USDJPY — снова берём из цены входа.
      rateManual = false;
      _syncRate();
    } else {
      rateManual = true;
    }
    notifyListeners();
  }

  /// Сохраняет курс в БД (при потере фокуса и перед «В дневник»).
  Future<void> commitRate() async {
    final i = instrument;
    final r = parseNum(rate);
    if (i != null &&
        i.rateMode == RateMode.multiply &&
        rateManual &&
        r != null &&
        r > 0 &&
        r != i.lastRate) {
      await _instruments.saveRate(i, r);
    }
  }

  /// Цена TP2 или null, если не введена/некорректна.
  double? get tp2Value {
    final v = parseNum(tp2);
    return (v != null && v > 0) ? v : null;
  }

  /// RR до TP2 относительно стопа, null — TP2 нет или он не с той стороны.
  double? get tp2Rr {
    final r = result;
    final t = tp2Value;
    final e = parseNum(entry);
    if (r == null || r.hasError || t == null || e == null) return null;
    if (isBuy ? t <= e : t >= e) return null;
    return (t - e).abs() / r.stopPrice;
  }

  /// Параметры для копирования в MT5; null, если корректного результата нет.
  ({String text, String summary})? get orderCopy {
    final i = instrument;
    final r = result;
    final e = parseNum(entry);
    if (i == null || r == null || r.hasError || r.lot <= 0 || e == null) {
      return null;
    }
    final lot = r.lot.toStringAsFixed(decimalsOf(i.lotStep));
    final d = i.priceDigits;
    return (
      text: orderText(
        symbol: i.symbol,
        isBuy: isBuy,
        lot: lot,
        entry: e,
        sl: r.slPrice,
        tp1: r.tp1,
        tp2: tp2Rr == null ? null : tp2Value,
        digits: d,
      ),
      summary: orderSummary(lot: lot, sl: r.slPrice, tp1: r.tp1, digits: d),
    );
  }

  void setTp2(String v) {
    tp2 = v;
    notifyListeners();
  }

  bool get hasInputs {
    final e = parseNum(entry);
    final stop = stopMode == StopMode.price ? parseNum(sl) : parseNum(points);
    return e != null && stop != null;
  }

  LotResult? get result {
    final i = instrument;
    if (i == null || !hasInputs) return null;
    return calculateLot(
      LotInput(
        instrument: i,
        isBuy: isBuy,
        entry: parseNum(entry)!,
        balance: parseNum(balance) ?? 0,
        riskMode: riskMode,
        riskValue: parseNum(risk) ?? 0,
        stopMode: stopMode,
        slPrice: parseNum(sl),
        stopPoints: parseNum(points),
        rate: needsRate ? parseNum(rate) : null,
        tp2: tp2Value,
      ),
    );
  }

  /// К какому полю относится ошибка расчёта.
  static CalcField fieldOfError(String e) {
    if (e.startsWith('Баланс')) return CalcField.balance;
    if (e.startsWith('Риск')) return CalcField.risk;
    if (e.startsWith('Укажи цену')) return CalcField.entry;
    if (e.startsWith('Курс')) return CalcField.rate;
    if (e.startsWith('SL') ||
        e.startsWith('Укажи SL') ||
        e.startsWith('Стоп')) {
      return CalcField.stop;
    }
    return CalcField.general;
  }
}
