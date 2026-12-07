import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import '../apis.dart';
import '../game_scan.dart';
import 'registry.dart';

/// Читает реестр (HKCU) и файлы лаунчеров. Ничего не пишет.
class WinGameLibrary implements GameLibraryApi {
  static const _maxFile = 1024 * 1024;

  static String? _read(String path) {
    try {
      final f = File(path);
      if (!f.existsSync() || f.lengthSync() > _maxFile) return null;
      return f.readAsStringSync();
    } catch (_) {
      return null;
    }
  }

  static List<String> _list(String dir) {
    try {
      final d = Directory(dir);
      if (!d.existsSync()) return const [];
      return [
        for (final e in d.listSync(followLinks: false))
          if (e is File) p.basename(e.path),
      ];
    } catch (_) {
      return const [];
    }
  }

  static bool _dir(String path) {
    try {
      return Directory(path).existsSync();
    } catch (_) {
      return false;
    }
  }

  static bool _file(String path) {
    try {
      return File(path).existsSync();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<List<FoundGame>> scan() => Isolate.run(_scanBlocking);

  static List<FoundGame> _scanBlocking() {
    final res = <FoundGame>[];
    try {
      final steam = WinReg.readString(hkcu, r'Software\Valve\Steam', 'SteamPath');
      if (steam != null) {
        res.addAll(scanSteamGames(
            steamPath: steam.replaceAll('/', r'\'), readFile: _read, listDir: _list, dirExists: _dir));
      }
    } catch (_) {}
    try {
      final pd = Platform.environment['ProgramData'] ?? '';
      res.addAll(scanEpicGames(
          programData: pd, readFile: _read, listDir: _list, fileExists: _file, dirExists: _dir));
    } catch (_) {}
    res.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return res;
  }
}
