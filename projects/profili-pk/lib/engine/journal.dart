import 'dart:convert';
import 'dart:io';

import '../models/action_config.dart';
import 'atomic_file.dart';

enum EntryStatus { applying, applied, failed, reverted }

class JournalEntry {
  JournalEntry({required this.config, required this.before, this.status = EntryStatus.applying});
  final ActionConfig config;
  final Map<String, dynamic> before;
  EntryStatus status;

  Map<String, dynamic> toJson() => {'config': config.toJson(), 'before': before, 'status': status.name};

  static JournalEntry? fromJson(Map<String, dynamic> j) {
    final c = ActionConfig.fromJson(Map<String, dynamic>.from(j['config'] as Map));
    if (c == null) return null;
    return JournalEntry(
      config: c,
      before: Map<String, dynamic>.from(j['before'] as Map),
      status: EntryStatus.values.firstWhere((s) => s.name == j['status'], orElse: () => EntryStatus.applying),
    );
  }
}

/// Журнал активного профиля (session.json).
class Session {
  Session({required this.profileId, required this.profileName, required this.autoRevert, DateTime? startedAt})
      : startedAt = startedAt ?? DateTime.now();
  final String profileId;
  final String profileName;
  final bool autoRevert;
  final DateTime startedAt;
  final entries = <JournalEntry>[];

  /// Снимок общего списка закрытия на момент применения (null — журнал старого формата).
  List<AppEntry>? sharedClose;

  /// Лаунчер, который профиль должен закрыть после игры ('steam' или 'epic'); null — не трогать.
  String? launcher;

  /// Лаунчер уже работал до профиля (тогда после игры его не закрываем).
  bool launcherWasRunning = true;

  /// Процесс игры профиля (для проверки перед закрытием лаунчера).
  String gameExe = '';
  String gameFolder = '';

  Map<String, dynamic> toJson() => {
        if (sharedClose != null) 'sharedClose': [for (final a in sharedClose!) {'exe': a.exe, 'force': a.force}],
        if (launcher != null) 'launcher': launcher,
        if (launcher != null) 'launcherWasRunning': launcherWasRunning,
        if (launcher != null && gameExe.isNotEmpty) 'gameExe': gameExe,
        if (launcher != null && gameFolder.isNotEmpty) 'gameFolder': gameFolder,
        'profileId': profileId,
        'profileName': profileName,
        'autoRevert': autoRevert,
        'startedAt': startedAt.toIso8601String(),
        'entries': entries.map((e) => e.toJson()).toList(),
      };

  static Session fromJson(Map<String, dynamic> j) {
    final s = Session(
      profileId: j['profileId'] as String,
      profileName: (j['profileName'] as String?) ?? '',
      autoRevert: (j['autoRevert'] as bool?) ?? false,
      startedAt: DateTime.tryParse((j['startedAt'] as String?) ?? ''),
    );
    final l = j['launcher'];
    if (l == 'steam' || l == 'epic') s.launcher = l as String;
    s.launcherWasRunning = j['launcherWasRunning'] != false;
    s.gameExe = (j['gameExe'] as String?) ?? '';
    s.gameFolder = (j['gameFolder'] as String?) ?? '';
    final sc = j['sharedClose'];
    if (sc is List) {
      s.sharedClose = [
        for (final e in sc)
          if (e is Map && e['exe'] is String) AppEntry(exe: e['exe'] as String, force: e['force'] == true),
      ];
    }
    for (final e in (j['entries'] as List?) ?? const []) {
      final entry = JournalEntry.fromJson(Map<String, dynamic>.from(e as Map));
      if (entry != null) s.entries.add(entry);
    }
    return s;
  }
}

class Journal {
  Journal(Directory dir) : file = File('${dir.path}${Platform.pathSeparator}session.json');
  final File file;

  Future<void> save(Session s) => writeAtomic(file, jsonEncode(s.toJson()));

  /// Найден повреждённый журнал (сбрасывается через [takeCorrupt]).
  bool _corrupt = false;

  bool takeCorrupt() {
    final v = _corrupt;
    _corrupt = false;
    return v;
  }

  /// Битый журнал: переименовываем в session.json.bad-<время>, запуск не блокируем.
  Future<Session?> load() async {
    try {
      if (!await file.exists()) return null;
      return Session.fromJson(Map<String, dynamic>.from(jsonDecode(await file.readAsString()) as Map));
    } catch (_) {
      _corrupt = true;
      try {
        await file.rename('${file.path}.bad-${fileStamp()}');
      } catch (_) {}
      return null;
    }
  }

  Future<void> clear() async {
    if (await file.exists()) await file.delete();
  }
}
