import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'scanner.dart';

/// Добавление музыки на iPhone: выбрать файлы и скопировать в Documents/Music.
abstract class MusicImporter {
  /// Сколько файлов добавлено (0 — отмена или ничего подходящего).
  Future<int> pickAndImport();
}

class FilePickerMusicImporter implements MusicImporter {
  FilePickerMusicImporter({Future<Directory> Function()? root})
    : _root = root ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _root;

  @override
  Future<int> pickAndImport() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.audio,
    );
    final paths = <String>[
      for (final f in picked)
        if (f.path != null) f.path!,
    ];
    final count = await importFiles(paths);
    // Копии picker-а во временной папке больше не нужны.
    for (final src in paths) {
      try {
        await File(src).delete();
      } catch (_) {}
    }
    return count;
  }

  /// Копирует файлы в Documents/Music, не затирая одноимённые.
  Future<int> importFiles(List<String> paths) async {
    final dir = Directory(p.join((await _root()).path, 'Music'));
    await dir.create(recursive: true);
    var count = 0;
    for (final src in paths) {
      if (!isSupportedAudio(src)) continue;
      final name = p.basenameWithoutExtension(src);
      final ext = p.extension(src);
      var dest = File(p.join(dir.path, '$name$ext'));
      for (var i = 2; await dest.exists(); i++) {
        dest = File(p.join(dir.path, '$name ($i)$ext'));
      }
      await File(src).copy(dest.path);
      count++;
    }
    return count;
  }
}
