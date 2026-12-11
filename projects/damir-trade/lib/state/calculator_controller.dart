import 'package:flutter/foundation.dart';

import '../data/prefs.dart';
import '../logic/instrument.dart';
import '../logic/lot_calculator.dart';
import 'instruments_controller.dart';

/// Число из поля: пробелы убираем, запятая = точка. Пусто/мусор -> null.
double? parseNum(String s) {
  final t = s.replaceAll(RegExp(r'\s'), '').replaceAll(',', '.');
  if (t.isEmpty) return null;
  return double.tryParse(t);
}

String fmtNum(double v, int digits) => v.toStringAsFixed(digits);

/// Подпись «1 п. = 0.0001».
String pointLabel(Instrument i) =>
    '1 п. = ${fmtNum(i.pointSize, decimalsOf(i.pointSize))}';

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
      return;
    }
    if (rateManual) return;
    if (i.rateMode == RateMode.divide) {
      rate = entry;
    } else if (rate.isEmpty && i.lastRate != null) {
      rate = i.lastRate.toString();
    }
  }

  void setInstrument(Instrument i) {
    _symbol = i.symbol;
    _prefs?.saveSymbol(i.symbol);
    rateManual = false;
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
    rateManual = true;
    final i = instrument;
    final r = parseNum(v);
    if (i != null && i.rateMode == RateMode.multiply && r != null && r > 0) {
      _instruments.saveRate(i, r);
    }
    notifyListeners();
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
