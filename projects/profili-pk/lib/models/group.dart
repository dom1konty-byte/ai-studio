import 'action_config.dart';

/// Вкладка-группа на главной: профили + «общие настройки вкладки».
class Group {
  const Group({
    required this.id,
    required this.name,
    this.icon = '🎮',
    this.color = 0xFF3F51B5,
    this.defaults = const [],
  });

  final String id;
  final String name;
  final String icon;
  final int color;

  /// Общие действия (без запуска): копируются в новый профиль вкладки.
  final List<ActionConfig> defaults;

  Group copyWith({String? name, String? icon, int? color, List<ActionConfig>? defaults}) => Group(
        id: id,
        name: name ?? this.name,
        icon: icon ?? this.icon,
        color: color ?? this.color,
        defaults: defaults ?? this.defaults,
      );

  factory Group.fromJson(Map<String, dynamic> j) => Group(
        id: j['id'] as String,
        name: (j['name'] as String?) ?? '',
        icon: (j['icon'] as String?) ?? '🎮',
        color: (j['color'] as int?) ?? 0xFF3F51B5,
        defaults: ((j['defaults'] as List?) ?? const [])
            .map((e) => ActionConfig.fromJson(Map<String, dynamic>.from(e as Map)))
            .whereType<ActionConfig>()
            .toList(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'icon': icon,
        'color': color,
        'defaults': defaults.map((a) => a.toJson()).toList(),
      };
}

const gamesGroupId = 'g-games';
const workGroupId = 'g-work';
const movieGroupId = 'g-movie';

/// Вкладка игр: на ней «Добавить игру».
bool isGamesGroup(Group g) => g.id == gamesGroupId || g.name.trim().toLowerCase() == 'игры';

/// Порядок действий в профиле.
const actionOrder = ['launch', 'display', 'power', 'closeApps', 'priority', 'audio', 'openApps', 'dnd'];

/// Заменить у профиля действия тех же типов, что в [defaults]; запуск не трогаем.
List<ActionConfig> applyDefaultsTo(List<ActionConfig> actions, List<ActionConfig> defaults) {
  final d = defaults.where((a) => a is! LaunchConfig).toList();
  final types = d.map((a) => a.type).toSet();
  final res = [...actions.where((a) => !types.contains(a.type)), ...d];
  res.sort((a, b) => actionOrder.indexOf(a.type).compareTo(actionOrder.indexOf(b.type)));
  return res;
}
