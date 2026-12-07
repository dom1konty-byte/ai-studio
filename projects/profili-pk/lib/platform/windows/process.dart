import 'dart:async';
import 'dart:ffi';
import 'dart:io' show Platform;

import 'package:ffi/ffi.dart';

import '../apis.dart';

// Процессы через kernel32/user32. Подход из chistka-pk/proc_ffi.dart.

final class _ProcessEntry extends Struct {
  @Uint32()
  external int dwSize;
  @Uint32()
  external int cntUsage;
  @Uint32()
  external int pid;
  @IntPtr()
  external int heapId;
  @Uint32()
  external int moduleId;
  @Uint32()
  external int threads;
  @Uint32()
  external int parentPid;
  @Int32()
  external int priClass;
  @Uint32()
  external int flags;
  @Array(260)
  external Array<Uint16> exeFile;
}

typedef _SnapN = IntPtr Function(Uint32, Uint32);
typedef _SnapD = int Function(int, int);
typedef _FirstN = Int32 Function(IntPtr, Pointer<_ProcessEntry>);
typedef _FirstD = int Function(int, Pointer<_ProcessEntry>);
typedef _OpenN = IntPtr Function(Uint32, Int32, Uint32);
typedef _OpenD = int Function(int, int, int);
typedef _CloseN = Int32 Function(IntPtr);
typedef _CloseD = int Function(int);
typedef _ImgN = Int32 Function(IntPtr, Uint32, Pointer<Utf16>, Pointer<Uint32>);
typedef _ImgD = int Function(int, int, Pointer<Utf16>, Pointer<Uint32>);
typedef _TermN = Int32 Function(IntPtr, Uint32);
typedef _TermD = int Function(int, int);
typedef _PrioN = Int32 Function(IntPtr, Uint32);
typedef _PrioD = int Function(int, int);
typedef _EnumCb = Int32 Function(IntPtr, IntPtr);
typedef _EnumN = Int32 Function(Pointer<NativeFunction<_EnumCb>>, IntPtr);
typedef _EnumD = int Function(Pointer<NativeFunction<_EnumCb>>, int);
typedef _WinPidN = Uint32 Function(IntPtr, Pointer<Uint32>);
typedef _WinPidD = int Function(int, Pointer<Uint32>);
typedef _VisibleN = Int32 Function(IntPtr);
typedef _VisibleD = int Function(int);
typedef _GetWinN = IntPtr Function(IntPtr, Uint32);
typedef _GetWinD = int Function(int, int);
typedef _TextLenN = Int32 Function(IntPtr);
typedef _TextLenD = int Function(int);
typedef _LongN = Int32 Function(IntPtr, Int32);
typedef _LongD = int Function(int, int);
typedef _HwndN = Int32 Function(IntPtr);
typedef _HwndD = int Function(int);
typedef _ShowN = Int32 Function(IntPtr, Int32);
typedef _ShowD = int Function(int, int);
typedef _PostN = Int32 Function(IntPtr, Uint32, IntPtr, IntPtr);
typedef _PostD = int Function(int, int, int, int);

typedef _TimesN = Int32 Function(IntPtr, Pointer<Uint64>, Pointer<Uint64>, Pointer<Uint64>, Pointer<Uint64>);
typedef _TimesD = int Function(int, Pointer<Uint64>, Pointer<Uint64>, Pointer<Uint64>, Pointer<Uint64>);
typedef _MemN = Int32 Function(IntPtr, Pointer<Uint64>, Uint32);
typedef _MemD = int Function(int, Pointer<Uint64>, int);

const _th32csSnapProcess = 0x2;
const _processQueryLimited = 0x1000;
const _processSetInformation = 0x200;
const _processTerminate = 0x1;
const _highPriorityClass = 0x80;
const _normalPriorityClass = 0x20;
const _wmClose = 0x10;
const _gwOwner = 4;
const _gwlExStyle = -20;
const _wsExToolWindow = 0x80;

final _k = DynamicLibrary.open('kernel32.dll');
final _u = DynamicLibrary.open('user32.dll');
final _snapshot = _k.lookupFunction<_SnapN, _SnapD>('CreateToolhelp32Snapshot');
final _first = _k.lookupFunction<_FirstN, _FirstD>('Process32FirstW');
final _next = _k.lookupFunction<_FirstN, _FirstD>('Process32NextW');
final _open = _k.lookupFunction<_OpenN, _OpenD>('OpenProcess');
final _close = _k.lookupFunction<_CloseN, _CloseD>('CloseHandle');
final _image = _k.lookupFunction<_ImgN, _ImgD>('QueryFullProcessImageNameW');
final _term = _k.lookupFunction<_TermN, _TermD>('TerminateProcess');
final _setPrio = _k.lookupFunction<_PrioN, _PrioD>('SetPriorityClass');
final _times = _k.lookupFunction<_TimesN, _TimesD>('GetProcessTimes');
final _memInfo = _k.lookupFunction<_MemN, _MemD>('K32GetProcessMemoryInfo');
final _enumWindows = _u.lookupFunction<_EnumN, _EnumD>('EnumWindows');
final _winPid = _u.lookupFunction<_WinPidN, _WinPidD>('GetWindowThreadProcessId');
final _visible = _u.lookupFunction<_VisibleN, _VisibleD>('IsWindowVisible');
final _getWindow = _u.lookupFunction<_GetWinN, _GetWinD>('GetWindow');
final _textLen = _u.lookupFunction<_TextLenN, _TextLenD>('GetWindowTextLengthW');
final _getLong = _u.lookupFunction<_LongN, _LongD>('GetWindowLongW');
final _isWindow = _u.lookupFunction<_HwndN, _HwndD>('IsWindow');
final _isIconic = _u.lookupFunction<_HwndN, _HwndD>('IsIconic');
final _foreground = _u.lookupFunction<_HwndN, _HwndD>('SetForegroundWindow');
final _showWindow = _u.lookupFunction<_ShowN, _ShowD>('ShowWindow');
final _post = _u.lookupFunction<_PostN, _PostD>('PostMessageW');

// Состояние для обратного вызова EnumWindows (вызывается синхронно в этом же потоке).
var _cbPids = <int>{};
var _cbCount = 0;
final _cbPidBuf = calloc<Uint32>();

int _enumCallback(int hwnd, int lparam) {
  _winPid(hwnd, _cbPidBuf);
  if (_cbPids.contains(_cbPidBuf.value) && _visible(hwnd) != 0) {
    if (_post(hwnd, _wmClose, 0, 0) != 0) _cbCount++;
  }
  return 1; // продолжать перебор
}

// Окна для windowPids: видимое, с заголовком, без владельца и не «панель инструментов».
var _winFound = <int>{};

int _windowsCallback(int hwnd, int lparam) {
  if (_visible(hwnd) != 0 &&
      _getWindow(hwnd, _gwOwner) == 0 &&
      _textLen(hwnd) > 0 &&
      (_getLong(hwnd, _gwlExStyle) & _wsExToolWindow) == 0) {
    _winPid(hwnd, _cbPidBuf);
    _winFound.add(_cbPidBuf.value);
  }
  return 1;
}

String _imagePath(int pid) {
  final h = _open(_processQueryLimited, 0, pid);
  if (h == 0) return '';
  final buf = calloc<Uint16>(1024);
  final size = calloc<Uint32>()..value = 1024;
  try {
    if (_image(h, 0, buf.cast<Utf16>(), size) == 0) return '';
    return buf.cast<Utf16>().toDartString(length: size.value);
  } finally {
    calloc.free(buf);
    calloc.free(size);
    _close(h);
  }
}

class WinProcess implements ProcessApi {
  // pid -> (имя, путь): путь спрашиваем у системы один раз на процесс, а не на каждом опросе.
  final _paths = <int, (String, String)>{};

  @override
  Future<List<ProcInfo>> list() async {
    final entry = calloc<_ProcessEntry>();
    final res = <ProcInfo>[];
    final snap = _snapshot(_th32csSnapProcess, 0);
    if (snap == -1 || snap == 0) {
      calloc.free(entry);
      throw StateError('Не удалось получить список процессов');
    }
    try {
      entry.ref.dwSize = sizeOf<_ProcessEntry>();
      var ok = _first(snap, entry);
      final seen = <int>{};
      while (ok != 0) {
        final chars = <int>[];
        for (var i = 0; i < 260; i++) {
          final c = entry.ref.exeFile[i];
          if (c == 0) break;
          chars.add(c);
        }
        final pid = entry.ref.pid;
        if (pid != 0) {
          final name = String.fromCharCodes(chars);
          seen.add(pid);
          var cached = _paths[pid];
          if (cached == null || cached.$1 != name) {
            cached = (name, _imagePath(pid));
            _paths[pid] = cached;
          }
          res.add(ProcInfo(pid: pid, name: name, path: cached.$2));
        }
        ok = _next(snap, entry);
      }
      _paths.removeWhere((pid, _) => !seen.contains(pid));
    } finally {
      _close(snap);
      calloc.free(entry);
    }
    return res;
  }

  // Время процессора (ядро + пользователь, 100 нс) и личная память (PrivateUsage); null = нет доступа.
  (int, int)? _sample(int pid) {
    final h = _open(_processQueryLimited, 0, pid);
    if (h == 0) return null;
    final t = calloc<Uint64>(4);
    // PROCESS_MEMORY_COUNTERS (64 бита): 72 байта, PagefileUsage (= PrivateUsage) на смещении 32.
    final m = calloc<Uint64>(10);
    try {
      if (_times(h, t, t + 1, t + 2, t + 3) == 0) return null;
      m.cast<Uint32>().value = 72;
      if (_memInfo(h, m, 72) == 0) return null;
      return (t[2] + t[3], m[4]);
    } finally {
      calloc.free(t);
      calloc.free(m);
      _close(h);
    }
  }

  @override
  Future<List<ProcUsage>> measure({Duration interval = const Duration(seconds: 1)}) async {
    final procs = await list();
    final first = <int, (int, int)>{};
    final started = DateTime.now();
    var n = 0;
    for (final p in procs) {
      if (++n % 40 == 0) await Future<void>.delayed(Duration.zero);
      final s = _sample(p.pid);
      if (s != null) first[p.pid] = s;
    }
    await Future<void>.delayed(interval);
    final wall = DateTime.now().difference(started).inMicroseconds * 10; // в единицах по 100 нс
    final cores = Platform.numberOfProcessors < 1 ? 1 : Platform.numberOfProcessors;
    final res = <ProcUsage>[];
    n = 0;
    for (final p in procs) {
      if (++n % 40 == 0) await Future<void>.delayed(Duration.zero);
      final a = first[p.pid];
      if (a == null) continue;
      final b = _sample(p.pid);
      if (b == null) continue;
      final cpu = wall <= 0 ? 0.0 : ((b.$1 - a.$1) / wall / cores * 100).clamp(0.0, 100.0);
      res.add(ProcUsage(pid: p.pid, name: p.name, path: p.path, memBytes: b.$2, cpuPercent: cpu));
    }
    return res;
  }

  @override
  int requestClose(Iterable<int> pids) {
    _cbPids = pids.toSet();
    if (_cbPids.isEmpty) return 0;
    _cbCount = 0;
    final cb = Pointer.fromFunction<_EnumCb>(_enumCallback, 1);
    _enumWindows(cb, 0);
    return _cbCount;
  }

  @override
  Set<int> windowPids() {
    _winFound = <int>{};
    final cb = Pointer.fromFunction<_EnumCb>(_windowsCallback, 1);
    _enumWindows(cb, 0);
    return _winFound;
  }

  @override
  bool terminate(int pid) {
    final h = _open(_processTerminate, 0, pid);
    if (h == 0) return false;
    try {
      return _term(h, 1) != 0;
    } finally {
      _close(h);
    }
  }

  // Только HIGH или NORMAL; REALTIME в коде нет.
  @override
  bool setPriority(int pid, {required bool high}) {
    final h = _open(_processSetInformation | _processQueryLimited, 0, pid);
    if (h == 0) return false;
    try {
      return _setPrio(h, high ? _highPriorityClass : _normalPriorityClass) != 0;
    } finally {
      _close(h);
    }
  }
}

// Окна для WinWindows.topWindows: те же условия, что в windowPids, но с дескрипторами.
var _topFound = <(int, int)>[];

int _topCallback(int hwnd, int lparam) {
  if (_visible(hwnd) != 0 &&
      _getWindow(hwnd, _gwOwner) == 0 &&
      _textLen(hwnd) > 0 &&
      (_getLong(hwnd, _gwlExStyle) & _wsExToolWindow) == 0) {
    _winPid(hwnd, _cbPidBuf);
    _topFound.add((hwnd, _cbPidBuf.value));
  }
  return 1;
}

class WinWindows implements WindowApi {
  @override
  List<WinInfo> topWindows() {
    _topFound = <(int, int)>[];
    final cb = Pointer.fromFunction<_EnumCb>(_topCallback, 1);
    _enumWindows(cb, 0);
    final paths = <int, String>{};
    return [
      for (final (h, pid) in _topFound) WinInfo(hwnd: h, pid: pid, path: paths.putIfAbsent(pid, () => _imagePath(pid))),
    ];
  }

  @override
  WinInfo? info(int hwnd) {
    if (hwnd == 0 || _isWindow(hwnd) == 0) return null;
    _winPid(hwnd, _cbPidBuf);
    final pid = _cbPidBuf.value;
    if (pid == 0) return null;
    return WinInfo(hwnd: hwnd, pid: pid, path: _imagePath(pid));
  }

  @override
  bool close(int hwnd) => _post(hwnd, _wmClose, 0, 0) != 0;

  @override
  void bringToFront(int hwnd) {
    if (_isIconic(hwnd) != 0) _showWindow(hwnd, 9); // SW_RESTORE
    _foreground(hwnd);
  }
}
