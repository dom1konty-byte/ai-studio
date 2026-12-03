import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../state/app_controller.dart';
import 'window_mode.dart';

/// Значок у часов, меню профилей и «крестик сворачивает в трей».
class TrayService with TrayListener, WindowListener {
  TrayService(this.controller, this.mode);
  final AppController controller;
  final WindowMode mode;

  static const _open = 'open';
  static const _revert = 'revert';
  static const _exit = 'exit';
  static const _profile = 'p:';
  static const _audio = 'a:';
  static const _volUp = 'vol+';
  static const _volDown = 'vol-';

  String _menuSig = '';

  Future<void> init() async {
    final icon = p.join(p.dirname(Platform.resolvedExecutable), 'data', 'flutter_assets', 'assets', 'icon',
        'app_icon.ico');
    await trayManager.setIcon(icon);
    await trayManager.setToolTip('Профили ПК');
    await _rebuild();
    controller.addListener(_onController);
    trayManager.addListener(this);
    windowManager.addListener(this);
    await windowManager.setPreventClose(true);
  }

  void _onController() => _rebuild();

  // Меню пересобираем только при изменении профилей или активного профиля.
  Future<void> _rebuild({bool refresh = false}) async {
    final st = controller.audioState(refresh: refresh);
    final devs = st.devices;
    final curAudio = st.currentId;
    final hasVol = st.volume != null;
    final sig = '$hasVol|${devs.map((d) => '${d.id}:${d.name}').join(',')}|$curAudio|${controller.activeId}|${controller.busy}|${controller.profiles.map((e) => '${e.id}:${e.name}:${controller.groupOf(e).id}').join(',')}|${controller.groups.map((g) => '${g.id}:${g.name}').join(',')}';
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
      if (devs.isNotEmpty)
        MenuItem.submenu(
          label: '🔊 Звук',
          submenu: Menu(items: [
            for (final d in devs)
              MenuItem.checkbox(key: '$_audio${d.id}', label: d.name, checked: d.id == curAudio),
            MenuItem.separator(),
            MenuItem(key: _volUp, label: 'Громче (+10%)', disabled: !hasVol),
            MenuItem(key: _volDown, label: 'Тише (−10%)', disabled: !hasVol),
          ]),
        ),
      MenuItem(key: _revert, label: 'Вернуть как было', disabled: !controller.isActive),
      MenuItem(key: _open, label: 'Открыть'),
      MenuItem.separator(),
      MenuItem(key: _exit, label: 'Выход'),
    ]));
  }

  Future<void> showWindow() => mode.openFull();

  /// Выход: сначала откат профиля, потом закрытие окна и значка.
  Future<void> destroy() async {
    controller.removeListener(_onController);
    try {
      await trayManager.destroy();
    } catch (_) {}
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
  }

  @override
  void onWindowClose() => windowManager.hide();

  @override
  void onWindowBlur() => mode.onBlur();

  /// Левый клик: мини-панель у часов; двойной — большое окно. Если большое окно уже открыто
  /// (там может быть редактор), просто поднимаем его.
  @override
  void onTrayIconMouseDown() async {
    try {
      if (!mode.compact && await windowManager.isVisible() && !await windowManager.isMinimized()) {
        await mode.openFull();
        return;
      }
    } catch (_) {}
    await mode.onTrayClick();
  }

  @override
  void onTrayIconRightMouseDown() async {
    // Устройства звука могли поменяться: меню пересобираем перед показом.
    try {
      await _rebuild(refresh: true);
    } catch (_) {}
    await trayManager.popUpContextMenu();
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    final key = menuItem.key ?? '';
    if (key == _open) {
      showWindow();
    } else if (key == _revert) {
      controller.revert();
    } else if (key == _exit) {
      controller.quit();
    } else if (key == _volUp || key == _volDown) {
      final cur = controller.audioState(refresh: true).volume;
      if (cur == null) return;
      controller.setAudioVolume((cur + (key == _volUp ? 10 : -10)).clamp(0, 100));
      _rebuild();
    } else if (key.startsWith(_audio)) {
      controller.switchAudioDevice(key.substring(_audio.length));
    } else if (key.startsWith(_profile)) {
      final pr = controller.byId(key.substring(_profile.length));
      if (pr != null && controller.problems[pr.id] == null) controller.activate(pr);
    }
  }
}
