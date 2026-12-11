import 'dart:io';

import 'package:path/path.dart' as p;

/// Скрины сделок: копии в `<documents>/screens/`, в БД — только имя файла.
class ScreenshotStore {
  ScreenshotStore(this.dir);

  /// Папка `<documents>/screens`.
  final Directory dir;

  String pathFor(String name) => p.join(dir.path, name);

  /// Копирует файл [sourcePath] в папку скринов, возвращает имя.
  Future<String> save(String sourcePath) async {
    await dir.create(recursive: true);
    final ext = p.extension(sourcePath).isEmpty
        ? '.jpg'
        : p.extension(sourcePath);
    final name = '${DateTime.now().microsecondsSinceEpoch}$ext';
    await File(sourcePath).copy(pathFor(name));
    return name;
  }

  /// Удаляет файлы, имён которых нет в [keep]. Возвращает число удалённых.
  Future<int> deleteUnreferenced(Set<String> keep) async {
    if (!await dir.exists()) return 0;
    var n = 0;
    await for (final e in dir.list(followLinks: false)) {
      if (e is! File) continue;
      if (keep.contains(p.basename(e.path))) continue;
      try {
        await e.delete();
        n++;
      } catch (_) {}
    }
    return n;
  }

  Future<void> delete(String? name) async {
    if (name == null || name.isEmpty) return;
    final f = File(pathFor(name));
    if (await f.exists()) await f.delete();
  }
}
