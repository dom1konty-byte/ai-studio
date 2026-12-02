import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:profili_pk/engine/game_watcher.dart';
import 'package:profili_pk/models/action_config.dart';
import 'package:profili_pk/models/profile.dart';
import 'package:profili_pk/platform/fake/fakes.dart';
import 'package:profili_pk/state/app_controller.dart';
import 'package:profili_pk/state/update_network.dart';
import 'package:profili_pk/state/cover_service.dart';
import 'package:profili_pk/core/update.dart';

const highPower = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c';
const gameExe = r'C:\G\game.exe';

class Rig {
  Rig({
    Directory? dir,
    FakeWorld? world,
    bool listen = true,
    UpdateNetwork? net,
    CoverNetwork? coverNet,
    DateTime Function()? clock,
    Future<void> Function(String, List<String>)? launch,
    bool migrate = false,
  })
      : dir = dir ?? Directory.systemTemp.createTempSync('profili_ctl'),
        w = world ?? FakeWorld() {
    w.shell.existing.add(gameExe);
    hotkeys = FakeHotkeys();
    autostart = FakeAutostart();
    files = FakeFilePicker();
    c = AppController(
      platforms: w.platforms,
      dataDir: this.dir,
      hotkeys: hotkeys,
      autostart: autostart,
      files: files,
      exePath: r'C:\App\profili_pk.exe',
      sleep: (_) async {},
      updateNetwork: net ?? NoNet(),
      coverNetwork: coverNet ?? FakeCoverNet(),
      updateRoot: Directory(this.dir.path).createTempSync('upd_root'),
      clock: clock,
      launchInstaller: launch,
      migrateWork: migrate,
      // Таймер не тикает сам: опрос вызывается из теста.
      periodic: (d, f) => Timer(const Duration(days: 1), () {}),
    );
    // Виджет-тесты сами слушают запросы (поток с одним слушателем).
    if (listen) c.requests.listen(requests.add);
  }

  final Directory dir;
  final FakeWorld w;
  late final FakeHotkeys hotkeys;
  late final FakeAutostart autostart;
  late final FakeFilePicker files;
  late final AppController c;
  final requests = <UiRequest>[];

  /// Тексты InfoRequest (нужен Rig с listen: true).
  List<String> get infos => [for (final r in requests) if (r is InfoRequest) r.message];

  /// Дождаться конца фоновых операций (откат, запись журнала).
  Future<void> settle() async {
    await until(() => !c.busy || c.quitting);
    await Future<void>.delayed(const Duration(milliseconds: 30));
  }

  void close() {
    c.dispose();
    // Своя временная папка; на Windows файл может быть ещё занят — не роняем тест.
    try {
      dir.deleteSync(recursive: true);
    } on FileSystemException {
      // папку уберёт система
    }
  }
}

Profile powerProfile({String id = 'p1', String name = 'Работа', String hotkey = ''}) => Profile(
      id: id,
      name: name,
      icon: '💼',
      color: 0xFF3D7BFF,
      hotkey: hotkey,
      actions: const [PowerConfig(guid: highPower)],
    );

Profile gameProfile() => const Profile(
      id: 'g1',
      name: 'Игра',
      actions: [
        PowerConfig(guid: highPower),
        LaunchConfig(kind: LaunchKind.exe, target: gameExe),
      ],
    );

Future<void> until(bool Function() cond) async {
  for (var i = 0; i < 600 && !cond(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  if (!cond()) throw StateError('условие не выполнилось');
}

// Ссылка, чтобы импорт GameWatcher не считался лишним в тестах, которые его проверяют.
typedef Watch = GameWatcher;

/// Сеть обновлений по умолчанию: ничего не находит.
class NoNet implements UpdateNetwork {
  @override
  Future<UpdateInfo?> fetchLatest() async => null;
  @override
  Future<String> fetchText(Uri url) async => '';
  @override
  Future<void> download(Uri url, File dest, void Function(int, int) onProgress) async {}
}

/// Сеть обложек для тестов: адрес -> байты; нет адреса — ошибка.
class FakeCoverNet implements CoverNetwork {
  FakeCoverNet([Map<String, List<int>>? data]) : data = data ?? {};
  final Map<String, List<int>> data;
  final requested = <Uri>[];

  /// true = сбой сети (исключение), а не «нет файла».
  bool failNet = false;
  @override
  Future<Uint8List> getBytes(Uri url, int maxBytes) async {
    requested.add(url);
    if (failNet) throw const SocketException('нет сети');
    final b = data[url.toString()];
    if (b == null) throw CoverNotFound('нет');
    return Uint8List.fromList(b);
  }
}

/// Минимальные «картинки» с правильной сигнатурой.
List<int> fakeJpeg([int extra = 20, int w = 64, int h = 48]) => [
      0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x11, 0x08, h >> 8, h & 255, w >> 8, w & 255, //
      ...List.filled(extra, 1),
    ];
List<int> fakePng([int w = 32, int h = 32]) => [
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52, //
      w >> 24, (w >> 16) & 255, (w >> 8) & 255, w & 255, h >> 24, (h >> 16) & 255, (h >> 8) & 255, h & 255, 1, 2, 3,
    ];
