import 'package:material_ui/material_ui.dart';

import '../services/connection.dart';
import '../theme.dart';

/// Серая панель с плашкой по центру: «Нет связи с <ПК>» + «Повторить» и «Сменить ПК».
class OfflineOverlay extends StatelessWidget {
  const OfflineOverlay({super.key, required this.pcName, required this.link, required this.onRetry, required this.onChangePc});

  final String pcName;
  final LinkStatus link;
  final VoidCallback onRetry;
  final VoidCallback onChangePc;

  @override
  Widget build(BuildContext context) {
    final unauthorized = link == LinkStatus.unauthorized;
    return ColoredBox(
      color: C.bg.withValues(alpha: 0.82),
      child: Center(
        child: Container(
          width: 340,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: C.tile, borderRadius: BorderRadius.circular(12), border: Border.all(color: C.track)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                unauthorized ? '$pcName не узнал это устройство' : 'Нет связи с $pcName',
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 18, color: C.text),
              ),
              const SizedBox(height: 4),
              Text(
                unauthorized ? 'Подключите телефон заново: PIN в значке агента у часов' : 'Проверьте, что ПК включён и в той же сети Wi-Fi',
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: C.muted),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  if (!unauthorized) ...[
                    Expanded(child: SizedBox(height: 48, child: FilledButton(onPressed: onRetry, child: const Text('Повторить')))),
                    const SizedBox(width: 8),
                  ],
                  Expanded(child: SizedBox(height: 48, child: OutlinedButton(onPressed: onChangePc, child: const Text('Сменить ПК', maxLines: 1)))),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
