import 'dart:io';

import '../apis.dart';
import '../steam_parser.dart';
import 'registry.dart';

class WinSteam implements SteamApi {
  @override
  String? exePath() {
    final steamPath = WinReg.readString(hkcu, r'Software\Valve\Steam', 'SteamPath');
    if (steamPath == null || steamPath.isEmpty) return null;
    return '${steamPath.replaceAll('/', '\\')}\\steam.exe';
  }

  @override
  String? gameFolder(String appId) {
    final steamPath = WinReg.readString(hkcu, r'Software\Valve\Steam', 'SteamPath');
    if (steamPath == null) return null;
    return findSteamGameFolder(
      appId: appId,
      steamPath: steamPath.replaceAll('/', r'\'),
      readFile: (path) {
        try {
          final f = File(path);
          return f.existsSync() ? f.readAsStringSync() : null;
        } catch (_) {
          return null;
        }
      },
      dirExists: (path) => Directory(path).existsSync(),
    );
  }
}
