import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Color;

import '../actions/action.dart';
import '../engine/atomic_file.dart';
import '../engine/game_watcher.dart';
import '../engine/journal.dart';
import '../engine/profile_runner.dart';
import '../engine/profile_store.dart';
import '../models/group.dart';
import '../models/templates.dart';
import '../engine/quit_command.dart';
import '../models/action_config.dart';
import '../models/profile.dart';
import '../platform/apis.dart';
import '../platform/game_scan.dart';
import '../platform/installed_apps.dart';
import '../platform/proc_match.dart' show normPath;
import '../actions/close_apps_action.dart' show CloseAppsAction, isProtectedProc;
import '../core/pc_checks.dart';
import '../platform/heavy_apps.dart';
import '../platform/open_whitelist.dart';
import '../platform/safe_paths.dart';
import '../platform/steam_parser.dart' show isSafeSteamId;
import '../core/accent.dart';
import '../core/update.dart';
import 'accent_decoder.dart';
import 'cover_service.dart';
import 'update_network.dart';
import 'package:flutter/painting.dart' show FileImage, ImageProvider, ResizeImage;

/// Сколько раз пробуем скачать фон и логотип игры.
const artMaxTries = 3;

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

/// Выход из программы при активном профиле: вернуть как было?
class QuitRequest extends UiRequest {
  QuitRequest(this.profileName);
  final String profileName;
  final answer = Completer<bool>();
}

/// Список «что не получилось».
class ErrorsRequest extends UiRequest {
  ErrorsRequest(this.title, this.errors);
  final String title;
  final List<ActionError> errors;

  /// Интерфейс завершает, когда пользователь закрыл окно со списком.
  final done = Completer<void>();
}

/// «Что съедает компьютер» перед игрой: ответ — выбранные программы или null («Играть так»).
class HeavyAppsRequest extends UiRequest {
  HeavyAppsRequest(this.apps);
  final List<HeavyApp> apps;
  final answer = Completer<List<HeavyApp>?>();
}

/// Короткое сообщение (SnackBar).
class InfoRequest extends UiRequest {
  InfoRequest(this.message);
  final String message;
}

class AppSettings {
  const AppSettings({
    this.revertHotkey = '',
    this.askOnGameExit = false,
    this.lastUpdateCheck,
    this.lastGroupId = '',
    this.closeAll = const [],
    this.minimizeToTray = true,
    this.gamesOffered = false,
    this.workMigrated = false,
    this.closeMigrated = false,
    this.discordMigrated = false,
    this.discordMigrateTries = 0,
    this.workMigrateTries = 0,
    this.artTries = const {},
    this.artVersion = '',
    this.smoothTransitions = true,
    this.bgMigrated = false,
    this.hintShown = 0,
  });

  /// Сколько раз пробовали скачать фон и логотип игры (профиль -> попытки, максимум [artMaxTries]).
  final Map<String, int> artTries;

  /// Версия программы, при которой считались попытки (при смене счётчик сбрасывается).
  final String artVersion;

  /// Плавные переходы (кросс-фейд фона, наведение на карточку); выкл = без анимаций.
  final bool smoothTransitions;

  /// Одноразовое назначение встроенных фонов существующим «Работа»/«Кино» выполнено.
  final bool bgMigrated;

  /// Сколько раз показана подсказка про двойной клик и перетаскивание (максимум 3).
  final int hintShown;

  /// Последняя открытая вкладка.
  final String lastGroupId;

  /// Последняя удачная проверка обновлений.
  final DateTime? lastUpdateCheck;

  /// Сочетание для «Вернуть как было».
  final String revertHotkey;

  /// false = вернуть сразу, true = спросить.
  final bool askOnGameExit;

  /// Программы, которые закрываются при запуске любого профиля.
  final List<AppEntry> closeAll;

  /// Сворачивать окно в трей при запуске профиля.
  final bool minimizeToTray;

  /// Окно «Найденные игры» уже предлагалось при первом открытии пустой вкладки «Игры».
  final bool gamesOffered;

  /// Одноразовая миграция 1.3.0 профиля «Работа» выполнена.
  final bool workMigrated;

  /// Одноразовая миграция 1.3.1: «Закрыть их после «Вернуть»» включено у существующих профилей.
  final bool closeMigrated;

  /// Одноразовая миграция 1.8.0: Discord добавлен в «Открыть программы» существующих игровых профилей.
  final bool discordMigrated;

  /// Сколько раз миграция Discord не увидела ни одной установленной программы (максимум 3).
  final int discordMigrateTries;

  /// Сколько раз миграция «Работы» не нашла ни одной установленной программы (максимум 3).
  final int workMigrateTries;

  AppSettings copyWith({
    String? revertHotkey,
    bool? askOnGameExit,
    DateTime? lastUpdateCheck,
    String? lastGroupId,
    List<AppEntry>? closeAll,
    bool? minimizeToTray,
    bool? gamesOffered,
    bool? workMigrated,
    bool? closeMigrated,
    bool? discordMigrated,
    int? discordMigrateTries,
    int? workMigrateTries,
    Map<String, int>? artTries,
    String? artVersion,
    bool? smoothTransitions,
    bool? bgMigrated,
    int? hintShown,
  }) =>
      AppSettings(
        lastGroupId: lastGroupId ?? this.lastGroupId,
        revertHotkey: revertHotkey ?? this.revertHotkey,
        askOnGameExit: askOnGameExit ?? this.askOnGameExit,
        lastUpdateCheck: lastUpdateCheck ?? this.lastUpdateCheck,
        closeAll: closeAll ?? this.closeAll,
        minimizeToTray: minimizeToTray ?? this.minimizeToTray,
        gamesOffered: gamesOffered ?? this.gamesOffered,
        workMigrated: workMigrated ?? this.workMigrated,
        closeMigrated: closeMigrated ?? this.closeMigrated,
        discordMigrated: discordMigrated ?? this.discordMigrated,
        discordMigrateTries: discordMigrateTries ?? this.discordMigrateTries,
        workMigrateTries: workMigrateTries ?? this.workMigrateTries,
        artTries: artTries ?? this.artTries,
        artVersion: artVersion ?? this.artVersion,
        smoothTransitions: smoothTransitions ?? this.smoothTransitions,
        bgMigrated: bgMigrated ?? this.bgMigrated,
        hintShown: hintShown ?? this.hintShown,
      );
}

/// Снимок состояния звука (см. [AppController.audioState]).
class AudioState {
  const AudioState(this.devices, this.currentId, this.volume);
  final List<AudioDevice> devices;
  final String? currentId;
  final int? volume;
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
    UpdateNetwork? updateNetwork,
    CoverNetwork? coverNetwork,
    Directory? updateRoot,
    DateTime Function()? clock,
    this.launchInstaller,
    this.migrateWork = true,
  })  : _dir = dataDir,
        _sleepFn = sleep ?? ((d) => Future<void>.delayed(d)),
        updateNetwork = updateNetwork ?? HttpUpdateNetwork(version: appVersion),
        updateRoot = updateRoot ?? Directory.systemTemp,
        _clock = clock ?? DateTime.now,
        store = ProfileStore(dataDir),
        covers = CoverStore(Directory('${dataDir.path}${Platform.pathSeparator}covers')),
        coverService = CoverService(coverNetwork ?? HttpCoverNetwork()),
        runner = ProfileRunner(platforms: platforms, dataDir: dataDir, sleep: sleep) {
    runner.profileLookup = byId;
    runner.sharedClose = () => settings.closeAll;
  }

  final Platforms platforms;
  final HotkeyApi hotkeys;
  final AutostartApi? autostart;
  final FilePickerApi? files;
  final String exePath;
  final ProfileStore store;
  final CoverStore covers;
  final CoverService coverService;

  /// Растёт при замене файла обложки: плитки перечитывают картинку.
  int coverRev = 0;
  final ProfileRunner runner;
  final Directory _dir;
  final Sleeper _sleepFn;
  final UpdateNetwork updateNetwork;

  /// Где создаётся своя подпапка для скачанного установщика (по умолчанию — временная папка).
  final Directory updateRoot;
  final DateTime Function() _clock;

  /// Запуск установщика (в тестах подменяется).
  final Future<void> Function(String exe, List<String> args)? launchInstaller;
  /// Одноразовая миграция профиля «Работа» при первом запуске 1.3.0 (тесты могут отключить).
  final bool migrateWork;

  /// Таймер опроса игры (в тестах подменяется).
  final PeriodicFactory? periodic;

  /// Выход из программы (закрыть окно и трей). Задаёт main.
  Future<void> Function()? onExit;

  /// Спрятать окно в трей (после запуска профиля). Задаёт main; в тестах подменяется.
  Future<void> Function()? hideWindow;

  /// Показать окно из трея перед вопросом или списком ошибок. Задаёт main; в тестах подменяется.
  Future<void> Function()? showWindow;

  /// Сколько ждать ответа в окне «Что съедает компьютер» (потом «Играть так»).
  Duration heavyTimeout = const Duration(seconds: 30);

  /// Настройки и профили загружены (init завершил чтение).
  bool loaded = false;

  List<Profile> profiles = const [];
  List<Group> groups = defaultGroups();
  AppSettings settings = const AppSettings();

  /// Профиль, который сейчас применяется (индикатор на плитке).
  String? busyId;
  bool _revertBusy = false;
  bool _recoverPending = false;
  bool _quitting = false;
  bool _revertAfterActivate = false;
  bool _hotkeysClosed = false;
  var _watchGen = 0;
  Future<void> _hkChain = Future.value();
  final _tracked = <UiRequest>[];
  RecoverRequest? _recoverReq;
  QuitRequest? _quitReq;
  Timer? _quitTimer;

  /// Пока идёт применение/откат, висит вопрос про восстановление или программа закрывается — плитки неактивны.
  bool get busy => busyId != null || _revertBusy || _recoverPending || _quitting;
  bool get reverting => _revertBusy;
  bool get quitting => _quitting;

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
  void emit(UiRequest r) => _emit(r);

  /// Единственная точка отправки запросов: после dispose ничего не отправляет,
  /// а ждущие ответа получают «нет».
  void _emit(UiRequest r) {
    if (_disposed || _requests.isClosed) {
      _cancelRequest(r);
      return;
    }
    if (r is! InfoRequest) {
      _tracked.add(r);
      _showWindowSafe();
    }
    _requests.add(r);
  }

  void _showWindowSafe() {
    final f = showWindow;
    if (f == null) return;
    try {
      unawaited(f().catchError((_) {}));
    } catch (_) {}
  }

  void _cancelRequest(UiRequest r) {
    switch (r) {
      case RecoverRequest():
        if (!r.answer.isCompleted) r.answer.complete(false);
      case GameExitRequest():
        if (!r.answer.isCompleted) r.answer.complete(false);
      case QuitRequest():
        if (!r.answer.isCompleted) r.answer.complete(false);
      case ErrorsRequest():
        if (!r.done.isCompleted) r.done.complete();
      case HeavyAppsRequest():
        if (!r.answer.isCompleted) r.answer.complete(null);
      case InfoRequest():
        break;
    }
  }

  /// Короткое сообщение пользователю.
  void showInfo(String message) => _emit(InfoRequest(message));

  void _error(String title, Object e) => _emit(ErrorsRequest(title, [ActionError('app', '$e')]));

  // ---------- запуск ----------

  Future<void> init() async {
    await covers.cleanup();
    final lib = await store.load();
    profiles = lib.profiles;
    groups = lib.groups;
    if (store.skipped < 0) {
      _emit(InfoRequest('Файл профилей был повреждён: загружены шаблоны, копия файла сохранена рядом (.bad).'));
    } else if (store.skipped > 0) {
      _emit(InfoRequest('Повреждённых профилей пропущено: ${store.skipped}. Копия файла сохранена рядом (.bad).'));
    }
    await _loadSettings();
    await _migrateBackgrounds();
    loaded = true;
    _refreshProblems();
    try {
      if (exePath.isNotEmpty) autostart?.refresh(exePath);
    } catch (_) {}
    notifyListeners();
    _hkSub = hotkeys.presses.listen(_onHotkey);
    await _applyHotkeys();
    final pending = await runner.pendingSession();
    _checkCorruptJournal();
    if (pending != null) unawaited(_recoverDialog(pending));
    migration = _migrateClose().then((_) => _migrateWork()).then((_) => _migrateDiscord());
    unawaited(_refreshAllAccents());
  }

  /// 1.6.0: существующим «Работа» и «Кино» без фона дать встроенный фон. Один раз.
  Future<void> _migrateBackgrounds() async {
    if (settings.bgMigrated) return;
    var changed = false;
    profiles = [
      for (final p in profiles)
        if (p.background.isEmpty && _templateBackground(p.name) != '')
          () {
            changed = true;
            final bg = _templateBackground(p.name);
            return p.copyWith(background: bg, accent: builtinAccentOf(bg));
          }()
        else
          p,
    ];
    settings = settings.copyWith(bgMigrated: true);
    try {
      if (changed) await _saveLibrary();
      await _saveSettings();
    } catch (_) {}
  }

  static String _templateBackground(String name) {
    final n = name.trim().toLowerCase();
    if (n == 'работа') return 'builtin:desk-night';
    if (n == 'кино') return 'builtin:cinema';
    return '';
  }

  /// Одноразовая миграция 1.3.0 (в фоне); тесты ждут её завершения.
  Future<void> migration = Future.value();

  /// 1.3.1: у всех существующих профилей включить «Закрыть их после «Вернуть как было»». Один раз.
  Future<void> _migrateClose() async {
    if (!migrateWork || settings.closeMigrated || _disposed) return;
    try {
      var changed = false;
      profiles = [
        for (final p in profiles)
          if (p.actions.any((a) => a is OpenAppsConfig && !a.closeAfter))
            () {
              changed = true;
              return p.copyWith(actions: [
                for (final a in p.actions)
                  if (a is OpenAppsConfig && !a.closeAfter) OpenAppsConfig(apps: a.apps) else a,
              ]);
            }()
          else
            p,
      ];
      if (changed) {
        await _saveLibrary();
        notifyListeners();
      }
      settings = settings.copyWith(closeMigrated: true);
      await _saveSettings();
    } catch (_) {
      // не вышло — повторим при следующем запуске
    }
  }

  /// Запись Discord из установленных программ; нет Discord или сбой поиска — null.
  Future<OpenEntry?> discordEntry() async {
    try {
      return discordOpenEntry(await installedApps());
    } catch (_) {
      return null;
    }
  }

  /// 1.8.0: Discord в «Открыть программы» у существующих игровых профилей (с запуском игры). Один раз:
  /// если пользователь потом уберёт Discord, он не вернётся. Нет Discord — молча ничего.
  /// Список программ пуст — до 3 попыток при следующих запусках.
  bool _wantsDiscord(Profile p) {
    final l = p.launch;
    if (l == null || !l.hasGame) return false;
    if (l.kind == LaunchKind.steam || l.kind == LaunchKind.epic) return true;
    final g = groupById(p.groupId);
    return g != null && isGamesGroup(g);
  }

  Future<void> _migrateDiscord() async {
    if (!migrateWork || settings.discordMigrated || _disposed) return;
    try {
      if (profiles.any(_wantsDiscord)) {
        final installed = await installedApps();
        if (_disposed) return;
        if (installed.isEmpty && settings.discordMigrateTries < 2) {
          settings = settings.copyWith(discordMigrateTries: settings.discordMigrateTries + 1);
          await _saveSettings();
          return;
        }
        final d = discordOpenEntry(installed);
        if (d != null) {
          var changed = false;
          profiles = [
            for (final p in profiles)
              if (_wantsDiscord(p))
                () {
                  final acts = actionsWithDiscord(p.actions, d);
                  if (identical(acts, p.actions)) return p;
                  changed = true;
                  return p.copyWith(actions: acts);
                }()
              else
                p,
          ];
          if (changed) {
            await _saveLibrary();
            notifyListeners();
          }
        }
      }
      settings = settings.copyWith(discordMigrated: true);
      await _saveSettings();
    } catch (_) {
      // не вышло — повторим при следующем запуске
    }
  }

  /// Профиль «Работа»: добавить «Открыть программы» (подбор по установленным). Экран не трогаем:
  /// в шаблонах «Работы» смены экрана не было, а выключателя у действия нет — удалять чужую настройку нельзя.
  /// Выполняется один раз; если список установленных пуст — до 3 попыток при следующих запусках.
  Future<void> _migrateWork() async {
    if (!migrateWork || settings.workMigrated || _disposed) return;
    try {
      final needs = profiles.any((p) => p.name.trim().toLowerCase() == 'работа');
      final added = <String>[];
      if (needs) {
        final installed = await installedApps();
        if (_disposed) return;
        if (installed.isEmpty && settings.workMigrateTries < 2) {
          settings = settings.copyWith(workMigrateTries: settings.workMigrateTries + 1);
          await _saveSettings();
          return;
        }
        final entries = workOpenEntries(installed);
        var changed = false;
        profiles = [
          for (final p in profiles)
            if (p.name.trim().toLowerCase() == 'работа')
              () {
                // Просьба пользователя: в «Работе» разрешение экрана не трогаем.
                final acts = [...p.actions.where((a) => a is! DisplayConfig)];
                var touched = acts.length != p.actions.length;
                if (!acts.any((a) => a is OpenAppsConfig)) {
                  final at = acts.indexWhere((a) => a is DndHintConfig);
                  acts.insert(at < 0 ? acts.length : at, OpenAppsConfig(apps: entries));
                  touched = true;
                }
                if (!touched) return p;
                changed = true;
                return p.copyWith(actions: acts);
              }()
            else
              p,
        ];
        if (changed) {
          added.addAll([for (final e in entries) if (e.name.isNotEmpty) e.name]);
          await _saveLibrary();
          notifyListeners();
        }
      }
      settings = settings.copyWith(workMigrated: true);
      await _saveSettings();
      if (added.isNotEmpty) {
        showInfo('Профиль «Работа» обновлён: экран не трогаем, добавлены программы: ${added.join(', ')}');
      }
    } catch (_) {
      // не вышло — попробуем при следующем запуске
    }
  }

  void _checkCorruptJournal() {
    if (runner.takeJournalCorrupt()) {
      _emit(InfoRequest('Журнал отката повреждён, откат не выполнен. Проверь настройки экрана, звука и питания.'));
    }
  }

  Future<void> _recoverDialog(Session pending) async {
    _recoverPending = true;
    notifyListeners();
    try {
      final req = RecoverRequest(pending.profileName);
      _recoverReq = req;
      _emit(req);
      final yes = await req.answer.future;
      _recoverReq = null;
      // Выход идёт (или закрылись): журнал остаётся для следующего запуска.
      if (_disposed || _quitting) return;
      if (yes) {
        await busyAction(() async {
          _showReport('Не всё удалось вернуть', await runner.recover());
        });
      } else {
        await runner.discardPending(pending);
      }
    } catch (e) {
      _error('Восстановление', e);
    } finally {
      _recoverPending = false;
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
          lastGroupId: (j['lastGroupId'] as String?) ?? '',
          lastUpdateCheck: DateTime.tryParse((j['lastUpdateCheck'] as String?) ?? ''),
          closeAll: _parseCloseAll(j['closeAll']),
          minimizeToTray: (j['minimizeToTray'] as bool?) ?? true,
          gamesOffered: (j['gamesOffered'] as bool?) ?? false,
          workMigrated: (j['workMigrated'] as bool?) ?? false,
          closeMigrated: (j['closeMigrated'] as bool?) ?? false,
          discordMigrated: (j['discordMigrated'] as bool?) ?? false,
          discordMigrateTries: (j['discordMigrateTries'] as int?) ?? 0,
          workMigrateTries: (j['workMigrateTries'] as int?) ?? 0,
          artTries: {
            if (j['artTries'] is Map)
              for (final e in (j['artTries'] as Map).entries)
                if (e.key is String && e.value is int) e.key as String: e.value as int,
          },
          artVersion: (j['artVersion'] as String?) ?? '',
          smoothTransitions: (j['smoothTransitions'] as bool?) ?? true,
          bgMigrated: (j['bgMigrated'] as bool?) ?? false,
          hintShown: (j['hintShown'] as int?) ?? 0,
        );
      }
    } catch (_) {}
  }

  Future<void> _saveSettings() => writeAtomic(
      _settingsFile,
      jsonEncode({
        'revertHotkey': settings.revertHotkey,
        'askOnGameExit': settings.askOnGameExit,
        'lastGroupId': settings.lastGroupId,
        'lastUpdateCheck': settings.lastUpdateCheck?.toIso8601String(),
        'closeAll': settings.closeAll.map((a) => a.toJson()).toList(),
        'minimizeToTray': settings.minimizeToTray,
        'gamesOffered': settings.gamesOffered,
        'workMigrated': settings.workMigrated,
        'closeMigrated': settings.closeMigrated,
        'discordMigrated': settings.discordMigrated,
        'discordMigrateTries': settings.discordMigrateTries,
        'workMigrateTries': settings.workMigrateTries,
        'artTries': settings.artTries,
        'artVersion': settings.artVersion,
        'smoothTransitions': settings.smoothTransitions,
        'bgMigrated': settings.bgMigrated,
        'hintShown': settings.hintShown,
      }));

  /// Общий список закрытия из файла: битые и небезопасные записи пропускаются.
  static List<AppEntry> _parseCloseAll(Object? raw) {
    final res = <AppEntry>[];
    if (raw is! List) return res;
    for (final e in raw) {
      try {
        final a = AppEntry.fromJson(Map<String, dynamic>.from(e as Map));
        if (relaunchPathError(a.exe) == null &&
            !isLauncherPath(a.exe) &&
            !res.any((r) => r.exe.toLowerCase() == a.exe.toLowerCase())) {
          res.add(AppEntry(exe: a.exe, force: a.force));
        }
      } catch (_) {}
    }
    return res;
  }

  // ---------- профили ----------

  Profile? byId(String id) => profiles.where((p) => p.id == id).firstOrNull;

  String newId() => 'p${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';

  void _refreshProblems() {
    problems = {};
    for (final p in profiles) {
      final l = p.launch;
      if (l == null) continue;
      if ((l.kind == LaunchKind.exe || l.kind == LaunchKind.shortcut) && l.target.isNotEmpty) {
        final bad = launchPathError(l.target);
        if (bad != null) {
          problems[p.id] = bad;
        } else if (!platforms.shell.fileExists(l.target)) {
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
    await _saveLibrary();
    _refreshProblems();
    notifyListeners();
    unawaited(refreshAccent(p.id));
    await _applyHotkeys(announce: p);
  }

  Future<void> deleteProfile(String id) async {
    if (activeId == id) await revert();
    final cov = byId(id)?.cover ?? '';
    profiles = profiles.where((p) => p.id != id).toList();
    await _saveLibrary();
    if (cov.isNotEmpty) await removeCoverFile(id, cov);
    await covers.deleteArt(id);
    for (final e in const ['jpg', 'png', 'webp']) {
      await covers.deleteBackground(id, '$id.bg.$e');
    }
    _artBusy.remove(id);
    if (settings.artTries.containsKey(id)) {
      settings = settings.copyWith(artTries: {...settings.artTries}..remove(id));
      try {
        await _saveSettings();
      } catch (_) {}
    }
    _refreshProblems();
    notifyListeners();
    await _applyHotkeys();
  }

  // ---------- обложки ----------

  /// Файл обложки профиля или null.
  File? coverFile(Profile p) => p.cover.isEmpty ? null : covers.fileOf(p.cover);

  void _evict(String name) {
    final f = covers.fileOf(name);
    if (f == null) return;
    _evictFile(f);
    coverRev++;
    final dot = name.indexOf('.');
    if (dot > 0) unawaited(refreshAccent(name.substring(0, dot)));
  }

  /// Выбросить картинку из кэша Flutter во всех размерах, в которых она показывается.
  void _evictFile(File f) {
    final providers = <ImageProvider>[
      FileImage(f),
      for (final w in const [64, 160, 400, 1280]) ResizeImage(FileImage(f), width: w),
      ResizeImage(FileImage(f), height: 264),
    ];
    for (final pr in providers) {
      try {
        unawaited(pr.evict().catchError((_) => false));
      } catch (_) {}
    }
  }

  Future<List<SteamHit>> searchCovers(String name) => coverService.search(name);

  Future<Uint8List?> tinyImage(Uri url) => coverService.tiny(url);

  /// Скачать обложку Steam и сохранить под именем профиля. Ошибка — CoverException.
  Future<String> setCoverFromSteam(String profileId, String appid, {bool temp = false}) async {
    if (!isValidAppId(appid)) throw CoverException('Неверный номер игры');
    final bytes = await coverService.fetchSteamCover(appid);
    if (bytes == null) throw CoverException('Не удалось скачать обложку');
    final name = await covers.save(profileId, bytes, temp: temp);
    _evict(name);
    notifyListeners();
    return name;
  }

  /// Копировать выбранный пользователем файл в covers/ (до 10 МБ, JPEG/PNG/WEBP).
  Future<String> setCoverFromFile(String profileId, String path, {bool temp = false}) async {
    final f = File(path);
    int len;
    try {
      len = await f.length();
    } on FileSystemException {
      throw CoverException('Не удалось открыть файл');
    }
    if (len <= 0 || len > maxUserCoverBytes) throw CoverException('Файл больше 10 МБ');
    final bytes = await f.readAsBytes();
    final size = imageSize(bytes);
    if (size != null && (size.w > maxCoverSide || size.h > maxCoverSide)) {
      throw CoverException('Картинка больше $maxCoverSide×$maxCoverSide пикселей');
    }
    final name = await covers.save(profileId, bytes, maxBytes: maxUserCoverBytes, temp: temp);
    _evict(name);
    notifyListeners();
    return name;
  }

  Future<void> removeCoverFile(String profileId, String name) async {
    await covers.delete(profileId, name);
    _evict(name);
    notifyListeners();
  }

  /// «Сохранить» в редакторе: временную обложку сделать постоянной.
  Future<String> commitCover(String profileId, String tempName) async {
    final name = await covers.commit(profileId, tempName);
    _evict(name);
    notifyListeners();
    return name;
  }

  // Название Epic-игры -> appid Steam (для обложки); null = не нашли.
  final _epicAppIds = <String, String?>{};

  /// appid Steam для обложки: Steam — из ссылки, Epic — поиск по названию в магазине Steam.
  Future<String?> coverAppIdFor(LaunchKind kind, String target, String name) async {
    if (kind == LaunchKind.steam) return isValidAppId(target.trim()) ? target.trim() : null;
    if (kind != LaunchKind.epic) return null;
    final key = name.trim().toLowerCase();
    if (key.isEmpty) return null;
    if (_epicAppIds.containsKey(key)) return _epicAppIds[key];
    try {
      final id = bestSteamMatch(name, await coverService.search(name))?.id;
      _epicAppIds[key] = id;
      return id;
    } catch (_) {
      return null; // сеть недоступна: в следующий раз попробуем снова
    }
  }

  /// Фон и логотип игры Steam (для главного экрана). Файлы рядом с обложкой.
  File? heroFile(Profile p) => covers.heroFile(p.id);
  File? logoFile(Profile p) => covers.logoFile(p.id);

  /// Steam-профиль без фона/логотипа: скачать в фоне (до [artMaxTries] попыток, потом не трогаем).
  /// Возвращает true, если что-то скачано. Ошибки сети игнорируются.
  Future<bool> ensureArt(Profile p) async {
    final l = p.launch;
    if (l == null || l.kind != LaunchKind.steam || !isValidAppId(l.target)) return false;
    final needHero = covers.heroFile(p.id) == null;
    final needLogo = covers.logoFile(p.id) == null;
    if (!needHero && !needLogo) return false;
    if (!_artBusy.add(p.id)) return false; // уже скачивается
    try {
      return await _ensureArt(p, l.target, needHero, needLogo);
    } finally {
      _artBusy.remove(p.id);
    }
  }

  final _artBusy = <String>{};

  Future<bool> _ensureArt(Profile p, String appid, bool needHero, bool needLogo) async {
    // Новая версия программы — попытки считаем заново.
    if (settings.artVersion != appVersion) {
      settings = settings.copyWith(artTries: const {}, artVersion: appVersion);
      try {
        await _saveSettings();
      } catch (_) {}
    }
    final tries = settings.artTries[p.id] ?? 0;
    if (tries >= artMaxTries) return false;
    var got = false;
    var failed = false; // сервер ответил «нет файла» (считается попыткой)
    var netError = false; // сеть/таймаут (попыткой не считается)
    try {
      if (needHero) {
        final r = await coverService.fetchSteamHeroResult(appid);
        if (r.bytes != null && byId(p.id) != null) {
          try {
            await covers.saveArt(p.id, r.bytes!, logo: false);
            got = true;
          } on CoverException {
            failed = true;
          }
        } else if (r.netError) {
          netError = true;
        } else {
          failed = true;
        }
      }
      if (needLogo) {
        final r = await coverService.fetchSteamLogoResult(appid);
        if (r.bytes != null && byId(p.id) != null) {
          try {
            await covers.saveArt(p.id, r.bytes!, logo: true);
            got = true;
          } on CoverException {
            // плохой логотип: для логотипа отсутствие нормально
          }
        } else if (r.netError) {
          netError = true;
        }
        // логотипа нет на сервере — нормально, попытки hero не тратим
      }
    } catch (_) {
      netError = true;
    }
    if (byId(p.id) == null) {
      await covers.deleteArt(p.id);
      return false;
    }
    if (failed || !netError) {
      // «нет файла» — попытка; всё скачано (или логотипа нет) — больше не пробуем.
      final n = failed ? tries + 1 : artMaxTries;
      settings = settings.copyWith(artTries: {...settings.artTries, p.id: n});
      try {
        await _saveSettings();
      } catch (_) {}
    }
    if (got) {
      coverRev++;
      _evictArt(p.id);
      notifyListeners();
      unawaited(refreshAccent(p.id));
    }
    return got;
  }

  void _evictArt(String id) {
    for (final f in [covers.heroFile(id), covers.logoFile(id)]) {
      if (f != null) _evictFile(f);
    }
  }

  /// Фон и логотипы для уже существующих Steam-профилей (в фоне, по одному).
  Future<void> ensureArtAll() async {
    for (final p in List.of(profiles)) {
      if (_disposed) return;
      await ensureArt(p);
    }
  }

  /// Профиль Steam/Epic без обложки: скачать сама. Тихо, ошибки сети игнорируются.
  Future<void> ensureCover(Profile p) async {
    final l = p.launch;
    if (l == null) return;
    final f = coverFile(p);
    if (f != null && await f.exists()) return;
    try {
      final appId = await coverAppIdFor(l.kind, l.target, p.name);
      if (appId == null) return;
      final name = await setCoverFromSteam(p.id, appId);
      final cur = byId(p.id);
      if (cur == null) {
        await removeCoverFile(p.id, name);
        return;
      }
      profiles = [for (final e in profiles) e.id == p.id ? e.copyWith(cover: name) : e];
      await _saveLibrary();
      notifyListeners();
    } catch (_) {}
  }

  // ---------- поиск установленных игр ----------

  /// Найти установленные игры Steam и Epic. Ошибка чтения — пустой список.
  Future<List<FoundGame>> scanGames() async {
    try {
      return await platforms.games.scan();
    } catch (_) {
      return const [];
    }
  }

  /// Ключи («steam:appid» и «epic:target») игр, уже добавленных в профили.
  Set<String> addedGameKeys() => {
        for (final p in profiles)
          if (p.launch case final l? when l.kind == LaunchKind.steam || l.kind == LaunchKind.epic)
            '${l.kind.name}:${l.target}',
      };

  /// Вкладка для найденных игр: «Игры», иначе текущая.
  Group get gamesGroup => groups.where(isGamesGroup).firstOrNull ?? currentGroup;

  /// Добавить выбранные игры профилями во вкладку «Игры»: копия общих настроек вкладки,
  /// запуск через лаунчер, ждать выход. Уже добавленные пропускаются. Обложки качаются в фоне.
  Future<List<Profile>> addFoundGames(List<FoundGame> games) async {
    final g = gamesGroup;
    final have = addedGameKeys();
    final added = <Profile>[];
    final cached = _installedCache;
    final discord = cached != null ? discordOpenEntry(cached) : await discordEntry();
    for (final game in games) {
      final kind = game.source == GameSource.steam ? LaunchKind.steam : LaunchKind.epic;
      final okTarget = kind == LaunchKind.steam ? isSafeSteamId(game.target) : isSafeEpicTarget(game.target);
      if (!okTarget || !have.add(game.key)) continue;
      var id = newId();
      var n = 0;
      while (profiles.any((p) => p.id == id) || added.any((p) => p.id == id)) {
        id = '${newId()}x${n++}';
      }
      final launch = LaunchConfig(
        kind: kind,
        target: game.target,
        gameExe: kind == LaunchKind.epic ? game.exe : '',
        gameFolder: kind == LaunchKind.epic ? game.folder : '',
        waitExit: true,
      );
      added.add(Profile(
        id: id,
        name: game.name,
        icon: g.icon,
        color: g.color,
        groupId: g.id,
        actions: _withDiscord(applyDefaultsTo([launch], g.defaults), discord),
      ));
    }
    if (added.isEmpty) return added;
    profiles = [...profiles, ...added];
    await _saveLibrary();
    _refreshProblems();
    notifyListeners();
    unawaited(_fetchCovers(added));
    return added;
  }

  List<ActionConfig> _withDiscord(List<ActionConfig> a, OpenEntry? d) => d == null ? a : actionsWithDiscord(a, d);

  Future<void> _fetchCovers(List<Profile> list) async {
    for (final p in list) {
      if (_disposed) return;
      await ensureCover(p);
      if (_disposed) return;
      await ensureArt(p);
    }
  }

  var _previewActive = 0;
  final _previewWait = <Completer<void>>[];
  final _previews = <String, Future<Uint8List?>>{};

  /// Обложка для окна «Найденные игры» (кэш; не больше 4 загрузок одновременно).
  Future<Uint8List?> previewCover(FoundGame game) => _previews.putIfAbsent(game.key, () async {
        while (_previewActive >= 4) {
          final w = Completer<void>();
          _previewWait.add(w);
          await w.future;
        }
        _previewActive++;
        try {
          final kind = game.source == GameSource.steam ? LaunchKind.steam : LaunchKind.epic;
          final appId = await coverAppIdFor(kind, game.id, game.name);
          if (appId == null || _disposed) return null;
          return await coverService.fetchSteamCover(appId);
        } catch (_) {
          return null;
        } finally {
          _previewActive--;
          if (_previewWait.isNotEmpty) _previewWait.removeAt(0).complete();
        }
      });

  /// Кэш превью очищается при закрытии окна «Найденные игры».
  void clearPreviews() => _previews.clear();

  Future<void> markGamesOffered() async {
    if (settings.gamesOffered) return;
    settings = settings.copyWith(gamesOffered: true);
    try {
      await _saveSettings();
    } catch (_) {}
  }

  // ---------- закрывать при запуске любого профиля ----------

  /// Запущенные программы с окнами: без системных, защищённых и самой программы; без уже выбранных.
  Future<List<ProcInfo>> windowApps() async {
    List<ProcInfo> procs;
    Set<int> win;
    try {
      procs = await platforms.process.list();
      win = platforms.process.windowPids();
    } catch (_) {
      return const [];
    }
    final have = settings.closeAll.map((a) => a.exe.toLowerCase()).toSet();
    final seen = <String>{};
    final res = <ProcInfo>[];
    for (final pr in procs) {
      if (!win.contains(pr.pid) || pr.path.isEmpty) continue;
      if (isProtectedProc(pr) || relaunchPathError(pr.path) != null) continue;
      final k = pr.path.toLowerCase();
      if (have.contains(k) || !seen.add(k)) continue;
      res.add(pr);
    }
    res.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return res;
  }

  /// Идёт поиск установленных программ при создании профиля из шаблона.
  bool scanning = false;
  bool _scanFailed = false;
  List<InstalledApp>? _installedCache;
  Future<List<InstalledApp>>? _installedLoading;

  /// Установленные программы; кэш до конца работы программы, [refresh] — сканировать заново.
  Future<List<InstalledApp>> installedApps({bool refresh = false}) {
    if (!refresh && _installedCache != null) return Future.value(_installedCache);
    if (!refresh && _installedLoading != null) return _installedLoading!;
    final done = Completer<List<InstalledApp>>();
    final f = done.future;
    _installedLoading = f;
    () async {
      try {
        final r = await platforms.installed.scan();
        _scanFailed = false;
        done.complete(_installedCache = r);
      } catch (_) {
        _scanFailed = true;
        done.complete(const <InstalledApp>[]);
      } finally {
        if (identical(_installedLoading, f)) _installedLoading = null;
      }
    }();
    return f;
  }

  /// Список для окна выбора: все установленные + запущенные сейчас, без уже выбранных.
  Future<List<PickApp>> closePickList({bool refresh = false}) async {
    final installed = await installedApps(refresh: refresh);
    final running = await windowApps();
    final have = settings.closeAll.map((a) => normPath(a.exe)).toSet();
    return arrangePick(
      installed: [for (final a in installed) if (!a.isStore && !have.contains(normPath(a.path))) a],
      running: running,
    );
  }

  /// Список для «Открыть программы»: все установленные, включая Store; запущенные не поднимаются наверх.
  Future<List<PickApp>> openPickList({bool refresh = false}) async {
    final installed = await installedApps(refresh: refresh);
    return arrangePick(installed: installed, running: const []);
  }

  Future<void> addCloseAll(Iterable<ProcInfo> apps) async {
    final list = [...settings.closeAll];
    for (final a in apps) {
      if (relaunchPathError(a.path) != null || isProtectedProc(a) || isLauncherPath(a.path)) continue;
      if (list.any((e) => e.exe.toLowerCase() == a.path.toLowerCase())) continue;
      list.add(AppEntry(exe: a.path));
    }
    await _setCloseAll(list);
  }

  Future<void> removeCloseAll(String exe) =>
      _setCloseAll([for (final a in settings.closeAll) if (a.exe != exe) a]);

  Future<void> setCloseAllForce(String exe, bool force) =>
      _setCloseAll([for (final a in settings.closeAll) a.exe == exe ? AppEntry(exe: a.exe, force: force) : a]);

  Future<void> _setCloseAll(List<AppEntry> list) async {
    settings = settings.copyWith(closeAll: list);
    notifyListeners();
    try {
      await _saveSettings();
    } catch (_) {}
  }

  Future<void> setMinimizeToTray(bool on) async {
    settings = settings.copyWith(minimizeToTray: on);
    notifyListeners();
    try {
      await _saveSettings();
    } catch (_) {}
  }

  Future<void> _saveChain = Future.value();

  /// Записи библиотеки идут строго по очереди; пишется состояние на момент записи.
  Future<void> _saveLibrary() {
    final next = _saveChain.then((_) => store.save(List.of(groups), List.of(profiles)));
    _saveChain = next.catchError((_) {});
    return next;
  }

  // ---------- вкладки ----------

  /// Вкладка профиля (неизвестная или пустая = первая).
  Group groupOf(Profile p) => groups.where((g) => g.id == p.groupId).firstOrNull ?? groups.first;

  /// Профили вкладки: закреплённые первыми, остальные в порядке списка.
  List<Profile> profilesIn(String groupId) {
    final l = [for (final p in profiles) if (groupOf(p).id == groupId) p];
    return [...l.where((p) => p.pinned), ...l.where((p) => !p.pinned)];
  }

  Group? groupById(String id) => groups.where((g) => g.id == id).firstOrNull;

  /// Открытая вкладка (запоминается).
  Group get currentGroup => groupById(settings.lastGroupId) ?? groups.first;

  Future<void> selectGroup(String id) async {
    if (groupById(id) == null || settings.lastGroupId == id) return;
    settings = settings.copyWith(lastGroupId: id);
    notifyListeners();
    try {
      await _saveSettings();
    } catch (_) {}
  }

  Future<Group> addGroup(String name, String icon, int color) async {
    final g = Group(id: 'g${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}', name: name, icon: icon, color: color);
    groups = [...groups, g];
    await _saveLibrary();
    notifyListeners();
    return g;
  }

  Future<void> updateGroup(String id, {String? name, String? icon, int? color}) async {
    groups = [for (final g in groups) g.id == id ? g.copyWith(name: name, icon: icon, color: color) : g];
    await _saveLibrary();
    notifyListeners();
  }

  /// Удалить вкладку. Есть профили -> нужен [moveTo], иначе false. Последнюю вкладку не удаляем.
  Future<bool> deleteGroup(String id, {String? moveTo}) async {
    if (groups.length < 2 || groupById(id) == null) return false;
    final inside = profilesIn(id);
    if (inside.isNotEmpty) {
      if (moveTo == null || moveTo == id || groupById(moveTo) == null) return false;
      final ids = inside.map((p) => p.id).toSet();
      profiles = [for (final p in profiles) ids.contains(p.id) ? p.copyWith(groupId: moveTo) : p];
    }
    groups = groups.where((g) => g.id != id).toList();
    await _saveLibrary();
    notifyListeners();
    return true;
  }

  /// Общие настройки вкладки; [applyToProfiles] -> заменить действия тех же типов у профилей вкладки.
  Future<void> saveGroupDefaults(String id, List<ActionConfig> defaults, {bool applyToProfiles = false}) async {
    final d = defaults.where((a) => a is! LaunchConfig).toList();
    final inside = profilesIn(id).map((p) => p.id).toSet();
    groups = [for (final g in groups) g.id == id ? g.copyWith(defaults: d) : g];
    if (applyToProfiles) {
      profiles = [
        for (final p in profiles) inside.contains(p.id) ? p.copyWith(actions: applyDefaultsTo(p.actions, d)) : p
      ];
    }
    await _saveLibrary();
    _refreshProblems();
    notifyListeners();
  }

  /// Шаблон -> новый профиль со своим id.
  Future<void> addFromTemplate(Profile tpl) async {
    var actions = tpl.actions;
    if (tpl.id == 'tpl-work') {
      // «Работа»: программы подбираются из установленных, звук — текущее устройство.
      List<InstalledApp> installed;
      scanning = true;
      notifyListeners();
      try {
        installed = await installedApps();
      } finally {
        scanning = false;
        notifyListeners();
      }
      if (_scanFailed) {
        showInfo('Не удалось найти установленные программы: добавлены только сайты, программы можно добавить вручную.');
      }
      final entries = workOpenEntries(installed);
      String cur = '';
      try {
        cur = platforms.audio.defaultDeviceId() ?? '';
      } catch (_) {}
      actions = [
        for (final a in actions)
          if (a is OpenAppsConfig && a.apps.isEmpty)
            OpenAppsConfig(apps: entries, closeAfter: a.closeAfter)
          else if (a is AudioConfig && a.deviceId.isEmpty)
            AudioConfig(deviceId: cur, volume: a.volume, mute: a.mute)
          else
            a,
      ];
    }
    await saveProfile(Profile(
        id: newId(),
        name: tpl.name,
        icon: tpl.icon,
        color: tpl.color,
        hotkey: '',
        actions: actions,
        background: tpl.background,
        accent: builtinAccentOf(tpl.background),
        groupId: groupById(tpl.groupId)?.id ?? currentGroup.id));
  }

  // ---------- акцент, фон, порядок, настройки вида (1.6.0) ----------

  /// Как вычислять акцент по файлу (в тестах подменяется).
  AccentDecoder accentDecoder = decodeForAccent;
  final _accentGen = <String, int>{};

  /// Акцент профиля: по картинке, иначе цвет профиля.
  Color accentOf(Profile p) => Color(p.accent > 0 ? p.accent : p.color);

  /// Файл своего фона профиля или null (встроенный фон файла не имеет).
  File? backgroundFile(Profile p) => p.background.isEmpty ? null : covers.bgFileOf(p.background);

  /// Id встроенного фона профиля или null.
  String? builtinBackgroundId(Profile p) {
    if (!p.background.startsWith('builtin:')) return null;
    final id = p.background.substring(8);
    return builtinBackgrounds.containsKey(id) ? id : null;
  }

  Future<int> _computeAccent(Profile p) async {
    final b = builtinAccentOf(p.background);
    if (b != 0) return b;
    final files = [backgroundFile(p), heroFile(p), coverFile(p)];
    var tried = false;
    for (final f in files) {
      if (f == null || !f.existsSync()) continue;
      final img = await accentDecoder(f);
      if (img == null) continue;
      final a = dominantAccent(img.rgba, img.width, img.height);
      if (a != null) return a;
      tried = true;
    }
    return tried ? -1 : 0; // -1: картинку пробовали, она серая — цвет профиля, не пересчитывать
  }

  /// Пересчитать акцент профиля по его картинке и сохранить (в фоне). Нет картинки — 0 (цвет профиля).
  Future<void> refreshAccent(String id) async {
    final gen = (_accentGen[id] ?? 0) + 1;
    _accentGen[id] = gen;
    try {
      final p = byId(id);
      if (p == null || _disposed) return;
      final acc = await _computeAccent(p);
      if (_disposed || _accentGen[id] != gen) return;
      final cur = byId(id);
      if (cur == null || cur.accent == acc) return;
      profiles = [for (final e in profiles) e.id == id ? e.copyWith(accent: acc) : e];
      notifyListeners();
      await _saveLibrary();
    } catch (_) {}
  }

  Future<void> _refreshAllAccents() async {
    for (final p in [...profiles]) {
      if (_disposed) return;
      if (p.accent != 0) continue;
      if (p.background.isEmpty && coverFile(p) == null && heroFile(p) == null) continue;
      await refreshAccent(p.id);
    }
  }

  Future<void> _setBackground(Profile p, String bg) async {
    final old = p.background;
    final accent = builtinAccentOf(bg);
    profiles = [for (final e in profiles) e.id == p.id ? e.copyWith(background: bg, accent: accent) : e];
    await _saveLibrary();
    if (old.isNotEmpty && old != bg && !old.startsWith('builtin:')) {
      await covers.deleteBackground(p.id, old);
      _evict(old);
    }
    await covers.deleteOtherBackgrounds(p.id, bg);
    coverRev++;
    notifyListeners();
    // Встроенный фон задаёт акцент сам; «нет фона» и свой файл — пересчёт по картинке.
    if (accent == 0) unawaited(refreshAccent(p.id));
  }

  /// Встроенный фон (`builtin:<id>`); неизвестный id — ошибка.
  Future<void> setBuiltinBackground(String profileId, String id) async {
    final p = byId(profileId);
    if (p == null) return;
    if (!builtinBackgrounds.containsKey(id)) throw CoverException('Нет такого фона');
    await _setBackground(p, 'builtin:$id');
  }

  /// Свой фон из выбранного файла (JPEG/PNG/WEBP, до 10 МБ и 4096 px). Ошибка — CoverException.
  Future<void> setBackgroundFromFile(String profileId, String path) async {
    final p = byId(profileId);
    if (p == null) return;
    final f = File(path);
    int len;
    try {
      len = await f.length();
    } on FileSystemException {
      throw CoverException('Не удалось открыть файл');
    }
    if (len <= 0 || len > maxUserCoverBytes) throw CoverException('Файл больше 10 МБ');
    final name = await covers.saveBackground(profileId, await f.readAsBytes());
    _evict(name);
    await _setBackground(p, name);
  }

  /// Убрать свой/встроенный фон профиля.
  Future<void> clearBackground(String profileId) async {
    final p = byId(profileId);
    if (p == null || p.background.isEmpty) return;
    await _setBackground(p, '');
  }

  /// Закрепить первой / открепить.
  Future<void> togglePin(String id) async {
    final p = byId(id);
    if (p == null) return;
    final pin = !p.pinned;
    final g = groupOf(p).id;
    final list = profilesIn(g);
    final first = pin ? [p.copyWith(pinned: true), ...list.where((e) => e.id != id)] : null;
    if (first != null) {
      _applyGroupOrder(g, first);
    } else {
      profiles = [for (final e in profiles) e.id == id ? e.copyWith(pinned: false) : e];
    }
    await _saveLibrary();
    notifyListeners();
  }

  /// Перенести профиль на место вставки [insertAt] (индекс в показанном списке до переноса).
  /// Закреплённые остаются в начале, обычные не заходят в закреплённые.
  Future<void> moveProfile(String id, int insertAt) async {
    final p = byId(id);
    if (p == null) return;
    final g = groupOf(p).id;
    final shown = profilesIn(g);
    final from = shown.indexWhere((e) => e.id == id);
    if (from < 0) return;
    final pins = shown.where((e) => e.pinned).length;
    var to = insertAt.clamp(p.pinned ? 0 : pins, p.pinned ? pins : shown.length);
    if (to > from) to--;
    if (to == from) return;
    final l = [...shown]
      ..removeAt(from)
      ..insert(to, shown[from]);
    _applyGroupOrder(g, l);
    await _saveLibrary();
    notifyListeners();
  }

  /// Порядок профилей вкладки = [ordered]; остальные профили остаются на своих местах.
  void _applyGroupOrder(String groupId, List<Profile> ordered) {
    final fresh = {for (final e in ordered) e.id: e};
    var k = 0;
    profiles = [
      for (final e in profiles)
        if (groupOf(e).id == groupId) fresh[ordered[k++].id]! else e,
    ];
  }

  Future<void> setSmoothTransitions(bool on) async {
    settings = settings.copyWith(smoothTransitions: on);
    notifyListeners();
    try {
      await _saveSettings();
    } catch (_) {}
  }

  /// Подсказка про двойной клик и перетаскивание: показана ещё раз (всего 3).
  static const hintMax = 3;
  bool get hintDue => settings.hintShown < hintMax;
  Future<void> markHintShown() async {
    if (!hintDue) return;
    settings = settings.copyWith(hintShown: settings.hintShown + 1);
    try {
      await _saveSettings();
    } catch (_) {}
  }

  // ---------- быстрый звук ----------

  AudioState? _audioCache;
  DateTime _audioAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Кэш состояния звука живёт 2 с: COM не опрашиваем на каждый notifyListeners.
  static const audioCacheTtl = Duration(seconds: 2);

  /// Текст последней ошибки изменения громкости (для одного сообщения после перетаскивания).
  String audioError = '';

  /// Устройства, текущее устройство и громкость; [refresh] — опросить заново (открытие меню, список).
  AudioState audioState({bool refresh = false}) {
    final now = DateTime.now();
    final c = _audioCache;
    if (!refresh && c != null && now.difference(_audioAt) < audioCacheTtl) return c;
    List<AudioDevice> devs = const [];
    String? cur;
    int? vol;
    try {
      devs = platforms.audio.devices();
    } catch (_) {}
    try {
      cur = platforms.audio.defaultDeviceId();
    } catch (_) {}
    try {
      vol = platforms.audio.getVolume('');
    } catch (_) {}
    _audioAt = now;
    return _audioCache = AudioState(devs, cur, vol);
  }

  /// Устройства вывода звука (пусто, если недоступно).
  List<AudioDevice> audioDevices() => audioState().devices;

  String? audioCurrentId() => audioState().currentId;

  /// Громкость 0..100 или null, если прочитать не удалось.
  int? audioVolume() => audioState().volume;

  /// Сделать устройство основным (работает и без профиля).
  void switchAudioDevice(String id) {
    try {
      if (!audioState(refresh: true).devices.any((d) => d.id == id)) throw StateError('устройство не найдено');
      platforms.audio.setDefault(id);
    } catch (e) {
      showInfo('Не удалось переключить звук: $e');
    }
    audioState(refresh: true);
    notifyListeners();
  }

  /// true = громкость выставлена. [quiet] — не показывать ошибку (ползунок: одно сообщение в конце).
  bool setAudioVolume(int percent, {bool quiet = false}) {
    final v = percent.clamp(0, 100);
    try {
      platforms.audio.setVolume('', v);
      final c = _audioCache;
      if (c != null) _audioCache = AudioState(c.devices, c.currentId, v);
      return true;
    } catch (e) {
      audioError = '$e';
      if (!quiet) showInfo('Не удалось изменить громкость: $e');
      return false;
    }
  }

  // ---------- применить / вернуть ----------

  /// Выполняет действие с индикатором «занято»; ошибки показывает, не пробрасывает.
  Future<void> busyAction(Future<void> Function() body) async {
    _revertBusy = true;
    notifyListeners();
    try {
      await body();
    } catch (e) {
      _error('Ошибка', e);
    } finally {
      _revertBusy = false;
      notifyListeners();
    }
  }

  void _showReport(String title, RunReport r) {
    if (!r.ok) _emit(ErrorsRequest(title, r.errors));
  }

  Future<void> activate(Profile p) async {
    if (busy || _disposed) return;
    if (runner.isActive && runner.activeId == p.id) {
      // Уже включён: ничего заново не открываем, только окно сайтов вперёд.
      await runner.focusSites();
      _emit(InfoRequest('Профиль «${p.name}» уже включён'));
      return;
    }
    busyId = p.id;
    _revertAfterActivate = false;
    notifyListeners();
    try {
      _stopWatcher();
      final extra = _wantsHeavy(p) ? await _askHeavy(p) : const <AppEntry>[];
      final report = await runner.activate(p, extraClose: extra);
      _showReport('«${p.name}»: что не получилось', report);
      _checkCorruptJournal();
      _startWatcher();
      if (report.ok && settings.minimizeToTray && !_revertAfterActivate && !_disposed) {
        try {
          await hideWindow?.call();
        } catch (_) {}
      }
    } catch (e) {
      _error('«${p.name}»: ошибка', e);
    } finally {
      busyId = null;
      notifyListeners();
    }
    // «Вернуть» нажали во время применения: откатываем сразу после него.
    if (_revertAfterActivate) {
      _revertAfterActivate = false;
      await revert();
    }
  }

  // ---------- что съедает компьютер ----------

  /// Замер программ с окнами и топ-5. [excludeGame] — не показывать игру этого профиля.
  Future<List<HeavyApp>> measureHeavy({Profile? excludeGame}) async {
    try {
      final usage = await platforms.process.measure();
      final win = platforms.process.windowPids();
      final l = excludeGame?.launch;
      final t = l == null ? null : GameTarget.fromLaunch(l, platforms.steam);
      return buildHeavyList(usage, win, game: (t == null || t.isEmpty) ? null : t.matches);
    } catch (_) {
      return const [];
    }
  }

  /// Перед игрой: окно со списком. Возвращает программы для мягкого закрытия (с перезапуском после игры).
  bool _wantsHeavy(Profile p) => p.launch != null && p.actions.any((a) => a is HeavyCloseConfig);

  Future<List<AppEntry>> _askHeavy(Profile p) async {
    try {
      final apps = await measureHeavy(excludeGame: p);
      if (apps.isEmpty || _disposed) return const [];
      final req = HeavyAppsRequest(apps);
      _emit(req);
      final timer = Timer(heavyTimeout, () {
        if (!req.answer.isCompleted) req.answer.complete(null);
      });
      List<HeavyApp>? chosen;
      try {
        chosen = await req.answer.future;
      } finally {
        timer.cancel();
      }
      return [for (final a in chosen ?? const <HeavyApp>[]) a.entry];
    } catch (_) {
      return const [];
    }
  }

  /// Вручную (без игры): мягко закрыть выбранные. Без перезапуска.
  Future<void> closeHeavyNow(List<HeavyApp> apps) async {
    if (apps.isEmpty || busy) return;
    await busyAction(() async {
      final action = CloseAppsAction(
          CloseAppsConfig(apps: [for (final a in apps) a.entry]), platforms.process, platforms.shell, _sleepFn);
      await action.apply(await action.capture());
    });
  }

  // ---------- проверка ПК и открытие страниц ----------

  /// Все 8 проверок (только чтение).
  List<CheckResult> runPcCheck() {
    PcCheckRaw raw;
    try {
      raw = platforms.pcCheck?.read() ?? const PcCheckRaw();
    } catch (_) {
      raw = const PcCheckRaw();
    }
    DisplayMode? cur;
    var modes = <DisplayMode>[];
    try {
      final dev = platforms.display.primaryDevice();
      if (dev != null) {
        cur = platforms.display.current(dev);
        modes = platforms.display.supported(dev);
      }
    } catch (_) {}
    String? guid;
    String? name;
    try {
      guid = platforms.power.activeScheme();
      name = platforms.power.schemes().where((s) => s.guid.toLowerCase() == guid?.toLowerCase()).firstOrNull?.name;
    } catch (_) {}
    return runPcChecks(
        raw: raw, currentMode: cur, modes: modes, powerGuid: guid, powerName: name, now: _clock());
  }

  void _stopWatcher() {
    _watchGen++;
    watcher?.stop();
    watcher = null;
  }

  void _startWatcher() {
    final t = runner.gameTarget;
    if (_disposed || _quitting || _revertBusy || _revertAfterActivate) return;
    if (!runner.isActive || !runner.autoRevert || t == null) return;
    final gen = ++_watchGen;
    watcher = GameWatcher(
      target: t,
      listProcesses: platforms.process.list,
      periodic: periodic,
      onStarted: (pid) {
        if (gen == _watchGen) unawaited(_onGameStarted(pid));
      },
      onExited: () {
        if (gen == _watchGen) unawaited(_onGameExit());
      },
      onTimeout: () {
        if (gen == _watchGen) {
          _emit(InfoRequest('Игра не запустилась за 3 минуты. Профиль остаётся активным — верни как было вручную.'));
        }
      },
    )..start();
  }

  Future<void> _onGameStarted(int pid) async {
    try {
      _showReport('Приоритет игры', await runner.applyPriority(pid));
    } catch (e) {
      _error('Приоритет игры', e);
    }
  }

  Future<void> _onGameExit() async {
    try {
      if (!runner.isActive || _quitting || _disposed) return;
      if (settings.askOnGameExit) {
        final req = GameExitRequest(activeName ?? '');
        _emit(req);
        if (!await req.answer.future || _disposed) return;
      }
      await revert();
    } catch (e) {
      _error('Возврат после игры', e);
    }
  }

  /// «Вернуть как было». Во время применения — встаёт в очередь и выполнится сразу после него.
  Future<void> revert() async {
    if (_recoverPending || _quitting || _disposed) return;
    if (busyId != null) {
      _revertAfterActivate = true;
      return;
    }
    if (_revertBusy || !runner.isActive) return;
    _stopWatcher();
    _revertBusy = true;
    notifyListeners();
    try {
      final name = activeName ?? '';
      final report = await runner.revert();
      _showReport('«$name»: что не вернулось', report);
    } catch (e) {
      _error('Возврат как было', e);
    } finally {
      _revertBusy = false;
      notifyListeners();
    }
  }

  /// Выход из программы: сначала отключаем горячие клавиши, потом спрашиваем про откат.
  /// [silent] (команда --quit): без вопросов, всегда откат, без окон; ошибки — в last_errors.txt.
  Future<void> quit({bool silent = false}) async {
    if (_quitting) {
      // Уже ждём ответ «вернуть?»: тихий выход отвечает «да».
      final q = _quitReq;
      if (silent && q != null && !q.answer.isCompleted) q.answer.complete(true);
      return;
    }
    _quitting = true;
    notifyListeners();
    try {
      // Вопрос про восстановление не выполняем параллельно с выходом: «нет», журнал остаётся.
      final rr = _recoverReq;
      if (rr != null && !rr.answer.isCompleted) rr.answer.complete(false);
      _stopWatcher();
      await _hkSub?.cancel();
      _hkSub = null;
      await _closeHotkeys();
      await runner.idle();
      if (_disposed && !silent) return;
      if (runner.isActive) {
        var yes = true;
        if (!silent) {
          final req = QuitRequest(activeName ?? '');
          _quitReq = req;
          _emit(req);
          yes = await req.answer.future;
          _quitReq = null;
          if (_disposed) return;
        }
        if (yes) {
          final name = activeName ?? '';
          final report = await runner.revert();
          await runner.launcherDone();
          if (!report.ok) {
            if (silent) {
              logLastErrors(
                _dir,
                '«$name»: что не вернулось: ${report.errors.map((e) => '${e.kind}: ${e.message}').join('; ')}',
              );
            } else {
              final err = ErrorsRequest('«$name»: что не вернулось', report.errors);
              _emit(err);
              await err.done.future.timeout(const Duration(minutes: 2), onTimeout: () {});
            }
          }
        }
        // «Нет»: журнал остаётся, при следующем запуске программа предложит вернуть.
      }
    } catch (e) {
      // выходим в любом случае
      if (silent) logLastErrors(_dir, 'ошибка при выходе: $e');
    }
    await onExit?.call();
  }

  // ---------- выход по команде --quit ----------

  /// Удалить старый quit.request и начать проверять файл раз в [interval].
  void startQuitWatch({Duration interval = const Duration(seconds: 1)}) {
    try {
      final f = quitRequestFile(_dir);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
    _quitTimer?.cancel();
    _quitTimer = Timer.periodic(interval, (_) => unawaited(pollQuitRequest()));
  }

  /// Есть quit.request -> удалить и выйти тихо. true, если запрос найден.
  Future<bool> pollQuitRequest() async {
    if (_disposed) return false;
    final f = quitRequestFile(_dir);
    try {
      if (!f.existsSync()) return false;
      f.deleteSync();
    } catch (_) {
      return false;
    }
    await quit(silent: true);
    return true;
  }

  Future<void> _closeHotkeys() async {
    if (_hotkeysClosed) return;
    _hotkeysClosed = true;
    try {
      await hotkeys.dispose();
    } catch (_) {}
  }

  // ---------- горячие клавиши ----------

  void _onHotkey(int id) {
    if (_quitting || _disposed) return;
    final t = _ids[id];
    if (t == null) return;
    if (t == _revertKey) {
      unawaited(revert());
    } else {
      final p = byId(t);
      if (p != null && problems[p.id] == null) unawaited(activate(p));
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

  // Изменения сочетаний идут строго по очереди.
  Future<void> _applyHotkeys({Profile? announce}) {
    final run = _hkChain.then((_) => _applyHotkeysNow(announce));
    _hkChain = run.then((_) {}, onError: (_) {});
    return run;
  }

  Future<void> _applyHotkeysNow(Profile? announce) async {
    if (_hotkeysClosed || _disposed) return;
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
    final Set<int> failed;
    try {
      failed = await hotkeys.setAll(map);
    } catch (e) {
      _emit(InfoRequest('Не удалось назначить горячие клавиши: $e'));
      return;
    }
    hotkeyErrors = {
      for (final id in failed) ids[id]!: 'Сочетание ${map[id]} занято другой программой. Выбери другое.',
    };
    if (announce != null && hotkeyErrors.containsKey(announce.id)) {
      _emit(InfoRequest(hotkeyErrors[announce.id]!));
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

  /// Открыть папку данных (там crash.log). Только эта папка.
  void openLogsFolder() {
    platforms.shell.open('explorer.exe', args: '"${_dir.path}"');
  }

  /// Только страницы из белого списка.
  void openSettingsPage(String uri) {
    if (isAllowedSettingsPage(uri)) platforms.shell.open(uri);
  }

  /// Только сайты производителей из белого списка.
  void openWebPage(String url) {
    if (isAllowedWebPage(url)) platforms.shell.open(url);
  }

  // После dispose асинхронные хвосты операций не должны падать.
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _quitTimer?.cancel();
    _updateTimer?.cancel();
    _stopWatcher();
    _hkSub?.cancel();
    if (!_hotkeysClosed) {
      _hotkeysClosed = true;
      unawaited(hotkeys.dispose().catchError((Object _) {}));
    }
    for (final r in _tracked) {
      _cancelRequest(r);
    }
    _tracked.clear();
    _requests.close();
    super.dispose();
  }

  // ---------- обновление ----------

  UpdateInfo? availableUpdate;
  bool updateBannerHidden = false;
  bool updateChecking = false;
  bool updateInstalling = false;
  double? updateProgress;
  UpdateStage updateStage = UpdateStage.downloading;
  int updateReceived = 0;
  int updateTotal = 0;
  Completer<void>? _updateCancel;
  Timer? _updateTimer;

  bool get showUpdateBanner => availableUpdate != null && !updateBannerHidden;

  /// Проверка при старте через [delay] и затем раз в сутки (таймер смотрит каждый час).
  void startUpdateChecks({Duration delay = const Duration(seconds: 10)}) {
    unawaited(Future<void>.delayed(delay).then((_) => autoCheckUpdates()));
    _updateTimer?.cancel();
    _updateTimer = periodic != null
        ? periodic!(const Duration(hours: 1), () => unawaited(autoCheckUpdates()))
        : Timer.periodic(const Duration(hours: 1), (_) => unawaited(autoCheckUpdates()));
  }

  /// Проверяет, только если прошли сутки с прошлой удачной проверки. Ошибки молча игнорируются.
  Future<void> autoCheckUpdates() async {
    if (_disposed || !isUpdateCheckDue(settings.lastUpdateCheck, _clock())) return;
    await checkForUpdates();
  }

  /// Спрашивает сеть о новой версии. Успех (даже «новее нет») запоминается как проверка.
  Future<UpdateCheck> checkForUpdates() async {
    if (updateChecking) return UpdateCheck.error;
    updateChecking = true;
    notifyListeners();
    try {
      final info = await updateNetwork.fetchLatest();
      settings = settings.copyWith(lastUpdateCheck: _clock());
      await _saveSettings();
      if (info != null && isNewerVersion(info.version, appVersion)) {
        if (availableUpdate?.version != info.version) updateBannerHidden = false;
        availableUpdate = info;
        return UpdateCheck.available;
      }
      availableUpdate = null;
      return UpdateCheck.upToDate;
    } catch (_) {
      return UpdateCheck.error;
    } finally {
      updateChecking = false;
      notifyListeners();
    }
  }

  void hideUpdateBanner() {
    updateBannerHidden = true;
    notifyListeners();
  }

  /// «Отмена» в диалоге обновления.
  void cancelUpdate() {
    final c = _updateCancel;
    if (c != null && !c.isCompleted) c.complete();
  }

  /// Качает установщик, сверяет SHA-256 и «MZ», запускает тихую установку и выходит (откат профиля).
  /// Возвращает текст ошибки, '' (отмена) или null (установщик запущен, программа закрывается).
  Future<String?> installUpdate() async {
    final info = availableUpdate;
    if (info == null) return 'Не удалось скачать обновление.';
    if (updateInstalling) return null;
    if (busy) return 'Дождитесь окончания операции.';
    final version = parseVersion(info.version)?.join('.');
    if (version == null) return 'Не удалось скачать обновление.';
    updateInstalling = true;
    updateProgress = 0;
    updateStage = UpdateStage.downloading;
    updateReceived = 0;
    updateTotal = 0;
    final cancel = _updateCancel = Completer<void>();
    notifyListeners();
    Directory? tmp;
    File? file;
    void dropDir() {
      try {
        final t = tmp;
        if (t != null && t.existsSync()) t.deleteSync(recursive: true);
      } catch (_) {}
    }

    try {
      // Старые подпапки прошлых попыток (только со своим префиксом).
      try {
        for (final e in updateRoot.listSync(followLinks: false)) {
          if (e is Directory && e.uri.pathSegments.where((x) => x.isNotEmpty).last.startsWith(_updateDirPrefix)) {
            try {
              e.deleteSync(recursive: true);
            } catch (_) {}
          }
        }
      } catch (_) {}
      tmp = await updateRoot.createTemp(_updateDirPrefix);
      file = File('${tmp.path}${Platform.pathSeparator}ProfiliPK-setup-$version.exe');
      final text = await updateNetwork.fetchText(info.checksumUrl);
      if (text.length > maxChecksumBytes) throw const FormatException('sha256');
      final expected = parseSha256(text);
      if (expected == null) throw const FormatException('sha256');
      final digest = info.installerDigest;
      if (digest != null && digest != expected) return _corrupt;
      final dl = updateNetwork.download(info.installerUrl, file, (got, total) {
        if (cancel.isCompleted) throw StateError('cancelled');
        updateReceived = got;
        updateTotal = total;
        updateProgress = total > 0 ? (got / total).clamp(0.0, 1.0) : null;
        notifyListeners();
      });
      final first = await Future.any<bool>([dl.then((_) => true), cancel.future.then((_) => false)]);
      if (!first) {
        try {
          await dl.timeout(const Duration(seconds: 3));
        } catch (_) {}
        dropDir();
        return '';
      }
      updateStage = UpdateStage.verifying;
      updateProgress = null;
      notifyListeners();
      final size = file.lengthSync();
      if (size <= 0 || size > maxInstallerBytes) {
        dropDir();
        return _corrupt;
      }
      final head = await file.openRead(0, 2).expand((b) => b).toList();
      final actual = (await sha256.bind(file.openRead()).first).toString();
      if (!looksLikeExe(head) || actual != expected || (digest != null && actual != digest)) {
        dropDir();
        return _corrupt;
      }
      updateStage = UpdateStage.launching;
      notifyListeners();
      const args = ['/SILENT', '/SUPPRESSMSGBOXES', '/NORESTART'];
      final launch = launchInstaller ??
          ((exe, a) => Process.start(exe, a, mode: ProcessStartMode.detached).then((_) {}));
      await launch(file.path, args);
      // Откат профиля и выход; установщик сам позовёт --quit (мьютекс уже освобождается).
      await quit(silent: true);
      return null;
    } catch (_) {
      dropDir();
      if (cancel.isCompleted) return '';
      return 'Не удалось скачать обновление. Проверьте интернет и попробуйте позже.';
    } finally {
      updateInstalling = false;
      updateProgress = null;
      _updateCancel = null;
      notifyListeners();
    }
  }

  static const _updateDirPrefix = 'ProfiliPK-update-';
  static const _corrupt = 'Файл повреждён, попробуйте позже.';
}

enum UpdateCheck { upToDate, available, error }
