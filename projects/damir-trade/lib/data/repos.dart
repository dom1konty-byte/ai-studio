import 'package:sqflite/sqflite.dart';

import '../logic/checklist.dart';
import '../logic/instrument.dart';
import '../logic/sessions.dart';
import '../logic/trade.dart';
import 'seed.dart';

class InstrumentRepo {
  InstrumentRepo(this.db);
  final Database db;

  Future<List<Instrument>> all() async {
    final rows = await db.query('instruments', orderBy: 'sort_order, id');
    return rows.map(Instrument.fromMap).toList();
  }

  /// Возвращает id новой записи. Бросает [DatabaseException] при дубле символа.
  Future<int> add(Instrument i) async {
    final rows = await db.rawQuery(
      'SELECT COALESCE(MAX(sort_order), -1) + 1 AS n FROM instruments',
    );
    final next = (rows.first['n'] as num).toInt();
    return db.insert(
      'instruments',
      i.copyWith(sortOrder: next).toMap()..remove('id'),
    );
  }

  Future<void> update(Instrument i) async {
    await db.update(
      'instruments',
      i.toMap(),
      where: 'id = ?',
      whereArgs: [i.id],
    );
  }

  Future<void> setArchived(int id, bool archived) async {
    await db.update(
      'instruments',
      {'archived': archived ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> setLastRate(int id, double? rate) async {
    await db.update(
      'instruments',
      {'last_rate': rate},
      where: 'id = ?',
      whereArgs: [id],
    );
  }
}

class ChecklistRepo {
  ChecklistRepo(this.db);
  final Database db;

  Future<List<ChecklistItem>> all() async {
    final rows = await db.query('checklist_items', orderBy: 'sort_order, id');
    return rows.map(ChecklistItem.fromMap).toList();
  }

  /// Синхронизация списка в заданном порядке: пункты с id обновляются на месте
  /// (id не меняются), без id — добавляются, отсутствующие — удаляются.
  Future<List<ChecklistItem>> replaceAll(List<ChecklistItem> items) async {
    await db.transaction((txn) async {
      final keep = items.where((e) => e.id != null).map((e) => e.id!).toList();
      if (keep.isEmpty) {
        await txn.delete('checklist_items');
      } else {
        await txn.delete(
          'checklist_items',
          where: 'id NOT IN (${List.filled(keep.length, '?').join(',')})',
          whereArgs: keep,
        );
      }
      for (var k = 0; k < items.length; k++) {
        final m = items[k].copyWith(sortOrder: k).toMap();
        if (items[k].id == null) {
          await txn.insert('checklist_items', m);
        } else {
          await txn.update(
            'checklist_items',
            m,
            where: 'id = ?',
            whereArgs: [items[k].id],
          );
        }
      }
    });
    return all();
  }

  Future<List<ChecklistItem>> resetDefault() async {
    await db.transaction((txn) async {
      await txn.delete('checklist_items');
      for (var k = 0; k < defaultChecklist.length; k++) {
        final m = defaultChecklist[k].copyWith(sortOrder: k).toMap()
          ..remove('id');
        await txn.insert('checklist_items', m);
      }
    });
    return all();
  }
}

class TradeRepo {
  TradeRepo(this.db);
  final Database db;

  Future<List<Trade>> all() async {
    final rows = await db.query('trades', orderBy: 'opened_at DESC, id DESC');
    return rows.map(Trade.fromMap).toList();
  }

  Future<int> count() async =>
      Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM trades')) ??
      0;

  Future<Trade?> byId(int id) async {
    final rows = await db.query('trades', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Trade.fromMap(rows.first);
  }

  /// Новая сделка (или восстановление с прежним id).
  Future<int> insert(Trade t) {
    final now = DateTime.now().toUtc();
    final m = t.copyWith(createdAt: t.createdAt ?? now, updatedAt: now).toMap();
    return db.insert('trades', m);
  }

  Future<void> update(Trade t) async {
    final m = t.copyWith(updatedAt: DateTime.now().toUtc()).toMap();
    await db.update('trades', m, where: 'id = ?', whereArgs: [t.id]);
  }

  Future<void> delete(int id) async {
    await db.delete('trades', where: 'id = ?', whereArgs: [id]);
  }
}

class SettingsRepo {
  SettingsRepo(this.db);
  final Database db;

  Future<String?> get(String key) async {
    final rows = await db.query('settings', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  Future<void> set(String key, String value) async {
    await db.insert('settings', {
      'key': key,
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<SessionBounds> loadBounds() async {
    final rows = await db.query('settings');
    final m = {...defaultSessionSettings};
    for (final r in rows) {
      m[r['key'] as String] = r['value'] as String;
    }
    int mins(String k) =>
        parseHm(m[k]!) ?? parseHm(defaultSessionSettings[k]!)!;
    return SessionBounds(
      asiaStart: mins('asia_start'),
      asiaEnd: mins('asia_end'),
      londonStart: mins('london_start'),
      londonEnd: mins('london_end'),
      nyStart: mins('ny_start'),
      nyEnd: mins('ny_end'),
    );
  }

  Future<void> saveBounds(SessionBounds b) async {
    await set('asia_start', formatHm(b.asiaStart));
    await set('asia_end', formatHm(b.asiaEnd));
    await set('london_start', formatHm(b.londonStart));
    await set('london_end', formatHm(b.londonEnd));
    await set('ny_start', formatHm(b.nyStart));
    await set('ny_end', formatHm(b.nyEnd));
  }
}

/// «05:30» -> 330; неверная строка -> null.
int? parseHm(String s) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(s.trim());
  if (m == null) return null;
  final h = int.parse(m.group(1)!), mi = int.parse(m.group(2)!);
  if (h > 23 || mi > 59) return null;
  return h * 60 + mi;
}

String formatHm(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';
