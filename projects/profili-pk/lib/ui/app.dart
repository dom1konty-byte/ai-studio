import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../state/app_controller.dart';
import 'home_screen.dart';
import 'theme.dart';

/// Корень приложения: тема, главная и показ диалогов по запросам контроллера.
class ProfiliApp extends StatefulWidget {
  const ProfiliApp({super.key, required this.controller});
  final AppController controller;

  @override
  State<ProfiliApp> createState() => _ProfiliAppState();
}

class _ProfiliAppState extends State<ProfiliApp> {
  final _nav = GlobalKey<NavigatorState>();
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  StreamSubscription<UiRequest>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.controller.requests.listen(_onRequest);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _onRequest(UiRequest r) async {
    final ctx = _nav.currentContext;
    if (ctx == null) return;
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
      case RecoverRequest():
        r.answer.complete(await _yesNo(ctx,
            title: 'Профиль не был отменён',
            text: 'Профиль «${r.profileName}» не был отменён. Вернуть как было?',
            yes: 'Вернуть',
            no: 'Нет, оставить'));
      case GameExitRequest():
        r.answer.complete(await _yesNo(ctx,
            title: 'Игра закрыта',
            text: 'Игра закрыта. Вернуть настройки, как было до профиля «${r.profileName}»?',
            yes: 'Вернуть',
            no: 'Пока оставить'));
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
        _ => kind,
      };

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Профили ПК',
      debugShowCheckedModeBanner: false,
      navigatorKey: _nav,
      scaffoldMessengerKey: _messenger,
      theme: buildTheme(),
      home: HomeScreen(controller: widget.controller),
    );
  }
}
