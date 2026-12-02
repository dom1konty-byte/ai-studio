import '../models/action_config.dart';
import '../models/profile.dart';
import '../platform/apis.dart';

/// Краткая сводка действий профиля для плитки: «2560×1440 · 165 Гц · Наушники 40%».
String profileSummary(Profile p, Platforms pl) {
  final parts = <String>[];
  for (final a in p.actions) {
    switch (a) {
      case LaunchConfig():
        parts.add(switch (a.kind) {
          LaunchKind.steam => 'Steam',
          LaunchKind.epic => 'Epic',
          _ => 'Запуск',
        });
      case DisplayConfig():
        parts.add('${a.width}×${a.height} · ${a.hz} Гц');
      case PowerConfig():
        parts.add('Питание');
      case CloseAppsConfig():
        if (a.apps.isNotEmpty) parts.add('Закрыть: ${a.apps.length}');
      case PriorityConfig():
        if (a.high) parts.add('Приоритет');
      case AudioConfig():
        final name = a.deviceId.isEmpty ? 'Звук' : _deviceName(a.deviceId, pl);
        parts.add(a.volume == null ? name : '$name ${a.volume}%');
        if (a.micId.isNotEmpty) parts.add('Микрофон');
      case OpenAppsConfig():
        if (a.apps.isNotEmpty) parts.add('Открыть: ${a.apps.length}');
      case DndHintConfig():
        break;
      case HeavyCloseConfig():
        parts.add('Тяжёлые программы');
    }
  }
  return parts.isEmpty ? 'Без действий' : parts.join(' · ');
}

String _deviceName(String id, Platforms pl) {
  try {
    return pl.audio.devices().where((d) => d.id == id).firstOrNull?.name ?? 'Звук';
  } catch (_) {
    return 'Звук';
  }
}
