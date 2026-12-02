import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../actions/action.dart';
import '../engine/atomic_file.dart';
import '../engine/game_watcher.dart';
import '../engine/profile_runner.dart';
import '../engine/profile_store.dart';
import '../models/action_config.dart';
import '../models/profile.dart';
import '../platform/apis.dart';

/// Запросы к интерфейсу: диалоги и сообщения. UI слушает [AppController.requests].
sealed class UiRequest {}

/// «Профиль X не был отменён. Вернуть как было?»
class RecoverRequest extends UiRequest {
  RecoverRequest(this.profileName);
  final String profileName;
  final answer = Completer<bool>();
}

/// Игра закрылась: вернуть сразу или спросить.
class GameExitRequest extends UiRequest {
  GameExitRequest(this.profileName);
  final String profileName;
  final answer = Completer<bool>();
}

/// Список «что не получилось».
class ErrorsRequest extends UiRequest {
  ErrorsRequest(this.title, this.errors);
  final String title;
  final List<ActionError> errors;
}

/// Короткое сообщение (SnackBar).
class InfoRequest extends UiRequest {
  InfoRequest(this.message);
  final String message;
}

class AppSettings {
  const AppSettings({this.revertHotkey = '', this.askOnGameExit = false});

  /// Сочетание для «Вернуть как было».
  final String revertHotkey;

  /// false = вернуть сразу, true = спросить.
  final bool askOnGameExit;

  AppSettings copyWith({String? revertHotkey, bool? askOnGameExit}) =>
      AppSettings(revertHotkey: revertHotkey ?? this.revertHotkey, askOnGameExit: askOnGameExit ?? this.askOnGameExit);
}

const _revertKey = 'revert';

class AppController extends ChangeNotifier {
  AppController({
    required this.platforms,
    required Directory dataDir,
    required this.hotkeys,
    this.autostart,
    this.files,
    this.exePath = '',
    Sleeper? sleep,
    this.periodic,
  })  : _dir = dataDir,
        store = ProfileStore(dataDir),
        runner = ProfileRunner(platforms: platforms, dataDir: dataDir, sleep: sleep);

  final Platforms platforms;
  final HotkeyApi hotkeys;
  final AutostartApi? autostart;
  final FilePickerApi? files;
  final String exePath;
  final ProfileStore store;
  final ProfileRunner runner;
  final Directory _dir;
  /// Таймер опроса игры (в тестах подменяется).
  final PeriodicFactory? periodic;

  /// Выход из программы (закрыть окно и трей). Задаёт main.
  Future<void> Function()? onExit;

  List<Profile> profiles = const [];
  AppSettings settings = const AppSettings();

  /// Профиль, который сейчас применяется (индикатор на плитке).
  String? busyId;
  bool _revertBusy = false;
  bool get busy => busyId != null || _revertBusy;
  bool get reverting => _revertBusy;

  String? get activeId => runner.activeId;
  String? get activeName => runner.activeName;
  bool get isActive => runner.isActive;

  /// Профиль с игрой: вернётся сам.
  bool get activeAutoRevert => runner.autoRevert;

  /// Проблема профиля («Не найден exe игры») по id.
  Map<String, String> problems = {};

  /// Ошибки горячих клавиш: id профиля или 'revert' -> текст.
  Map<String, String> hotkeyErrors = {};

  GameWatcher? watcher;
  final _requests = StreamController<UiRequest>();
  Stream<UiRequest> get requests => _requests.stream;
  StreamSubscription<int>? _hkSub;
  var _ids = <int, String>{};
  var _disposed = false;

  File get _settingsFile => File('${_dir.path}${Platform.pathSeparator}settings.json');

  /// Показать запрос в интерфейсе (используют тесты).
  @visibleForTesting
  void emit(UiRequest r) => _requests.add(r);

  // ---------- запуск ----------

  Future<void> init() async {
    profiles = await store.load();
    await _loadSettings();
    _refreshProblems();
    notifyListeners();
    _hkSub = hotkeys.presses.listen(_onHotkey);
    await _applyHotkeys();
    final pending = await runner.pendingSession();
    if (pending != null) unawaited(_recoverDialog(pending.profileName));
  }

  Future<void> _recoverDialog(String name) async {
    final req = RecoverRequest(name);
    _requests.add(req);
    final yes = await req.answer.future;
    if (yes) {
      busyAction(() async {
        _showReport('Не всё удалось вернуть', await runner.recover());
      });
    } else {
      await runner.discardPending();
      notifyListeners();
    }
  }

  Future<void> _loadSettings() async {
    try {
      if (await _settingsFile.exists()) {
        final j = jsonDecode(await _settingsFile.readAsString()) as Map;
        settings = AppSettings(
          revertHotkey: (j['revertHotkey'] as String?) ?? '',
          askOnGameExit: (j['askOnGameExit'] as bool?) ?? false,
        );
      }
    } catch (_) {}
  }

  Future<void> _saveSettings() => writeAtomic(
      _settingsFile, jsonEncode({'revertHotkey': settings.revertHotkey, 'askOnGameExit': settings.askOnGameExit}));

  // ---------- профили ----------

  Profile? byId(String id) => profiles.where((p) => p.id == id).firstOrNull;

  String newId() => 'p${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';

  void _refreshProblems() {
    problems = {};
    for (final p in profiles) {
      final l = p.launch;
      if (l == null) continue;
      if ((l.kind == LaunchKind.exe || l.kind == LaunchKind.shortcut) && l.target.isNotEmpty) {
        if (!platforms.shell.fileExists(l.target)) {
          problems[p.id] = l.kind == LaunchKind.exe ? 'Не найден exe игры' : 'Не найден ярлык';
        }
      }
    }
  }

  /// Сохранить новый или изменённый профиль.
  Future<void> saveProfile(Profile p) async {
    final i = profiles.indexWhere((e) => e.id == p.id);
    profiles = [...profiles];
    if (i >= 0) {
      profiles[i] = p;
    } else {
      profiles.add(p);
    }
    await store.save(profiles);
    _refreshProblems();
    notifyListeners();
    await _applyHotkeys(announce: p);
  }

  Future<void> deleteProfile(String id) async {
    if (activeId == id) await revert();
    profiles = profiles.where((p) => p.id != id).toList();
    await store.save(profiles);
    _refreshProblems();
    notifyListeners();
    await _applyHotkeys();
  }

  /// Шаблон -> новый профиль со своим id.
  Future<void> addFromTemplate(Profile tpl) => saveProfile(Profile(
      id: newId(), name: tpl.name, icon: tpl.icon, color: tpl.color, hotkey: '', actions: tpl.actions));

  // ---------- применить / вернуть ----------

  /// Выполняет действие с индикатором «занято», ошибки не пробрасывает.
  Future<void> busyAction(Future<void> Function() body) async {
    _revertBusy = true;
    notifyListeners();
    try {
      await body();
    } finally {
      _revertBusy = false;
      notifyListeners();
    }
  }

  void _showReport(String title, RunReport r) {
    if (!r.ok && !_requests.isClosed) _requests.add(ErrorsRequest(title, r.errors));
  }

  Future<void> activate(Profile p) async {
    if (busy) return;
    busyId = p.id;
    notifyListeners();
    try {
      watcher?.stop();
      watcher = null;
      final report = await runner.activate(p);
      _showReport('«${p.name}»: что не получилось', report);
      _startWatcher();
    } finally {
      busyId = null;
      notifyListeners();
    }
  }

  void _startWatcher() {
    final t = runner.gameTarget;
    if (!runner.isActive || !runner.autoRevert || t == null) return;
    watcher = GameWatcher(
      target: t,
      listProcesses: platforms.process.list,
      periodic: periodic,
      onStarted: (pid) async {
        final r = await runner.applyPriority(pid);
        _showReport('Приоритет игры', r);
      },
      onExited: _onGameExit,
      onTimeout: () => _requests.add(InfoRequest(
          'Игра не запустилась за 3 минуты. Профиль остаётся активным — верни как было вручную.')),
    )..start();
  }

  Future<void> _onGameExit() async {
    if (!runner.isActive) return;
    if (settings.askOnGameExit) {
      final name = activeName ?? '';
      final req = GameExitRequest(name);
      _requests.add(req);
      if (!await req.answer.future) return;
    }
    await revert();
  }

  /// «Вернуть как было».
  Future<void> revert() async {
    if (_revertBusy || !runner.isActive) return;
    watcher?.stop();
    watcher = null;
    _revertBusy = true;
    notifyListeners();
    try {
      final name = activeName ?? '';
      final report = await runner.revert();
      _showReport('«$name»: что не вернулось', report);
    } finally {
      _revertBusy = false;
      notifyListeners();
    }
  }

  /// Выход из программы: сначала откат.
  Future<void> quit() async {
    try {
      watcher?.stop();
      if (runner.isActive) await runner.revert();
    } catch (_) {}
    await _hkSub?.cancel();
    await hotkeys.dispose();
    await onExit?.call();
  }

  // ---------- горячие клавиши ----------

  void _onHotkey(int id) {
    final t = _ids[id];
    if (t == null) return;
    if (t == _revertKey) {
      revert();
    } else {
      final p = byId(t);
      if (p != null && problems[p.id] == null) activate(p);
    }
  }

  /// Чужое сочетание в программе: текст ошибки или null.
  String? hotkeyConflict(String combo, {String? exceptProfileId, bool exceptRevert = false}) {
    if (combo.isEmpty) return null;
    if (!exceptRevert && settings.revertHotkey == combo) return 'Уже стоит на «Вернуть как было»';
    for (final p in profiles) {
      if (p.id != exceptProfileId && p.hotkey == combo) return 'Уже стоит на профиле «${p.name}»';
    }
    return null;
  }

  Future<void> _applyHotkeys({Profile? announce}) async {
    final map = <int, String>{};
    final ids = <int, String>{};
    var n = 1;
    if (settings.revertHotkey.isNotEmpty) {
      map[n] = settings.revertHotkey;
      ids[n++] = _revertKey;
    }
    for (final p in profiles) {
      if (p.hotkey.isEmpty) continue;
      map[n] = p.hotkey;
      ids[n++] = p.id;
    }
    _ids = ids;
    final failed = await hotkeys.setAll(map);
    hotkeyErrors = {
      for (final id in failed) ids[id]!: 'Сочетание ${map[id]} занято другой программой. Выбери другое.',
    };
    if (announce != null && hotkeyErrors.containsKey(announce.id) && !_disposed) {
      _requests.add(InfoRequest(hotkeyErrors[announce.id]!));
    }
    notifyListeners();
  }

  /// Задать сочетание «Вернуть». Текст ошибки или null.
  Future<String?> setRevertHotkey(String combo) async {
    final c = hotkeyConflict(combo, exceptRevert: true);
    if (c != null) return c;
    settings = settings.copyWith(revertHotkey: combo);
    await _saveSettings();
    await _applyHotkeys();
    return hotkeyErrors[_revertKey];
  }

  Future<void> setAskOnGameExit(bool ask) async {
    settings = settings.copyWith(askOnGameExit: ask);
    await _saveSettings();
    notifyListeners();
  }

  // ---------- автозапуск ----------

  bool get autostartEnabled => autostart?.isEnabled() ?? false;

  void setAutostart(bool on) {
    autostart?.setEnabled(on, exePath);
    notifyListeners();
  }

  // ---------- помощники для редактора ----------

  void openSettingsPage(String uri) => platforms.shell.open(uri);

  // После dispose асинхронные хвосты операций не должны падать.
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    watcher?.stop();
    _hkSub?.cancel();
    _requests.close();
    super.dispose();
  }
}
