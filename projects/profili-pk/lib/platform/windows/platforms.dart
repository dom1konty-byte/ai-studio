import '../apis.dart';
import 'audio.dart';
import 'display.dart';
import 'games.dart';
import 'installed.dart';
import 'browser.dart';
import 'pc_check.dart';
import 'power.dart';
import 'process.dart';
import 'shell.dart';
import 'steam.dart';

/// Настоящие реализации Windows. Только для Windows (на других системах упадёт при вызове).
Platforms windowsPlatforms() => Platforms(
      display: WinDisplay(),
      power: WinPower(),
      process: WinProcess(),
      shell: WinShell(),
      steam: WinSteam(),
      audio: WinAudio(),
      games: WinGameLibrary(),
      installed: WinInstalledApps(),
      pcCheck: WinPcCheck(),
      browser: WinBrowser(),
      windows: WinWindows(),
    );
