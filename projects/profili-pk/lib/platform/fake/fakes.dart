import 'dart:async';

import '../../models/action_config.dart';
import '../apis.dart';
import '../game_scan.dart';
import '../installed_apps.dart';

// Заглушки для тестов. Общий журнал вызовов [log] показывает порядок действий.

class FakeWorld {
  final log = <String>[];

  /// Ключи вида 'display.apply' — вызов бросит исключение.
  final failOn = <String>{};

  void hit(String call) {
    log.add(call);
    if (failOn.contains(call)) throw StateError('сбой: $call');
  }

  late final display = FakeDisplay(this);
  late final power = FakePower(this);
  late final process = FakeProcess(this);
  late final shell = FakeShell(this);
  late final steam = FakeSteam();
  late final audio = FakeAudio(this);
  late final games = FakeGameLibrary();
  late final installed = FakeInstalledApps();
  late final pcCheck = FakePcCheck();
  late final browser = FakeBrowser();
  late final windows = FakeWindows(this);

  Platforms get platforms =>
      Platforms(display: display, power: power, process: process, shell: shell, steam: steam, audio: audio, games: games, installed: installed, pcCheck: pcCheck, browser: browser, windows: windows);
}

class FakeDisplay implements DisplayApi {
  FakeDisplay(this.w);
  final FakeWorld w;
  DisplayMode currentMode = const DisplayMode(1920, 1080, 60);
  var modes = const [DisplayMode(1920, 1080, 60), DisplayMode(1920, 1080, 144), DisplayMode(1280, 720, 60)];

  @override
  String? primaryDevice() => r'\\.\DISPLAY1';
  @override
  DisplayMode? current(String device) => currentMode;
  @override
  List<DisplayMode> supported(String device) => modes;
  @override
  void apply(String device, DisplayMode mode) {
    w.hit('display.apply');
    currentMode = mode;
  }

  @override
  void restore(String device, DisplayMode snapshot) {
    w.hit('display.restore');
    currentMode = snapshot;
  }
}

class FakePower implements PowerApi {
  FakePower(this.w);
  final FakeWorld w;
  String active = '381b4222-f694-41f0-9685-ff5bb260df2e';

  @override
  String? activeScheme() => active;
  @override
  List<PowerScheme> schemes() => const [
        PowerScheme('381b4222-f694-41f0-9685-ff5bb260df2e', 'Сбалансированная'),
        PowerScheme('8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c', 'Высокая производительность'),
      ];
  @override
  void setActive(String guid) {
    w.hit('power.set');
    active = guid;
  }
}

class FakeProcess implements ProcessApi {
  FakeProcess(this.w);
  final FakeWorld w;
  final procs = <ProcInfo>[];

  /// Процессы, которые не закрываются мягко.
  final stubborn = <int>{};

  /// pid процессов с окнами.
  final windowed = <int>{};
  final priorities = <int, bool>{};

  /// Что вернёт measure().
  var usages = <ProcUsage>[];
  var measures = 0;

  @override
  Future<List<ProcUsage>> measure({Duration interval = const Duration(seconds: 1)}) async {
    measures++;
    return List.of(usages);
  }

  /// Пока задан и не завершён — list() ждёт (имитация долгого применения).
  Completer<void>? gate;

  @override
  Future<List<ProcInfo>> list() async {
    final g = gate;
    if (g != null) await g.future;
    return List.of(procs);
  }

  @override
  int requestClose(Iterable<int> pids) {
    var n = 0;
    for (final pid in pids) {
      w.hit('proc.close');
      if (!stubborn.contains(pid)) procs.removeWhere((p) => p.pid == pid);
      n++;
    }
    return n;
  }

  @override
  Set<int> windowPids() => Set.of(windowed);

  @override
  bool terminate(int pid) {
    w.hit('proc.terminate');
    procs.removeWhere((p) => p.pid == pid);
    return true;
  }

  @override
  bool setPriority(int pid, {required bool high}) {
    w.hit('proc.priority.${high ? 'high' : 'normal'}');
    priorities[pid] = high;
    return true;
  }
}

class FakeShell implements ShellApi {
  FakeShell(this.w);
  final FakeWorld w;
  final existing = <String>{};
  final opened = <String>[];

  /// Содержимое файлов (.url) по пути.
  final texts = <String, String>{};

  /// Вызывается при каждом открытии (тест может «запустить процесс»).
  void Function(String target)? onOpen;

  @override
  bool open(String target, {String args = '', String workDir = ''}) {
    w.hit('shell.open');
    opened.add(args.isEmpty ? target : '$target $args');
    onOpen?.call(target);
    return true;
  }

  @override
  bool fileExists(String path) => existing.contains(path);

  @override
  String? readTextFile(String path) => texts[path];
}

class FakeSteam implements SteamApi {
  final folders = <String, String>{};
  @override
  String? gameFolder(String appId) => folders[appId];
}

class FakeGameLibrary implements GameLibraryApi {
  var games = <FoundGame>[];
  var scans = 0;
  @override
  Future<List<FoundGame>> scan() async {
    scans++;
    return List.of(games);
  }
}

class FakeInstalledApps implements InstalledAppsApi {
  var apps = <InstalledApp>[];
  var scans = 0;
  var fail = false;
  @override
  Future<List<InstalledApp>> scan() async {
    scans++;
    if (fail) throw StateError('скан не удался');
    return List.of(apps);
  }
}

class FakeAudio implements AudioApi {
  FakeAudio(this.w);
  final FakeWorld w;
  String? defaultId = 'speakers';
  final volume = <String, int>{'speakers': 70, 'headset': 30};
  final mute = <String, bool>{'speakers': false, 'headset': false};
  var failVolume = false;
  String? defaultMic = 'mic';
  var mics = const [AudioDevice('mic', 'Микрофон'), AudioDevice('headmic', 'Гарнитура')];

  @override
  List<AudioDevice> captureDevices() => mics;
  @override
  String? defaultCaptureId() => defaultMic;
  @override
  void setDefaultCapture(String id) {
    w.hit('audio.mic');
    if (!mics.any((d) => d.id == id)) throw StateError('нет микрофона $id');
    defaultMic = id;
  }

  @override
  List<AudioDevice> devices() => const [AudioDevice('speakers', 'Колонки'), AudioDevice('headset', 'Наушники')];
  @override
  String? defaultDeviceId() => defaultId;
  @override
  void setDefault(String id) {
    w.hit('audio.default');
    if (!volume.containsKey(id)) throw StateError('нет устройства $id');
    defaultId = id;
  }

  String _id(String id) => id.isEmpty ? (defaultId ?? '') : id;
  @override
  int getVolume(String id) {
    if (failVolume) throw StateError('громкость недоступна');
    return volume[_id(id)] ?? 0;
  }
  @override
  void setVolume(String id, int percent) {
    w.hit('audio.volume');
    volume[_id(id)] = percent;
  }

  @override
  bool getMute(String id) => mute[_id(id)] ?? false;
  @override
  void setMute(String id, bool m) {
    w.hit('audio.mute');
    mute[_id(id)] = m;
  }
}

class FakeHotkeys implements HotkeyApi {
  final _ctl = StreamController<int>.broadcast();
  Map<int, String> bound = {};

  bool disposed = false;

  /// Сочетания, которые «заняты другой программой».
  final busy = <String>{};

  @override
  Stream<int> get presses => _ctl.stream;

  @override
  Future<Set<int>> setAll(Map<int, String> bindings) async {
    bound = Map.of(bindings);
    return {for (final e in bindings.entries) if (busy.contains(e.value)) e.key};
  }

  /// Имитация нажатия.
  void press(int id) => _ctl.add(id);

  @override
  Future<void> dispose() async {
    disposed = true;
    await _ctl.close();
  }
}

class FakeAutostart implements AutostartApi {
  bool enabled = false;
  String? path;
  @override
  bool isEnabled() => enabled;
  @override
  void refresh(String exePath) {
    if (enabled && path != exePath) path = exePath;
  }

  @override
  void setEnabled(bool e, String exePath) {
    enabled = e;
    path = exePath;
  }
}

class FakeFilePicker implements FilePickerApi {
  String? next;
  @override
  Future<String?> pickFile({required String label, required List<String> extensions}) async => next;
}

class FakePcCheck implements PcCheckApi {
  var raw = const PcCheckRaw();
  var reads = 0;
  @override
  PcCheckRaw read() {
    reads++;
    return raw;
  }
}

class FakeBrowser implements BrowserApi {
  String? progId;

  /// ProgId -> строка команды.
  final commands = <String, String>{};

  @override
  String? defaultProgId() => progId;
  @override
  String? openCommand(String progId) => commands[progId];
}

class FakeWindows implements WindowApi {
  FakeWindows(this.w);
  final FakeWorld w;
  final windows = <WinInfo>[];
  final closed = <int>[];
  final focused = <int>[];

  @override
  List<WinInfo> topWindows() => List.of(windows);
  @override
  WinInfo? info(int hwnd) => windows.where((x) => x.hwnd == hwnd).firstOrNull;
  @override
  bool close(int hwnd) {
    w.hit('win.close');
    closed.add(hwnd);
    windows.removeWhere((x) => x.hwnd == hwnd);
    return true;
  }

  @override
  void bringToFront(int hwnd) => focused.add(hwnd);
}
