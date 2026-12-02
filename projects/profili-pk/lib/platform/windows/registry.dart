import 'dart:ffi';

import 'package:ffi/ffi.dart';

// Минимум реестра через advapi32: чтение строки и своё значение в HKCU.

typedef _OpenN = Int32 Function(IntPtr, Pointer<Utf16>, Uint32, Uint32, Pointer<IntPtr>);
typedef _OpenD = int Function(int, Pointer<Utf16>, int, int, Pointer<IntPtr>);
typedef _QueryN = Int32 Function(
    IntPtr, Pointer<Utf16>, Pointer<Uint32>, Pointer<Uint32>, Pointer<Uint8>, Pointer<Uint32>);
typedef _QueryD = int Function(
    int, Pointer<Utf16>, Pointer<Uint32>, Pointer<Uint32>, Pointer<Uint8>, Pointer<Uint32>);
typedef _CloseN = Int32 Function(IntPtr);
typedef _CloseD = int Function(int);
typedef _CreateN = Int32 Function(IntPtr, Pointer<Utf16>, Uint32, Pointer<Utf16>, Uint32, Uint32,
    Pointer<Void>, Pointer<IntPtr>, Pointer<Uint32>);
typedef _CreateD = int Function(int, Pointer<Utf16>, int, Pointer<Utf16>, int, int, Pointer<Void>,
    Pointer<IntPtr>, Pointer<Uint32>);
typedef _SetN = Int32 Function(IntPtr, Pointer<Utf16>, Uint32, Uint32, Pointer<Uint8>, Uint32);
typedef _SetD = int Function(int, Pointer<Utf16>, int, int, Pointer<Uint8>, int);
typedef _EnumN = Int32 Function(IntPtr, Uint32, Pointer<Utf16>, Pointer<Uint32>, Pointer<Void>, Pointer<Void>,
    Pointer<Void>, Pointer<Void>);
typedef _EnumD = int Function(
    int, int, Pointer<Utf16>, Pointer<Uint32>, Pointer<Void>, Pointer<Void>, Pointer<Void>, Pointer<Void>);
typedef _DelN = Int32 Function(IntPtr, Pointer<Utf16>);
typedef _DelD = int Function(int, Pointer<Utf16>);

const hkcr = -2147483648; // 0x80000000
const hkcu = -2147483647; // 0x80000001
const hklm = -2147483646; // 0x80000002
const _keyRead = 0x20019;
const _keyWrite = 0x20006;
const _regSz = 1;
const _regExpandSz = 2;
const _regDword = 4;

class WinReg {
  static final DynamicLibrary _adv = DynamicLibrary.open('advapi32.dll');
  static final _OpenD _open = _adv.lookupFunction<_OpenN, _OpenD>('RegOpenKeyExW');
  static final _QueryD _query = _adv.lookupFunction<_QueryN, _QueryD>('RegQueryValueExW');
  static final _CloseD _close = _adv.lookupFunction<_CloseN, _CloseD>('RegCloseKey');
  static final _CreateD _create = _adv.lookupFunction<_CreateN, _CreateD>('RegCreateKeyExW');
  static final _SetD _set = _adv.lookupFunction<_SetN, _SetD>('RegSetValueExW');
  static final _DelD _del = _adv.lookupFunction<_DelN, _DelD>('RegDeleteValueW');

  static final _EnumD _enum = _adv.lookupFunction<_EnumN, _EnumD>('RegEnumKeyExW');

  /// Имена подразделов (только чтение). Нет ключа -> пустой список.
  static List<String> subKeys(int hive, String sub) {
    final s = sub.toNativeUtf16();
    final key = calloc<IntPtr>();
    final buf = calloc<Uint16>(256).cast<Utf16>();
    final len = calloc<Uint32>();
    final res = <String>[];
    try {
      if (_open(hive, s, 0, _keyRead, key) != 0) return res;
      try {
        for (var i = 0; i < 5000; i++) {
          len.value = 256;
          if (_enum(key.value, i, buf, len, nullptr, nullptr, nullptr, nullptr) != 0) break;
          res.add(buf.toDartString(length: len.value));
        }
      } finally {
        _close(key.value);
      }
    } finally {
      calloc.free(s);
      calloc.free(key);
      calloc.free(buf);
      calloc.free(len);
    }
    return res;
  }

  static String? readString(int hive, String sub, String name) {
    final s = sub.toNativeUtf16();
    final n = name.toNativeUtf16();
    final key = calloc<IntPtr>();
    final type = calloc<Uint32>();
    final size = calloc<Uint32>();
    try {
      if (_open(hive, s, 0, _keyRead, key) != 0) return null;
      final h = key.value;
      try {
        if (_query(h, n, nullptr, type, nullptr, size) != 0) return null;
        if (type.value != _regSz && type.value != _regExpandSz) return null;
        final bytes = size.value;
        if (bytes < 2 || bytes > 65536) return null;
        final buf = calloc<Uint8>(bytes + 2);
        try {
          if (_query(h, n, nullptr, type, buf, size) != 0) return null;
          return buf.cast<Utf16>().toDartString();
        } finally {
          calloc.free(buf);
        }
      } finally {
        _close(h);
      }
    } finally {
      calloc.free(s);
      calloc.free(n);
      calloc.free(key);
      calloc.free(type);
      calloc.free(size);
    }
  }

  /// REG_DWORD (только чтение). Нет ключа, значения или доступа -> null.
  static int? readDword(int hive, String sub, String name) {
    final s = sub.toNativeUtf16();
    final n = name.toNativeUtf16();
    final key = calloc<IntPtr>();
    final type = calloc<Uint32>();
    final size = calloc<Uint32>()..value = 4;
    final buf = calloc<Uint32>();
    try {
      if (_open(hive, s, 0, _keyRead, key) != 0) return null;
      try {
        if (_query(key.value, n, nullptr, type, buf.cast<Uint8>(), size) != 0) return null;
        if (type.value != _regDword || size.value != 4) return null;
        return buf.value;
      } finally {
        _close(key.value);
      }
    } finally {
      calloc.free(s);
      calloc.free(n);
      calloc.free(key);
      calloc.free(type);
      calloc.free(size);
      calloc.free(buf);
    }
  }

  static void setString(int hive, String sub, String name, String value) {
    final s = sub.toNativeUtf16();
    final n = name.toNativeUtf16();
    final v = value.toNativeUtf16();
    final key = calloc<IntPtr>();
    try {
      final rc = _create(hive, s, 0, nullptr, 0, _keyWrite, nullptr, key, nullptr);
      if (rc != 0) throw StateError('Реестр: код $rc');
      try {
        final bytes = (value.length + 1) * 2;
        final rc2 = _set(key.value, n, 0, _regSz, v.cast<Uint8>(), bytes);
        if (rc2 != 0) throw StateError('Реестр: код $rc2');
      } finally {
        _close(key.value);
      }
    } finally {
      calloc.free(s);
      calloc.free(n);
      calloc.free(v);
      calloc.free(key);
    }
  }

  static void deleteValue(int hive, String sub, String name) {
    final s = sub.toNativeUtf16();
    final n = name.toNativeUtf16();
    final key = calloc<IntPtr>();
    try {
      if (_open(hive, s, 0, _keyWrite, key) != 0) return;
      try {
        _del(key.value, n);
      } finally {
        _close(key.value);
      }
    } finally {
      calloc.free(s);
      calloc.free(n);
      calloc.free(key);
    }
  }
}
