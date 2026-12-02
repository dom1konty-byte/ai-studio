import 'dart:convert';
import 'dart:io';

import '../models/group.dart';
import '../models/profile.dart';
import '../models/templates.dart';
import 'atomic_file.dart';

/// Вкладки и профили.
class Library {
  const Library(this.groups, this.profiles);
  final List<Group> groups;
  final List<Profile> profiles;
}

/// Старый профиль -> id вкладки: игра -> «Игры», по имени «Работа»/«Кино», иначе «Игры».
String migrateGroupId(Profile p) {
  if (p.launch?.waitExit ?? false) return gamesGroupId;
  final n = p.name.trim().toLowerCase();
  if (n == 'работа') return workGroupId;
  if (n == 'кино') return movieGroupId;
  return gamesGroupId;
}

/// profiles.json в папке данных. Формат 2: {version:2, groups:[...], profiles:[...]}.
/// Формат 1 (1.0.0): {version:1, profiles:[...]} или просто список — мигрирует.
class ProfileStore {
  ProfileStore(Directory dir) : file = File('${dir.path}${Platform.pathSeparator}profiles.json');
  final File file;

  /// Сколько профилей из файла пропущено как повреждённые (после последней загрузки).
  int skipped = 0;

  /// Файл прочитан в старом формате: перед первой записью формата 2 сохранить копию.
  bool _needsV1Backup = false;

  Library _fresh() => Library(defaultGroups(), startProfiles());

  /// Нет файла -> вкладки и шаблоны. Битый файл -> копия .bad-<время> и шаблоны.
  /// Битый отдельный профиль пропускается, остальные загружаются.
  Future<Library> load() async {
    skipped = 0;
    _needsV1Backup = false;
    if (!await file.exists()) return _fresh();
    try {
      final j = jsonDecode(await file.readAsString());
      final List rawProfiles;
      var version = 1;
      var rawGroups = const [];
      if (j is List) {
        rawProfiles = j;
      } else {
        j as Map;
        final v = j['version'];
        version = v is num ? v.toInt() : 1;
        rawProfiles = (j['profiles'] as List?) ?? const [];
        rawGroups = (j['groups'] as List?) ?? const [];
      }
      var profiles = <Profile>[];
      for (final e in rawProfiles) {
        try {
          profiles.add(Profile.fromJson(Map<String, dynamic>.from(e as Map)));
        } catch (_) {
          skipped++;
        }
      }
      var groups = <Group>[];
      if (version >= 2) {
        for (final e in rawGroups) {
          try {
            groups.add(Group.fromJson(Map<String, dynamic>.from(e as Map)));
          } catch (_) {}
        }
      }
      // Вкладки с повторяющимся id: оставляем первую, профили не теряем.
      final seen = <String>{};
      groups = [for (final g in groups) if (seen.add(g.id)) g];
      if (version < 2) _needsV1Backup = true;
      if (version < 2 || groups.isEmpty) {
        // Миграция: три вкладки, профили по правилам; общие настройки пустые (данные не меняем).
        groups = defaultGroups(withDefaults: false);
        if (version < 2) profiles = [for (final p in profiles) p.copyWith(groupId: migrateGroupId(p))];
      }
      // Профиль без существующей вкладки -> первая.
      final ids = groups.map((g) => g.id).toSet();
      profiles = [for (final p in profiles) ids.contains(p.groupId) ? p : p.copyWith(groupId: groups.first.id)];
      if (skipped > 0) await _backup();
      return Library(groups, profiles);
    } catch (_) {
      skipped = -1;
      await _backup();
      return _fresh();
    }
  }

  Future<void> _backup() async {
    try {
      await file.copy('${file.path}.bad-${fileStamp()}');
    } catch (_) {}
  }

  Future<void> save(List<Group> groups, List<Profile> profiles) async {
    if (_needsV1Backup) {
      try {
        if (await file.exists()) await file.copy('${file.path}.v1-${fileStamp()}');
        _needsV1Backup = false;
      } catch (_) {}
    }
    await writeAtomic(
        file,
        jsonEncode({
          'version': 2,
          'groups': groups.map((g) => g.toJson()).toList(),
          'profiles': profiles.map((p) => p.toJson()).toList(),
        }));
  }
}
