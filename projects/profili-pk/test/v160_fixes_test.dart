import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:profili_pk/platform/window_mode.dart';
import 'package:profili_pk/state/cover_service.dart';

import 'support.dart';

class _Api implements CompactWindowApi {
  _Api(this.mode);
  WindowMode? mode;
  final calls = <String>[];
  bool compactDuringLeave = true;
  @override
  Future<void> enterCompact() async {
    calls.add('enter');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }

  @override
  Future<void> leaveCompact() async {
    calls.add('leave');
    compactDuringLeave = mode!.compact;
    await mode!.onBlur(); // фокус потерян посреди перехода
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }

  @override
  Future<void> showFull() async => calls.add('full');
  @override
  Future<void> hide() async => calls.add('hide');
}

Uint8List _webp(String tag, List<int> body) {
  final b = BytesBuilder()
    ..add('RIFF'.codeUnits)
    ..add([0, 0, 0, 0])
    ..add('WEBP'.codeUnits)
    ..add(tag.codeUnits)
    ..add([0, 0, 0, 0])
    ..add(body);
  return b.toBytes();
}

void main() {
  group('позиция панели по монитору и DPI', () {
    // Монитор не в нуле, DPI 144 (150%): все числа физические.
    const mon = Rect.fromLTWH(1920, 0, 2880, 1620);
    Offset at(Rect work) => compactOriginForMonitor(rcMonitor: mon, rcWork: work, dpi: 144);
    test('панель задач снизу, сверху, слева, справа', () {
      // логические: монитор x 1280..3200, ширина 1920, высота 1080
      expect(at(const Rect.fromLTRB(1920, 0, 4800, 1560)), const Offset(3200 - 360 - 12, 1040 - 460 - 12));
      expect(at(const Rect.fromLTRB(1920, 60, 4800, 1620)), const Offset(3200 - 360 - 12, 40 + 12));
      expect(at(const Rect.fromLTRB(2010, 0, 4800, 1620)), const Offset(1340 + 12, 1080 - 460 - 12));
      expect(at(const Rect.fromLTRB(1920, 0, 4710, 1620)), const Offset(3140 - 360 - 12, 1080 - 460 - 12));
    });
    test('сторона панели задач', () {
      const m = Rect.fromLTWH(0, 0, 1920, 1080);
      expect(taskbarSide(m, const Rect.fromLTRB(0, 0, 1920, 1040)), TaskbarSide.bottom);
      expect(taskbarSide(m, const Rect.fromLTRB(0, 40, 1920, 1080)), TaskbarSide.top);
      expect(taskbarSide(m, const Rect.fromLTRB(60, 0, 1920, 1080)), TaskbarSide.left);
      expect(taskbarSide(m, const Rect.fromLTRB(0, 0, 1860, 1080)), TaskbarSide.right);
      expect(taskbarSide(m, m), TaskbarSide.none);
    });
  });

  group('границы обычного окна', () {
    bool on(Offset o) => o.dx >= 0 && o.dx < 1920 && o.dy >= 0 && o.dy < 1080;
    const min = Size(900, 600);
    test('разумные и неразумные', () {
      expect(boundsSane(const Rect.fromLTWH(100, 100, 1100, 720), min, on), isTrue);
      expect(boundsSane(null, min, on), isFalse);
      expect(boundsSane(const Rect.fromLTWH(100, 100, 360, 460), min, on), isFalse); // размер панели
      expect(boundsSane(const Rect.fromLTWH(-32000, -32000, 1100, 720), min, on), isFalse); // свёрнуто
      expect(boundsSane(const Rect.fromLTWH(5000, 100, 1100, 720), min, on), isFalse); // монитор отключён
      expect(boundsSane(Rect.fromLTWH(double.nan, 0, 1100, 720), min, on), isFalse);
    });
    test('по умолчанию 1100×720 по центру, не больше рабочей области', () {
      expect(defaultNormalBounds(const Rect.fromLTWH(0, 0, 1920, 1040)), const Rect.fromLTWH(410, 160, 1100, 720));
      expect(defaultNormalBounds(const Rect.fromLTWH(0, 0, 800, 600)), const Rect.fromLTWH(0, 0, 800, 600));
    });
  });

  group('режим окна: переходы', () {
    test('потеря фокуса в переходе не мешает; compact=false до leaveCompact', () async {
      var now = DateTime(2026, 1, 1, 12);
      final api = _Api(null);
      final m = WindowMode(api, clock: () => now);
      api.mode = m;
      await m.openCompact();
      now = now.add(const Duration(seconds: 1));
      await m.closeCompact();
      expect(api.calls, ['enter', 'hide', 'leave']); // onBlur внутри leave ничего не добавил
      expect(api.compactDuringLeave, isFalse);
      expect(m.compact, isFalse);
      expect(m.busy, isFalse);
      await m.openCompact();
      now = now.add(const Duration(seconds: 1));
      await m.openFull();
      expect(api.calls.sublist(3), ['enter', 'leave', 'full']);
    });
  });

  group('WEBP и удаление старых фонов', () {
    test('размер из VP8X, VP8L, VP8', () {
      final x = _webp('VP8X', [0, 0, 0, 0, 0x0F, 0x04, 0, 0x37, 0x02, 0]); // 1040×568
      expect(imageSize(x), (w: 1040, h: 568));
      // VP8L: ширина-1 = 99 (14 бит), высота-1 = 49
      const w = 99, h = 49;
      final bits = w | (h << 14);
      final l = _webp('VP8L', [0x2F, bits & 255, (bits >> 8) & 255, (bits >> 16) & 255, (bits >> 24) & 255, 0, 0, 0, 0, 0, 0]);
      expect(imageSize(l), (w: 100, h: 50));
      final v = _webp('VP8 ', [0, 0, 0, 0x9D, 0x01, 0x2A, 200, 0, 100, 0]);
      expect(imageSize(v), (w: 200, h: 100));
      expect(imageSize(_webp('VP8 ', [0, 0, 0, 1, 2, 3, 4, 5, 6, 7])), isNull);
      expect(imageSize(_webp('VP8X', [0, 0])), isNull);
    });

    test('WEBP без читаемого размера отклоняется; огромный отклоняется', () async {
      final r = Rig();
      addTearDown(r.close);
      await expectLater(r.c.covers.saveBackground('a', _webp('VP8 ', List.filled(12, 1))), throwsA(isA<CoverException>()));
      final big = _webp('VP8X', [0, 0, 0, 0, 0xFF, 0xFF, 0x0F, 0x10, 0, 0]);
      await expectLater(r.c.covers.saveBackground('a', big), throwsA(isA<CoverException>()));
      final ok = _webp('VP8 ', [0, 0, 0, 0x9D, 0x01, 0x2A, 200, 0, 100, 0]);
      expect(await r.c.covers.saveBackground('a', ok), 'a.bg.webp');
    });

    test('saveBackground не трогает старые файлы; deleteOtherBackgrounds убирает их', () async {
      final r = Rig();
      addTearDown(r.close);
      final dir = r.c.covers.dir..createSync(recursive: true);
      File(p.join(dir.path, 'a.bg.png')).writeAsBytesSync([1]);
      File(p.join(dir.path, 'b.bg.png')).writeAsBytesSync([1]);
      final ok = _webp('VP8 ', [0, 0, 0, 0x9D, 0x01, 0x2A, 200, 0, 100, 0]);
      final name = await r.c.covers.saveBackground('a', ok);
      expect(File(p.join(dir.path, 'a.bg.png')).existsSync(), isTrue); // библиотека ещё не сохранена
      await r.c.covers.deleteOtherBackgrounds('a', name);
      expect(File(p.join(dir.path, 'a.bg.png')).existsSync(), isFalse);
      expect(File(p.join(dir.path, name)).existsSync(), isTrue);
      expect(File(p.join(dir.path, 'b.bg.png')).existsSync(), isTrue);
    });
  });
}
