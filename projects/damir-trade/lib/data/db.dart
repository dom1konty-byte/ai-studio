import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../logic/instrument.dart';
import 'seed.dart';

const int dbVersion = 1;
const String dbFileName = 'damir_trade.db';

/// Открывает БД. [path] == null -> стандартная папка баз данных.
Future<Database> openAppDatabase({
  String? path,
  DatabaseFactory? factory,
  bool singleInstance = true,
}) async {
  final f = factory ?? databaseFactory;
  final full = path ?? p.join(await f.getDatabasesPath(), dbFileName);
  return f.openDatabase(
    full,
    options: OpenDatabaseOptions(
      version: dbVersion,
      singleInstance: singleInstance,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, v) => migrate(db, 0, v),
      onUpgrade: (db, o, n) => migrate(db, o, n),
    ),
  );
}

/// Миграции по шагам. Старые шаги не менять: новый шаг = новый `if`.
Future<void> migrate(Database db, int oldVersion, int newVersion) async {
  if (oldVersion < 1) {
    await _v1(db);
  }
  // if (oldVersion < 2) { ... }
}

Future<void> _v1(Database db) async {
  await db.execute('''
CREATE TABLE instruments(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  symbol TEXT NOT NULL UNIQUE,
  contract_size REAL NOT NULL,
  point_size REAL NOT NULL,
  quote_currency TEXT NOT NULL DEFAULT 'USD',
  rate_mode TEXT NOT NULL DEFAULT 'none',
  last_rate REAL,
  min_lot REAL NOT NULL DEFAULT 0.01,
  lot_step REAL NOT NULL DEFAULT 0.01,
  price_digits INTEGER NOT NULL DEFAULT 2,
  is_preset INTEGER NOT NULL DEFAULT 0,
  sort_order INTEGER NOT NULL DEFAULT 0,
  archived INTEGER NOT NULL DEFAULT 0
)''');
  await db.execute('''
CREATE TABLE checklist_items(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  text TEXT NOT NULL,
  grp TEXT NOT NULL DEFAULT '',
  sort_order INTEGER NOT NULL DEFAULT 0,
  enabled INTEGER NOT NULL DEFAULT 1
)''');
  await db.execute('''
CREATE TABLE trades(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  opened_at TEXT NOT NULL,
  instrument_id INTEGER,
  symbol TEXT NOT NULL,
  direction TEXT NOT NULL,
  zone TEXT NOT NULL,
  choch INTEGER NOT NULL DEFAULT 0,
  rr REAL NOT NULL,
  result TEXT NOT NULL,
  plan_followed INTEGER NOT NULL DEFAULT 1,
  violations TEXT NOT NULL DEFAULT '',
  session TEXT NOT NULL DEFAULT 'outside',
  session_manual INTEGER NOT NULL DEFAULT 0,
  lot REAL,
  risk_usd REAL,
  screenshot TEXT,
  note TEXT NOT NULL DEFAULT '',
  created_at TEXT,
  updated_at TEXT
)''');
  await db.execute('CREATE INDEX idx_trades_opened_at ON trades(opened_at)');
  await db.execute('''
CREATE TABLE settings(
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL
)''');

  final batch = db.batch();
  for (final i in instrumentPresets) {
    batch.insert('instruments', i.toMap());
  }
  for (var k = 0; k < defaultChecklist.length; k++) {
    batch.insert(
      'checklist_items',
      defaultChecklist[k].copyWith(sortOrder: k).toMap(),
    );
  }
  defaultSessionSettings.forEach((key, value) {
    batch.insert('settings', {'key': key, 'value': value});
  });
  await batch.commit(noResult: true);
}
