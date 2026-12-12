/// Текст с параметрами ордера для ручного ввода в MT5.
String orderText({
  required String symbol,
  required bool isBuy,
  required String lot,
  required double entry,
  required double sl,
  required double tp1,
  double? tp2,
  required int digits,
}) {
  String p(double v) => v.toStringAsFixed(digits);
  return '$symbol ${isBuy ? 'Buy' : 'Sell'} $lot'
      ' | Вход ${p(entry)} | SL ${p(sl)} | TP1 ${p(tp1)}'
      '${tp2 == null ? '' : ' | TP2 ${p(tp2)}'}';
}

/// Короткое подтверждение для SnackBar.
String orderSummary({
  required String lot,
  required double sl,
  required double tp1,
  required int digits,
}) =>
    'Скопировано: лот $lot, SL ${sl.toStringAsFixed(digits)}, '
    'TP1 ${tp1.toStringAsFixed(digits)}';
