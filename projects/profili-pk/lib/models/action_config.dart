// Настройки действий профиля. Чистый Dart, JSON туда и обратно.

enum LaunchKind { exe, shortcut, steam, epic }

enum OpenKind { exe, store, url }

class DisplayMode {
  const DisplayMode(this.width, this.height, this.hz);
  final int width;
  final int height;
  final int hz;

  @override
  bool operator ==(Object other) =>
      other is DisplayMode && other.width == width && other.height == height && other.hz == hz;

  @override
  int get hashCode => Object.hash(width, height, hz);

  @override
  String toString() => '$width×$height, $hz Гц';
}

class AppEntry {
  const AppEntry({required this.exe, this.args = '', this.force = false});
  final String exe;
  final String args;
  final bool force;

  factory AppEntry.fromJson(Map<String, dynamic> j) => AppEntry(
        exe: j['exe'] as String,
        args: (j['args'] as String?) ?? '',
        force: (j['force'] as bool?) ?? false,
      );

  Map<String, dynamic> toJson() => {'exe': exe, 'args': args, 'force': force};
}

sealed class ActionConfig {
  const ActionConfig();

  String get type;
  Map<String, dynamic> toJson();

  /// Неизвестный тип -> null (профиль из будущей версии не ломает загрузку).
  static ActionConfig? fromJson(Map<String, dynamic> j) {
    switch (j['type']) {
      case 'launch':
        return LaunchConfig.fromJson(j);
      case 'display':
        return DisplayConfig.fromJson(j);
      case 'power':
        return PowerConfig.fromJson(j);
      case 'closeApps':
        return CloseAppsConfig.fromJson(j);
      case 'priority':
        return PriorityConfig.fromJson(j);
      case 'audio':
        return AudioConfig.fromJson(j);
      case 'openApps':
        return OpenAppsConfig.fromJson(j);
      case 'dnd':
        return const DndHintConfig();
      case 'heavyClose':
        return const HeavyCloseConfig();
    }
    return null;
  }
}

class LaunchConfig extends ActionConfig {
  const LaunchConfig({
    required this.kind,
    required this.target,
    this.gameExe = '',
    this.gameFolder = '',
    this.waitExit = true,
    this.closeLauncher = true,
  });

  final LaunchKind kind;

  /// exe/lnk: путь; steam: appid; epic: id приложения.
  final String target;

  /// Процесс игры (путь к exe) — для лаунчеров и ярлыков.
  final String gameExe;

  /// Папка игры (Steam находится сама по appid).
  final String gameFolder;

  /// «Вернуть всё после выхода из этой программы/игры». У старых файлов поля нет -> true.
  final bool waitExit;

  /// Закрыть Steam/Epic после игры, если он открылся ради неё. У старых файлов поля нет -> true.
  final bool closeLauncher;

  /// Лаунчер, который можно закрыть после игры (только Steam и Epic при слежении за игрой).
  bool get canCloseLauncher => hasGame && (kind == LaunchKind.steam || kind == LaunchKind.epic);

  @override
  String get type => 'launch';

  /// Следим за процессом и откатываем после его выхода.
  bool get hasGame =>
      waitExit && (kind == LaunchKind.exe || kind == LaunchKind.steam || gameExe.isNotEmpty || gameFolder.isNotEmpty);

  factory LaunchConfig.fromJson(Map<String, dynamic> j) => LaunchConfig(
        kind: LaunchKind.values.firstWhere((k) => k.name == j['kind'], orElse: () => LaunchKind.exe),
        target: (j['target'] as String?) ?? '',
        gameExe: (j['gameExe'] as String?) ?? '',
        gameFolder: (j['gameFolder'] as String?) ?? '',
        waitExit: (j['waitExit'] as bool?) ?? true,
        closeLauncher: (j['closeLauncher'] as bool?) ?? true,
      );

  @override
  Map<String, dynamic> toJson() =>
      {'type': type, 'kind': kind.name, 'target': target, 'gameExe': gameExe, 'gameFolder': gameFolder, 'waitExit': waitExit, 'closeLauncher': closeLauncher};
}

class DisplayConfig extends ActionConfig {
  const DisplayConfig({this.device = '', required this.width, required this.height, required this.hz});

  /// Пусто = основной монитор.
  final String device;
  final int width;
  final int height;
  final int hz;

  @override
  String get type => 'display';

  DisplayMode get mode => DisplayMode(width, height, hz);

  factory DisplayConfig.fromJson(Map<String, dynamic> j) => DisplayConfig(
        device: (j['device'] as String?) ?? '',
        width: j['width'] as int,
        height: j['height'] as int,
        hz: j['hz'] as int,
      );

  @override
  Map<String, dynamic> toJson() => {'type': type, 'device': device, 'width': width, 'height': height, 'hz': hz};
}

class PowerConfig extends ActionConfig {
  const PowerConfig({required this.guid});
  final String guid;

  @override
  String get type => 'power';

  factory PowerConfig.fromJson(Map<String, dynamic> j) => PowerConfig(guid: j['guid'] as String);

  @override
  Map<String, dynamic> toJson() => {'type': type, 'guid': guid};
}

class CloseAppsConfig extends ActionConfig {
  const CloseAppsConfig({this.apps = const []});
  final List<AppEntry> apps;

  @override
  String get type => 'closeApps';

  factory CloseAppsConfig.fromJson(Map<String, dynamic> j) => CloseAppsConfig(
        apps: ((j['apps'] as List?) ?? const [])
            .map((e) => AppEntry.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );

  @override
  Map<String, dynamic> toJson() => {'type': type, 'apps': apps.map((a) => a.toJson()).toList()};
}

class PriorityConfig extends ActionConfig {
  const PriorityConfig({this.high = false});

  /// По умолчанию выключено; максимум «Высокий», «Реального времени» нет.
  final bool high;

  @override
  String get type => 'priority';

  factory PriorityConfig.fromJson(Map<String, dynamic> j) => PriorityConfig(high: (j['high'] as bool?) ?? false);

  @override
  Map<String, dynamic> toJson() => {'type': type, 'high': high};
}

class AudioConfig extends ActionConfig {
  const AudioConfig({this.deviceId = '', this.volume, this.mute});

  /// Пусто = не менять устройство.
  final String deviceId;

  /// 0..100 или null = не менять.
  final int? volume;
  final bool? mute;

  @override
  String get type => 'audio';

  factory AudioConfig.fromJson(Map<String, dynamic> j) => AudioConfig(
        deviceId: (j['deviceId'] as String?) ?? '',
        volume: (j['volume'] as int?)?.clamp(0, 100),
        mute: j['mute'] as bool?,
      );

  @override
  Map<String, dynamic> toJson() => {'type': type, 'deviceId': deviceId, 'volume': volume, 'mute': mute};
}

/// Подсказка «Не беспокоить»: ничего не переключает, только открывает настройки Windows.
class DndHintConfig extends ActionConfig {
  const DndHintConfig();

  @override
  String get type => 'dnd';

  @override
  Map<String, dynamic> toJson() => {'type': type};
}

/// «Закрыть тяжёлые программы перед игрой» (режим «спрашивать»): сам по себе ничего не делает,
/// перед запуском игры показывается окно «Что съедает компьютер». Есть в списке = включено.
class HeavyCloseConfig extends ActionConfig {
  const HeavyCloseConfig();

  @override
  String get type => 'heavyClose';

  @override
  Map<String, dynamic> toJson() => {'type': type, 'mode': 'ask'};
}

/// Одна запись «Открыть программы»: exe — путь, store — AUMID, url — https-адрес.
class OpenEntry {
  const OpenEntry({required this.name, required this.kind, required this.target, this.args = '', this.match = ''});
  final String name;
  final OpenKind kind;
  final String target;

  /// Параметры запуска exe (только безопасный вид «--processStart Имя.exe», см. [openEntryError]).
  final String args;

  /// Имя exe реального процесса, если запускающий файл другой (Discord: Update.exe -> Discord.exe).
  /// Такая программа остаётся в трее после мягкого закрытия, это не ошибка.
  final String match;

  factory OpenEntry.fromJson(Map<String, dynamic> j) => OpenEntry(
        name: (j['name'] as String?) ?? '',
        kind: OpenKind.values.firstWhere((k) => k.name == j['kind'], orElse: () => OpenKind.exe),
        target: (j['target'] as String?) ?? '',
        args: (j['args'] as String?) ?? '',
        match: (j['match'] as String?) ?? '',
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'kind': kind.name,
        'target': target,
        if (args.isNotEmpty) 'args': args,
        if (match.isNotEmpty) 'match': match,
      };

  @override
  bool operator ==(Object other) =>
      other is OpenEntry &&
      other.name == name &&
      other.kind == kind &&
      other.target == target &&
      other.args == args &&
      other.match == match;

  @override
  int get hashCode => Object.hash(name, kind, target, args, match);
}

/// «Открыть программы»: по очереди открывает записи. [closeAfter] — при «Вернуть как было»
/// мягко закрыть все программы из списка, открытые в этот момент (по умолчанию включено).
class OpenAppsConfig extends ActionConfig {
  const OpenAppsConfig({this.apps = const [], this.closeAfter = true});
  final List<OpenEntry> apps;
  final bool closeAfter;

  @override
  String get type => 'openApps';

  factory OpenAppsConfig.fromJson(Map<String, dynamic> j) => OpenAppsConfig(
        apps: [
          for (final e in (j['apps'] as List?) ?? const [])
            if (e is Map) OpenEntry.fromJson(Map<String, dynamic>.from(e)),
        ],
        closeAfter: (j['closeAfter'] as bool?) ?? true,
      );

  @override
  Map<String, dynamic> toJson() => {'type': type, 'apps': apps.map((a) => a.toJson()).toList(), 'closeAfter': closeAfter};
}
