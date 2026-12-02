import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../apis.dart';
import '../guid.dart';

// Схемы питания через powrprof.dll (без powercfg).

typedef _GetActiveN = Uint32 Function(IntPtr, Pointer<Pointer<Uint8>>);
typedef _GetActiveD = int Function(int, Pointer<Pointer<Uint8>>);
typedef _SetActiveN = Uint32 Function(IntPtr, Pointer<Uint8>);
typedef _SetActiveD = int Function(int, Pointer<Uint8>);
typedef _EnumN = Uint32 Function(
    IntPtr, Pointer<Uint8>, Pointer<Uint8>, Uint32, Uint32, Pointer<Uint8>, Pointer<Uint32>);
typedef _EnumD = int Function(
    int, Pointer<Uint8>, Pointer<Uint8>, int, int, Pointer<Uint8>, Pointer<Uint32>);
typedef _NameN = Uint32 Function(
    IntPtr, Pointer<Uint8>, Pointer<Uint8>, Pointer<Uint8>, Pointer<Uint8>, Pointer<Uint32>);
typedef _NameD = int Function(
    int, Pointer<Uint8>, Pointer<Uint8>, Pointer<Uint8>, Pointer<Uint8>, Pointer<Uint32>);
typedef _LocalFreeN = IntPtr Function(Pointer<Void>);
typedef _LocalFreeD = int Function(Pointer<Void>);

const _accessScheme = 16;
const _errorMoreData = 234;

class WinPower implements PowerApi {
  static final _p = DynamicLibrary.open('powrprof.dll');
  static final _getActive = _p.lookupFunction<_GetActiveN, _GetActiveD>('PowerGetActiveScheme');
  static final _setActive = _p.lookupFunction<_SetActiveN, _SetActiveD>('PowerSetActiveScheme');
  static final _enum = _p.lookupFunction<_EnumN, _EnumD>('PowerEnumerate');
  static final _name = _p.lookupFunction<_NameN, _NameD>('PowerReadFriendlyName');
  static final _localFree =
      DynamicLibrary.open('kernel32.dll').lookupFunction<_LocalFreeN, _LocalFreeD>('LocalFree');

  @override
  String? activeScheme() {
    final out = calloc<Pointer<Uint8>>();
    try {
      if (_getActive(0, out) != 0) return null;
      final g = out.value;
      final guid = bytesToGuid(g.asTypedList(16));
      _localFree(g.cast());
      return guid;
    } finally {
      calloc.free(out);
    }
  }

  @override
  void setActive(String guid) {
    final buf = calloc<Uint8>(16);
    try {
      buf.asTypedList(16).setAll(0, guidToBytes(guid));
      final rc = _setActive(0, buf);
      if (rc != 0) throw StateError('Не удалось переключить схему питания (код $rc)');
    } finally {
      calloc.free(buf);
    }
  }

  @override
  List<PowerScheme> schemes() {
    final res = <PowerScheme>[];
    final buf = calloc<Uint8>(16);
    final size = calloc<Uint32>();
    try {
      for (var i = 0; i < 100; i++) {
        size.value = 16;
        final rc = _enum(0, nullptr, nullptr, _accessScheme, i, buf, size);
        if (rc != 0) break; // ERROR_NO_MORE_ITEMS или сбой
        final bytes = Uint8List.fromList(buf.asTypedList(16));
        final guid = bytesToGuid(bytes);
        res.add(PowerScheme(guid, _friendlyName(buf) ?? guid));
      }
    } finally {
      calloc.free(buf);
      calloc.free(size);
    }
    return res;
  }

  String? _friendlyName(Pointer<Uint8> guid) {
    final size = calloc<Uint32>();
    try {
      var rc = _name(0, guid, nullptr, nullptr, nullptr, size);
      if (rc != 0 && rc != _errorMoreData) return null;
      final bytes = size.value;
      if (bytes < 2 || bytes > 4096) return null;
      final buf = calloc<Uint8>(bytes + 2);
      try {
        rc = _name(0, guid, nullptr, nullptr, buf, size);
        if (rc != 0) return null;
        return buf.cast<Utf16>().toDartString();
      } finally {
        calloc.free(buf);
      }
    } finally {
      calloc.free(size);
    }
  }
}
