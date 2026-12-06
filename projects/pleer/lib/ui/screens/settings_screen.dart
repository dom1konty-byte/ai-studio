import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../state/library.dart';
import '../../state/settings.dart';
import '../routes.dart';
import '../widgets/states.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final animations = ref.watch(animationsSettingProvider);
    final colorCovers = ref.watch(colorCoversProvider);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: IconButton(
                    tooltip: 'Назад',
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Symbols.arrow_back_sharp, weight: 300),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Align(alignment: Alignment.centerLeft, child: ScreenHeader(title: 'НАСТРОЙКИ')),
                ),
                const SizedBox(height: 8),
                _SwitchRow(
                  title: 'АНИМАЦИИ',
                  subtitle: 'Мигание, печать текста, переходы',
                  value: animations,
                  onChanged: ref.read(animationsSettingProvider.notifier).set,
                ),
                _SwitchRow(
                  title: 'ЦВЕТНЫЕ ОБЛОЖКИ',
                  subtitle: 'Выключено: обложки чёрно-белые',
                  value: colorCovers,
                  onChanged: ref.read(colorCoversProvider.notifier).set,
                ),
                InkWell(
                  splashFactory: NoSplash.splashFactory,
                  highlightColor: WolnaColors.surface,
                  onTap: () {
                    ref.read(libraryProvider.notifier).scan();
                    showInfo(context, 'Ищу музыку…');
                  },
                  child: Container(
                    height: 64,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: WolnaColors.line))),
                    child: Row(
                      children: [
                        Expanded(child: Text('ПЕРЕСКАНИРОВАТЬ МУЗЫКУ', style: mono(size: 13, weight: 500, letterSpacing: 13 * 0.04))),
                        const Icon(Symbols.refresh_sharp, weight: 300, color: WolnaColors.textDim),
                      ],
                    ),
                  ),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Text('ВОЛНА · $appVersion', style: dimStyle),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({required this.title, required this.subtitle, required this.value, required this.onChanged});

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      splashFactory: NoSplash.splashFactory,
      highlightColor: WolnaColors.surface,
      onTap: () => onChanged(!value),
      child: Container(
        constraints: const BoxConstraints(minHeight: 72),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: WolnaColors.line))),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: mono(size: 13, weight: 500, letterSpacing: 13 * 0.04)),
                  const SizedBox(height: 4),
                  Text(subtitle, style: dimStyle),
                ],
              ),
            ),
            Switch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}
