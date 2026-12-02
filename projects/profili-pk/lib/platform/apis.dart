import '../models/action_config.dart';
import 'game_scan.dart';
import 'installed_apps.dart';

// Интерфейсы Windows-функций. Реализации: windows/, заглушки для тестов: fake/.

abstract class DisplayApi {
  /// Имя основного монитора (например \\.\DISPLAY1).
  String? primaryDevice();
  DisplayMode? current(String device);

  /// Только режимы, которые поддерживает монитор, без дублей.
  List<DisplayMode> supported(String device);

  /// Временно (без записи в реестр). Ошибка -> исключение с понятным текстом.
  void apply(String device, DisplayMode mode);

  /// Вернуть режим из снимка.
  void restore(String device, DisplayMode snapshot);
}

class PowerScheme {
  const PowerScheme(this.guid, this.name);
  final String guid;
  final String name;
}

abstract class PowerApi {
  String? activeScheme();
  List<PowerScheme> schemes();
  void setActive(String guid);
}

class ProcInfo {
  const ProcInfo({required this.pid, required this.name, this.path = ''});
  final int pid;

  /// Имя exe, например game.exe.
  final String name;

  /// Полный путь; пусто, если доступ закрыт.
  final String path;
}

/// Замер процесса: рабочий набор памяти и загрузка процессора (% от всего процессора).
class ProcUsage {
  const ProcUsage({
    required this.pid,
    required this.name,
    this.path = '',
    this.memBytes = 0,
    this.cpuPercent = 0,
  });
  final int pid;
  final String name;
  final String path;
  final int memBytes;
  final double cpuPercent;
}

abstract class ProcessApi {
  Future<List<ProcInfo>> list();

  /// Память и процессор по процессам: два замера времени с интервалом [interval]. Без прав на процесс — пропуск.
  Future<List<ProcUsage>> measure({Duration interval = const Duration(seconds: 1)});

  /// WM_CLOSE видимым окнам этих процессов (один проход по окнам). Сколько окон получили сообщение.
  int requestClose(Iterable<int> pids);
  bool terminate(int pid);

  /// pid процессов с обычными видимыми окнами (есть заголовок, не служебные).
  Set<int> windowPids();
  bool setPriority(int pid, {required bool high});
}

abstract class ShellApi {
  /// ShellExecuteW(open). true = запущено.
  bool open(String target, {String args = '', String workDir = ''});
  bool fileExists(String path);

  /// Начало текстового файла (для .url) или null.
  String? readTextFile(String path);
}

abstract class SteamApi {
  /// Папка игры по appid или null.
  String? gameFolder(String appId);
}

/// Автопоиск установленных игр (только чтение, без прав администратора).
abstract class GameLibraryApi {
  Future<List<FoundGame>> scan();
}

class AudioDevice {
  const AudioDevice(this.id, this.name);
  final String id;
  final String name;
}

abstract class AudioApi {
  List<AudioDevice> devices();
  String? defaultDeviceId();
  void setDefault(String id);

  /// Устройства записи (микрофоны).
  List<AudioDevice> captureDevices();
  String? defaultCaptureId();

  /// Микрофон по умолчанию для всех ролей.
  void setDefaultCapture(String id);

  /// Пустой id = устройство по умолчанию. Громкость 0..100.
  int getVolume(String id);
  void setVolume(String id, int percent);
  bool getMute(String id);
  void setMute(String id, bool mute);
}

abstract class AutostartApi {
  bool isEnabled();
  void setEnabled(bool enabled, String exePath);

  /// Если значение есть, но путь к exe другой (программу переустановили) — обновить.
  void refresh(String exePath);
}

/// Глобальные горячие клавиши (работают при окне в трее).
abstract class HotkeyApi {
  /// id нажатого сочетания.
  Stream<int> get presses;

  /// Заменяет все сочетания (id -> «Ctrl+Alt+1»). Возвращает id, которые не удалось занять.
  Future<Set<int>> setAll(Map<int, String> bindings);

  Future<void> dispose();
}

/// Выбор файла в диалоге (null = отмена).
abstract class FilePickerApi {
  Future<String?> pickFile({required String label, required List<String> extensions});
}

/// Сырые значения для «Проверки ПК для игр» (только чтение). null = не удалось прочитать.
class PcCheckRaw {
  const PcCheckRaw({
    this.gameMode,
    this.gameDvrEnabled,
    this.appCaptureEnabled,
    this.hwSchMode,
    this.gpuPrefs,
    this.driverDate,
    this.driverProvider,
    this.driverDesc,
    this.diskFree,
    this.diskTotal,
  });

  /// HKCU\Software\Microsoft\GameBar AutoGameModeEnabled (нет значения = null = включён по умолчанию).
  final int? gameMode;
  final int? gameDvrEnabled;
  final int? appCaptureEnabled;
  final int? hwSchMode;

  /// DirectXUserGlobalSettings.
  final String? gpuPrefs;
  final String? driverDate;
  final String? driverProvider;
  final String? driverDesc;
  final int? diskFree;
  final int? diskTotal;
}

/// Чтение реестра и диска для проверки ПК. Только чтение, только заранее известные ключи.
abstract class PcCheckApi {
  PcCheckRaw read();
}

/// Верхнее видимое окно: дескриптор, процесс и путь его exe.
class WinInfo {
  const WinInfo({required this.hwnd, required this.pid, required this.path});
  final int hwnd;
  final int pid;
  final String path;
}

abstract class WindowApi {
  /// Верхние видимые окна с заголовком (без служебных).
  List<WinInfo> topWindows();

  /// Окно по дескриптору или null, если его уже нет.
  WinInfo? info(int hwnd);

  /// WM_CLOSE одному окну.
  bool close(int hwnd);
  void bringToFront(int hwnd);
}

/// Браузер по умолчанию из реестра (только чтение).
abstract class BrowserApi {
  /// ProgId обработчика https или null.
  String? defaultProgId();

  /// Строка команды shell\open\command для ProgId или null.
  String? openCommand(String progId);
}

class Platforms {
  const Platforms({
    required this.display,
    required this.power,
    required this.process,
    required this.shell,
    required this.steam,
    required this.audio,
    required this.games,
    required this.installed,
    this.pcCheck,
    this.browser,
    this.windows,
  });
  final DisplayApi display;
  final PowerApi power;
  final ProcessApi process;
  final ShellApi shell;
  final SteamApi steam;
  final AudioApi audio;
  final GameLibraryApi games;
  final InstalledAppsApi installed;
  final PcCheckApi? pcCheck;
  final BrowserApi? browser;
  final WindowApi? windows;
}
