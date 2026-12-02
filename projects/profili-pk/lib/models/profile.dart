import 'action_config.dart';

class Profile {
  const Profile({
    required this.id,
    required this.name,
    this.icon = '🎮',
    this.color = 0xFF3F51B5,
    this.hotkey = '',
    this.actions = const [],
    this.groupId = '',
  });

  final String id;
  final String name;
  final String icon;

  /// ARGB.
  final int color;

  /// Например «Ctrl+Alt+1»; пусто = нет.
  final String hotkey;
  final List<ActionConfig> actions;

  /// Вкладка; пусто или неизвестная = первая вкладка.
  final String groupId;

  LaunchConfig? get launch => actions.whereType<LaunchConfig>().firstOrNull;

  /// Профиль с игрой откатывается сам после выхода из игры.
  bool get autoRevert => launch?.hasGame ?? false;

  Profile copyWith({String? name, String? icon, int? color, String? hotkey, List<ActionConfig>? actions, String? groupId}) => Profile(
        id: id,
        name: name ?? this.name,
        icon: icon ?? this.icon,
        color: color ?? this.color,
        hotkey: hotkey ?? this.hotkey,
        actions: actions ?? this.actions,
        groupId: groupId ?? this.groupId,
      );

  factory Profile.fromJson(Map<String, dynamic> j) => Profile(
        id: j['id'] as String,
        name: (j['name'] as String?) ?? '',
        icon: (j['icon'] as String?) ?? '🎮',
        color: (j['color'] as int?) ?? 0xFF3F51B5,
        hotkey: (j['hotkey'] as String?) ?? '',
        actions: ((j['actions'] as List?) ?? const [])
            .map((e) => ActionConfig.fromJson(Map<String, dynamic>.from(e as Map)))
            .whereType<ActionConfig>()
            .toList(),
        groupId: (j['groupId'] as String?) ?? '',
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'icon': icon,
        'color': color,
        'hotkey': hotkey,
        'actions': actions.map((a) => a.toJson()).toList(),
        'groupId': groupId,
      };
}
