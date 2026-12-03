import 'package:path/path.dart' as p;

import 'apis.dart';

// Сопоставление процессов с exe или папкой. Пути Windows, регистр не важен.

String normPath(String path) => p.windows.normalize(path).toLowerCase();

String baseName(String path) => p.windows.basename(path).toLowerCase();

/// Процесс = нужный exe: по полному пути, а если путь процесса недоступен — по имени.
bool procMatchesExe(ProcInfo proc, String exe) {
  if (exe.isEmpty) return false;
  final hasDir = p.windows.dirname(exe) != '.';
  if (proc.path.isNotEmpty) {
    if (hasDir) return normPath(proc.path) == normPath(exe);
    return proc.name.toLowerCase() == exe.toLowerCase();
  }
  return proc.name.toLowerCase() == baseName(exe);
}

bool procInFolder(ProcInfo proc, String folder) {
  if (folder.isEmpty || proc.path.isEmpty) return false;
  return p.windows.isWithin(normPath(folder), normPath(proc.path));
}
