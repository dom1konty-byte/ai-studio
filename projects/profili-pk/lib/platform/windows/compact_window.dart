import 'dart:ffi' hide Size;
import 'dart:ui' show PlatformDispatcher, Rect, Size;

import 'package:ffi/ffi.dart';
import 'package:window_manager/window_manager.dart';

import '../window_mode.dart';
import 'single_instance.dart';

typedef _CursorN = Int32 Function(Pointer<Int32>);
typedef _CursorD = int Function(Pointer<Int32>);
typedef _MonFromPtN = IntPtr Function(Int64, Uint32);
typedef _MonFromPtD = int Function(int, int);
typedef _MonInfoN = Int32 Function(IntPtr, Pointer<Int32>);
typedef _MonInfoD = int Function(int, Pointer<Int32>);
typedef _DpiMonN = Int32 Function(IntPtr, Int32, Pointer<Uint32>, Pointer<Uint32>);
typedef _DpiMonD = int Function(int, int, Pointer<Uint32>, Pointer<Uint32>);
typedef _HwndN = IntPtr Function();
typedef _HwndD = int Function();
typedef _DpiWinN = Uint32 Function(IntPtr);
typedef _DpiWinD = int Function(int);
typedef _DwmN = Int32 Function(IntPtr, Uint32, Pointer<Int32>, Uint32);
typedef _DwmD = int Function(int, int, Pointer<Int32>, int);
typedef _FindN = IntPtr Function(Pointer<Utf16>, Pointer<Utf16>);
typedef _FindD = int Function(Pointer<Utf16>, Pointer<Utf16>);

/// Монитор в физических пикселях: рамка, рабочая область и DPI (96 = 100%).
typedef MonitorInfo = ({Rect monitor, Rect work, double dpi});

int _pt(int x, int y) => (x & 0xFFFFFFFF) | (y << 32);

int _dpiOf(int hmon) {
  try {
    final dx = calloc<Uint32>(), dy = calloc<Uint32>();
    try {
      final f = DynamicLibrary.open('shcore.dll').lookupFunction<_DpiMonN, _DpiMonD>('GetDpiForMonitor');
      if (f(hmon, 0, dx, dy) == 0 && dx.value > 0) return dx.value; // MDT_EFFECTIVE_DPI
    } finally {
      calloc.free(dx);
      calloc.free(dy);
    }
  } catch (_) {}
  try {
    final u = DynamicLibrary.open('user32.dll');
    final h = u.lookupFunction<_HwndN, _HwndD>('GetActiveWindow')();
    if (h != 0) {
      final d = u.lookupFunction<_DpiWinN, _DpiWinD>('GetDpiForWindow')(h);
      if (d > 0) return d;
    }
  } catch (_) {}
  return (_ratio() * 96).round();
}

MonitorInfo? _monitorAt(int x, int y, int flags) {
  try {
    final u = DynamicLibrary.open('user32.dll');
    final from = u.lookupFunction<_MonFromPtN, _MonFromPtD>('MonitorFromPoint');
    final info = u.lookupFunction<_MonInfoN, _MonInfoD>('GetMonitorInfoW');
    final hmon = from(_pt(x, y), flags);
    if (hmon == 0) return null;
    final mi = calloc<Int32>(10); // MONITORINFO: cbSize, rcMonitor, rcWork, dwFlags
    try {
      mi[0] = 40;
      if (info(hmon, mi) == 0) return null;
      return (
        monitor: Rect.fromLTRB(mi[1].toDouble(), mi[2].toDouble(), mi[3].toDouble(), mi[4].toDouble()),
        work: Rect.fromLTRB(mi[5].toDouble(), mi[6].toDouble(), mi[7].toDouble(), mi[8].toDouble()),
        dpi: _dpiOf(hmon).toDouble(),
      );
    } finally {
      calloc.free(mi);
    }
  } catch (_) {
    return null;
  }
}

/// Монитор под курсором (ближайший); null — не удалось.
MonitorInfo? readCursorMonitor() {
  try {
    final u = DynamicLibrary.open('user32.dll');
    final pt = calloc<Int32>(2);
    try {
      if (u.lookupFunction<_CursorN, _CursorD>('GetCursorPos')(pt) == 0) return null;
      return _monitorAt(pt[0], pt[1], 2); // MONITOR_DEFAULTTONEAREST
    } finally {
      calloc.free(pt);
    }
  } catch (_) {
    return null;
  }
}

/// Точка (физические пиксели) лежит на каком-то мониторе.
bool _onAnyMonitor(int x, int y) => _monitorAt(x, y, 0) != null; // MONITOR_DEFAULTTONULL

double _ratio() {
  final v = PlatformDispatcher.instance.views;
  final r = v.isEmpty ? 1.0 : v.first.devicePixelRatio;
  return r <= 0 ? 1.0 : r;
}

/// Скругление углов у окна без рамки (Windows 11; на старых системах ничего не делает).
/// Вызывать после show(): окно уже активно, берём его HWND.
void _roundCorners() {
  try {
    final u = DynamicLibrary.open('user32.dll');
    final dwm = DynamicLibrary.open('dwmapi.dll').lookupFunction<_DwmN, _DwmD>('DwmSetWindowAttribute');
    var h = u.lookupFunction<_HwndN, _HwndD>('GetActiveWindow')();
    if (h == 0) {
      final find = u.lookupFunction<_FindN, _FindD>('FindWindowW');
      final cls = mainWindowClass.toNativeUtf16();
      final title = mainWindowTitle.toNativeUtf16();
      try {
        h = find(cls, title);
      } finally {
        calloc.free(cls);
        calloc.free(title);
      }
    }
    if (h == 0) return;
    final pref = calloc<Int32>()..value = 2; // DWMWCP_ROUND
    try {
      dwm(h, 33, pref, 4); // DWMWA_WINDOW_CORNER_PREFERENCE
    } finally {
      calloc.free(pref);
    }
  } catch (_) {}
}

/// Мини-панель на настоящем окне через window_manager.
class WindowManagerCompact with WindowListener implements CompactWindowApi {
  WindowManagerCompact() {
    windowManager.addListener(this);
  }

  Rect? _saved;
  Rect? _lastNormal; // последние нормальные границы (логические), пока окно не в режиме панели
  bool _wasMax = false;
  bool _in = false;

  static const _minNormal = Size(900, 600);

  @override
  void onWindowMoved() => _remember();
  @override
  void onWindowResized() => _remember();

  bool _saneLogical(Rect? b) {
    final k = _ratio();
    return boundsSane(b, _minNormal, (o) => _onAnyMonitor((o.dx * k).round(), (o.dy * k).round()));
  }

  Future<void> _remember() async {
    if (_in) return;
    try {
      if (!await windowManager.isVisible() || await windowManager.isMinimized() || await windowManager.isMaximized()) return;
      final b = await windowManager.getBounds();
      if (!_in && _saneLogical(b)) _lastNormal = b;
    } catch (_) {}
  }

  @override
  Future<void> enterCompact() async {
    if (!_in) {
      _in = true;
      try {
        if (await windowManager.isMinimized()) await windowManager.restore();
      } catch (_) {}
      final visible = await windowManager.isVisible();
      _wasMax = await windowManager.isMaximized();
      if (_wasMax && visible) await windowManager.unmaximize();
      Rect? cur;
      if (visible) {
        try {
          cur = await windowManager.getBounds();
        } catch (_) {}
      }
      if (!_saneLogical(cur)) cur = _lastNormal;
      if (!_saneLogical(cur)) {
        final m = readCursorMonitor();
        final k = m == null ? 1.0 : m.dpi / 96;
        final w = m == null ? const Rect.fromLTWH(0, 0, 1280, 800) : Rect.fromLTRB(m.work.left / k, m.work.top / k, m.work.right / k, m.work.bottom / k);
        cur = defaultNormalBounds(w);
      }
      _saved = cur;
      await windowManager.setMinimumSize(compactSize);
      await windowManager.setResizable(false);
      await windowManager.setAsFrameless();
      await windowManager.setSkipTaskbar(true);
      await windowManager.setAlwaysOnTop(true);
      try {
        await windowManager.setOpacity(0.96);
      } catch (_) {}
    }
    await windowManager.setSize(compactSize);
    final m = readCursorMonitor();
    if (m != null) {
      await windowManager.setPosition(compactOriginForMonitor(rcMonitor: m.monitor, rcWork: m.work, dpi: m.dpi));
    }
    try {
      if (await windowManager.isMinimized()) await windowManager.restore();
    } catch (_) {}
    await windowManager.show();
    await windowManager.focus();
    _roundCorners();
  }

  @override
  Future<void> leaveCompact() async {
    if (!_in) return;
    _in = false;
    try {
      await windowManager.setAlwaysOnTop(false);
      await windowManager.setSkipTaskbar(false);
      try {
        await windowManager.setOpacity(1);
      } catch (_) {}
      await windowManager.setTitleBarStyle(TitleBarStyle.normal);
      await windowManager.setResizable(true);
      await windowManager.setMinimumSize(_minNormal);
    } finally {
      final b = _saved;
      if (b != null) await windowManager.setBounds(b);
      if (_wasMax) await windowManager.maximize();
    }
  }

  @override
  Future<void> showFull() async {
    try {
      if (await windowManager.isMinimized()) await windowManager.restore();
    } catch (_) {}
    await windowManager.show();
    await windowManager.focus();
    await _remember();
  }

  @override
  Future<void> hide() => windowManager.hide();
}
