import 'dart:io';

import 'package:file_selector/file_selector.dart';

import 'models.dart';

String _dir(String env) =>
    '${Platform.environment[env] ?? Directory.systemTemp.path}${Platform.pathSeparator}AvtoUstanovshchik';

/// Файл списка своих программ: %APPDATA%\AvtoUstanovshchik\programs.json.
class Storage {
  Storage([String? path]) : file = File(path ?? '${_dir('APPDATA')}${Platform.pathSeparator}programs.json');
  final File file;

  /// Пустой список, если файла нет или он битый.
  Future<List<Program>> load() async {
    try {
      return decodePrograms(await file.readAsString());
    } catch (_) {
      return [];
    }
  }

  Future<void> save(List<Program> list) async {
    await file.parent.create(recursive: true);
    await file.writeAsString(encodePrograms(list));
  }
}

/// Лог: %LOCALAPPDATA%\AvtoUstanovshchik\log.txt.
class FileLog {
  FileLog([String? path]) : file = File(path ?? '${_dir('LOCALAPPDATA')}${Platform.pathSeparator}log.txt');
  final File file;

  void call(String line) {
    try {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync('${DateTime.now().toIso8601String()} $line\n', mode: FileMode.append);
    } catch (_) {}
  }
}

const _json = XTypeGroup(label: 'JSON', extensions: ['json']);

Future<String?> pickSavePath() async =>
    (await getSaveLocation(suggestedName: 'programs.json', acceptedTypeGroups: [_json]))?.path;

Future<String?> pickOpenPath() async => (await openFile(acceptedTypeGroups: [_json]))?.path;
