import 'dart:async';

import '../services/updater.dart';
import '../widgets/update_dialog.dart';

import 'package:material_ui/material_ui.dart';

import '../models/pc.dart';
import '../services/app_services.dart';
import '../services/connection.dart';
import '../state/panel_controller.dart';
import '../state/weather_controller.dart';
import '../theme.dart';
import '../widgets/clock_overlay.dart';
import '../widgets/offline_overlay.dart';
import '../widgets/page_dots.dart';
import '../widgets/status_bar.dart';
import 'buttons_page.dart';
import 'panel_page.dart';
import 'settings_screen.dart';
import 'studio_page.dart';

/// Рабочая оболочка: строка состояния с шестерёнкой, 3 страницы свайпом (Главная, Кнопки, Студия), точки.
class Shell extends StatefulWidget {
  const Shell({
    super.key,
    required this.pc,
    required this.services,
    required this.onChangePc,
    required this.onLogout,
    this.connection,
  });

  final PairedPc pc;
  final AppServices services;
  final VoidCallback onChangePc;
  final VoidCallback onLogout;

  /// Для тестов: готовое соединение.
  final PcConnection? connection;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  late final PcConnection _conn;
  late final PanelController _panel;
  late final WeatherController _weather;
  late final PageController _pages;
  late int _page;
  late String _city;
  bool _clock = false;
  Timer? _idle;
  bool _foreground = true;
  StreamSubscription<String>? _errSub;
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    final s = widget.services;
    _page = s.settings.lastPage;
    _pages = PageController(initialPage: _page);
    _conn =
        widget.connection ??
        PcConnection(
          pc: widget.pc,
          factory: s.transport,
          deviceName: s.deviceName,
          discovery: s.discovery,
          onPcMoved: s.store.save,
        );
    _panel = PanelController(
      connection: _conn,
      refresh: Duration(seconds: s.settings.refreshSeconds),
      now: s.now,
    );
    _weather = WeatherController(
      service: s.weather,
      city: () => s.settings.city,
    );
    _city = s.settings.city;
    s.settings.addListener(_onSettings);
    _errSub = _panel.errors.listen(_showError);
    s.updates
      ?..addListener(_onUpdate)
      ..startPeriodic();
    _conn.start();
    _restartIdle();
    WidgetsBinding.instance.addObserver(this);
    final ls = WidgetsBinding.instance.lifecycleState;
    _foreground = ls == null || ls == AppLifecycleState.resumed;
    _applyWakelock();
  }

  /// Вместо сна — часы: wakelock держим, пока приложение на переднем плане.
  void _applyWakelock() {
    final a = widget.services.awake;
    if (_foreground && widget.services.settings.clockInsteadOfSleep) {
      a.enable();
    } else if (!_clock) {
      a.disable();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground && _clock) {
      // Ушли из приложения: снять и wakelock, и приглушение (часы остаются, при возврате включатся заново).
      widget.services.awake
        ..disable()
        ..undim();
      return;
    }
    if (_foreground && _clock) {
      widget.services.awake
        ..enable()
        ..dim();
      return;
    }
    _applyWakelock();
  }

  void _onSettings() {
    final st = widget.services.settings;
    _panel.refresh = Duration(seconds: st.refreshSeconds);
    _restartIdle();
    _applyWakelock();
    if (st.city != _city) {
      _city = st.city;
      _weather.cityChanged();
    }
  }

  /// Таймер бездействия: через N минут без касаний включает часы. Диалог/другой экран сверху — не включает.
  void _restartIdle() {
    _idle?.cancel();
    _idle = null;
    final min = widget.services.settings.idleMinutes;
    if (min == 0 || _clock) return;
    _idle = Timer(Duration(minutes: min), () {
      if (!mounted || _clock) return;
      if (ModalRoute.of(context)?.isCurrent ?? true) {
        setState(() => _clock = true);
      } else {
        _restartIdle();
      }
    });
  }

  void _openClock() {
    _idle?.cancel();
    setState(() => _clock = true);
  }

  void _closeClock() {
    if (!_clock) return;
    setState(() => _clock = false);
    _restartIdle();
  }

  @override
  void dispose() {
    _idle?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    if (!_clock) widget.services.awake.disable();
    widget.services.settings.removeListener(_onSettings);
    widget.services.updates
      ?..removeListener(_onUpdate)
      ..stop();
    _errSub?.cancel();
    _panel.dispose();
    _weather.dispose();
    _conn.dispose();
    _pages.dispose();
    super.dispose();
  }

  /// Нашлась новая сборка — один раз за запуск показываем диалог.
  void _onUpdate() {
    final u = widget.services.updates;
    final info = u?.info;
    if (u == null ||
        info == null ||
        u.phase != UpdatePhase.available ||
        u.promptedBuild == info.build ||
        !mounted) {
      return;
    }
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    u.promptedBuild = info.build;
    showDialog<void>(
      context: context,
      builder: (_) => UpdateDialog(controller: u),
    );
  }

  void _showError(String text) {
    _messenger.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(text), duration: const Duration(seconds: 3)),
      );
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (ctx) => SettingsScreen(
          pc: widget.pc,
          settings: widget.services.settings,
          updates: widget.services.updates,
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
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _restartIdle(),
      child: Stack(
        children: [
          ScaffoldMessenger(
            key: _messenger,
            child: Scaffold(
              body: Stack(
                children: [
                  Column(
                    children: [
                      // Строка состояния и оверлей перестраиваются только при смене связи/загрузки, а не на каждый stats.
                      _Select<(LinkStatus, bool)>(
                        listenable: _panel,
                        select: () => (_panel.link, _panel.loading),
                        builder: (context, v) => PanelStatusBar(
                          battery: s.battery,
                          now: s.now,
                          pcName: widget.pc.name,
                          link: v.$1,
                          mainPage: _page == 0,
                          loading: v.$2,
                        ),
                      ),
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
                                // Каждая страница слушает контроллер сама; PageView и оболочка на stats не перестраиваются.
                                ListenableBuilder(
                                  listenable: Listenable.merge([
                                    _panel,
                                    s.settings,
                                  ]),
                                  builder: (_, __) => PanelPage(
                                    controller: _panel,
                                    weather: _weather,
                                    city: () => s.settings.city,
                                    now: s.now,
                                    onPower: _power,
                                    showSeek: s.settings.showSeek,
                                    showSkip: s.settings.showSkip,
                                  ),
                                ),
                                ListenableBuilder(
                                  listenable: _panel,
                                  builder: (_, __) =>
                                      ButtonsPage(controller: _panel),
                                ),
                                ListenableBuilder(
                                  listenable: _panel,
                                  builder: (_, __) =>
                                      StudioPage(controller: _panel),
                                ),
                              ],
                            ),
                            Positioned.fill(
                              child: _Select<(LinkStatus, LinkProblem?)>(
                                listenable: _panel,
                                select: () => (_panel.link, _conn.problem),
                                builder: (context, v) {
                                  final down =
                                      v.$1 == LinkStatus.offline ||
                                      v.$1 == LinkStatus.unauthorized;
                                  if (!down) return const SizedBox.shrink();
                                  return OfflineOverlay(
                                    pcName: widget.pc.name,
                                    link: v.$1,
                                    problem: v.$2,
                                    onRetry: _panel.retry,
                                    onChangePc: widget.onChangePc,
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                      PageDots(count: 3, index: _page),
                    ],
                  ),
                  // Шестерёнка в углу строки состояния; зона нажатия 48×48 выходит за высоту строки.
                  Positioned(
                    top: 0,
                    right: 0,
                    width: 48,
                    height: 48,
                    child: Semantics(
                      button: true,
                      label: 'Настройки',
                      child: Tooltip(
                        message: 'Настройки',
                        child: InkResponse(
                          onTap: _openSettings,
                          radius: 26,
                          child: const Column(
                            children: [
                              SizedBox(
                                height: 30,
                                child: Center(
                                  child: Icon(
                                    Icons.settings_outlined,
                                    size: 20,
                                    color: C.muted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Луна (режим часов) левее шестерёнки, зона 48×48.
                  Positioned(
                    top: 0,
                    right: 48,
                    width: 48,
                    height: 48,
                    child: Semantics(
                      button: true,
                      label: 'Часы',
                      child: Tooltip(
                        message: 'Часы',
                        child: InkResponse(
                          onTap: _openClock,
                          radius: 26,
                          child: const Column(
                            children: [
                              SizedBox(
                                height: 30,
                                child: Center(
                                  child: Icon(
                                    Icons.bedtime_outlined,
                                    size: 20,
                                    color: C.muted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_clock)
            Positioned.fill(
              child: ClockOverlay(
                panel: _panel,
                weather: _weather,
                city: () => s.settings.city,
                battery: s.battery,
                awake: s.awake,
                keepAwake: _foreground && s.settings.clockInsteadOfSleep,
                now: s.now,
                onExit: _closeClock,
              ),
            ),
        ],
      ),
    );
  }
}

/// Перестраивает потомка, только когда выбранное значение изменилось (а не на каждое уведомление).
class _Select<T> extends StatefulWidget {
  const _Select({
    required this.listenable,
    required this.select,
    required this.builder,
  });

  final Listenable listenable;
  final T Function() select;
  final Widget Function(BuildContext context, T value) builder;

  @override
  State<_Select<T>> createState() => _SelectState<T>();
}

class _SelectState<T> extends State<_Select<T>> {
  late T _value;

  @override
  void initState() {
    super.initState();
    _value = widget.select();
    widget.listenable.addListener(_changed);
  }

  @override
  void didUpdateWidget(_Select<T> old) {
    super.didUpdateWidget(old);
    if (old.listenable != widget.listenable) {
      old.listenable.removeListener(_changed);
      widget.listenable.addListener(_changed);
    }
    _value = widget.select();
  }

  void _changed() {
    final v = widget.select();
    if (v != _value) setState(() => _value = v);
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _value);
}

/// Диалог подтверждения: «Отмена» (основная, слева) и красная кнопка действия. Сам закрывается через ttl.
class _ConfirmDialog extends StatefulWidget {
  const _ConfirmDialog({
    required this.title,
    required this.action,
    required this.ttl,
  });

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
    // Агент ждёт ttl; закрываемся на секунду раньше, чтобы не нажать «Выключить» по просроченному коду.
    final wait = widget.ttl - const Duration(seconds: 1);
    _timer = Timer(wait.isNegative ? Duration.zero : wait, () {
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
              Text(
                widget.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 20, color: C.text),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: FilledButton(
                        autofocus: true,
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Отмена'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: C.error,
                          foregroundColor: Colors.black,
                        ),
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
