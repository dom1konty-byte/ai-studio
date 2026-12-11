class ChecklistItem {
  const ChecklistItem({
    this.id,
    required this.text,
    this.group = '',
    this.sortOrder = 0,
    this.enabled = true,
  });

  final int? id;
  final String text;
  final String group;
  final int sortOrder;
  final bool enabled;

  ChecklistItem copyWith({
    int? id,
    String? text,
    String? group,
    int? sortOrder,
    bool? enabled,
  }) =>
      ChecklistItem(
        id: id ?? this.id,
        text: text ?? this.text,
        group: group ?? this.group,
        sortOrder: sortOrder ?? this.sortOrder,
        enabled: enabled ?? this.enabled,
      );

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'text': text,
        'grp': group,
        'sort_order': sortOrder,
        'enabled': enabled ? 1 : 0,
      };

  factory ChecklistItem.fromMap(Map<String, Object?> m) => ChecklistItem(
        id: m['id'] as int?,
        text: m['text'] as String,
        group: (m['grp'] as String?) ?? '',
        sortOrder: (m['sort_order'] as num?)?.toInt() ?? 0,
        enabled: (m['enabled'] as num?) != 0,
      );
}

class ChecklistState {
  const ChecklistState({
    required this.isEmpty,
    required this.canEnter,
    required this.missing,
  });

  /// Нет ни одного включённого пункта.
  final bool isEmpty;
  final bool canEnter;

  /// Невыполненные включённые пункты в порядке списка.
  final List<ChecklistItem> missing;
}

/// [checked] — индексы (в [items]) отмеченных пунктов.
ChecklistState evaluateChecklist(
    List<ChecklistItem> items, Set<int> checked) {
  final missing = <ChecklistItem>[];
  var active = 0;
  for (var k = 0; k < items.length; k++) {
    final it = items[k];
    if (!it.enabled) continue;
    active++;
    if (!checked.contains(k)) missing.add(it);
  }
  return ChecklistState(
    isEmpty: active == 0,
    canEnter: active > 0 && missing.isEmpty,
    missing: missing,
  );
}

/// Группы включённых пунктов в порядке первого появления.
Map<String, List<ChecklistItem>> groupChecklist(List<ChecklistItem> items) {
  final out = <String, List<ChecklistItem>>{};
  for (final it in items.where((e) => e.enabled)) {
    out.putIfAbsent(it.group, () => []).add(it);
  }
  return out;
}
