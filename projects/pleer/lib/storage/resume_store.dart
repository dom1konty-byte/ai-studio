import 'dart:convert';

import 'package:audio_service/audio_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Что помнить между запусками: очередь (ID, исходный порядок), текущий трек, позиция, перемешивание, повтор.
/// Очередь лежит в отдельном ключе (большая, пишется только при изменении),
/// индекс и позиция — в маленьком (пишется часто).
class ResumeData {
  const ResumeData({
    required this.queueIds,
    List<int>? originalIds,
    required this.index,
    required this.positionMs,
    required this.shuffle,
    required this.repeat,
  }) : originalIds = originalIds ?? queueIds;

  final List<int> queueIds;

  /// Порядок до перемешивания.
  final List<int> originalIds;
  final int index;
  final int positionMs;
  final bool shuffle;
  final AudioServiceRepeatMode repeat;

  Map<String, Object?> queueJson() => {'queueIds': queueIds, if (shuffle) 'originalIds': originalIds};

  Map<String, Object?> stateJson() => {
    'index': index,
    'positionMs': positionMs,
    'shuffle': shuffle,
    'loop': repeat == AudioServiceRepeatMode.one ? 2 : (repeat == AudioServiceRepeatMode.none ? 0 : 1),
  };

  factory ResumeData.fromJson(Map<String, Object?> state, [Map<String, Object?>? queue]) {
    List<int> ids(Object? v) => [for (final e in v! as List) e as int];
    final q = queue ?? state; // старый формат: всё в одном ключе
    final queueIds = ids(q['queueIds']);
    return ResumeData(
      queueIds: queueIds,
      originalIds: q['originalIds'] == null ? null : ids(q['originalIds']),
      index: state['index']! as int,
      positionMs: state['positionMs']! as int,
      shuffle: state['shuffle'] as bool? ?? false,
      repeat: switch (state['loop']) {
        1 => AudioServiceRepeatMode.all,
        2 => AudioServiceRepeatMode.one,
        _ => AudioServiceRepeatMode.none,
      },
    );
  }
}

class ResumeStore {
  ResumeStore(this._prefs);

  static const key = 'resume';
  static const queueKey = 'resume_queue';
  final SharedPreferences _prefs;

  ResumeData? load() {
    final raw = _prefs.getString(key);
    if (raw == null) return null;
    try {
      final queueRaw = _prefs.getString(queueKey);
      return ResumeData.fromJson(
        jsonDecode(raw) as Map<String, Object?>,
        queueRaw == null ? null : jsonDecode(queueRaw) as Map<String, Object?>,
      );
    } catch (_) {
      return null;
    }
  }

  /// Пишет только очередь (при её изменении).
  Future<void> saveQueue(ResumeData data) => _prefs.setString(queueKey, jsonEncode(data.queueJson()));

  /// Пишет индекс, позицию и режимы (маленький ключ).
  Future<void> saveState(ResumeData data) => _prefs.setString(key, jsonEncode(data.stateJson()));

  Future<void> save(ResumeData data) async {
    await saveQueue(data);
    await saveState(data);
  }
}
