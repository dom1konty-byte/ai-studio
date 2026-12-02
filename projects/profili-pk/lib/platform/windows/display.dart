import 'dart:ffi';

import 'package:ffi/ffi.dart';

import '../../models/action_config.dart';
import '../apis.dart';

// Экран: EnumDisplaySettingsW + ChangeDisplaySettingsExW. Без CDS_UPDATEREGISTRY:
// изменение временное, после перезагрузки вернётся прежний режим.

typedef _EnumSetN = Int32 Function(Pointer<Utf16>, Uint32, Pointer<Uint8>);
typedef _EnumSetD = int Function(Pointer<Utf16>, int, Pointer<Uint8>);
typedef _ChangeN = Int32 Function(Pointer<Utf16>, Pointer<Uint8>, IntPtr, Uint32, Pointer<Void>);
typedef _ChangeD = int Function(Pointer<Utf16>, Pointer<Uint8>, int, int, Pointer<Void>);
typedef _EnumDevN = Int32 Function(Pointer<Utf16>, Uint32, Pointer<Uint8>, Uint32);
typedef _EnumDevD = int Function(Pointer<Utf16>, int, Pointer<Uint8>, int);

// DEVMODEW: 220 байт, поля по смещениям.
const _dmSize = 220;
const _offSize = 68;
const _offFields = 72;
const _offOrientation = 84; // dmDisplayOrientation
const _offBpp = 168;
const _offWidth = 172;
const _offHeight = 176;
const _offFreq = 184;
const _dmBpp = 0x40000;
const _dmWidth = 0x80000;
const _dmHeight = 0x100000;
const _dmFreq = 0x400000;
const _enumCurrent = 0xFFFFFFFF;
const _cdsTest = 2;

// DISPLAY_DEVICEW: 840 байт.
const _ddSize = 840;
const _ddOffState = 324;
const _ddPrimary = 4;

const _results = {
  1: 'нужна перезагрузка',
  -1: 'не удалось сменить режим',
  -2: 'режим не поддерживается',
  -3: 'недопустимые параметры',
  -4: 'недопустимые флаги',
  -5: 'драйвер не принял режим',
};

class WinDisplay implements DisplayApi {
  static final _u = DynamicLibrary.open('user32.dll');
  static final _enumSet = _u.lookupFunction<_EnumSetN, _EnumSetD>('EnumDisplaySettingsW');
  static final _change = _u.lookupFunction<_ChangeN, _ChangeD>('ChangeDisplaySettingsExW');
  static final _enumDev = _u.lookupFunction<_EnumDevN, _EnumDevD>('EnumDisplayDevicesW');

  Pointer<Utf16> _dev(String d) => d.isEmpty ? nullptr : d.toNativeUtf16();
  void _free(Pointer<Utf16> p) {
    if (p != nullptr) calloc.free(p);
  }

  Pointer<Uint8> _newMode() {
    final m = calloc<Uint8>(_dmSize);
    m.cast<Uint16>()[_offSize ~/ 2] = _dmSize;
    return m;
  }

  int _u32(Pointer<Uint8> m, int off) => (m + off).cast<Uint32>().value;
  void _setU32(Pointer<Uint8> m, int off, int v) => (m + off).cast<Uint32>().value = v;

  @override
  String? primaryDevice() {
    final dd = calloc<Uint8>(_ddSize);
    try {
      for (var i = 0; i < 32; i++) {
        dd.cast<Uint32>().value = _ddSize;
        if (_enumDev(nullptr, i, dd, 0) == 0) break;
        if (_u32(dd, _ddOffState) & _ddPrimary != 0) return (dd + 4).cast<Utf16>().toDartString();
      }
      return null;
    } finally {
      calloc.free(dd);
    }
  }

  @override
  DisplayMode? current(String device) {
    final d = _dev(device);
    final m = _newMode();
    try {
      if (_enumSet(d, _enumCurrent, m) == 0) return null;
      return DisplayMode(_u32(m, _offWidth), _u32(m, _offHeight), _u32(m, _offFreq));
    } finally {
      _free(d);
      calloc.free(m);
    }
  }

  @override
  List<DisplayMode> supported(String device) {
    final d = _dev(device);
    final m = _newMode();
    final cur = _newMode();
    final set = <DisplayMode>{};
    try {
      final hasCur = _enumSet(d, _enumCurrent, cur) != 0;
      for (var i = 0; i < 5000; i++) {
        if (_enumSet(d, i, m) == 0) break;
        if (_u32(m, _offBpp) < 32) continue;
        if (hasCur && _u32(m, _offOrientation) != _u32(cur, _offOrientation)) continue;
        final hz = _u32(m, _offFreq);
        if (hz <= 1) continue; // 0/1 = «режим по умолчанию», не реальная частота
        set.add(DisplayMode(_u32(m, _offWidth), _u32(m, _offHeight), hz));
      }
    } finally {
      _free(d);
      calloc.free(m);
      calloc.free(cur);
    }
    final list = set.toList()
      ..sort((a, b) {
        final byW = b.width.compareTo(a.width);
        if (byW != 0) return byW;
        final byH = b.height.compareTo(a.height);
        return byH != 0 ? byH : b.hz.compareTo(a.hz);
      });
    return list;
  }

  String _text(int rc) => _results[rc] ?? 'код $rc';

  @override
  void apply(String device, DisplayMode mode) {
    final d = _dev(device);
    final m = _newMode();
    try {
      // Берём текущие настройки целиком и меняем только размер и частоту.
      if (_enumSet(d, _enumCurrent, m) == 0) throw StateError('Не удалось прочитать режим экрана');
      _setU32(m, _offWidth, mode.width);
      _setU32(m, _offHeight, mode.height);
      _setU32(m, _offFreq, mode.hz);
      _setU32(m, _offFields, _u32(m, _offFields) | _dmBpp | _dmWidth | _dmHeight | _dmFreq);
      final test = _change(d, m, 0, _cdsTest, nullptr);
      if (test != 0) throw StateError('Режим ${mode.width}×${mode.height}, ${mode.hz} Гц: ${_text(test)}');
      final rc = _change(d, m, 0, 0, nullptr);
      if (rc != 0) throw StateError('Не удалось сменить режим: ${_text(rc)}');
    } finally {
      _free(d);
      calloc.free(m);
    }
  }

  @override
  void restore(String device, DisplayMode snapshot) {
    final d = _dev(device);
    try {
      // Сначала режим из реестра (то, что было до нас).
      _change(d, nullptr, 0, 0, nullptr);
    } finally {
      _free(d);
    }
    if (current(device) != snapshot) {
      apply(device, snapshot);
    }
  }
}
