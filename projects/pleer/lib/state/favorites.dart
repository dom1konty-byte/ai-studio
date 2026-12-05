import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../storage/prefs.dart';

/// Избранное: ID треков, свежие сверху.
class FavoritesController extends Notifier<List<int>> {
  static const key = 'favorites';

  @override
  List<int> build() {
    final raw = ref.read(sharedPrefsProvider).getString(key);
    if (raw == null) return const [];
    try {
      return [for (final v in jsonDecode(raw) as List) v as int];
    } catch (_) {
      return const [];
    }
  }

  bool isFavorite(int id) => state.contains(id);

  void pruneMissing(Set<int> existing) {
    if (state.every(existing.contains)) return;
    state = [for (final v in state) if (existing.contains(v)) v];
    unawaited(ref.read(sharedPrefsProvider).setString(key, jsonEncode(state)));
  }

  void toggle(int id) {
    state = state.contains(id) ? [for (final v in state) if (v != id) v] : [id, ...state];
    unawaited(ref.read(sharedPrefsProvider).setString(key, jsonEncode(state)));
  }
}

final favoritesProvider = NotifierProvider<FavoritesController, List<int>>(FavoritesController.new);
