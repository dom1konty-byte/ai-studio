import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/pc.dart';
import '../services/app_services.dart';
import '../services/connection.dart';
import '../state/panel_controller.dart';
import '../theme.dart';
import '../widgets/offline_overlay.dart';
import '../widgets/page_dots.dart';
import '../widgets/status_bar.dart';
import 'buttons_page.dart';
import 'menu_screen.dart';
import 'panel_page.dart';
import 'settings_screen.dart';

/// Рабочая оболочка: строка состояния, страницы Панель ↔ Кнопки (свайп), точки, меню.
class Shell extends StatefulWidget {
  const Shell({super.key, required this.pc, required this.services, required this.onChangePc, required this.onLogout, this.connection});

  final PairedPc pc;
  final AppServices services;
  final VoidCallback onChangePc;
  final VoidCallback onLogout;

  /// Для тестов: готовое соединение.
  final PcConnection? connection;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  late final PcConnection _conn;
  late final PanelController _panel;
  late final PageController _pages;
  late int _page;
  StreamSubscription<String>? _errSub;
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    final s = widget.services;
    _page = s.settings.lastPage;
    _pages = PageController(initialPage: _page);
    _conn = widget.connection ?? PcConnection(pc: widget.pc, factory: s.transport, deviceName: s.deviceName);
    _panel = PanelController(connection: _conn, pcName: widget.pc.name, refresh: Duration(seconds: s.settings.refreshSeconds), now: s.now);
    s.settings.addListener(_onSettings);
    _errSub = _panel.errors.listen(_showError);
    _conn.start();
  }

  void _onSettings() => _panel.refresh = Duration(seconds: widget.services.settings.refreshSeconds);

  @override
  void dispose() {
    widget.services.settings.removeListener(_onSettings);
    _errSub?.cancel();
    _panel.dispose();
    _conn.dispose();
    _pages.dispose();
    super.dispose();
  }

  void _showError(String text) {
    _messenger.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 3)));
  }

  void _goto(int page) {
    _pages.animateToPage(page, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  Future<void> _openMenu() async {
    final choice = await Navigator.of(context).push<MenuChoice>(
      MaterialPageRoute(
        builder: (_) => MenuScreen(
          battery: widget.services.battery,
          now: widget.services.now,
          pcName: widget.pc.name,
          link: _conn.status,
          currentPage: _page,
        ),
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case MenuChoice.panel:
        _goto(0);
      case MenuChoice.buttons:
        _goto(1);
      case MenuChoice.settings:
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (ctx) => SettingsScreen(
              pc: widget.pc,
              settings: widget.services.settings,
              onChangePc: () {
                Navigator.of(ctx).pop();
                widget.onChangePc();
              },
              onLogout: () {
                Navigator.of(ctx).pop();
                widget.onLogout();
              },
            ),
          ),
        );
    }
  }

  Future<void> _power(String action) async {
    final confirm = await _panel.requestPower(action);
    if (confirm == null || !mounted) return;
    final name = widget.pc.name;
    final shutdown = action == 'shutdown';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => _ConfirmDialog(
        title: shutdown ? 'Выключить $name?' : 'Отправить $name в сон?',
        action: shutdown ? 'Выключить' : 'Сон',
        ttl: confirm.ttl,
      ),
    );
    if (ok == true) await _panel.confirmPower(confirm);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.services;
    return ScaffoldMessenger(
      key: _messenger,
      child: Scaffold(
        body: ListenableBuilder(
          listenable: _panel,
          builder: (context, _) {
            final link = _panel.link;
            final down = link == LinkStatus.offline || link == LinkStatus.unauthorized;
            return Column(
              children: [
                PanelStatusBar(battery: s.battery, now: s.now, pcName: widget.pc.name, link: link, onMenu: _openMenu, loading: _panel.loading),
                Expanded(
                  child: Stack(
                    children: [
                      PageView(
                        controller: _pages,
                        onPageChanged: (i) {
                          setState(() => _page = i);
                          s.settings.setLastPage(i);
                        },
                        children: [
                          PanelPage(controller: _panel, onPower: _power),
                          ButtonsPage(controller: _panel),
                        ],
                      ),
                      if (down)
                        Positioned.fill(
                          child: OfflineOverlay(pcName: widget.pc.name, link: link, onRetry: _panel.retry, onChangePc: widget.onChangePc),
                        ),
                    ],
                  ),
                ),
                PageDots(count: 2, index: _page),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Диалог подтверждения: «Отмена» (основная, слева) и красная кнопка действия. Сам закрывается через ttl.
class _ConfirmDialog extends StatefulWidget {
  const _ConfirmDialog({required this.title, required this.action, required this.ttl});

  final String title;
  final String action;
  final Duration ttl;

  @override
  State<_ConfirmDialog> createState() => _ConfirmDialogState();
}

class _ConfirmDialogState extends State<_ConfirmDialog> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.ttl, () {
      if (mounted) Navigator.of(context).pop(false);
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: C.tile,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 20, color: C.text)),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(child: SizedBox(height: 48, child: FilledButton(autofocus: true, onPressed: () => Navigator.pop(context, false), child: const Text('Отмена')))),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: C.error, foregroundColor: Colors.black),
                        onPressed: () => Navigator.pop(context, true),
                        child: Text(widget.action, maxLines: 1),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
