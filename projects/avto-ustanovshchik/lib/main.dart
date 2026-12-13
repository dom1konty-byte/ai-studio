import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'core/direct.dart';
import 'core/installer.dart';
import 'core/settings_backup.dart';
import 'core/storage.dart';
import 'core/update.dart';
import 'core/winget.dart';
import 'ui/home_page.dart';

void main() {
  final log = FileLog();
  final direct = DirectInstaller(log: log.call);
  final winget = Winget(runProcess, direct);
  final appDir = File(Platform.resolvedExecutable).parent.path;
  runApp(App(
    home: HomePage(
      winget: winget,
      storage: Storage(),
      backup: SettingsBackup(log: log.call),
      appDir: appDir,
      updater: Updater(log: log.call, logPath: log.file.path),
      flashDir: isFlashDir(appDir) ? appDir : null,
      queue: InstallQueue(RealExecutor(winget, direct), log.call),
      openLog: () async {
        try {
          final f = log.file;
          if (!await f.exists()) return false;
          await Process.start(systemTool('notepad.exe'), [f.path]);
          return true;
        } catch (_) {
          return false;
        }
      },
    ),
  ));
}

ThemeData _theme(Brightness b) {
  final light = b == Brightness.light;
  final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF3B6FD4), brightness: b);
  return ThemeData(
    useMaterial3: true,
    colorScheme: light
        ? scheme.copyWith(
            primary: const Color(0xFF2F5CB8),
            onSurface: const Color(0xFF1B2230),
            onSurfaceVariant: const Color(0xFF566072),
            outlineVariant: const Color(0xFFDDE3EE),
            error: const Color(0xFFBA1A1A),
          )
        : scheme,
    fontFamily: 'Segoe UI',
    scaffoldBackgroundColor: light ? const Color(0xFFF5F7FB) : null,
    cardTheme: CardThemeData(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      color: light ? Colors.white : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: light ? const Color(0xFFDDE3EE) : scheme.outlineVariant),
      ),
    ),
  );
}

class App extends StatelessWidget {
  const App({super.key, required this.home});
  final Widget home;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Авто-установщик',
        debugShowCheckedModeBanner: false,
        themeMode: ThemeMode.system,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        home: home,
      );
}
