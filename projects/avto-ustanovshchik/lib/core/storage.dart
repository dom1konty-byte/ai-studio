import 'dart:io';

import 'package:file_selector/file_selector.dart';

import 'models.dart';

/// Папка AvtoUstanovshchik внутри переменной env; пустая переменная — ошибка (без запасного пути в TEMP).
String _dir(String env) {
  final v = Platform.environment[env] ?? '';
  if (v.isEmpty) throw StateError('Переменная $env не задана');
  return '$v${Platform.pathSeparator}AvtoUstanovshchik';
}

/// Файл списка своих программ: %APPDATA%\AvtoUstanovshchik\programs.json.
class Storage {
  Storage([this._path]);
  final String? _path;

  /// Сообщение пользователю после [load] (например, файл был битый).
  String? loadWarning;

  File get file => File(_path ?? '${_dir('APPDATA')}${Platform.pathSeparator}programs.json');

  /// Пустой список, если файла нет или он битый (битый переименовывается в .bad).
  Future<List<Program>> load() async {
    loadWarning = null;
    try {
      final f = file;
      if (!await f.exists()) return [];
      try {
        return decodePrograms(await f.readAsString());
      } on FormatException {
        await f.rename('${f.path}.bad');
        loadWarning = 'Файл списка был повреждён, сохранён как programs.json.bad';
        return [];
      }
    } catch (_) {
      return [];
    }
  }

  /// Запись через временный файл и rename. Бросает ошибку, если не вышло.
  Future<void> save(List<Program> list) async {
    final f = file;
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(encodePrograms(list), flush: true);
    await tmp.rename(f.path);
  }
}

/// Лог: %LOCALAPPDATA%\AvtoUstanovshchik\log.txt.
class FileLog {
  FileLog([this._path]);
  final String? _path;

  File get file => File(_path ?? '${_dir('LOCALAPPDATA')}${Platform.pathSeparator}log.txt');

  void call(String line) {
    try {
      final f = file;
      f.parent.createSync(recursive: true);
      final clean = line.replaceAll(RegExp(r'[\r\n]+'), ' ');
      f.writeAsStringSync('${DateTime.now().toIso8601String()} $clean\n', mode: FileMode.append);
    } catch (_) {}
  }
}

const _json = XTypeGroup(label: 'JSON', extensions: ['json']);

Future<String?> pickSavePath() async =>
    (await getSaveLocation(suggestedName: 'programs.json', acceptedTypeGroups: [_json]))?.path;

Future<String?> pickOpenPath() async => (await openFile(acceptedTypeGroups: [_json]))?.path;
