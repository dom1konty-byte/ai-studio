/// Как перевести валюту котировки в USD.
enum RateMode {
  /// Котировка уже в USD.
  none,

  /// Курс вида XXXUSD (EURUSD): сумма × курс.
  multiply,

  /// Курс вида USDXXX (USDJPY): сумма ÷ курс.
  divide;

  static RateMode parse(String? s) => RateMode.values.firstWhere(
    (e) => e.name == s,
    orElse: () => RateMode.none,
  );
}

/// Торговый инструмент.
class Instrument {
  const Instrument({
    this.id,
    required this.symbol,
    required this.contractSize,
    required this.pointSize,
    this.quoteCurrency = 'USD',
    this.rateMode = RateMode.none,
    this.lastRate,
    this.minLot = 0.01,
    this.lotStep = 0.01,
    this.priceDigits = 2,
    this.isPreset = false,
    this.sortOrder = 0,
    this.archived = false,
  });

  final int? id;
  final String symbol;

  /// Единиц базового актива в 1 лоте.
  final double contractSize;

  /// Сколько цены в 1 «пункте» интерфейса.
  final double pointSize;
  final String quoteCurrency;
  final RateMode rateMode;
  final double? lastRate;
  final double minLot;
  final double lotStep;
  final int priceDigits;
  final bool isPreset;
  final int sortOrder;
  final bool archived;

  Instrument copyWith({
    int? id,
    String? symbol,
    double? contractSize,
    double? pointSize,
    String? quoteCurrency,
    RateMode? rateMode,
    double? lastRate,
    double? minLot,
    double? lotStep,
    int? priceDigits,
    bool? isPreset,
    int? sortOrder,
    bool? archived,
  }) => Instrument(
    id: id ?? this.id,
    symbol: symbol ?? this.symbol,
    contractSize: contractSize ?? this.contractSize,
    pointSize: pointSize ?? this.pointSize,
    quoteCurrency: quoteCurrency ?? this.quoteCurrency,
    rateMode: rateMode ?? this.rateMode,
    lastRate: lastRate ?? this.lastRate,
    minLot: minLot ?? this.minLot,
    lotStep: lotStep ?? this.lotStep,
    priceDigits: priceDigits ?? this.priceDigits,
    isPreset: isPreset ?? this.isPreset,
    sortOrder: sortOrder ?? this.sortOrder,
    archived: archived ?? this.archived,
  );

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'symbol': symbol,
    'contract_size': contractSize,
    'point_size': pointSize,
    'quote_currency': quoteCurrency,
    'rate_mode': rateMode.name,
    'last_rate': lastRate,
    'min_lot': minLot,
    'lot_step': lotStep,
    'price_digits': priceDigits,
    'is_preset': isPreset ? 1 : 0,
    'sort_order': sortOrder,
    'archived': archived ? 1 : 0,
  };

  factory Instrument.fromMap(Map<String, Object?> m) => Instrument(
    id: m['id'] as int?,
    symbol: m['symbol'] as String,
    contractSize: (m['contract_size'] as num).toDouble(),
    pointSize: (m['point_size'] as num).toDouble(),
    quoteCurrency: (m['quote_currency'] as String?) ?? 'USD',
    rateMode: RateMode.parse(m['rate_mode'] as String?),
    lastRate: (m['last_rate'] as num?)?.toDouble(),
    minLot: (m['min_lot'] as num?)?.toDouble() ?? 0.01,
    lotStep: (m['lot_step'] as num?)?.toDouble() ?? 0.01,
    priceDigits: (m['price_digits'] as num?)?.toInt() ?? 2,
    isPreset: (m['is_preset'] as num?) == 1,
    sortOrder: (m['sort_order'] as num?)?.toInt() ?? 0,
    archived: (m['archived'] as num?) == 1,
  );
}

/// Ошибка пары «минимальный лот / шаг лота» или null.
String? minLotError(double? minLot, double? lotStep) {
  if (minLot == null || lotStep == null) return null;
  if (minLot < lotStep - 1e-12) return 'Не меньше шага лота';
  return null;
}

/// Пресеты. Для индексов параметры зависят от брокера: сверять с MT5.
const List<Instrument> instrumentPresets = [
  Instrument(
    symbol: 'XAUUSD',
    contractSize: 100,
    pointSize: 0.01,
    priceDigits: 2,
    isPreset: true,
    sortOrder: 0,
  ),
  Instrument(
    symbol: 'NAS100',
    contractSize: 1,
    pointSize: 1.0,
    priceDigits: 2,
    isPreset: true,
    sortOrder: 1,
  ),
  Instrument(
    symbol: 'GER40',
    contractSize: 1,
    pointSize: 1.0,
    quoteCurrency: 'EUR',
    rateMode: RateMode.multiply,
    priceDigits: 2,
    isPreset: true,
    sortOrder: 2,
  ),
  Instrument(
    symbol: 'EURUSD',
    contractSize: 100000,
    pointSize: 0.0001,
    priceDigits: 5,
    isPreset: true,
    sortOrder: 3,
  ),
  Instrument(
    symbol: 'GBPUSD',
    contractSize: 100000,
    pointSize: 0.0001,
    priceDigits: 5,
    isPreset: true,
    sortOrder: 4,
  ),
  Instrument(
    symbol: 'USDJPY',
    contractSize: 100000,
    pointSize: 0.01,
    quoteCurrency: 'JPY',
    rateMode: RateMode.divide,
    priceDigits: 3,
    isPreset: true,
    sortOrder: 5,
  ),
];
