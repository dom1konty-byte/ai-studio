import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../platform/window_mode.dart';
import '../state/app_controller.dart';
import 'heavy_dialog.dart';
import 'home_screen.dart';
import 'mini_panel.dart';
import 'theme.dart';

/// Показ окна перед диалогом (окно может быть спрятано в трее). В тестах подменяется.
abstract class WindowPresenter {
  Future<void> bringToFront();
}

/// Корень приложения: тема, главная и показ диалогов по запросам контроллера.
class ProfiliApp extends StatefulWidget {
  const ProfiliApp({super.key, required this.controller, this.window, this.mode});
  final AppController controller;
  final WindowPresenter? window;

  /// Режим окна (мини-панель у часов); null — мини-панели нет.
  final WindowMode? mode;

  @override
  State<ProfiliApp> createState() => _ProfiliAppState();
}

class _ProfiliAppState extends State<ProfiliApp> {
  final _nav = GlobalKey<NavigatorState>();
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  StreamSubscription<UiRequest>? _sub;

  // Запросы, пришедшие до готовности навигатора, ждут первого кадра.
  final _early = <UiRequest>[];
  var _ready = false;
  // Диалоги идут по одному.
  Future<void> _chain = Future.value();

  @override
  void initState() {
    super.initState();
    _sub = widget.controller.requests.listen(_enqueue);
    WidgetsBinding.instance.addPostFrameCallback((_) => _markReady());
  }

  void _markReady() {
    if (!mounted) return;
    if (_nav.currentContext == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _markReady());
      return;
    }
    _ready = true;
    final queued = [..._early];
    _early.clear();
    queued.forEach(_enqueue);
  }

  void _enqueue(UiRequest r) {
    if (!_ready || _nav.currentContext == null) {
      _early.add(r);
      return;
    }
    _chain = _chain.then((_) async {
      try {
        await _onRequest(r);
      } catch (_) {
        try {
          _cancel(r);
        } catch (_) {}
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    for (final r in _early) {
      _cancel(r);
    }
    _early.clear();
    super.dispose();
  }

  Future<void> _onRequest(UiRequest r) async {
    if (_nav.currentContext == null) {
      _cancel(r);
      return;
    }
    // Окно может быть спрятано в трее: показываем только для диалогов (не для коротких сообщений).
    if (r is! InfoRequest) {
      try {
        // Диалог не помещается в мини-панель: сначала обычное окно.
        await widget.mode?.ensureFull();
        await widget.window?.bringToFront();
      } catch (_) {}
    }
    final ctx = _nav.currentContext;
    if (ctx == null || !ctx.mounted) {
      _cancel(r);
      return;
    }
    switch (r) {
      case InfoRequest():
        _messenger.currentState?.showSnackBar(SnackBar(content: Text(r.message), duration: const Duration(seconds: 8)));
      case ErrorsRequest():
        await showDialog<void>(
          context: ctx,
          builder: (dc) => AlertDialog(
            title: Text(r.title),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final e in r.errors)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text('• ${_kindName(e.kind)}: ${_clean(e.message)}'),
                    ),
                ]),
              ),
            ),
            actions: [FilledButton(onPressed: () => Navigator.pop(dc), child: const Text('Понятно'))],
          ),
        );
        if (!r.done.isCompleted) r.done.complete();
      case HeavyAppsRequest():
        final res = await showHeavyDialog(ctx,
            load: Future.value(r.apps),
            yes: 'Закрыть и играть',
            no: 'Играть так',
            closeWhen: r.answer.future,
            note: 'Закрываются мягко, как кнопкой «×» (несохранённое может потеряться). '
                'После игры запустятся снова.');
        if (!r.answer.isCompleted) r.answer.complete(res);
      case RecoverRequest():
        r.answer.complete(await _yesNo(ctx,
            title: 'Профиль не был отменён',
            text: 'Профиль «${r.profileName}» не был отменён. Вернуть как было?',
            yes: 'Вернуть',
            no: 'Нет, оставить'));
      case QuitRequest():
        r.answer.complete(await _yesNo(ctx,
            title: 'Выход из программы',
            text: 'Профиль «${r.profileName}» активен. Вернуть как было перед выходом?',
            yes: 'Да, вернуть',
            no: 'Нет, оставить как есть'));
      case GameExitRequest():
        r.answer.complete(await _yesNo(ctx,
            title: 'Игра закрыта',
            text: 'Игра закрыта. Вернуть настройки, как было до профиля «${r.profileName}»?',
            yes: 'Вернуть',
            no: 'Пока оставить'));
    }
  }

  void _cancel(UiRequest r) {
    switch (r) {
      case RecoverRequest():
        if (!r.answer.isCompleted) r.answer.complete(false);
      case GameExitRequest():
        if (!r.answer.isCompleted) r.answer.complete(false);
      case QuitRequest():
        if (!r.answer.isCompleted) r.answer.complete(false);
      case ErrorsRequest():
        if (!r.done.isCompleted) r.done.complete();
      case HeavyAppsRequest():
        if (!r.answer.isCompleted) r.answer.complete(null);
      case InfoRequest():
        break;
    }
  }

  Future<bool> _yesNo(BuildContext ctx,
      {required String title, required String text, required String yes, required String no}) async {
    final v = await showDialog<bool>(
      context: ctx,
      barrierDismissible: false,
      builder: (dc) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, false), child: Text(no)),
          FilledButton(onPressed: () => Navigator.pop(dc, true), child: Text(yes)),
        ],
      ),
    );
    return v ?? false;
  }

  static String _clean(String m) => m.replaceFirst(RegExp(r'^(Bad state|Exception|StateError): '), '');

  static String _kindName(String kind) => switch (kind) {
        'launch' => 'Запуск',
        'display' => 'Экран',
        'power' => 'Питание',
        'closeApps' => 'Закрытие программ',
        'priority' => 'Приоритет',
        'audio' => 'Звук',
        'revert' => 'Возврат',
        'app' => 'Программа',
        _ => kind,
      };

  /// Компактный режим: обычный экран остаётся в дереве (не теряет состояние), поверх — мини-панель.
  Widget _withCompact(Widget child) {
    final mode = widget.mode!;
    return ListenableBuilder(
      listenable: mode,
      builder: (context, _) => Stack(fit: StackFit.expand, children: [
        // Обычный экран не выбрасываем (редактор и выбор не теряются). В компактном режиме он
        // скрыт и считается на размере обычного окна, чтобы маленькое окно его не ломало.
        Offstage(
          offstage: mode.compact,
          child: TickerMode(
            enabled: !mode.compact,
            child: OverflowBox(
              alignment: Alignment.topLeft,
              minWidth: mode.compact ? 900 : null,
              maxWidth: mode.compact ? 900 : null,
              minHeight: mode.compact ? 600 : null,
              maxHeight: mode.compact ? 600 : null,
              child: child,
            ),
          ),
        ),
        if (mode.compact)
          Positioned.fill(
            child: HeroControllerScope.none(
              child: Navigator(
                key: const Key('compact-nav'),
                onGenerateRoute: (_) => PageRouteBuilder<void>(
                  pageBuilder: (_, __, ___) => MiniPanel(controller: widget.controller, mode: mode),
                ),
              ),
            ),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Профили ПК',
      debugShowCheckedModeBanner: false,
      navigatorKey: _nav,
      scaffoldMessengerKey: _messenger,
      theme: buildTheme(),
      builder: widget.mode == null ? null : (context, child) => _withCompact(child ?? const SizedBox.shrink()),
      home: HomeScreen(controller: widget.controller),
    );
  }
}
