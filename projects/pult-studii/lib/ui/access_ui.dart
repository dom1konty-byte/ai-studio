// Доступ директора: карточки выбора.
import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import '../models/safety.dart';
import '../state/app_controller.dart';

/// Блок «Доступ директора»: две карточки-радио.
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
  ];

  Future<void> _pick(BuildContext context, AccessLevel level) async {
    final c = controller;
    if (level == c.accessLevel) return;
    await c.setAccessLevel(level);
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
                      color: level == current ? Rubka.primary : Rubka.bento),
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
