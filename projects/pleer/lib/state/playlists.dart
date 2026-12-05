import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/playlist.dart';
import '../storage/prefs.dart';

/// Плейлисты. Каждое изменение сразу пишется в shared_preferences (JSON, только ID треков).
class PlaylistsController extends Notifier<List<Playlist>> {
  static const key = 'playlists';
  int _seq = 0;

  @override
  List<Playlist> build() {
    final raw = ref.read(sharedPrefsProvider).getString(key);
    if (raw == null) return const [];
    try {
      return [for (final j in jsonDecode(raw) as List) Playlist.fromJson((j as Map).cast<String, Object?>())];
    } catch (_) {
      return const [];
    }
  }

  void _set(List<Playlist> value) {
    state = value;
    unawaited(ref.read(sharedPrefsProvider).setString(key, jsonEncode([for (final p in value) p.toJson()])));
  }

  void _update(String id, Playlist Function(Playlist) change) =>
      _set([for (final p in state) p.id == id ? change(p) : p]);

  Playlist? byId(String id) {
    for (final p in state) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Выкидывает треки, которых больше нет в библиотеке.
  void pruneMissing(Set<int> existing) {
    if (state.every((p) => p.trackIds.every(existing.contains))) return;
    _set([for (final p in state) p.copyWith(trackIds: [for (final t in p.trackIds) if (existing.contains(t)) t])]);
  }

  Playlist create(String name) {
    final clean = name.trim();
    final p = Playlist(id: '${DateTime.now().microsecondsSinceEpoch}-${_seq++}', name: clean.isEmpty ? 'Плейлист' : clean);
    _set([...state, p]);
    return p;
  }

  void rename(String id, String name) {
    final clean = name.trim();
    if (clean.isEmpty) return;
    _update(id, (p) => p.copyWith(name: clean));
  }

  void delete(String id) => _set([for (final p in state) if (p.id != id) p]);

  /// Добавляет трек в конец. Если он уже есть, ничего не меняет и возвращает false.
  bool addTrack(String id, int trackId) {
    final p = byId(id);
    if (p == null || p.trackIds.contains(trackId)) return false;
    _update(id, (p) => p.copyWith(trackIds: [...p.trackIds, trackId]));
    return true;
  }

  void removeTrack(String id, int trackId) =>
      _update(id, (p) => p.copyWith(trackIds: [for (final t in p.trackIds) if (t != trackId) t]));

  /// [newIndex] считается уже после удаления из старого места (как в ReorderableListView.onReorderItem).
  void reorder(String id, int oldIndex, int newIndex) {
    final p = byId(id);
    if (p == null || oldIndex < 0 || oldIndex >= p.trackIds.length) return;
    final ids = List.of(p.trackIds);
    final moved = ids.removeAt(oldIndex);
    ids.insert(newIndex.clamp(0, ids.length), moved);
    _update(id, (p) => p.copyWith(trackIds: ids));
  }
}

final playlistsProvider = NotifierProvider<PlaylistsController, List<Playlist>>(PlaylistsController.new);
