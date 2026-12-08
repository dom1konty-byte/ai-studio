import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../data/crash_log.dart';
import '../../platform/platform.dart';
import '../../state/import.dart';
import '../../state/library.dart';
import '../../state/settings.dart';
import '../../update/update_state.dart';
import '../../update/updater.dart';
import '../routes.dart';
import '../widgets/collection_header.dart';
import '../widgets/states.dart';
import 'crash_screen.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final animations = ref.watch(animationsSettingProvider);
    final colorCovers = ref.watch(colorCoversProvider);
    final info = ref.watch(packageInfoProvider).value;
    final version = info == null ? appVersion : '${info.version} (${info.buildNumber})';
    final hasCrash = (ref.watch(crashLogTextProvider).value ?? '').isNotEmpty;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              children: [
                const BackBar(),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Align(alignment: Alignment.centerLeft, child: ScreenHeader(title: 'Настройки')),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView(
                    children: [
                      _SwitchRow(
                        title: 'Анимации',
                        subtitle: 'Мигание точки, переходы',
                        value: animations,
                        onChanged: ref.read(animationsSettingProvider.notifier).set,
                      ),
                      _SwitchRow(
                        title: 'Цветные обложки',
                        subtitle: 'Выключено: обложки чёрно-белые',
                        value: colorCovers,
                        onChanged: ref.read(colorCoversProvider.notifier).set,
                      ),
                      if (isIos)
                        InkWell(
                          splashFactory: NoSplash.splashFactory,
                          highlightColor: WolnaColors.surface,
                          onTap: () => addMusic(context, ref),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 64),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                              child: Row(
                                children: [
                                  Expanded(child: Text('Добавить музыку', style: rowTitleStyle)),
                                  const Icon(Symbols.add_sharp, size: 22, weight: 200, color: WolnaColors.textDim),
                                ],
                              ),
                            ),
                          ),
                        ),
                      InkWell(
                        splashFactory: NoSplash.splashFactory,
                        highlightColor: WolnaColors.surface,
                        onTap: () {
                          ref.read(libraryProvider.notifier).scan();
                          showInfo(context, 'Ищу музыку…');
                        },
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 64),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            child: Row(
                              children: [
                                Expanded(child: Text('Пересканировать музыку', style: rowTitleStyle)),
                                const Icon(Symbols.refresh_sharp, size: 22, weight: 200, color: WolnaColors.textDim),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (!isIos)
                      InkWell(
                        splashFactory: NoSplash.splashFactory,
                        highlightColor: WolnaColors.surface,
                        onTap: () async {
                          final outcome = await ref.read(updateProvider.notifier).check();
                          if (!context.mounted) return;
                          showInfo(
                            context,
                            switch (outcome) {
                              CheckOutcome.available => 'Есть обновление',
                              CheckOutcome.upToDate => 'У тебя последняя версия',
                              CheckOutcome.failed => 'Не удалось проверить',
                            },
                          );
                        },
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 64),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            child: Row(
                              children: [
                                Expanded(child: Text('Проверить обновления', style: rowTitleStyle)),
                                const Icon(Symbols.system_update_sharp, size: 22, weight: 200, color: WolnaColors.textDim),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (hasCrash)
                        InkWell(
                          splashFactory: NoSplash.splashFactory,
                          highlightColor: WolnaColors.surface,
                          onTap: () async {
                            await pushScreen(context, const CrashScreen());
                            ref.invalidate(crashLogTextProvider);
                          },
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 64),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                              child: Row(
                                children: [
                                  Expanded(child: Text('Отчёт о сбое', style: rowTitleStyle)),
                                  const Icon(Symbols.chevron_right_sharp, size: 22, weight: 200, color: WolnaColors.textDim),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Text('Волна · $version', style: dimStyle),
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
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 72),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: rowTitleStyle),
                    const SizedBox(height: 2),
                    Text(subtitle, style: dimStyle),
                  ],
                ),
              ),
              Switch(value: value, onChanged: onChanged),
            ],
          ),
        ),
      ),
    );
  }
}
