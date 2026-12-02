import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../state/app_controller.dart';

/// Значок у часов, меню профилей и «крестик сворачивает в трей».
class TrayService with TrayListener, WindowListener {
  TrayService(this.controller);
  final AppController controller;

  static const _open = 'open';
  static const _revert = 'revert';
  static const _exit = 'exit';
  static const _profile = 'p:';

  String _menuSig = '';

  Future<void> init() async {
    final icon = p.join(p.dirname(Platform.resolvedExecutable), 'data', 'flutter_assets', 'assets', 'icon',
        'app_icon.ico');
    await trayManager.setIcon(icon);
    await trayManager.setToolTip('Профили ПК');
    await _rebuild();
    controller.addListener(_rebuild);
    trayManager.addListener(this);
    windowManager.addListener(this);
    await windowManager.setPreventClose(true);
  }

  // Меню пересобираем только при изменении профилей или активного профиля.
  Future<void> _rebuild() async {
    final sig = '${controller.activeId}|${controller.busy}|${controller.profiles.map((e) => '${e.id}:${e.name}:${controller.groupOf(e).id}').join(',')}|${controller.groups.map((g) => '${g.id}:${g.name}').join(',')}';
    if (sig == _menuSig) return;
    _menuSig = sig;
    await trayManager.setContextMenu(Menu(items: [
      for (final g in controller.groups)
        if (controller.profilesIn(g.id).isNotEmpty)
          MenuItem.submenu(
            label: '${g.icon} ${g.name}',
            submenu: Menu(items: [
              for (final pr in controller.profilesIn(g.id))
                MenuItem.checkbox(key: '$_profile${pr.id}', label: pr.name, checked: controller.activeId == pr.id),
            ]),
          ),
      if (controller.profiles.isNotEmpty) MenuItem.separator(),
      MenuItem(key: _revert, label: 'Вернуть как было', disabled: !controller.isActive),
      MenuItem(key: _open, label: 'Открыть'),
      MenuItem.separator(),
      MenuItem(key: _exit, label: 'Выход'),
    ]));
  }

  Future<void> showWindow() async {
    try {
      if (await windowManager.isMinimized()) await windowManager.restore();
    } catch (_) {}
    await windowManager.show();
    await windowManager.focus();
  }

  /// Выход: сначала откат профиля, потом закрытие окна и значка.
  Future<void> destroy() async {
    controller.removeListener(_rebuild);
    try {
      await trayManager.destroy();
    } catch (_) {}
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
  }

  @override
  void onWindowClose() => windowManager.hide();

  @override
  void onTrayIconMouseDown() => showWindow();

  @override
  void onTrayIconRightMouseDown() => trayManager.popUpContextMenu();

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    final key = menuItem.key ?? '';
    if (key == _open) {
      showWindow();
    } else if (key == _revert) {
      controller.revert();
    } else if (key == _exit) {
      controller.quit();
    } else if (key.startsWith(_profile)) {
      final pr = controller.byId(key.substring(_profile.length));
      if (pr != null && controller.problems[pr.id] == null) controller.activate(pr);
    }
  }
}
