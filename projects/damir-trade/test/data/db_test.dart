import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:damir_trade/data/db.dart';
import 'package:damir_trade/data/repos.dart';
import 'package:damir_trade/data/seed.dart';
import 'package:damir_trade/logic/checklist.dart';
import 'package:damir_trade/logic/instrument.dart';
import 'package:damir_trade/logic/sessions.dart';
import 'package:damir_trade/logic/trade.dart';

import '../helpers.dart';

Future<Database> memDb() => openAppDatabase(
  path: inMemoryDatabasePath,
  factory: databaseFactoryFfi,
  singleInstance: false,
);

void main() {
  setUpAll(initFfi);

  test('первый запуск засевает пресеты, чек-лист и сессии', () async {
    final db = await memDb();
    final ins = await InstrumentRepo(db).all();
    expect(ins.map((e) => e.symbol), [
      'XAUUSD',
      'NAS100',
      'GER40',
      'EURUSD',
      'GBPUSD',
      'USDJPY',
    ]);
    expect(ins.every((e) => e.isPreset && !e.archived), isTrue);

    final cl = await ChecklistRepo(db).all();
    expect(cl.length, 8);
    expect(groupChecklist(cl).keys, [grpStructure, grpEntry, grpPsychology]);
    expect(cl.first.text, 'HTF: BOS / CHoCH определён');

    final b = await SettingsRepo(db).loadBounds();
    expect(b.asiaStart, 300);
    expect(b.nyEnd, 120);
    await db.close();
  });

  test('migrate(0 -> 1) на пустой БД создаёт всё и данные целы при повторном открытии', () async {
    final dir = Directory.systemTemp.createTempSync('dbtest');
    final path = '${dir.path}/t.db';
    var db = await openAppDatabase(path: path, factory: databaseFactoryFfi);
    await TradeRepo(db).insert(
      Trade(
        openedAt: DateTime.utc(2026, 12, 1, 8),
        symbol: 'XAUUSD',
        direction: Direction.buy,
        zone: Zone.ob,
        rr: 5,
        result: TradeResult.tp1,
      ),
    );
    await db.close();

    db = await openAppDatabase(path: path, factory: databaseFactoryFfi);
    expect(
      (await InstrumentRepo(db).all()).length,
      6,
      reason: 'без повторного засева',
    );
    expect((await ChecklistRepo(db).all()).length, 8);
    expect(await TradeRepo(db).count(), 1);
    expect(await db.getVersion(), dbVersion);
    await db.close();
    dir.deleteSync(recursive: true);
  });

  test('сделка: сохранение, чтение, правка, удаление', () async {
    final db = await memDb();
    final repo = TradeRepo(db);
    final t = Trade(
      openedAt: DateTime.utc(2026, 12, 10, 21, 30),
      instrumentId: 1,
      symbol: 'XAUUSD',
      direction: Direction.sell,
      zone: Zone.fvg,
      choch: true,
      rr: -1,
      result: TradeResult.sl,
      planFollowed: false,
      violations: const ['emotions', 'moved_stop'],
      session: Session.newYork,
      sessionManual: true,
      lot: 0.2,
      riskUsd: 100,
      screenshot: '123.jpg',
      note: 'заметка, "кавычки"',
    );
    final id = await repo.insert(t);
    final back = (await repo.byId(id))!;
    expect(back.id, id);
    expect(back.openedAt, DateTime.utc(2026, 12, 10, 21, 30));
    expect(back.symbol, 'XAUUSD');
    expect(back.direction, Direction.sell);
    expect(back.zone, Zone.fvg);
    expect(back.choch, isTrue);
    expect(back.rr, -1);
    expect(back.result, TradeResult.sl);
    expect(back.planFollowed, isFalse);
    expect(back.violations, ['emotions', 'moved_stop']);
    expect(back.session, Session.newYork);
    expect(back.sessionManual, isTrue);
    expect(back.lot, 0.2);
    expect(back.riskUsd, 100);
    expect(back.screenshot, '123.jpg');
    expect(back.note, 'заметка, "кавычки"');
    expect(back.createdAt, isNotNull);

    await repo.update(back.copyWith(rr: 2, result: TradeResult.tp1));
    expect((await repo.byId(id))!.rr, 2);

    // порядок: новые сверху
    await repo.insert(t.copyWith(openedAt: DateTime.utc(2026, 12, 11)));
    final all = await repo.all();
    expect(all.first.openedAt, DateTime.utc(2026, 12, 11));

    await repo.delete(id);
    expect(await repo.count(), 1);
    await db.close();
  });

  test('чек-лист: порядок сохраняется и меняется', () async {
    final db = await memDb();
    final repo = ChecklistRepo(db);
    final cl = await repo.all();
    final reordered = [cl[2], cl[0], ...cl.sublist(3), cl[1]];
    final saved = await repo.replaceAll(reordered);
    expect(saved.map((e) => e.text), reordered.map((e) => e.text));
    expect(saved.map((e) => e.sortOrder), List.generate(8, (i) => i));
    final reset = await repo.resetDefault();
    expect(reset.map((e) => e.text), defaultChecklist.map((e) => e.text));
    await db.close();
  });

  test('инструменты: добавить, дубль, скрыть, курс', () async {
    final db = await memDb();
    final repo = InstrumentRepo(db);
    final id = await repo.add(
      const Instrument(
        symbol: 'GBPJPY',
        contractSize: 100000,
        pointSize: 0.01,
        quoteCurrency: 'JPY',
        rateMode: RateMode.divide,
      ),
    );
    expect((await repo.all()).last.symbol, 'GBPJPY');
    await expectLater(
      repo.add(
        const Instrument(symbol: 'GBPJPY', contractSize: 1, pointSize: 1),
      ),
      throwsA(isA<DatabaseException>()),
    );
    await repo.setArchived(id, true);
    expect((await repo.all()).last.archived, isTrue);
    await repo.setLastRate(id, 190.5);
    expect((await repo.all()).last.lastRate, 190.5);
    await db.close();
  });

  test('границы сессий сохраняются', () async {
    final db = await memDb();
    final repo = SettingsRepo(db);
    await repo.saveBounds(const SessionBounds(asiaStart: 6 * 60 + 30));
    expect((await repo.loadBounds()).asiaStart, 390);
    expect(formatHm(390), '06:30');
    expect(parseHm('25:00'), isNull);
    await db.close();
  });
}
