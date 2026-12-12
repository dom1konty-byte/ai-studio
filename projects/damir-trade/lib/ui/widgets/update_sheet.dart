import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import '../../services/updater.dart';
import '../theme.dart';

/// Нижний лист «Доступна версия 1.0.N» с кнопкой «Обновить».
Future<void> showUpdateSheet(BuildContext context, UpdateController c) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: DisciploColors.background,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => UpdateSheet(controller: c),
  );
}

class UpdateSheet extends StatelessWidget {
  const UpdateSheet({super.key, required this.controller});
  final UpdateController controller;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) => _content(context),
        ),
      ),
    );
  }

  Widget _content(BuildContext context) {
    final c = controller;
    final dc = context.dc;
    final busy = c.phase == UpdatePhase.downloading;
    final needPerm = c.phase == UpdatePhase.needPermission;
    final failed = c.phase == UpdatePhase.error && c.error != null;
    final String text;
    if (needPerm) {
      text =
          'Разрешите приложению «Установку неизвестных приложений»: '
          'нажмите «Открыть настройку», включите переключатель и вернитесь.';
    } else if (failed) {
      text = c.error!;
    } else if (busy) {
      text = 'Скачиваю… ${(c.progress * 100).round()}%';
    } else if (c.isIos) {
      text = 'Обновление откроется в AltStore.';
    } else {
      text = 'Скачаю, проверю файл и открою установщик.';
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          c.info == null
              ? 'Обновление'
              : 'Доступна версия ${c.info!.version}',
          style: GoogleFonts.inter(
            fontSize: 22,
            fontWeight: FontWeight.w600,
            color: DisciploColors.text,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          text,
          style: TextStyle(
            fontSize: 14,
            color: failed ? dc.forbidden : dc.textSecondary,
          ),
        ),
        if (busy) ...[
          const SizedBox(height: 12),
          LinearProgressIndicator(
            key: const Key('update-progress'),
            value: c.progress > 0 ? c.progress : null,
          ),
        ],
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 50,
                child: OutlinedButton(
                  onPressed: busy ? null : () => Navigator.pop(context),
                  child: const Text('Позже'),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SizedBox(
                height: 50,
                child: FilledButton(
                  key: const Key('update-go'),
                  onPressed: busy
                      ? null
                      : (needPerm ? c.openPermissionSettings : c.install),
                  child: Text(
                    needPerm
                        ? 'Открыть настройку'
                        : (failed ? 'Повторить' : 'Обновить'),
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
