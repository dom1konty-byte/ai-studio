import 'dart:async';
import 'dart:ffi';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

import '../../models/hotkey.dart';
import '../apis.dart';

// Глобальные горячие клавиши: отдельный isolate держит RegisterHotKey(NULL, ...)
// и крутит GetMessageW. WM_HOTKEY -> SendPort. Остановка: PostThreadMessageW(WM_QUIT).

const _wmHotkey = 0x0312;
const _wmQuit = 0x0012;
const _wmUser = 0x0400;
const _modNoRepeat = 0x4000;

typedef _RegN = Int32 Function(IntPtr, Int32, Uint32, Uint32);
typedef _RegD = int Function(int, int, int, int);
typedef _UnregN = Int32 Function(IntPtr, Int32);
typedef _UnregD = int Function(int, int);
typedef _GetMsgN = Int32 Function(Pointer<Uint8>, IntPtr, Uint32, Uint32);
typedef _GetMsgD = int Function(Pointer<Uint8>, int, int, int);
typedef _PeekN = Int32 Function(Pointer<Uint8>, IntPtr, Uint32, Uint32, Uint32);
typedef _PeekD = int Function(Pointer<Uint8>, int, int, int, int);
typedef _TidN = Uint32 Function();
typedef _TidD = int Function();
typedef _PostN = Int32 Function(Uint32, Uint32, IntPtr, IntPtr);
typedef _PostD = int Function(int, int, int, int);

/// args: [SendPort, список из троек id, mods, vk]
void _hotkeyMain(List<Object> args) {
  final out = args[0] as SendPort;
  final flat = (args[1] as List).cast<int>();
  final u = DynamicLibrary.open('user32.dll');
  final k = DynamicLibrary.open('kernel32.dll');
  final reg = u.lookupFunction<_RegN, _RegD>('RegisterHotKey');
  final unreg = u.lookupFunction<_UnregN, _UnregD>('UnregisterHotKey');
  final getMsg = u.lookupFunction<_GetMsgN, _GetMsgD>('GetMessageW');
  final peek = u.lookupFunction<_PeekN, _PeekD>('PeekMessageW');
  final tid = k.lookupFunction<_TidN, _TidD>('GetCurrentThreadId')();
  // Буфер под MSG (48 байт на x64): message со смещения 8, wParam со смещения 16.
  final msg = calloc<Uint8>(64);
  final registered = <int>[];
  final failed = <int>[];
  try {
    // Создаёт очередь сообщений потока, иначе PostThreadMessageW не дойдёт.
    peek(msg, 0, _wmUser, _wmUser, 0);
    // tid уходит первым, до регистрации: остановить isolate можно в любой момент.
    out.send({'tid': tid});
    for (var i = 0; i + 2 < flat.length; i += 3) {
      if (reg(0, flat[i], flat[i + 1] | _modNoRepeat, flat[i + 2]) != 0) {
        registered.add(flat[i]);
      } else {
        failed.add(flat[i]);
      }
    }
    out.send({'failed': failed});
    final data = msg.cast<Uint64>();
    while (true) {
      final r = getMsg(msg, 0, 0, 0);
      if (r <= 0) break; // 0 = WM_QUIT, -1 = сбой
      final message = (msg + 8).cast<Uint32>().value;
      if (message == _wmHotkey) out.send(data[2]); // wParam
    }
  } finally {
    for (final id in registered) {
      unreg(0, id);
    }
    calloc.free(msg);
  }
}

class WinHotkeys implements HotkeyApi {
  final _ctl = StreamController<int>.broadcast();
  Isolate? _iso;
  ReceivePort? _port;
  int _tid = 0;
  Completer<void>? _exited;
  // Все изменения идут строго по очереди: два isolate одновременно не бывает.
  Future<void> _chain = Future.value();

  @override
  Stream<int> get presses => _ctl.stream;

  Future<T> _serial<T>(Future<T> Function() body) {
    final run = _chain.then((_) => body());
    _chain = run.then((_) {}, onError: (_) {});
    return run;
  }

  Future<void> _stop() async {
    final iso = _iso;
    if (iso == null) return;
    _iso = null;
    final exited = _exited;
    var asked = false;
    if (_tid != 0) {
      final post = DynamicLibrary.open('user32.dll').lookupFunction<_PostN, _PostD>('PostThreadMessageW');
      asked = post(_tid, _wmQuit, 0, 0) != 0;
    }
    try {
      if (!asked) throw TimeoutException('нет tid');
      await exited?.future.timeout(const Duration(seconds: 2));
    } catch (_) {
      iso.kill(priority: Isolate.immediate);
    }
    _port?.close();
    _port = null;
    _tid = 0;
  }

  @override
  Future<Set<int>> setAll(Map<int, String> bindings) => _serial(() => _setAll(bindings));

  Future<Set<int>> _setAll(Map<int, String> bindings) async {
    await _stop();
    final failed = <int>{};
    final flat = <int>[];
    for (final e in bindings.entries) {
      final hk = parseHotkey(e.value);
      if (hk == null) {
        failed.add(e.key);
      } else {
        flat.addAll([e.key, hk.mods, hk.vk]);
      }
    }
    if (flat.isEmpty) return failed;
    final port = ReceivePort();
    final ready = Completer<Map>();
    final exited = Completer<void>();
    port.listen((m) {
      if (m is Map) {
        if (m.containsKey('tid')) {
          _tid = m['tid'] as int;
        } else if (!ready.isCompleted) {
          ready.complete(m);
        }
      } else if (m is int) {
        _ctl.add(m);
      } else if (m == null && !exited.isCompleted) {
        exited.complete();
      }
    });
    _port = port;
    _exited = exited;
    _iso = await Isolate.spawn(_hotkeyMain, <Object>[port.sendPort, flat],
        onExit: port.sendPort, debugName: 'hotkeys');
    try {
      final r = await ready.future.timeout(const Duration(seconds: 3));
      failed.addAll((r['failed'] as List).cast<int>());
    } catch (_) {
      failed.addAll(bindings.keys);
      await _stop(); // isolate не должен жить без учёта
    }
    return failed;
  }

  @override
  Future<void> dispose() => _serial(() async {
        await _stop();
        if (!_ctl.isClosed) await _ctl.close();
      });
}
