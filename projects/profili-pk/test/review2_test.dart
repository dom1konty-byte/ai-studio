import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:profili_pk/platform/game_scan.dart';
import 'package:profili_pk/platform/installed_apps.dart';
import 'package:profili_pk/state/cover_service.dart';

import 'support.dart';

/// Сеть обложек: считает одновременные загрузки и держит их, пока не откроют ворота.
class _GateNet implements CoverNetwork {
  final gate = Completer<void>();
  var now = 0;
  var peak = 0;
  var calls = 0;
  @override
  Future<Uint8List> getBytes(Uri url, int maxBytes) async {
    calls++;
    now++;
    if (now > peak) peak = now;
    await gate.future;
    now--;
    return Uint8List.fromList(fakeJpeg());
  }
}

void main() {
  test('превью обложек: не больше 4 загрузок одновременно; кэш очищается', () async {
    final net = _GateNet();
    final rig = Rig(coverNet: net);
    addTearDown(rig.close);
    await rig.c.init();
    final games = [
      for (var i = 1; i <= 12; i++) FoundGame(source: GameSource.steam, id: '$i', name: 'G$i', folder: r'C:\S\G'),
    ];
    final futs = [for (final g in games) rig.c.previewCover(g)];
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(net.peak, lessThanOrEqualTo(4));
    net.gate.complete();
    final res = await Future.wait(futs);
    expect(res.every((b) => b != null), isTrue);
    expect(net.peak, lessThanOrEqualTo(4));
    final before = net.calls;
    await rig.c.previewCover(games.first);
    expect(net.calls, before); // из кэша
    rig.c.clearPreviews();
    await rig.c.previewCover(games.first);
    expect(net.calls, greaterThan(before));
  });

  test('installedApps: параллельные вызовы сканируют один раз, refresh — заново', () async {
    final rig = Rig();
    addTearDown(rig.close);
    rig.w.installed.apps = [const InstalledApp(name: 'A', path: r'C:\A\a.exe')];
    final r = await Future.wait([rig.c.installedApps(), rig.c.installedApps()]);
    expect(rig.w.installed.scans, 1);
    expect(r.first.length, 1);
    await rig.c.installedApps(refresh: true);
    expect(rig.w.installed.scans, 2);
  });
}
