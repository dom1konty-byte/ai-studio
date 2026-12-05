import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../state/library.dart';
import '../../state/settings.dart';
import '../routes.dart';
import '../widgets/glass_panel.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final animations = ref.watch(animationsSettingProvider);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Назад',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Symbols.arrow_back_rounded, weight: 300),
                      ),
                      const Text('Настройки', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w600)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  GlassPanel(
                    child: Column(
                      children: [
                        SwitchListTile(
                          title: const Text('Анимации'),
                          subtitle: const Text('Плывущий фон, переходы, отдача', style: dimStyle),
                          value: animations,
                          onChanged: ref.read(animationsSettingProvider.notifier).set,
                        ),
                        ListTile(
                          title: const Text('Пересканировать музыку'),
                          leading: const Icon(Symbols.refresh_rounded, weight: 300),
                          onTap: () {
                            ref.read(libraryProvider.notifier).scan();
                            showInfo(context, 'Ищу музыку…');
                          },
                        ),
                        const ListTile(
                          title: Text('О приложении'),
                          subtitle: Text('Волна', style: dimStyle),
                          trailing: Text(appVersion, style: dimStyle),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
