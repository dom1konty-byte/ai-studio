import 'package:flutter/foundation.dart';

import '../data/repos.dart';
import '../logic/instrument.dart';

class InstrumentsController extends ChangeNotifier {
  InstrumentsController(this._repo);
  final InstrumentRepo _repo;

  List<Instrument> all = const [];
  bool loaded = false;

  List<Instrument> get visible => all.where((e) => !e.archived).toList();

  Future<void> load() async {
    all = await _repo.all();
    loaded = true;
    notifyListeners();
  }

  Future<void> add(Instrument i) async {
    await _repo.add(i);
    await load();
  }

  Future<void> update(Instrument i) async {
    await _repo.update(i);
    await load();
  }

  Future<void> setArchived(Instrument i, bool v) async {
    await _repo.setArchived(i.id!, v);
    await load();
  }

  Future<void> saveRate(Instrument i, double? rate) async {
    if (i.id == null) return;
    await _repo.setLastRate(i.id!, rate);
    final k = all.indexWhere((e) => e.id == i.id);
    if (k >= 0) {
      all = [...all]..[k] = all[k].copyWith(lastRate: rate);
    }
  }

  Instrument? bySymbol(String? s) {
    for (final i in all) {
      if (i.symbol == s) return i;
    }
    return null;
  }
}
