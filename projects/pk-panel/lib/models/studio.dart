/// Данные вкладки «Студия»: сборки GitHub, проекты, ИИ-сессии. Только просмотр.
class GhRun {
  const GhRun({
    required this.project,
    required this.name,
    required this.branch,
    required this.status,
    this.conclusion,
    this.startedAt,
    this.updatedAt,
  });

  final String project;
  final String name;
  final String branch;

  /// queued | in_progress | completed
  final String status;

  /// success | failure | cancelled | …; пока идёт — null.
  final String? conclusion;
  final DateTime? startedAt;
  final DateTime? updatedAt;

  bool get running => status != 'completed';
  bool get success => status == 'completed' && conclusion == 'success';
  bool get failed =>
      status == 'completed' &&
      (conclusion == 'failure' ||
          conclusion == 'timed_out' ||
          conclusion == 'cancelled' ||
          conclusion == 'startup_failure');
}

class StudioProject {
  const StudioProject({
    required this.slug,
    required this.name,
    required this.stage,
    required this.waitingYes,
  });
  final String slug;
  final String name;
  final String stage;
  final bool waitingYes;
}

class StudioSession {
  const StudioSession({
    required this.project,
    required this.title,
    required this.where,
    required this.activeMinutes,
    this.idleMinutes = 0,
  });

  /// slug проекта.
  final String project;

  /// Начало первого сообщения сессии (до 60 символов), может быть пустым.
  final String title;

  /// «pc» — Claude Code на ПК.
  final String where;

  /// Сколько минут идёт сессия.
  final int activeMinutes;

  /// Сколько минут назад была последняя запись; 0–1 — идёт прямо сейчас.
  final int idleMinutes;

  String get whereLabel => switch (where) {
    'pc' => 'Claude Code на ПК',
    'cloud' => 'облако',
    _ => where,
  };
}

class StudioState {
  const StudioState({
    this.ghOk = true,
    this.ghError,
    this.runs = const [],
    this.projects = const [],
    this.sessions = const [],
  });

  final bool ghOk;
  final String? ghError;
  final List<GhRun> runs;
  final List<StudioProject> projects;
  final List<StudioSession> sessions;

  factory StudioState.fromJson(Map<String, Object?> j) {
    String str(Object? v) => v is String ? v : '';
    Map<String, Object?> asMap(Object? v) =>
        v is Map ? v.cast<String, Object?>() : const {};
    List<Map<String, Object?>> maps(Object? v) => v is List
        ? [
            for (final e in v)
              if (e is Map) e.cast<String, Object?>(),
          ]
        : const [];
    final gh = asMap(j['gh']);
    return StudioState(
      ghOk: gh['ok'] != false,
      ghError: gh['error'] is String ? gh['error']! as String : null,
      runs: [
        for (final r in maps(gh['runs']))
          GhRun(
            project: str(r['project']),
            name: str(r['name']),
            branch: str(r['branch']),
            status: str(r['status']),
            conclusion: r['conclusion'] is String
                ? r['conclusion']! as String
                : null,
            startedAt: DateTime.tryParse(str(r['startedAt'])),
            updatedAt: DateTime.tryParse(str(r['updatedAt'])),
          ),
      ],
      projects: [
        for (final p in maps(j['projects']))
          StudioProject(
            slug: str(p['slug']),
            name: str(p['name']),
            stage: str(p['stage']),
            waitingYes: p['waitingYes'] == true,
          ),
      ],
      sessions: [
        for (final s in maps(j['sessions']))
          StudioSession(
            project: str(s['project']),
            title: str(s['title']),
            where: str(s['where']),
            activeMinutes: s['activeMinutes'] is num
                ? (s['activeMinutes']! as num).round()
                : 0,
            idleMinutes: s['idleMinutes'] is num
                ? (s['idleMinutes']! as num).round()
                : 0,
          ),
      ],
    );
  }
}

/// «2 мин», «14 мин назад», «3 ч назад», «вчера», «5 дн назад».
String ago(DateTime? t, DateTime now, {bool suffix = true}) {
  if (t == null) return '';
  final d = now.toUtc().difference(t.toUtc());
  final tail = suffix ? ' назад' : '';
  if (d.inMinutes < 1) return suffix ? 'только что' : '1 мин';
  if (d.inMinutes < 60) return '${d.inMinutes} мин$tail';
  if (d.inHours < 24) return '${d.inHours} ч$tail';
  if (d.inHours < 48) return 'вчера';
  return '${d.inDays} дн$tail';
}
