import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import 'engine/atomic_file.dart';
import 'engine/quit_command.dart';
import 'platform/fake/fakes.dart';
import 'platform/tray_service.dart';
import 'platform/window_presenter.dart';
import 'platform/windows/autostart.dart';
import 'platform/windows/file_picker.dart';
import 'platform/windows/hotkeys.dart';
import 'platform/windows/platforms.dart';
import 'platform/windows/single_instance.dart';
import 'state/app_controller.dart';
import 'ui/app.dart';

Future<void> main(List<String> args) async {
  // Режим --quit: до окна, трея и мьютекса. Просит первый экземпляр выйти и ждёт его завершения.
  if (isQuitCommand(args)) {
    if (Platform.isWindows) {
      await runQuitCommand(dataDir: defaultDataDir(), mutexExists: SingleInstance.mutexExists);
    }
    exit(0);
  }
  WidgetsFlutterBinding.ensureInitialized();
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
  runApp(ProfiliApp(controller: controller, window: win ? WindowManagerPresenter() : null));
  try {
    await controller.init();
  } catch (e) {
    controller.showInfo('Не удалось загрузить данные: $e');
  }
  controller.startQuitWatch();
  if (win) {
    try {
      final tray = TrayService(controller);
      // onExit задаём до tray.init(): выход (в т.ч. --quit) должен работать, даже если трей не поднялся.
      controller.onExit = () async {
        try {
          await tray.destroy();
        } catch (_) {}
        exit(0);
      };
      await tray.init();
    } catch (_) {
      // Нет значка в трее — окно остаётся обычным.
      if (trayOnly) await windowManager.show();
    }
  }
}
