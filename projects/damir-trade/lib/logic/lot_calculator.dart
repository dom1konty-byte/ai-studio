import 'dart:math' as math;

import 'instrument.dart';

enum RiskMode { percent, amount }

enum StopMode { price, points }

class LotInput {
  const LotInput({
    required this.instrument,
    required this.isBuy,
    required this.entry,
    this.balance = 0,
    this.riskMode = RiskMode.percent,
    this.riskValue = 0,
    this.stopMode = StopMode.price,
    this.slPrice,
    this.stopPoints,
    this.rate,
  });

  final Instrument instrument;
  final bool isBuy;
  final double entry;
  final double balance;
  final RiskMode riskMode;

  /// Процент или сумма в $, в зависимости от [riskMode].
  final double riskValue;
  final StopMode stopMode;
  final double? slPrice;
  final double? stopPoints;

  /// Курс к USD (для [RateMode.multiply] / [RateMode.divide]).
  final double? rate;
}

class LotResult {
  const LotResult.error(this.error)
    : lot = 0,
      actualRiskUsd = 0,
      riskUsd = 0,
      stopPrice = 0,
      stopPoints = 0,
      slPrice = 0,
      tp1 = 0,
      lossPerLotUsd = 0,
      pointValueUsd = 0,
      warning = null,
      riskWarning = null;

  const LotResult({
    required this.lot,
    required this.actualRiskUsd,
    required this.riskUsd,
    required this.stopPrice,
    required this.stopPoints,
    required this.slPrice,
    required this.tp1,
    required this.lossPerLotUsd,
    required this.pointValueUsd,
    this.warning,
    this.riskWarning,
  }) : error = null;

  final String? error;
  final String? warning;

  /// Предупреждение о слишком большом риске (> 5% баланса).
  final String? riskWarning;
  final double lot;
  final double actualRiskUsd;
  final double riskUsd;
  final double stopPrice;
  final double stopPoints;
  final double slPrice;
  final double tp1;

  /// Убыток в USD на 1 лот при данном стопе.
  final double lossPerLotUsd;

  /// Стоимость 1 пункта на 1 лот в USD (для сверки с брокером).
  final double pointValueUsd;

  bool get hasError => error != null;
}

double roundTo(double v, int digits) {
  final f = math.pow(10, digits).toDouble();
  return (v * f).round() / f;
}

/// Число знаков после запятой у шага (0.01 -> 2, 0.1 -> 1, 1 -> 0).
int decimalsOf(double step) {
  var d = 0;
  var s = step;
  while (d < 8 && (s - s.roundToDouble()).abs() > 1e-9) {
    s *= 10;
    d++;
  }
  return d;
}

/// Доля баланса, выше которой показываем предупреждение.
const double maxSafeRiskFraction = 0.05;

String _fmt(double v, [int d = 2]) => v.toStringAsFixed(d);

LotResult calculateLot(LotInput i) {
  final ins = i.instrument;

  // Риск в USD.
  final double riskUsd;
  if (i.riskMode == RiskMode.percent) {
    if (i.balance <= 0) {
      return const LotResult.error('Баланс должен быть больше 0');
    }
    riskUsd = i.balance * i.riskValue / 100;
  } else {
    riskUsd = i.riskValue;
  }
  if (!(riskUsd > 0)) return const LotResult.error('Риск должен быть больше 0');
  if (i.balance > 0 && riskUsd >= i.balance) {
    return const LotResult.error('Риск должен быть меньше баланса');
  }
  String? riskWarning;
  if (i.balance > 0 && riskUsd > i.balance * maxSafeRiskFraction) {
    riskWarning = 'Риск больше 5% — точно?';
  }
  if (!(i.entry > 0)) return const LotResult.error('Укажи цену входа');
  if (!(ins.contractSize > 0) || !(ins.pointSize > 0) || !(ins.lotStep > 0)) {
    return const LotResult.error('Неверные параметры инструмента');
  }

  // Стоп.
  final double stopPrice;
  final double slPrice;
  if (i.stopMode == StopMode.price) {
    final sl = i.slPrice;
    if (sl == null || sl <= 0) return const LotResult.error('Укажи SL');
    if (i.isBuy && sl >= i.entry) {
      return const LotResult.error('SL должен быть ниже входа');
    }
    if (!i.isBuy && sl <= i.entry) {
      return const LotResult.error('SL должен быть выше входа');
    }
    stopPrice = roundTo((i.entry - sl).abs(), 10);
    slPrice = sl;
  } else {
    final pts = i.stopPoints;
    if (pts == null || !(pts > 0)) {
      return const LotResult.error('Стоп должен быть больше 0');
    }
    stopPrice = roundTo(pts * ins.pointSize, 10);
    slPrice = roundTo(
      i.isBuy ? i.entry - stopPrice : i.entry + stopPrice,
      ins.priceDigits,
    );
  }
  if (!(stopPrice > 0)) {
    return const LotResult.error('Стоп должен быть больше 0');
  }

  // Перевод в USD.
  final double toUsd;
  switch (ins.rateMode) {
    case RateMode.none:
      toUsd = 1;
    case RateMode.multiply:
    case RateMode.divide:
      final r = i.rate;
      if (r == null || !(r > 0)) {
        return const LotResult.error('Курс должен быть больше 0');
      }
      toUsd = ins.rateMode == RateMode.multiply ? r : 1 / r;
  }

  final pointValueUsd = ins.pointSize * ins.contractSize * toUsd;
  final lossPerLotUsd = stopPrice * ins.contractSize * toUsd;
  final stopPoints = stopPrice / ins.pointSize;

  final steps = (riskUsd / lossPerLotUsd / ins.lotStep + 1e-9).floor();
  final lot = roundTo(steps * ins.lotStep, decimalsOf(ins.lotStep));

  final tp1 = roundTo(
    i.isBuy ? i.entry + 5 * stopPrice : i.entry - 5 * stopPrice,
    ins.priceDigits,
  );

  String? warning;
  var finalLot = lot;
  var actual = lot * lossPerLotUsd;
  if (lot < ins.minLot - 1e-12) {
    finalLot = 0;
    actual = 0;
    final atMin = ins.minLot * lossPerLotUsd;
    final pct = i.balance > 0 ? ' (${_fmt(atMin / i.balance * 100, 1)}%)' : '';
    warning =
        'Лот меньше минимального ${ins.minLot}. '
        'При ${ins.minLot} риск = ${_fmt(atMin)}\$$pct';
  }

  return LotResult(
    lot: finalLot,
    actualRiskUsd: roundTo(actual, 2),
    riskUsd: riskUsd,
    stopPrice: stopPrice,
    stopPoints: roundTo(stopPoints, 6),
    slPrice: slPrice,
    tp1: tp1,
    lossPerLotUsd: roundTo(lossPerLotUsd, 6),
    pointValueUsd: roundTo(pointValueUsd, 6),
    warning: warning,
    riskWarning: riskWarning,
  );
}
