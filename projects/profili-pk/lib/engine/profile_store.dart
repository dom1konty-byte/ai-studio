import 'dart:convert';
import 'dart:io';

import '../models/profile.dart';
import '../models/templates.dart';
import 'atomic_file.dart';

/// profiles.json в папке данных.
class ProfileStore {
  ProfileStore(Directory dir) : file = File('${dir.path}${Platform.pathSeparator}profiles.json');
  final File file;

  /// Нет файла -> шаблоны. Битый файл -> копия .bad и шаблоны.
  Future<List<Profile>> load() async {
    if (!await file.exists()) return profileTemplates();
    try {
      final j = jsonDecode(await file.readAsString()) as Map;
      return ((j['profiles'] as List?) ?? const [])
          .map((e) => Profile.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      try {
        await file.copy('${file.path}.bad');
      } catch (_) {}
      return profileTemplates();
    }
  }

  Future<void> save(List<Profile> profiles) =>
      writeAtomic(file, jsonEncode({'version': 1, 'profiles': profiles.map((p) => p.toJson()).toList()}));
}
