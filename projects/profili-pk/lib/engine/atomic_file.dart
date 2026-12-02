import 'dart:io';

/// Атомарная запись: сначала во временный файл, потом rename.
Future<void> writeAtomic(File file, String text) async {
  await file.parent.create(recursive: true);
  final tmp = File('${file.path}.tmp');
  await tmp.writeAsString(text, flush: true);
  await tmp.rename(file.path);
}

/// Папка данных: %APPDATA%\ProfiliPK.
Directory defaultDataDir() {
  final base = Platform.environment['APPDATA'] ?? Directory.systemTemp.path;
  return Directory('$base${Platform.pathSeparator}ProfiliPK');
}
