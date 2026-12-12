import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:damir_trade/data/repos.dart';
import 'package:damir_trade/data/screenshot_store.dart';
import 'package:damir_trade/data/seed.dart';
import 'package:damir_trade/logic/checklist.dart';
import 'package:damir_trade/logic/trade.dart';

import '../helpers.dart';
import 'db_test.dart' show memDb;

void main() {
  test('resetDefault: возвращает список по умолчанию', () async {
    final db = await memDb();
    final repo = ChecklistRepo(db);
    await repo.replaceAll(const [ChecklistItem(text: 'x')]);
    final r = await repo.resetDefault();
    expect(r.map((e) => e.text), defaultChecklist.map((e) => e.text));
    await db.close();
  });

  test('курс: в БД только при commitRate, пустой USDJPY = вход', () async {
    final deps = await makeDeps();
    final c = deps.calculator;
    final eur = deps.instruments.all.firstWhere((e) => e.symbol == 'GER40');
    c.setInstrument(eur);
    c.setRate('1.08');
    expect(deps.instruments.bySymbol('GER40')!.lastRate, isNull);
    await c.commitRate();
    expect(deps.instruments.bySymbol('GER40')!.lastRate, 1.08);

    // запомненный курс подставляется и помечается
    c.setInstrument(deps.instruments.bySymbol('GER40')!);
    expect(c.rate, '1.08');
    expect(c.rateFromMemory, isTrue);
    c.setRate('1.1');
    expect(c.rateFromMemory, isFalse);

    final jpy = deps.instruments.all.firstWhere((e) => e.symbol == 'USDJPY');
    c.setInstrument(jpy);
    c.setEntry('150.5');
    c.setRate('149');
    expect(c.rateManual, isTrue);
    c.setRate('');
    expect(c.rateManual, isFalse);
    expect(c.rate, '150.5');
    await deps.db.close();
  });

  test('TP2: RR считается только с нужной стороны', () async {
    final deps = await makeDeps();
    final c = deps.calculator;
    c.setInstrument(
      deps.instruments.all.firstWhere((e) => e.symbol == 'XAUUSD'),
    );
    c.setBalance('10000');
    c.setRisk('1');
    c.setBuy(true);
    c.setEntry('2650');
    c.setSl('2645');
    expect(c.tp2Rr, isNull);
    c.setTp2('2665');
    expect(c.tp2Rr, closeTo(3, 1e-9));
    c.setTp2('2640');
    expect(c.tp2Rr, isNull);
    await deps.db.close();
  });

  test('чистка скринов: остаются только привязанные', () async {
    final dir = Directory.systemTemp.createTempSync('scr');
    addTearDown(() => dir.deleteSync(recursive: true));
    File(p.join(dir.path, 'a.jpg')).writeAsStringSync('a');
    File(p.join(dir.path, 'b.jpg')).writeAsStringSync('b');
    final store = ScreenshotStore(dir);
    final n = await store.deleteUnreferenced({'a.jpg'});
    expect(n, 1);
    expect(File(p.join(dir.path, 'a.jpg')).existsSync(), isTrue);
    expect(File(p.join(dir.path, 'b.jpg')).existsSync(), isFalse);
  });

  test('cleanOrphanScreens по сделкам', () async {
    final deps = await makeDeps();
    final dir = deps.screens.dir..createSync(recursive: true);
    File(p.join(dir.path, 'keep.jpg')).writeAsStringSync('k');
    File(p.join(dir.path, 'orphan.jpg')).writeAsStringSync('o');
    await deps.tradeRepo.insert(
      Trade(
        openedAt: DateTime.utc(2026, 1, 1),
        symbol: 'XAUUSD',
        direction: Direction.buy,
        zone: Zone.ob,
        rr: 1,
        result: TradeResult.tp1,
        screenshot: 'keep.jpg',
      ),
    );
    await deps.cleanOrphanScreens();
    expect(File(p.join(dir.path, 'keep.jpg')).existsSync(), isTrue);
    expect(File(p.join(dir.path, 'orphan.jpg')).existsSync(), isFalse);
    await deps.db.close();
  });
}
