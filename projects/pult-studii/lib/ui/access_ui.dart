// Доступ директора: карточки выбора, диалог полного доступа, красная плашка.
import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import '../models/safety.dart';
import '../services/rate_limit.dart';
import '../state/app_controller.dart';

const fullWarning =
    'Директор сможет делать на компьютере всё без вопросов. Ошибка или '
    'вредная инструкция в чужом файле может навредить. Включай только когда '
    'нужно.';

/// Варианты срока полного доступа (по умолчанию 1 ч).
const fullSpans = <(String, Duration)>[
  ('30 мин', Duration(minutes: 30)),
  ('1 ч', Duration(hours: 1)),
  ('2 ч', Duration(hours: 2)),
  ('4 ч', Duration(hours: 4)),
];

/// Диалог включения полного доступа. Вернёт выбранный срок или null.
Future<Duration?> showFullAccessDialog(BuildContext context) {
  return showDialog<Duration>(
    context: context,
    builder: (_) => const _FullDialog(),
  );
}

class _FullDialog extends StatefulWidget {
  const _FullDialog();

  @override
  State<_FullDialog> createState() => _FullDialogState();
}

class _FullDialogState extends State<_FullDialog> {
  Duration _span = const Duration(hours: 1);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const Key('full-dialog'),
      scrollable: true,
      title: const Text('Полный доступ'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(fullWarning, style: Rubka.body(size: 14, color: Rubka.error)),
          const SizedBox(height: 16),
          Text('На сколько включить:', style: Rubka.body(size: 14)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (label, d) in fullSpans)
                ChoiceChip(
                  label: Text(label),
                  selected: _span == d,
                  onSelected: (_) => setState(() => _span = d),
                ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
            key: const Key('full-cancel'),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Отмена')),
        FilledButton(
            key: const Key('full-enable'),
            onPressed: () => Navigator.of(context).pop(_span),
            child: const Text('Включить')),
      ],
    );
  }
}

/// Блок «Доступ директора»: три карточки-радио.
class AccessSection extends StatelessWidget {
  const AccessSection({super.key, required this.controller});

  final AppController controller;

  static const _items = <(AccessLevel, String, String)>[
    (
      AccessLevel.normal,
      'Обычный',
      'Директор работает только с проектами и безопасными командами. '
          'Всё остальное спросит у тебя.'
    ),
    (
      AccessLevel.install,
      'Всё с моим разрешением (советую)',
      'Директор может попросить сделать что угодно: поставить программу, '
          'открыть сайт, запустить команду. Ты видишь, что именно, и решаешь: '
          'разрешить, разрешить всегда или отказать. Опасное и самое опасное '
          'спрашивает отдельно и просит подтвердить.'
    ),
    (
      AccessLevel.full,
      'Полный доступ на время',
      'Директор делает всё без вопросов, пока не выйдет срок. Только самое '
          'опасное (форматирование дисков, реестр, удаление системных папок) '
          'всё равно спросит: нужно будет ввести ДА.'
    ),
  ];

  Future<void> _pick(BuildContext context, AccessLevel level) async {
    final c = controller;
    if (level == c.accessLevel) return;
    if (level != AccessLevel.full) {
      await c.setAccessLevel(level);
      return;
    }
    final span = await showFullAccessDialog(context);
    if (span != null) await c.enableFull(span);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final current = controller.accessLevel;
        return Column(
          key: const Key('access-section'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 16, bottom: 4),
              child: Text('Доступ директора',
                  style: Rubka.head(16, color: Rubka.ink)),
            ),
            for (final (level, title, text) in _items)
              Container(
                key: Key('access-${level.name}'),
                margin: const EdgeInsets.symmetric(vertical: 4),
                decoration: BoxDecoration(
                  color: level == current ? Rubka.selected : Rubka.bento,
                  border: Border.all(
                      color: level == current
                          ? Rubka.primary
                          : level == AccessLevel.full
                              ? Rubka.tagBadFg
                              : Rubka.bento),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => _pick(context, level),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                            level == current
                                ? Icons.radio_button_checked
                                : Icons.radio_button_unchecked,
                            color: level == current
                                ? Rubka.primary
                                : Rubka.ink2),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(title,
                                  style: Rubka.body(
                                      size: 14, weight: FontWeight.w600)),
                              const SizedBox(height: 2),
                              Text(text,
                                  style: Rubka.body(
                                      size: 13, color: Rubka.ink2)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Красная плашка «Полный доступ до HH:MM · Выключить» (пусто вне full).
class FullAccessBanner extends StatelessWidget {
  const FullAccessBanner({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final until = controller.fullUntil;
        if (controller.accessLevel != AccessLevel.full || until == null) {
          return const SizedBox.shrink();
        }
        return Container(
          key: const Key('full-banner'),
          height: 32,
          padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
          color: Rubka.error,
          child: Row(
            children: [
              const Icon(Icons.warning_amber, size: 16, color: Colors.white),
              const SizedBox(width: 8),
              Flexible(
                child: Text('Полный доступ до ${hhmm(until)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Rubka.body(size: 13, color: Colors.white)),
              ),
              const Text(' · ', style: TextStyle(color: Colors.white)),
              TextButton(
                key: const Key('full-off'),
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 28),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () =>
                    controller.setAccessLevel(AccessLevel.install),
                child: const Text('Выключить'),
              ),
            ],
          ),
        );
      },
    );
  }
}
