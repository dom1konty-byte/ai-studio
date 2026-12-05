import 'dart:convert';

import 'package:audio_service/audio_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Что помнить между запусками: очередь (ID), текущий трек, позиция, перемешивание, повтор.
class ResumeData {
  const ResumeData({
    required this.queueIds,
    required this.index,
    required this.positionMs,
    required this.shuffle,
    required this.repeat,
  });

  final List<int> queueIds;
  final int index;
  final int positionMs;
  final bool shuffle;
  final AudioServiceRepeatMode repeat;

  Map<String, Object?> toJson() => {
        'queueIds': queueIds,
        'index': index,
        'positionMs': positionMs,
        'shuffle': shuffle,
        'loop': repeat == AudioServiceRepeatMode.one ? 2 : (repeat == AudioServiceRepeatMode.none ? 0 : 1),
      };

  factory ResumeData.fromJson(Map<String, Object?> json) => ResumeData(
        queueIds: [for (final v in json['queueIds']! as List) v as int],
        index: json['index']! as int,
        positionMs: json['positionMs']! as int,
        shuffle: json['shuffle'] as bool? ?? false,
        repeat: switch (json['loop']) {
          1 => AudioServiceRepeatMode.all,
          2 => AudioServiceRepeatMode.one,
          _ => AudioServiceRepeatMode.none,
        },
      );
}

class ResumeStore {
  ResumeStore(this._prefs);

  static const key = 'resume';
  final SharedPreferences _prefs;

  ResumeData? load() {
    final raw = _prefs.getString(key);
    if (raw == null) return null;
    try {
      return ResumeData.fromJson(jsonDecode(raw) as Map<String, Object?>);
    } catch (_) {
      return null;
    }
  }

  Future<void> save(ResumeData data) => _prefs.setString(key, jsonEncode(data.toJson()));
}
