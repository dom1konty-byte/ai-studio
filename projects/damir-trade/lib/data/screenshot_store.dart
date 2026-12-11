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

  Future<void> delete(String? name) async {
    if (name == null || name.isEmpty) return;
    final f = File(pathFor(name));
    if (await f.exists()) await f.delete();
  }
}
