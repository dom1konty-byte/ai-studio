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

  void toggle(int id) {
    state = state.contains(id)
        ? [
            for (final v in state)
              if (v != id) v,
          ]
        : [id, ...state];
    unawaited(ref.read(sharedPrefsProvider).setString(key, jsonEncode(state)));
  }
}

final favoritesProvider = NotifierProvider<FavoritesController, List<int>>(FavoritesController.new);
