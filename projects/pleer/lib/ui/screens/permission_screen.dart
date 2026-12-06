import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../state/permission.dart';
import '../widgets/blink.dart';
import '../widgets/dot_grid.dart';
import '../widgets/dot_text.dart';

class PermissionScreen extends ConsumerWidget {
  const PermissionScreen({super.key});

  // Сетка 9x7: «волна» из точек.
  static const _wave = {3, 12, 21, 20, 29, 38, 47, 56, 7, 16, 25, 34, 43, 41, 31, 50, 59, 61, 53, 45, 37, 28, 19};

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(accessProvider);
    final controller = ref.read(accessProvider.notifier);
    final denied = status == AccessStatus.denied || status == AccessStatus.permanentlyDenied;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const DotFrame(cols: 9, rows: 7, pitch: 12, lit: _wave),
                  const SizedBox(height: 32),
                  const DotMatrixText('НУЖЕН ДОСТУП К МУЗЫКЕ', pitch: 32 / 7, maxLines: 3, typewriter: true),
                  const SizedBox(height: 16),
                  Text(
                    'Волна играет файлы, которые лежат на телефоне. Она только читает музыку и ничего никуда не отправляет.',
                    style: mono(size: 14, color: WolnaColors.textDim, height: 1.5),
                  ),
                  if (denied) ...[
                    const SizedBox(height: 16),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(padding: EdgeInsets.only(top: 4), child: BlinkDot()),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'БЕЗ ДОСТУПА ВОЛНА НЕ НАЙДЁТ МУЗЫКУ',
                            style: mono(size: 13, weight: 500, letterSpacing: 13 * 0.04, color: WolnaColors.accent),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 32),
                  if (!denied)
                    SizedBox(width: double.infinity, child: FilledButton(onPressed: controller.request, child: const Text('РАЗРЕШИТЬ')))
                  else ...[
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: status == AccessStatus.permanentlyDenied ? controller.openSettings : controller.request,
                        child: const Text('ПОПРОБОВАТЬ СНОВА'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(onPressed: controller.openSettings, child: const Text('ОТКРЫТЬ НАСТРОЙКИ')),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
