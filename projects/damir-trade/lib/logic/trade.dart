import 'sessions.dart';

enum Direction {
  buy('Buy'),
  sell('Sell');

  const Direction(this.label);
  final String label;
  static Direction parse(String? s) => Direction.values.firstWhere(
    (e) => e.name == s,
    orElse: () => Direction.buy,
  );
}

enum Zone {
  ob('OB'),
  fvg('FVG'),
  bb('BB'),
  ifvg('IFVG'),
  imb('IMB');

  const Zone(this.label);
  final String label;
  static Zone parse(String? s) =>
      Zone.values.firstWhere((e) => e.name == s, orElse: () => Zone.ob);
}

enum TradeResult {
  tp1('TP1'),
  tp2('TP2'),
  be('БУ'),
  sl('SL'),
  partial('Частично');

  const TradeResult(this.label);
  final String label;
  static TradeResult parse(String? s) => TradeResult.values.firstWhere(
    (e) => e.name == s,
    orElse: () => TradeResult.sl,
  );
}

/// RR по умолчанию для результата (если поле пустое).
double? defaultRrFor(TradeResult r) => switch (r) {
  TradeResult.sl => -1,
  TradeResult.tp1 => 5,
  TradeResult.be => 0,
  _ => null,
};

/// Ошибка согласованности результата и RR или null.
/// TP1/TP2 требуют RR > 0, SL — RR < 0, БУ — RR = 0, «частично» — любой.
String? rrResultError(TradeResult? r, double? rr) {
  if (r == null || rr == null) return null;
  switch (r) {
    case TradeResult.tp1:
    case TradeResult.tp2:
      return rr > 0 ? null : 'Для ${r.label} RR должен быть больше 0';
    case TradeResult.sl:
      return rr < 0 ? null : 'Для SL RR должен быть меньше 0';
    case TradeResult.be:
      return rr == 0 ? null : 'Для БУ RR должен быть 0';
    case TradeResult.partial:
      return null;
  }
}

class Trade {
  const Trade({
    this.id,
    required this.openedAt,
    this.instrumentId,
    required this.symbol,
    required this.direction,
    required this.zone,
    this.choch = false,
    required this.rr,
    required this.result,
    this.planFollowed = true,
    this.violations = const [],
    this.session = Session.outside,
    this.sessionManual = false,
    this.lot,
    this.riskUsd,
    this.screenshot,
    this.note = '',
    this.createdAt,
    this.updatedAt,
  });

  final int? id;

  /// Время входа (UTC).
  final DateTime openedAt;
  final int? instrumentId;
  final String symbol;
  final Direction direction;
  final Zone zone;
  final bool choch;
  final double rr;
  final TradeResult result;
  final bool planFollowed;

  /// Коды нарушений.
  final List<String> violations;
  final Session session;
  final bool sessionManual;
  final double? lot;
  final double? riskUsd;

  /// Только имя файла.
  final String? screenshot;
  final String note;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  Trade copyWith({
    int? id,
    DateTime? openedAt,
    int? instrumentId,
    String? symbol,
    Direction? direction,
    Zone? zone,
    bool? choch,
    double? rr,
    TradeResult? result,
    bool? planFollowed,
    List<String>? violations,
    Session? session,
    bool? sessionManual,
    double? lot,
    double? riskUsd,
    String? screenshot,
    String? note,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => Trade(
    id: id ?? this.id,
    openedAt: openedAt ?? this.openedAt,
    instrumentId: instrumentId ?? this.instrumentId,
    symbol: symbol ?? this.symbol,
    direction: direction ?? this.direction,
    zone: zone ?? this.zone,
    choch: choch ?? this.choch,
    rr: rr ?? this.rr,
    result: result ?? this.result,
    planFollowed: planFollowed ?? this.planFollowed,
    violations: violations ?? this.violations,
    session: session ?? this.session,
    sessionManual: sessionManual ?? this.sessionManual,
    lot: lot ?? this.lot,
    riskUsd: riskUsd ?? this.riskUsd,
    screenshot: screenshot ?? this.screenshot,
    note: note ?? this.note,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'opened_at': openedAt.toUtc().toIso8601String(),
    'instrument_id': instrumentId,
    'symbol': symbol,
    'direction': direction.name,
    'zone': zone.name,
    'choch': choch ? 1 : 0,
    'rr': rr,
    'result': result.name,
    'plan_followed': planFollowed ? 1 : 0,
    'violations': violations.join(','),
    'session': session.name,
    'session_manual': sessionManual ? 1 : 0,
    'lot': lot,
    'risk_usd': riskUsd,
    'screenshot': screenshot,
    'note': note,
    'created_at': createdAt?.toUtc().toIso8601String(),
    'updated_at': updatedAt?.toUtc().toIso8601String(),
  };

  factory Trade.fromMap(Map<String, Object?> m) {
    DateTime? dt(Object? v) =>
        v == null ? null : DateTime.parse(v as String).toUtc();
    final v = (m['violations'] as String?) ?? '';
    return Trade(
      id: m['id'] as int?,
      openedAt: DateTime.parse(m['opened_at'] as String).toUtc(),
      instrumentId: m['instrument_id'] as int?,
      symbol: m['symbol'] as String,
      direction: Direction.parse(m['direction'] as String?),
      zone: Zone.parse(m['zone'] as String?),
      choch: (m['choch'] as num?) == 1,
      rr: (m['rr'] as num).toDouble(),
      result: TradeResult.parse(m['result'] as String?),
      planFollowed: (m['plan_followed'] as num?) == 1,
      violations: v.isEmpty ? const [] : v.split(','),
      session: Session.parse(m['session'] as String?),
      sessionManual: (m['session_manual'] as num?) == 1,
      lot: (m['lot'] as num?)?.toDouble(),
      riskUsd: (m['risk_usd'] as num?)?.toDouble(),
      screenshot: m['screenshot'] as String?,
      note: (m['note'] as String?) ?? '',
      createdAt: dt(m['created_at']),
      updatedAt: dt(m['updated_at']),
    );
  }
}
