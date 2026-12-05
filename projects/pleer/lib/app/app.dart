import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../state/cover.dart';
import '../state/permission.dart';
import '../state/player.dart';
import '../ui/screens/home_screen.dart';
import '../ui/screens/permission_screen.dart';
import '../ui/widgets/blob_background.dart';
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
      // Один фон на всё приложение, под навигатором.
      builder: (context, child) => Stack(
        fit: StackFit.expand,
        children: [
          // Перестраивается только фон, а не всё MaterialApp.
          Consumer(
            builder: (context, ref, _) =>
                BlobBackground(colors: ref.watch(blobColorsProvider), animate: ref.watch(animationsEnabledProvider)),
          ),
          if (child != null) child,
        ],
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
    return switch (ref.watch(accessProvider)) {
      AccessStatus.granted => const HomeScreen(),
      AccessStatus.unknown => const Scaffold(body: SizedBox.shrink()),
      _ => const PermissionScreen(),
    };
  }
}
