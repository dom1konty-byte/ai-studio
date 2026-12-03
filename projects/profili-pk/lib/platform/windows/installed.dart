import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

import '../guid.dart';
import '../installed_apps.dart';
import 'registry.dart';

// Установленные программы: ярлыки меню Пуск (цель через IShellLinkW) и реестр Uninstall.
// Только чтение. Сканирование идёт в отдельном изоляте, чтобы окно не подвисало.

const _clsidShellLink = '00021401-0000-0000-c000-000000000046';
const _iidShellLinkW = '000214f9-0000-0000-c000-000000000046';
const _iidPersistFile = '0000010b-0000-0000-c000-000000000046';

typedef _CoInitN = Int32 Function(Pointer<Void>, Uint32);
typedef _CoInitD = int Function(Pointer<Void>, int);
typedef _CoCreateN = Int32 Function(
    Pointer<Uint8>, Pointer<Void>, Uint32, Pointer<Uint8>, Pointer<Pointer<Void>>);
typedef _CoCreateD = int Function(
    Pointer<Uint8>, Pointer<Void>, int, Pointer<Uint8>, Pointer<Pointer<Void>>);
typedef _ReleaseN = Uint32 Function(Pointer<Void>);
typedef _ReleaseD = int Function(Pointer<Void>);
typedef _QiN = Int32 Function(Pointer<Void>, Pointer<Uint8>, Pointer<Pointer<Void>>);
typedef _QiD = int Function(Pointer<Void>, Pointer<Uint8>, Pointer<Pointer<Void>>);
typedef _LoadN = Int32 Function(Pointer<Void>, Pointer<Utf16>, Uint32);
typedef _LoadD = int Function(Pointer<Void>, Pointer<Utf16>, int);
typedef _GetPathN = Int32 Function(Pointer<Void>, Pointer<Utf16>, Int32, Pointer<Void>, Uint32);
typedef _GetPathD = int Function(Pointer<Void>, Pointer<Utf16>, int, Pointer<Void>, int);

typedef _CoUninitN = Void Function();
typedef _CoUninitD = void Function();
typedef _DriveTypeN = Uint32 Function(Pointer<Utf16>);
typedef _DriveTypeD = int Function(Pointer<Utf16>);

const _driveFixed = 3;

final _driveCache = <String, bool>{};

/// Диск с путём — локальный постоянный (не сетевой, не съёмный, не CD).
bool _onFixedDrive(String path) {
  final root = p.windows.rootPrefix(path);
  if (root.isEmpty || root.startsWith(r'\\')) return false;
  final key = root.toLowerCase();
  return _driveCache.putIfAbsent(key, () {
    final r = (root.endsWith(r'\') ? root : '$root\\').toNativeUtf16();
    try {
      final f = DynamicLibrary.open('kernel32.dll').lookupFunction<_DriveTypeN, _DriveTypeD>('GetDriveTypeW');
      return f(r) == _driveFixed;
    } catch (_) {
      return false;
    } finally {
      calloc.free(r);
    }
  });
}

Pointer<NativeFunction<T>> _slot<T extends Function>(Pointer<Void> self, int i) {
  final vtbl = self.cast<Pointer<Pointer<Void>>>().value;
  return vtbl[i].cast<NativeFunction<T>>();
}

void _release(Pointer<Void> o) {
  if (o == nullptr) return;
  _slot<_ReleaseN>(o, 2).asFunction<_ReleaseD>()(o);
}

Pointer<Uint8> _guid(String g) {
  final b = calloc<Uint8>(16);
  b.asTypedList(16).setAll(0, guidToBytes(g));
  return b;
}

class WinInstalledApps implements InstalledAppsApi {
  @override
  Future<List<InstalledApp>> scan() => Isolate.run(_scanBlocking);
}

List<InstalledApp> _scanBlocking() {
  final raw = <InstalledApp>[];
  try {
    raw.addAll(_shortcuts());
  } catch (_) {}
  try {
    raw.addAll(_appsFolder());
  } catch (_) {}
  try {
    raw.addAll(_registry());
  } catch (_) {}
  return filterInstalled(raw);
}

// ---------- ярлыки ----------

List<InstalledApp> _shortcuts() {
  final ole = DynamicLibrary.open('ole32.dll');
  // S_OK (0) и S_FALSE (1) — можно работать; иначе (например, другой режим потока) результата нет.
  final hr = ole.lookupFunction<_CoInitN, _CoInitD>('CoInitializeEx')(nullptr, 2);
  if (hr != 0 && hr != 1) return const [];
  try {
    return _shortcutsInited(ole);
  } finally {
    ole.lookupFunction<_CoUninitN, _CoUninitD>('CoUninitialize')();
  }
}

List<InstalledApp> _shortcutsInited(DynamicLibrary ole) {
  final coCreate = ole.lookupFunction<_CoCreateN, _CoCreateD>('CoCreateInstance');

  final env = Platform.environment;
  final roots = [
    for (final k in const ['APPDATA', 'ProgramData'])
      if ((env[k] ?? '').isNotEmpty) p.windows.join(env[k]!, 'Microsoft', 'Windows', 'Start Menu', 'Programs'),
  ];
  final links = <String>[];
  for (final r in roots) {
    _walk(Directory(r), 0, links);
  }

  final clsid = _guid(_clsidShellLink), iid = _guid(_iidShellLinkW), iidPf = _guid(_iidPersistFile);
  final linkOut = calloc<Pointer<Void>>();
  final pfOut = calloc<Pointer<Void>>();
  final buf = calloc<Uint16>(1100).cast<Utf16>();
  final res = <InstalledApp>[];
  try {
    if (coCreate(clsid, nullptr, 1, iid, linkOut) < 0) return res;
    final link = linkOut.value;
    try {
      if (_slot<_QiN>(link, 0).asFunction<_QiD>()(link, iidPf, pfOut) < 0) return res;
      final pf = pfOut.value;
      try {
        for (final lnk in links) {
          final f = lnk.toNativeUtf16();
          try {
            if (_slot<_LoadN>(pf, 5).asFunction<_LoadD>()(pf, f, 0) < 0) continue;
          } finally {
            calloc.free(f);
          }
          buf.cast<Uint16>().asTypedList(1100).fillRange(0, 1100, 0);
          if (_slot<_GetPathN>(link, 3).asFunction<_GetPathD>()(link, buf, 1000, nullptr, 0) != 0) continue;
          final target = buf.toDartString();
          if (target.isEmpty || target.startsWith(r'\\')) continue;
          if (!target.toLowerCase().endsWith('.exe') || !p.windows.isAbsolute(target)) continue;
          if (!_onFixedDrive(target)) continue;
          try {
            if (!File(target).existsSync()) continue;
          } catch (_) {
            continue;
          }
          res.add(InstalledApp(name: p.windows.basenameWithoutExtension(lnk), path: target));
        }
      } finally {
        _release(pf);
      }
    } finally {
      _release(link);
    }
  } finally {
    calloc.free(clsid);
    calloc.free(iid);
    calloc.free(iidPf);
    calloc.free(linkOut);
    calloc.free(pfOut);
    calloc.free(buf);
  }
  return res;
}

void _walk(Directory d, int depth, List<String> out) {
  if (depth > 4 || out.length > 5000) return;
  try {
    for (final e in d.listSync(followLinks: false)) {
      if (e is File && e.path.toLowerCase().endsWith('.lnk')) {
        out.add(e.path);
      } else if (e is Directory) {
        _walk(e, depth + 1, out);
      }
    }
  } catch (_) {}
}

// ---------- «Все приложения» (Store и обычные программы) ----------

// FOLDERID_AppsFolder, BHID_EnumItems, IID_IShellItem, IID_IEnumShellItems.
const _folderAppsFolder = '1e87508d-89c2-42f0-8a7e-645a0f50ca58';
const _bhidEnumItems = '94f60519-2850-4924-aa5a-d15e84868039';
const _iidShellItem = '43826d1e-e718-42ee-bc55-a1e261c37bfe';
const _iidEnumShellItems = '70629033-e363-4a28-a567-0db78006e6d7';

// SIGDN: NORMALDISPLAY = 0, PARENTRELATIVEPARSING = 0x80018001, DESKTOPABSOLUTEPARSING = 0x80028000.
const _sigdnNormal = 0;
const _sigdnRelParsing = 0x80018001;
const _sigdnAbsParsing = 0x80028000;

typedef _KnownItemN = Int32 Function(
    Pointer<Uint8>, Uint32, Pointer<Void>, Pointer<Uint8>, Pointer<Pointer<Void>>);
typedef _KnownItemD = int Function(Pointer<Uint8>, int, Pointer<Void>, Pointer<Uint8>, Pointer<Pointer<Void>>);
// IShellItem::BindToHandler (слот 3).
typedef _BindN = Int32 Function(
    Pointer<Void>, Pointer<Void>, Pointer<Uint8>, Pointer<Uint8>, Pointer<Pointer<Void>>);
typedef _BindD = int Function(
    Pointer<Void>, Pointer<Void>, Pointer<Uint8>, Pointer<Uint8>, Pointer<Pointer<Void>>);
// IShellItem::GetDisplayName (слот 5).
typedef _DispN = Int32 Function(Pointer<Void>, Uint32, Pointer<Pointer<Utf16>>);
typedef _DispD = int Function(Pointer<Void>, int, Pointer<Pointer<Utf16>>);
// IEnumShellItems::Next (слот 3).
typedef _NextN = Int32 Function(Pointer<Void>, Uint32, Pointer<Pointer<Void>>, Pointer<Uint32>);
typedef _NextD = int Function(Pointer<Void>, int, Pointer<Pointer<Void>>, Pointer<Uint32>);
typedef _FreeN = Void Function(Pointer<Void>);
typedef _FreeD = void Function(Pointer<Void>);

typedef _KfPathN = Int32 Function(Pointer<Uint8>, Uint32, Pointer<Void>, Pointer<Pointer<Utf16>>);
typedef _KfPathD = int Function(Pointer<Uint8>, int, Pointer<Void>, Pointer<Pointer<Utf16>>);

final _guidStrict = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');

/// Путь известной папки по GUID (SHGetKnownFolderPath); null — не удалось.
String? _knownFolder(String guid, _KfPathD fn, _FreeD free) {
  if (!_guidStrict.hasMatch(guid)) return null;
  final g = _guid(guid);
  final out = calloc<Pointer<Utf16>>();
  try {
    out.value = nullptr;
    final hr = fn(g, 0, nullptr, out);
    final ptr = out.value;
    if (ptr == nullptr) return null;
    try {
      return hr < 0 ? null : ptr.toDartString();
    } finally {
      free(ptr.cast());
    }
  } finally {
    calloc.free(g);
    calloc.free(out);
  }
}

String? _displayName(Pointer<Void> item, int sigdn, Pointer<Pointer<Utf16>> out, _FreeD free) {
  out.value = nullptr;
  if (_slot<_DispN>(item, 5).asFunction<_DispD>()(item, sigdn, out) < 0) return null;
  final ptr = out.value;
  if (ptr == nullptr) return null;
  try {
    return ptr.toDartString();
  } finally {
    free(ptr.cast());
  }
}

/// Перечисление папки «Все приложения»: Store по AUMID и обычные exe. Любая ошибка -> пустой список.
List<InstalledApp> _appsFolder() {
  final ole = DynamicLibrary.open('ole32.dll');
  final hr = ole.lookupFunction<_CoInitN, _CoInitD>('CoInitializeEx')(nullptr, 2);
  if (hr != 0 && hr != 1) return const [];
  try {
    return _appsFolderInited(ole);
  } finally {
    ole.lookupFunction<_CoUninitN, _CoUninitD>('CoUninitialize')();
  }
}

List<InstalledApp> _appsFolderInited(DynamicLibrary ole) {
  final known = DynamicLibrary.open('shell32.dll').lookupFunction<_KnownItemN, _KnownItemD>('SHGetKnownFolderItem');
  final free = ole.lookupFunction<_FreeN, _FreeD>('CoTaskMemFree');
  final kfPath = DynamicLibrary.open('shell32.dll').lookupFunction<_KfPathN, _KfPathD>('SHGetKnownFolderPath');
  final folderId = _guid(_folderAppsFolder), iidItem = _guid(_iidShellItem);
  final bhid = _guid(_bhidEnumItems), iidEnum = _guid(_iidEnumShellItems);
  final folderOut = calloc<Pointer<Void>>(), enumOut = calloc<Pointer<Void>>();
  final itemOut = calloc<Pointer<Void>>(), fetched = calloc<Uint32>();
  final strOut = calloc<Pointer<Utf16>>();
  final res = <InstalledApp>[];
  Pointer<Void> folder = nullptr, en = nullptr;
  try {
    if (known(folderId, 0, nullptr, iidItem, folderOut) < 0) return res;
    folder = folderOut.value;
    if (folder == nullptr) return res;
    if (_slot<_BindN>(folder, 3).asFunction<_BindD>()(folder, nullptr, bhid, iidEnum, enumOut) < 0) return res;
    en = enumOut.value;
    if (en == nullptr) return res;
    final next = _slot<_NextN>(en, 3).asFunction<_NextD>();
    for (var i = 0; i < 4000; i++) {
      fetched.value = 0;
      itemOut.value = nullptr;
      if (next(en, 1, itemOut, fetched) != 0 || fetched.value == 0) break; // S_FALSE = конец
      final item = itemOut.value;
      if (item == nullptr) break;
      try {
        final name = _displayName(item, _sigdnNormal, strOut, free);
        final parsing = _displayName(item, _sigdnRelParsing, strOut, free) ??
            _displayName(item, _sigdnAbsParsing, strOut, free);
        if (name == null || parsing == null) continue;
        final app = parseAppsFolderEntry(name, parsing, resolveKnown: (g) => _knownFolder(g, kfPath, free));
        if (app == null) continue;
        if (!app.isStore) {
          if (!_onFixedDrive(app.path)) continue;
          try {
            if (!File(app.path).existsSync()) continue;
          } catch (_) {
            continue;
          }
        }
        res.add(app);
      } catch (_) {
        // одна запись не читается — идём дальше
      } finally {
        _release(item);
      }
    }
  } finally {
    _release(en);
    _release(folder);
    for (final g in [folderId, iidItem, bhid, iidEnum]) {
      calloc.free(g);
    }
    for (final m in [folderOut, enumOut, itemOut, strOut]) {
      calloc.free(m);
    }
    calloc.free(fetched);
  }
  return res;
}

// ---------- реестр Uninstall ----------

List<String> _exesIn(String dir) {
  try {
    return [
      for (final e in Directory(dir).listSync(followLinks: false))
        if (e is File && e.path.toLowerCase().endsWith('.exe')) p.windows.basename(e.path),
    ];
  } catch (_) {
    return const [];
  }
}

List<InstalledApp> _registry() {
  const roots = [
    (hkcu, r'Software\Microsoft\Windows\CurrentVersion\Uninstall'),
    (hklm, r'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'),
    (hklm, r'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'),
  ];
  final res = <InstalledApp>[];
  for (final (hive, base) in roots) {
    for (final k in WinReg.subKeys(hive, base)) {
      final sub = '$base\\$k';
      final name = WinReg.readString(hive, sub, 'DisplayName');
      if (name == null || name.trim().isEmpty) continue;
      final exe = exeFromUninstall(
        displayIcon: WinReg.readString(hive, sub, 'DisplayIcon'),
        installLocation: WinReg.readString(hive, sub, 'InstallLocation'),
        env: Platform.environment,
        listExes: _exesIn,
      );
      if (exe == null || !_onFixedDrive(exe)) continue;
      try {
        if (!File(exe).existsSync()) continue;
      } catch (_) {
        continue;
      }
      res.add(InstalledApp(name: name.trim(), path: exe));
    }
  }
  return res;
}
