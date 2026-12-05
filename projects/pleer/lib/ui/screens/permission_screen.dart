import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../state/permission.dart';
import '../widgets/states.dart';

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
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Symbols.library_music_rounded, size: 64, weight: 300, color: WolnaColors.text),
                  const SizedBox(height: 24),
                  Text(
                    denied ? 'Без доступа Волна не найдёт музыку' : 'Нужен доступ к музыке',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Волна играет файлы, которые лежат на телефоне. Она только читает музыку и ничего никуда не отправляет.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16, color: WolnaColors.textDim),
                  ),
                  const SizedBox(height: 32),
                  if (!denied)
                    GlassButton(label: 'Разрешить', expand: true, onPressed: controller.request)
                  else ...[
                    GlassButton(
                      label: 'Попробовать снова',
                      expand: true,
                      onPressed: status == AccessStatus.permanentlyDenied ? controller.openSettings : controller.request,
                    ),
                    const SizedBox(height: 12),
                    GlassButton(label: 'Открыть настройки', expand: true, onPressed: controller.openSettings),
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
