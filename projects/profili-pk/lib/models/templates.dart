import 'action_config.dart';
import 'group.dart';
import 'profile.dart';

// Готовые шаблоны. Разрешение и звук не заданы: пользователь выбирает в редакторе.
const highPerformanceGuid = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c';

List<Profile> profileTemplates() => const [
      Profile(
        id: 'tpl-game',
        name: 'Игра',
        icon: '🎮',
        color: 0xFF3F51B5,
        groupId: gamesGroupId,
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
        groupId: workGroupId,
        background: 'builtin:desk-night',
        accent: 0xFF4C8DFF,
        actions: [AudioConfig(), OpenAppsConfig(), DndHintConfig()],
      ),
      Profile(
        id: 'tpl-movie',
        name: 'Кино',
        icon: '🎬',
        color: 0xFF8E24AA,
        groupId: movieGroupId,
        background: 'builtin:cinema',
        accent: 0xFFE0463C,
        actions: [AudioConfig(volume: 40), DndHintConfig()],
      ),
    ];

/// Три вкладки по умолчанию. У «Игр» общие настройки как у шаблона игры.
List<Group> defaultGroups({bool withDefaults = true}) => [
      Group(
        id: gamesGroupId,
        name: 'Игры',
        icon: '🎮',
        color: 0xFFFF6A00,
        defaults: withDefaults
            ? const [
                PowerConfig(guid: highPerformanceGuid),
                CloseAppsConfig(),
                PriorityConfig(),
                DndHintConfig(),
              ]
            : const [],
      ),
      const Group(id: workGroupId, name: 'Работа', icon: '💼', color: 0xFF00897B),
      const Group(id: movieGroupId, name: 'Кино', icon: '🎬', color: 0xFF8E24AA),
    ];

/// Пустое состояние: вкладка «Игры» пустая, «Работа» и «Кино» с шаблонами.
List<Profile> startProfiles() => [for (final t in profileTemplates()) if (t.groupId != gamesGroupId) t];
