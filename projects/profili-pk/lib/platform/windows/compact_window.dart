import 'dart:ffi' hide Size;
import 'dart:ui' show PlatformDispatcher, Rect, Size;

import 'package:ffi/ffi.dart';
import 'package:window_manager/window_manager.dart';

import '../window_mode.dart';
import 'single_instance.dart';

typedef _SpiN = Int32 Function(Uint32, Uint32, Pointer<Void>, Uint32);
typedef _SpiD = int Function(int, int, Pointer<Void>, int);
typedef _MetricN = Int32 Function(Int32);
typedef _MetricD = int Function(int);
typedef _DwmN = Int32 Function(IntPtr, Uint32, Pointer<Int32>, Uint32);
typedef _DwmD = int Function(int, int, Pointer<Int32>, int);
typedef _FindN = IntPtr Function(Pointer<Utf16>, Pointer<Utf16>);
typedef _FindD = int Function(Pointer<Utf16>, Pointer<Utf16>);

/// Экран и рабочая область (без панели задач) в логических пикселях; null — не удалось.
({Rect screen, Rect work})? readWorkArea() {
  try {
    final u = DynamicLibrary.open('user32.dll');
    final spi = u.lookupFunction<_SpiN, _SpiD>('SystemParametersInfoW');
    final metric = u.lookupFunction<_MetricN, _MetricD>('GetSystemMetrics');
    final rect = calloc<Int32>(4);
    try {
      if (spi(0x0030, 0, rect.cast(), 0) == 0) return null; // SPI_GETWORKAREA
      final k = _ratio();
      final work = Rect.fromLTRB(rect[0] / k, rect[1] / k, rect[2] / k, rect[3] / k);
      final screen = Rect.fromLTWH(0, 0, metric(0) / k, metric(1) / k); // SM_CXSCREEN, SM_CYSCREEN
      return (screen: screen, work: work);
    } finally {
      calloc.free(rect);
    }
  } catch (_) {
    return null;
  }
}

double _ratio() {
  final v = PlatformDispatcher.instance.views;
  final r = v.isEmpty ? 1.0 : v.first.devicePixelRatio;
  return r <= 0 ? 1.0 : r;
}

/// Скругление углов у окна без рамки (Windows 11; на старых системах ничего не делает).
void _roundCorners() {
  try {
    final u = DynamicLibrary.open('user32.dll');
    final find = u.lookupFunction<_FindN, _FindD>('FindWindowW');
    final dwm = DynamicLibrary.open('dwmapi.dll').lookupFunction<_DwmN, _DwmD>('DwmSetWindowAttribute');
    final cls = mainWindowClass.toNativeUtf16();
    final title = mainWindowTitle.toNativeUtf16();
    final pref = calloc<Int32>()..value = 2; // DWMWCP_ROUND
    try {
      final h = find(cls, title);
      if (h != 0) dwm(h, 33, pref, 4); // DWMWA_WINDOW_CORNER_PREFERENCE
    } finally {
      calloc.free(cls);
      calloc.free(title);
      calloc.free(pref);
    }
  } catch (_) {}
}

/// Мини-панель на настоящем окне через window_manager.
class WindowManagerCompact implements CompactWindowApi {
  Rect? _saved;
  bool _wasMax = false;
  bool _in = false;

  static const _minNormal = Size(900, 600);

  @override
  Future<void> enterCompact() async {
    if (!_in) {
      _in = true;
      _wasMax = await windowManager.isMaximized();
      if (_wasMax) await windowManager.unmaximize();
      _saved = await windowManager.getBounds();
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
    final wa = readWorkArea();
    if (wa != null) {
      final o = compactOrigin(screen: wa.screen, work: wa.work);
      await windowManager.setPosition(o);
    }
    _roundCorners();
    try {
      if (await windowManager.isMinimized()) await windowManager.restore();
    } catch (_) {}
    await windowManager.show();
    await windowManager.focus();
  }

  @override
  Future<void> leaveCompact() async {
    if (!_in) return;
    _in = false;
    await windowManager.setAlwaysOnTop(false);
    await windowManager.setSkipTaskbar(false);
    try {
      await windowManager.setOpacity(1);
    } catch (_) {}
    await windowManager.setTitleBarStyle(TitleBarStyle.normal);
    await windowManager.setResizable(true);
    await windowManager.setMinimumSize(_minNormal);
    final b = _saved;
    if (b != null) await windowManager.setBounds(b);
    if (_wasMax) await windowManager.maximize();
  }

  @override
  Future<void> showFull() async {
    try {
      if (await windowManager.isMinimized()) await windowManager.restore();
    } catch (_) {}
    await windowManager.show();
    await windowManager.focus();
  }

  @override
  Future<void> hide() => windowManager.hide();
}
