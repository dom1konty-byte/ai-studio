import 'package:material_ui/material_ui.dart';

import '../services/updater.dart';
import '../theme.dart';

/// Диалог «Доступно обновление»: кнопка «Обновить», прогресс загрузки, понятные ошибки.
class UpdateDialog extends StatelessWidget {
  const UpdateDialog({super.key, required this.controller});

  final UpdateController controller;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: C.tile,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: ListenableBuilder(
            listenable: controller,
            builder: (context, _) => _content(context),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context) {
    final c = controller;
    final build = c.info?.build;
    final busy = c.phase == UpdatePhase.downloading;
    final needPerm = c.phase == UpdatePhase.needPermission;
    final String text;
    if (needPerm) {
      text =
          'Чтобы поставить обновление, разреши этому приложению '
          '«Установку неизвестных приложений». Нажми «Открыть настройку», '
          'включи переключатель и вернись сюда.';
    } else if (c.phase == UpdatePhase.error && c.error != null) {
      text = c.error!;
    } else if (busy) {
      text = 'Скачиваю… ${(c.progress * 100).round()}%';
    } else {
      text = 'Новая сборка готова. Скачаю, проверю и открою установщик.';
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          build == null ? 'Обновление' : 'Доступно обновление (сборка $build)',
          style: const TextStyle(fontSize: 20, color: C.text),
        ),
        const SizedBox(height: 6),
        Text(
          text,
          style: TextStyle(
            fontSize: 13,
            color: c.phase == UpdatePhase.error ? C.error : C.muted,
          ),
        ),
        if (busy) ...[
          const SizedBox(height: 10),
          LinearProgressIndicator(
            key: const Key('update-progress'),
            value: c.progress > 0 ? c.progress : null,
            backgroundColor: C.track,
          ),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 48,
                child: OutlinedButton(
                  onPressed: busy ? null : () => Navigator.pop(context),
                  child: const Text('Позже'),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SizedBox(
                height: 48,
                child: FilledButton(
                  key: const Key('update-go'),
                  onPressed: busy
                      ? null
                      : (needPerm ? c.openPermissionSettings : c.install),
                  child: Text(
                    needPerm
                        ? 'Открыть настройку'
                        : (c.phase == UpdatePhase.error
                              ? 'Повторить'
                              : 'Обновить'),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
