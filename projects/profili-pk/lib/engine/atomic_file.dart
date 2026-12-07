import 'dart:io';

var _tmpCounter = 0;

/// Метка времени для имён файлов (без символов, запрещённых в Windows).
String fileStamp() => DateTime.now().toIso8601String().replaceAll(RegExp(r'[^0-9]'), '');

/// Атомарная запись: сначала во временный файл (уникальное имя), потом rename.
Future<void> writeAtomic(File file, String text) async {
  await file.parent.create(recursive: true);
  final tmp = File('${file.path}.$pid.${_tmpCounter++}.tmp');
  try {
    await tmp.writeAsString(text, flush: true);
    await tmp.rename(file.path);
  } catch (_) {
    try {
      if (await tmp.exists()) await tmp.delete();
    } catch (_) {}
    rethrow;
  }
}

/// Папка данных: %APPDATA%\ProfiliPK.
Directory defaultDataDir() {
  final base = Platform.environment['APPDATA'] ?? Directory.systemTemp.path;
  return Directory('$base${Platform.pathSeparator}ProfiliPK');
}
