import 'dart:ffi';

import 'package:ffi/ffi.dart';

import '../apis.dart';
import '../guid.dart';

// Звук через COM (vtable) прямо из Dart FFI, без C++.
// Слоты vtable: IMMDeviceEnumerator, IMMDevice, IPropertyStore, IAudioEndpointVolume — из
// документации Windows; IPolicyConfig (недокументированный, как в SoundSwitch/EarTrumpet):
// 0-2 IUnknown, 3 GetMixFormat ... 13 SetDefaultEndpoint.

typedef _ReleaseN = Uint32 Function(Pointer<Void>);
typedef _ReleaseD = int Function(Pointer<Void>);
typedef _IIOutN = Int32 Function(Pointer<Void>, Int32, Int32, Pointer<Pointer<Void>>);
typedef _IIOutD = int Function(Pointer<Void>, int, int, Pointer<Pointer<Void>>);
typedef _IdOutN = Int32 Function(Pointer<Void>, Pointer<Utf16>, Pointer<Pointer<Void>>);
typedef _IdOutD = int Function(Pointer<Void>, Pointer<Utf16>, Pointer<Pointer<Void>>);
typedef _CountN = Int32 Function(Pointer<Void>, Pointer<Uint32>);
typedef _CountD = int Function(Pointer<Void>, Pointer<Uint32>);
typedef _ItemN = Int32 Function(Pointer<Void>, Uint32, Pointer<Pointer<Void>>);
typedef _ItemD = int Function(Pointer<Void>, int, Pointer<Pointer<Void>>);
typedef _ActivateN = Int32 Function(
    Pointer<Void>, Pointer<Uint8>, Uint32, Pointer<Void>, Pointer<Pointer<Void>>);
typedef _ActivateD = int Function(
    Pointer<Void>, Pointer<Uint8>, int, Pointer<Void>, Pointer<Pointer<Void>>);
typedef _GetIdN = Int32 Function(Pointer<Void>, Pointer<Pointer<Utf16>>);
typedef _GetIdD = int Function(Pointer<Void>, Pointer<Pointer<Utf16>>);
typedef _GetValN = Int32 Function(Pointer<Void>, Pointer<Uint8>, Pointer<Uint8>);
typedef _GetValD = int Function(Pointer<Void>, Pointer<Uint8>, Pointer<Uint8>);
typedef _SetVolN = Int32 Function(Pointer<Void>, Float, Pointer<Uint8>);
typedef _SetVolD = int Function(Pointer<Void>, double, Pointer<Uint8>);
typedef _GetVolN = Int32 Function(Pointer<Void>, Pointer<Float>);
typedef _GetVolD = int Function(Pointer<Void>, Pointer<Float>);
typedef _SetMuteN = Int32 Function(Pointer<Void>, Int32, Pointer<Uint8>);
typedef _SetMuteD = int Function(Pointer<Void>, int, Pointer<Uint8>);
typedef _GetMuteN = Int32 Function(Pointer<Void>, Pointer<Int32>);
typedef _GetMuteD = int Function(Pointer<Void>, Pointer<Int32>);
typedef _SetDefN = Int32 Function(Pointer<Void>, Pointer<Utf16>, Int32);
typedef _SetDefD = int Function(Pointer<Void>, Pointer<Utf16>, int);

typedef _CoInitN = Int32 Function(Pointer<Void>, Uint32);
typedef _CoInitD = int Function(Pointer<Void>, int);
typedef _CoCreateN = Int32 Function(
    Pointer<Uint8>, Pointer<Void>, Uint32, Pointer<Uint8>, Pointer<Pointer<Void>>);
typedef _CoCreateD = int Function(
    Pointer<Uint8>, Pointer<Void>, int, Pointer<Uint8>, Pointer<Pointer<Void>>);
typedef _CoFreeN = Void Function(Pointer<Void>);
typedef _CoFreeD = void Function(Pointer<Void>);
typedef _PvClearN = Int32 Function(Pointer<Uint8>);
typedef _PvClearD = int Function(Pointer<Uint8>);

const _clsidEnumerator = 'bcde0395-e52f-467c-8e3d-c4579291692e';
const _iidEnumerator = 'a95664d2-9614-4f35-a746-de8db63617e6';
const _iidEndpointVolume = '5cdf2c82-841e-4546-9722-0cf74078229a';
const _clsidPolicyConfig = '870af99c-171d-4f9e-af0d-e63df40c2bc9';
const _iidPolicyConfig = 'f8679f50-850a-41cf-9c72-430f290290c8';
const _pkeyFriendlyName = 'a45c254e-df1c-4efd-8020-67d146a850e0'; // pid 14

const _clsctxAll = 23;
const _eRender = 0;
const _eCapture = 1;
const _eConsole = 0;
const _eMultimedia = 1;
const _eCommunications = 2;
const _stateActive = 1;
const _vtLpwstr = 31;

final _ole = DynamicLibrary.open('ole32.dll');
final _coInit = _ole.lookupFunction<_CoInitN, _CoInitD>('CoInitializeEx');
final _coCreate = _ole.lookupFunction<_CoCreateN, _CoCreateD>('CoCreateInstance');
final _coFree = _ole.lookupFunction<_CoFreeN, _CoFreeD>('CoTaskMemFree');
final _pvClear = _ole.lookupFunction<_PvClearN, _PvClearD>('PropVariantClear');

Pointer<Uint8> _guidPtr(String g) {
  final p = calloc<Uint8>(16);
  p.asTypedList(16).setAll(0, guidToBytes(g));
  return p;
}

Pointer<NativeFunction<T>> _slot<T extends Function>(Pointer<Void> self, int i) {
  final vtbl = self.cast<Pointer<Pointer<Void>>>().value;
  return vtbl[i].cast<NativeFunction<T>>();
}

void _check(int hr, String what) {
  if (hr < 0) throw StateError('Звук: $what (0x${(hr & 0xFFFFFFFF).toRadixString(16)})');
}

void _release(Pointer<Void> o) {
  if (o == nullptr) return;
  _slot<_ReleaseN>(o, 2).asFunction<_ReleaseD>()(o);
}

/// Вызывает [body] с COM-объектом и освобождает его.
T _using<T>(Pointer<Void> o, T Function(Pointer<Void>) body) {
  try {
    return body(o);
  } finally {
    _release(o);
  }
}

class WinAudio implements AudioApi {
  WinAudio() {
    // Поток Flutter уже в STA; повторный вызов вернёт S_FALSE или RPC_E_CHANGED_MODE — не важно.
    _coInit(nullptr, 2);
  }

  Pointer<Void> _create(String clsid, String iid) {
    final c = _guidPtr(clsid), i = _guidPtr(iid);
    final out = calloc<Pointer<Void>>();
    try {
      _check(_coCreate(c, nullptr, _clsctxAll, i, out), 'CoCreateInstance');
      return out.value;
    } finally {
      calloc.free(c);
      calloc.free(i);
      calloc.free(out);
    }
  }

  Pointer<Void> _enumerator() => _create(_clsidEnumerator, _iidEnumerator);

  Pointer<Void> _device(Pointer<Void> en, String id) {
    final s = id.toNativeUtf16();
    final out = calloc<Pointer<Void>>();
    try {
      _check(_slot<_IdOutN>(en, 5).asFunction<_IdOutD>()(en, s, out), 'GetDevice');
      return out.value;
    } finally {
      calloc.free(s);
      calloc.free(out);
    }
  }

  String _deviceId(Pointer<Void> dev) {
    final out = calloc<Pointer<Utf16>>();
    try {
      _check(_slot<_GetIdN>(dev, 5).asFunction<_GetIdD>()(dev, out), 'GetId');
      final s = out.value.toDartString();
      _coFree(out.value.cast());
      return s;
    } finally {
      calloc.free(out);
    }
  }

  String _friendlyName(Pointer<Void> dev) {
    final out = calloc<Pointer<Void>>();
    final key = calloc<Uint8>(20);
    final pv = calloc<Uint8>(24); // PROPVARIANT на x64
    try {
      key.asTypedList(16).setAll(0, guidToBytes(_pkeyFriendlyName));
      (key + 16).cast<Uint32>().value = 14;
      _check(_slot<_ItemN>(dev, 4).asFunction<_ItemD>()(dev, 0, out), 'OpenPropertyStore'); // STGM_READ = 0
      return _using(out.value, (store) {
        _check(_slot<_GetValN>(store, 5).asFunction<_GetValD>()(store, key, pv), 'GetValue');
        if (pv.cast<Uint16>().value != _vtLpwstr) return '';
        final p = (pv + 8).cast<Pointer<Utf16>>().value;
        return p == nullptr ? '' : p.toDartString();
      });
    } finally {
      _pvClear(pv); // обнулённый PROPVARIANT (VT_EMPTY) очищать безопасно
      calloc.free(out);
      calloc.free(key);
      calloc.free(pv);
    }
  }

  @override
  List<AudioDevice> devices() => _list(_eRender);

  @override
  List<AudioDevice> captureDevices() => _list(_eCapture);

  List<AudioDevice> _list(int flow) {
    return _using(_enumerator(), (en) {
      final coll = calloc<Pointer<Void>>();
      final count = calloc<Uint32>();
      try {
        _check(_slot<_IIOutN>(en, 3).asFunction<_IIOutD>()(en, flow, _stateActive, coll), 'EnumAudioEndpoints');
        return _using(coll.value, (c) {
          _check(_slot<_CountN>(c, 3).asFunction<_CountD>()(c, count), 'GetCount');
          final res = <AudioDevice>[];
          for (var i = 0; i < count.value; i++) {
            final item = calloc<Pointer<Void>>();
            try {
              _check(_slot<_ItemN>(c, 4).asFunction<_ItemD>()(c, i, item), 'Item');
              _using(item.value, (d) {
                final id = _deviceId(d);
                final name = _friendlyName(d);
                res.add(AudioDevice(id, name.isEmpty ? id : name));
              });
            } finally {
              calloc.free(item);
            }
          }
          return res;
        });
      } finally {
        calloc.free(coll);
        calloc.free(count);
      }
    });
  }

  @override
  String? defaultDeviceId() => _defaultId(_eRender);

  @override
  String? defaultCaptureId() => _defaultId(_eCapture);

  String? _defaultId(int flow) {
    return _using(_enumerator(), (en) {
      final out = calloc<Pointer<Void>>();
      try {
        final hr = _slot<_IIOutN>(en, 4).asFunction<_IIOutD>()(en, flow, _eConsole, out);
        if (hr < 0) return null; // нет устройств вывода
        return _using(out.value, _deviceId);
      } finally {
        calloc.free(out);
      }
    });
  }

  @override
  void setDefault(String id) => _setDefaultAll(id);

  /// Для устройства записи SetDefaultEndpoint тот же: роли применяются к его потоку (eCapture).
  @override
  void setDefaultCapture(String id) => _setDefaultAll(id);

  void _setDefaultAll(String id) {
    final pc = _create(_clsidPolicyConfig, _iidPolicyConfig);
    _using(pc, (p) {
      final s = id.toNativeUtf16();
      try {
        final fn = _slot<_SetDefN>(p, 13).asFunction<_SetDefD>();
        for (final role in const [_eConsole, _eMultimedia, _eCommunications]) {
          _check(fn(p, s, role), 'SetDefaultEndpoint');
        }
      } finally {
        calloc.free(s);
      }
    });
  }

  /// Громкость устройства; пустой id = устройство по умолчанию.
  T _withVolume<T>(String id, T Function(Pointer<Void> vol) body) {
    return _using(_enumerator(), (en) {
      final dev = id.isEmpty ? _defaultDevice(en) : _device(en, id);
      return _using(dev, (d) {
        final iid = _guidPtr(_iidEndpointVolume);
        final out = calloc<Pointer<Void>>();
        try {
          _check(_slot<_ActivateN>(d, 3).asFunction<_ActivateD>()(d, iid, _clsctxAll, nullptr, out), 'Activate');
          return _using(out.value, body);
        } finally {
          calloc.free(iid);
          calloc.free(out);
        }
      });
    });
  }

  Pointer<Void> _defaultDevice(Pointer<Void> en) {
    final out = calloc<Pointer<Void>>();
    try {
      _check(_slot<_IIOutN>(en, 4).asFunction<_IIOutD>()(en, _eRender, _eConsole, out), 'GetDefaultAudioEndpoint');
      return out.value;
    } finally {
      calloc.free(out);
    }
  }

  @override
  int getVolume(String id) => _withVolume(id, (v) {
        final f = calloc<Float>();
        try {
          _check(_slot<_GetVolN>(v, 9).asFunction<_GetVolD>()(v, f), 'GetMasterVolumeLevelScalar');
          return (f.value * 100).round();
        } finally {
          calloc.free(f);
        }
      });

  @override
  void setVolume(String id, int percent) => _withVolume(id, (v) {
        final level = percent.clamp(0, 100) / 100.0;
        _check(_slot<_SetVolN>(v, 7).asFunction<_SetVolD>()(v, level, nullptr), 'SetMasterVolumeLevelScalar');
      });

  @override
  bool getMute(String id) => _withVolume(id, (v) {
        final m = calloc<Int32>();
        try {
          _check(_slot<_GetMuteN>(v, 15).asFunction<_GetMuteD>()(v, m), 'GetMute');
          return m.value != 0;
        } finally {
          calloc.free(m);
        }
      });

  @override
  void setMute(String id, bool mute) => _withVolume(id, (v) {
        _check(_slot<_SetMuteN>(v, 14).asFunction<_SetMuteD>()(v, mute ? 1 : 0, nullptr), 'SetMute');
      });
}
