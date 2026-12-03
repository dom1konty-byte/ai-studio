import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

import '../apis.dart';

typedef _ShellN = IntPtr Function(
    IntPtr, Pointer<Utf16>, Pointer<Utf16>, Pointer<Utf16>, Pointer<Utf16>, Int32);
typedef _ShellD = int Function(int, Pointer<Utf16>, Pointer<Utf16>, Pointer<Utf16>, Pointer<Utf16>, int);

class WinShell implements ShellApi {
  static final _ShellD _exec =
      DynamicLibrary.open('shell32.dll').lookupFunction<_ShellN, _ShellD>('ShellExecuteW');

  @override
  bool open(String target, {String args = '', String workDir = ''}) {
    final dir = workDir.isNotEmpty
        ? workDir
        : (p.windows.isAbsolute(target) && !target.contains('://') ? p.windows.dirname(target) : '');
    final verb = 'open'.toNativeUtf16();
    final file = target.toNativeUtf16();
    final prm = args.isEmpty ? nullptr : args.toNativeUtf16();
    final wd = dir.isEmpty ? nullptr : dir.toNativeUtf16();
    try {
      return _exec(0, verb, file, prm, wd, 1) > 32; // SW_SHOWNORMAL
    } finally {
      calloc.free(verb);
      calloc.free(file);
      if (prm != nullptr) calloc.free(prm);
      if (wd != nullptr) calloc.free(wd);
    }
  }

  @override
  bool fileExists(String path) => File(path).existsSync();

  @override
  String? readTextFile(String path) {
    try {
      final f = File(path);
      if (f.lengthSync() > 65536) return null;
      return f.readAsStringSync();
    } catch (_) {
      return null;
    }
  }
}
