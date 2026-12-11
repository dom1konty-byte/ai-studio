import 'package:shared_preferences/shared_preferences.dart';

/// Последние значения калькулятора.
class CalcPrefs {
  CalcPrefs(this._p);
  final SharedPreferences _p;

  static Future<CalcPrefs> open() async =>
      CalcPrefs(await SharedPreferences.getInstance());

  String? get symbol => _p.getString('calc_symbol');
  String get balance => _p.getString('calc_balance') ?? '';
  String get risk => _p.getString('calc_risk') ?? '1';
  bool get riskPercent => _p.getBool('calc_risk_percent') ?? true;
  bool get isBuy => _p.getBool('calc_is_buy') ?? true;

  void saveSymbol(String v) => _p.setString('calc_symbol', v);
  void saveBalance(String v) => _p.setString('calc_balance', v);
  void saveRisk(String v) => _p.setString('calc_risk', v);
  void saveRiskPercent(bool v) => _p.setBool('calc_risk_percent', v);
  void saveIsBuy(bool v) => _p.setBool('calc_is_buy', v);
}
