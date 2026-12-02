import 'package:window_manager/window_manager.dart';

import '../ui/app.dart';

/// Показывает окно из трея перед диалогом.
class WindowManagerPresenter implements WindowPresenter {
  @override
  Future<void> bringToFront() async {
    try {
      if (await windowManager.isMinimized()) await windowManager.restore();
    } catch (_) {}
    await windowManager.show();
    await windowManager.focus();
  }
}
