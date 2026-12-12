import 'package:flutter/foundation.dart';

import '../data/repos.dart';
import '../logic/checklist.dart';

class ChecklistController extends ChangeNotifier {
  ChecklistController(this._repo);
  final ChecklistRepo _repo;

  List<ChecklistItem> items = const [];
  final Set<int> _checkedIds = {};
  bool loaded = false;

  Future<void> load() async {
    items = await _repo.all();
    _checkedIds.removeWhere((id) => !items.any((e) => e.id == id));
    loaded = true;
    notifyListeners();
  }

  bool isChecked(ChecklistItem i) => _checkedIds.contains(i.id);

  ChecklistState get state {
    final idx = <int>{
      for (var k = 0; k < items.length; k++)
        if (_checkedIds.contains(items[k].id)) k,
    };
    return evaluateChecklist(items, idx);
  }

  int get activeCount => items.where((e) => e.enabled).length;
  int get checkedCount =>
      items.where((e) => e.enabled && _checkedIds.contains(e.id)).length;

  int checkedIn(Iterable<ChecklistItem> group) =>
      group.where((e) => _checkedIds.contains(e.id)).length;

  void toggle(ChecklistItem i, bool v) {
    if (v) {
      _checkedIds.add(i.id!);
    } else {
      _checkedIds.remove(i.id);
    }
    notifyListeners();
  }

  void resetChecks() {
    _checkedIds.clear();
    notifyListeners();
  }

  // ---- редактор ----

  Future<void> _save(List<ChecklistItem> next) async {
    items = await _repo.replaceAll(next);
    _checkedIds.removeWhere((id) => !items.any((e) => e.id == id));
    notifyListeners();
  }

  Future<void> add(String text, String group) =>
      _save([...items, ChecklistItem(text: text, group: group)]);

  Future<void> edit(ChecklistItem it, {String? text, String? group}) => _save([
    for (final e in items)
      e.id == it.id ? e.copyWith(text: text, group: group) : e,
  ]);

  Future<void> setEnabled(ChecklistItem it, bool v) => _save([
    for (final e in items) e.id == it.id ? e.copyWith(enabled: v) : e,
  ]);

  Future<void> remove(ChecklistItem it) =>
      _save(items.where((e) => e.id != it.id).toList());

  Future<void> reorder(int oldIndex, int newIndex) {
    final l = [...items];
    l.insert(newIndex, l.removeAt(oldIndex));
    return _save(l);
  }

  Future<void> resetDefault() async {
    items = await _repo.resetDefault();
    _checkedIds.clear();
    notifyListeners();
  }

  List<String> get groups {
    final out = <String>[];
    for (final e in items) {
      if (e.group.isNotEmpty && !out.contains(e.group)) out.add(e.group);
    }
    return out;
  }
}
