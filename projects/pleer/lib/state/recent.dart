import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../storage/prefs.dart';

/// Недавно игравшие: ID, свежие сверху, без повторов, не больше [limit].
class RecentController extends Notifier<List<int>> {
  static const key = 'recent';
  static const limit = 50;

  @override
  List<int> build() {
    final raw = ref.read(sharedPrefsProvider).getString(key);
    if (raw == null) return const [];
    try {
      return [for (final v in jsonDecode(raw) as List) v as int].take(limit).toList();
    } catch (_) {
      return const [];
    }
  }

  void add(int id) {
    _set([id, for (final v in state) if (v != id) v].take(limit).toList());
  }

  void pruneMissing(Set<int> existing) {
    if (state.every(existing.contains)) return;
    _set([for (final v in state) if (existing.contains(v)) v]);
  }

  void clear() => _set(const []);

  void _set(List<int> value) {
    state = value;
    unawaited(ref.read(sharedPrefsProvider).setString(key, jsonEncode(value)));
  }
}

final recentProvider = NotifierProvider<RecentController, List<int>>(RecentController.new);
