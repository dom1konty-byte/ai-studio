import 'action_config.dart';
import 'profile.dart';

// Готовые шаблоны. Разрешение и звук не заданы: пользователь выбирает в редакторе.
const highPerformanceGuid = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c';

List<Profile> profileTemplates() => const [
      Profile(
        id: 'tpl-game',
        name: 'Игра',
        icon: '🎮',
        color: 0xFF3F51B5,
        actions: [
          PowerConfig(guid: highPerformanceGuid),
          CloseAppsConfig(),
          PriorityConfig(),
          DndHintConfig(),
        ],
      ),
      Profile(
        id: 'tpl-work',
        name: 'Работа',
        icon: '💼',
        color: 0xFF00897B,
        actions: [CloseAppsConfig(), DndHintConfig()],
      ),
      Profile(
        id: 'tpl-movie',
        name: 'Кино',
        icon: '🎬',
        color: 0xFF8E24AA,
        actions: [AudioConfig(volume: 40), DndHintConfig()],
      ),
    ];
