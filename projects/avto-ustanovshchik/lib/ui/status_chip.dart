import 'package:material_ui/material_ui.dart';

import '../core/installer.dart';

enum ChipKind { checking, waiting, running, done, already, failed, inList }

class StatusChip extends StatelessWidget {
  const StatusChip(this.kind, {super.key, this.tooltip});
  final ChipKind kind;
  final String? tooltip;

  static ChipKind? fromPhase(Phase p) => switch (p) {
        Phase.waiting => ChipKind.waiting,
        Phase.running => ChipKind.running,
        Phase.done => ChipKind.done,
        Phase.already => ChipKind.already,
        Phase.failed => ChipKind.failed,
      };

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final light = Theme.brightnessOf(context) == Brightness.light;
    // (текст, иконка, цвет текста, фон)
    final (label, icon, fg, bg) = switch (kind) {
      ChipKind.checking => ('Проверяю…', null, cs.onSurfaceVariant, cs.surfaceContainerHighest),
      ChipKind.waiting => (
          'ждёт', Icons.schedule,
          light ? const Color(0xFF566072) : cs.onSurfaceVariant,
          light ? const Color(0xFFEEF1F6) : cs.surfaceContainerHighest),
      ChipKind.running => (
          'ставится…', null,
          light ? const Color(0xFF2F5CB8) : cs.onPrimaryContainer,
          light ? const Color(0xFFE3EDFC) : cs.primaryContainer),
      ChipKind.done => (
          'установлена', Icons.check_circle,
          light ? const Color(0xFF1B6E2E) : cs.onTertiaryContainer,
          light ? const Color(0xFFE3F4E6) : cs.tertiaryContainer),
      ChipKind.already || ChipKind.inList => (
          kind == ChipKind.inList ? 'в списке' : 'уже стоит', Icons.task_alt,
          light ? const Color(0xFF0B6B7A) : cs.onSecondaryContainer,
          light ? const Color(0xFFDDF1F4) : cs.secondaryContainer),
      ChipKind.failed => (
          'ошибка', Icons.error_outline,
          light ? const Color(0xFFBA1A1A) : cs.onErrorContainer,
          light ? const Color(0xFFFDE7E7) : cs.errorContainer),
    };
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null)
          Icon(icon, size: 16, color: fg)
        else
          SizedBox.square(
              dimension: 16, child: CircularProgressIndicator(strokeWidth: 2, color: fg)),
        const SizedBox(width: 4),
        Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg)),
      ]),
    );
    return tooltip == null ? chip : Tooltip(message: tooltip!, child: chip);
  }
}
