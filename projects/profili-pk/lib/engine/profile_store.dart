import 'dart:convert';
import 'dart:io';

import '../models/profile.dart';
import '../models/templates.dart';
import 'atomic_file.dart';

/// profiles.json в папке данных.
class ProfileStore {
  ProfileStore(Directory dir) : file = File('${dir.path}${Platform.pathSeparator}profiles.json');
  final File file;

  /// Сколько профилей из файла пропущено как повреждённые (после последней загрузки).
  int skipped = 0;

  /// Нет файла -> шаблоны. Битый файл -> копия .bad-<время> и шаблоны.
  /// Битый отдельный профиль пропускается, остальные загружаются.
  Future<List<Profile>> load() async {
    skipped = 0;
    if (!await file.exists()) return profileTemplates();
    try {
      final j = jsonDecode(await file.readAsString()) as Map;
      final res = <Profile>[];
      for (final e in (j['profiles'] as List?) ?? const []) {
        try {
          res.add(Profile.fromJson(Map<String, dynamic>.from(e as Map)));
        } catch (_) {
          skipped++;
        }
      }
      if (skipped > 0) await _backup();
      return res;
    } catch (_) {
      skipped = -1;
      await _backup();
      return profileTemplates();
    }
  }

  Future<void> _backup() async {
    try {
      await file.copy('${file.path}.bad-${fileStamp()}');
    } catch (_) {}
  }

  Future<void> save(List<Profile> profiles) =>
      writeAtomic(file, jsonEncode({'version': 1, 'profiles': profiles.map((p) => p.toJson()).toList()}));
}
