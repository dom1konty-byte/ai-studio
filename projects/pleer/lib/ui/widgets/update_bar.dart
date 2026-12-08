import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../platform/platform.dart';
import '../../update/update_state.dart';
import 'blink.dart';
import '../routes.dart';

/// Тонкая строка над мини-плеером: «Есть обновление ● Обновить».
class UpdateBar extends ConsumerWidget {
  const UpdateBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (isIos) return const SizedBox.shrink();
    final s = ref.watch(updateProvider);
    ref.listen(updateProvider.select((u) => u.message), (_, msg) {
      if (msg == null) return;
      showInfo(context, msg);
      ref.read(updateProvider.notifier).clearMessage();
    });
    if (!s.available) return const SizedBox.shrink();
    final String label;
    if (s.downloading) {
      final p = s.progress;
      label = p == null ? 'Скачиваю…' : 'Скачиваю ${(p * 100).round()}%';
    } else {
      label = 'Обновить';
    }
    return InkWell(
      splashFactory: NoSplash.splashFactory,
      highlightColor: WolnaColors.surface,
      onTap: s.downloading ? null : ref.read(updateProvider.notifier).install,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Text('Есть обновление', style: dimStyle),
              const SizedBox(width: 8),
              const BlinkDot(size: 6),
              const Spacer(),
              Text(label, style: txt(size: 12, weight: 500)),
            ],
          ),
        ),
      ),
    );
  }
}
