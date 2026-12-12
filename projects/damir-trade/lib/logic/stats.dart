import 'sessions.dart';
import 'trade.dart';

class StatsSummary {
  const StatsSummary({
    required this.total,
    required this.wins,
    required this.losses,
    required this.breakevens,
    required this.winrate,
    required this.avgRr,
    required this.planPct,
  });

  final int total;
  final int wins;
  final int losses;

  /// БУ и «частично» с rr = 0 — вне винрейта.
  final int breakevens;

  /// Доля 0..1; null, если нет плюсовых и минусовых сделок.
  final double? winrate;
  final double? avgRr;

  /// Доля сделок по плану 0..1; null при пустом списке.
  final double? planPct;
}

enum Outcome { win, loss, neutral }

Outcome outcomeOf(Trade t) {
  switch (t.result) {
    case TradeResult.tp1:
    case TradeResult.tp2:
      return Outcome.win;
    case TradeResult.sl:
      return Outcome.loss;
    case TradeResult.be:
      return Outcome.neutral;
    case TradeResult.partial:
      if (t.rr > 0) return Outcome.win;
      if (t.rr < 0) return Outcome.loss;
      return Outcome.neutral;
  }
}

StatsSummary computeStats(List<Trade> trades) {
  var w = 0, l = 0, n = 0, plan = 0;
  var rrSum = 0.0;
  for (final t in trades) {
    switch (outcomeOf(t)) {
      case Outcome.win:
        w++;
      case Outcome.loss:
        l++;
      case Outcome.neutral:
        n++;
    }
    rrSum += t.rr;
    if (t.planFollowed) plan++;
  }
  final total = trades.length;
  return StatsSummary(
    total: total,
    wins: w,
    losses: l,
    breakevens: n,
    winrate: (w + l) == 0 ? null : w / (w + l),
    avgRr: total == 0 ? null : rrSum / total,
    planPct: total == 0 ? null : plan / total,
  );
}

String _two(int v) => v.toString().padLeft(2, '0');

/// Понедельник недели (ISO) по дате UTC+5, ключ «гггг-мм-дд».
String weekKey(DateTime t) {
  final l = toLocalUtc5(t);
  final d = DateTime.utc(
    l.year,
    l.month,
    l.day,
  ).subtract(Duration(days: l.weekday - 1));
  return '${d.year}-${_two(d.month)}-${_two(d.day)}';
}

/// Месяц по дате UTC+5, ключ «гггг-мм».
String monthKey(DateTime t) {
  final l = toLocalUtc5(t);
  return '${l.year}-${_two(l.month)}';
}

Map<String, StatsSummary> groupStats(
  List<Trade> trades,
  String Function(Trade) key,
) {
  final groups = <String, List<Trade>>{};
  for (final t in trades) {
    groups.putIfAbsent(key(t), () => []).add(t);
  }
  return {for (final e in groups.entries) e.key: computeStats(e.value)};
}

Map<String, StatsSummary> statsByWeek(List<Trade> t) =>
    groupStats(t, (x) => weekKey(x.openedAt));
Map<String, StatsSummary> statsByMonth(List<Trade> t) =>
    groupStats(t, (x) => monthKey(x.openedAt));
Map<String, StatsSummary> statsBySymbol(List<Trade> t) =>
    groupStats(t, (x) => x.symbol);
Map<String, StatsSummary> statsByZone(List<Trade> t) =>
    groupStats(t, (x) => x.zone.label);
Map<String, StatsSummary> statsBySession(List<Trade> t) =>
    groupStats(t, (x) => x.session.label);

/// Накопленный RR по порядку времени входа.
List<double> cumulativeRr(List<Trade> trades) {
  final sorted = [...trades]..sort((a, b) => a.openedAt.compareTo(b.openedAt));
  var s = 0.0;
  return [for (final t in sorted) s += t.rr];
}
