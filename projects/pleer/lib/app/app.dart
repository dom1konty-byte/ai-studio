import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/crash_log.dart';
import '../state/permission.dart';
import '../ui/routes.dart';
import '../ui/screens/crash_screen.dart';
import '../ui/screens/home_screen.dart';
import '../ui/screens/permission_screen.dart';
import '../ui/widgets/blink.dart';
import 'theme.dart';

class WolnaApp extends StatelessWidget {
  const WolnaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Волна',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      themeMode: ThemeMode.dark,
      darkTheme: buildTheme(),
      // Один общий тикер для мягко мигающих точек.
      builder: (context, child) => BlinkScope(
        // Крупный системный шрифт растёт не больше чем на 30%: вёрстка не ломается.
        child: MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: child ?? const SizedBox.shrink()),
      ),
      home: const _RootGate(),
    );
  }
}

/// Доступ выдан — библиотека, иначе экран разрешения. Проверяем заново при возврате из настроек.
class _RootGate extends ConsumerStatefulWidget {
  const _RootGate();

  @override
  ConsumerState<_RootGate> createState() => _RootGateState();
}

class _RootGateState extends ConsumerState<_RootGate> with WidgetsBindingObserver {
  bool _dismissed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ref.read(accessProvider.notifier).refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final body = switch (ref.watch(accessProvider)) {
      AccessStatus.granted => const HomeScreen(),
      AccessStatus.unknown => const Scaffold(body: SizedBox.shrink()),
      _ => const PermissionScreen(),
    };
    final hasCrash = (ref.watch(crashLogTextProvider).value ?? '').isNotEmpty;
    if (!hasCrash || _dismissed) return body;
    return Column(
      children: [
        Material(
          color: WolnaColors.surface,
          child: SafeArea(
            bottom: false,
            child: InkWell(
              onTap: () async {
                await pushScreen(context, const CrashScreen());
                ref.invalidate(crashLogTextProvider);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(
                  children: [
                    Expanded(child: Text('Был сбой — открыть отчёт', style: txt(size: 13))),
                    GestureDetector(
                      onTap: () => setState(() => _dismissed = true),
                      child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.close, size: 18)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Expanded(child: MediaQuery.removePadding(context: context, removeTop: true, child: body)),
      ],
    );
  }
}
