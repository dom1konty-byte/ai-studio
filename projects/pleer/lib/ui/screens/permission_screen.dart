import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../state/permission.dart';

class PermissionScreen extends ConsumerWidget {
  const PermissionScreen({super.key});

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
                  Text('Нужен доступ к музыке', style: titleStyle),
                  const SizedBox(height: 12),
                  Text(
                    'Волна играет файлы, которые лежат на телефоне. Она только читает музыку и ничего никуда не отправляет.',
                    style: txt(size: 14, color: WolnaColors.textDim, height: 1.5),
                  ),
                  if (denied) ...[
                    const SizedBox(height: 16),
                    Text('Без доступа Волна не найдёт музыку', style: txt(size: 14, weight: 500)),
                  ],
                  const SizedBox(height: 32),
                  if (!denied)
                    SizedBox(width: double.infinity, child: FilledButton(onPressed: controller.request, child: const Text('Разрешить')))
                  else ...[
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: status == AccessStatus.permanentlyDenied ? controller.openSettings : controller.request,
                        child: const Text('Попробовать снова'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: TextButton(onPressed: controller.openSettings, child: const Text('Открыть настройки')),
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
