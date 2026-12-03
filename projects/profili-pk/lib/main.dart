import 'dart:async';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import 'engine/atomic_file.dart';
import 'engine/crash_log.dart';
import 'engine/quit_command.dart';
import 'platform/fake/fakes.dart';
import 'platform/tray_service.dart';
import 'platform/window_mode.dart';
import 'platform/window_presenter.dart';
import 'platform/windows/compact_window.dart';
import 'platform/windows/autostart.dart';
import 'platform/windows/file_picker.dart';
import 'platform/windows/hotkeys.dart';
import 'platform/windows/platforms.dart';
import 'platform/windows/single_instance.dart';
import 'state/app_controller.dart';
import 'ui/app.dart';
import 'ui/theme.dart';

void _logCrash(Object error, StackTrace? stack) => appendCrashLog(defaultDataDir(), error, stack);

void main(List<String> args) {
  runZonedGuarded(() => _start(args), _logCrash);
}

/// Окно с текстом ошибки, если программа не смогла запуститься.
class StartupErrorApp extends StatelessWidget {
  const StartupErrorApp({super.key, required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Профили ПК',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(32),
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Профили ПК не смогли запуститься',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                const Text('Ошибка записана в crash.log в папке %APPDATA%\\ProfiliPK.'),
                const SizedBox(height: 12),
                SelectableText(text),
              ]),
            ),
          ),
        ),
      );
}

Future<void> _start(List<String> args) async {
  var appShown = false;
  try {
    await _run(args, () => appShown = true);
  } catch (e, st) {
    _logCrash(e, st);
    if (appShown) return;
    // Сбой до показа окна: всё равно показываем окно с ошибкой, а не закрываемся молча.
    try {
      WidgetsFlutterBinding.ensureInitialized();
      if (Platform.isWindows) {
        await windowManager.ensureInitialized();
        await windowManager.waitUntilReadyToShow(
            const WindowOptions(title: mainWindowTitle, size: Size(900, 600), center: true), () async {
          await windowManager.show();
          await windowManager.focus();
        });
      }
      runApp(StartupErrorApp(text: '$e\n\n$st'));
    } catch (e2, st2) {
      _logCrash(e2, st2);
    }
  }
}

Future<void> _run(List<String> args, void Function() markShown) async {
  // Режим --quit: до окна, трея и мьютекса. Просит первый экземпляр выйти и ждёт его завершения.
  if (isQuitCommand(args)) {
    if (Platform.isWindows) {
      await runQuitCommand(dataDir: defaultDataDir(), mutexExists: SingleInstance.mutexExists);
    }
    exit(0);
  }
  WidgetsFlutterBinding.ensureInitialized();
  FlutterError.onError = (FlutterErrorDetails d) {
    FlutterError.presentError(d);
    _logCrash(d.exception, d.stack);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    _logCrash(error, stack);
    return true;
  };
  final trayOnly = args.contains('--tray');
  final win = Platform.isWindows;
  if (win && !SingleInstance.acquire()) {
    // Второй запуск: показать окно первого и выйти.
    if (!trayOnly) SingleInstance.showExisting();
    exit(0);
  }
  final AppController controller;
  if (win) {
    controller = AppController(
      platforms: windowsPlatforms(),
      dataDir: defaultDataDir(),
      hotkeys: WinHotkeys(),
      autostart: WinAutostart(),
      files: WinFilePicker(),
      exePath: Platform.resolvedExecutable,
    );
  } else {
    // Не Windows (запуск для разработки): заглушки.
    final w = FakeWorld();
    controller = AppController(
      platforms: w.platforms,
      dataDir: Directory.systemTemp.createTempSync('profili_dev'),
      hotkeys: FakeHotkeys(),
      autostart: FakeAutostart(),
      files: FakeFilePicker(),
    );
  }
  if (win) {
    await windowManager.ensureInitialized();
    // Вопросы и ошибки показываем в видимом окне (оно могло быть свёрнуто в трей).
    controller.showWindow = () async {
      await windowManager.show();
      await windowManager.focus();
    };
    const options = WindowOptions(
      title: mainWindowTitle,
      size: Size(1100, 720),
      minimumSize: Size(900, 600),
      center: true,
    );
    // Окно показываем сами (в шаблоне this->Show() отключён); --tray — не показываем.
    await windowManager.waitUntilReadyToShow(options, () async {
      if (!trayOnly) {
        await windowManager.show();
        await windowManager.focus();
      }
    });
  }
  final mode = win ? WindowMode(WindowManagerCompact()) : null;
  runApp(ProfiliApp(controller: controller, window: win ? WindowManagerPresenter() : null, mode: mode));
  markShown();
  try {
    await controller.init();
  } catch (e) {
    controller.showInfo('Не удалось загрузить данные: $e');
  }
  controller.startQuitWatch();
  controller.startUpdateChecks();
  unawaited(controller.ensureArtAll());
  if (win) {
    try {
      final tray = TrayService(controller, mode!);
      // onExit задаём до tray.init(): выход (в т.ч. --quit) должен работать, даже если трей не поднялся.
      controller.onExit = () async {
        try {
          await tray.destroy();
        } catch (_) {}
        exit(0);
      };
      await tray.init();
      // Прятать окно можно, только когда значок в трее поднялся.
      controller.hideWindow = mode.hide;
    } catch (_) {
      // Нет значка в трее — окно остаётся обычным.
      if (trayOnly) await windowManager.show();
    }
  }
}
