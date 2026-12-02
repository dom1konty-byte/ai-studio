import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import '../../core/pc_checks.dart' show parseDriverDate;
import '../apis.dart';
import 'registry.dart';

// «Проверка ПК для игр»: только чтение нескольких известных ключей реестра и размера диска.

typedef _EnumDevN = Int32 Function(Pointer<Utf16>, Uint32, Pointer<Uint8>, Uint32);
typedef _EnumDevD = int Function(Pointer<Utf16>, int, Pointer<Uint8>, int);
typedef _DiskN = Int32 Function(Pointer<Utf16>, Pointer<Uint64>, Pointer<Uint64>, Pointer<Uint64>);
typedef _DiskD = int Function(Pointer<Utf16>, Pointer<Uint64>, Pointer<Uint64>, Pointer<Uint64>);

const _ddSize = 840;
const _ddOffString = 68;
const _ddOffState = 324;
const _ddPrimary = 4;

const _videoClass = r'SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}';

class WinPcCheck implements PcCheckApi {
  static final _enumDev =
      DynamicLibrary.open('user32.dll').lookupFunction<_EnumDevN, _EnumDevD>('EnumDisplayDevicesW');
  static final _disk =
      DynamicLibrary.open('kernel32.dll').lookupFunction<_DiskN, _DiskD>('GetDiskFreeSpaceExW');

  @override
  PcCheckRaw read() {
    final adapter = _primaryAdapter();
    final drv = _driver(adapter);
    final disk = _systemDisk();
    return PcCheckRaw(
      gameMode: WinReg.readDword(hkcu, r'Software\Microsoft\GameBar', 'AutoGameModeEnabled'),
      gameDvrEnabled: WinReg.readDword(hkcu, r'System\GameConfigStore', 'GameDVR_Enabled'),
      appCaptureEnabled:
          WinReg.readDword(hkcu, r'Software\Microsoft\Windows\CurrentVersion\GameDVR', 'AppCaptureEnabled'),
      hwSchMode: WinReg.readDword(hklm, r'SYSTEM\CurrentControlSet\Control\GraphicsDrivers', 'HwSchMode'),
      gpuPrefs: WinReg.readString(hkcu, r'Software\Microsoft\DirectX\UserGpuPreferences', 'DirectXUserGlobalSettings'),
      driverDate: drv?.$1,
      driverProvider: drv?.$2,
      driverDesc: drv?.$3 ?? adapter,
      diskFree: disk?.$1,
      diskTotal: disk?.$2,
    );
  }

  String? _primaryAdapter() {
    final dd = calloc<Uint8>(_ddSize);
    try {
      for (var i = 0; i < 32; i++) {
        dd.cast<Uint32>().value = _ddSize;
        if (_enumDev(nullptr, i, dd, 0) == 0) break;
        final state = (dd + _ddOffState).cast<Uint32>().value;
        if (state & _ddPrimary != 0) return (dd + _ddOffString).cast<Utf16>().toDartString();
      }
    } catch (_) {
      // не удалось — вернём null
    } finally {
      calloc.free(dd);
    }
    return null;
  }

  /// (дата, производитель, описание) драйвера основного адаптера из реестра класса видеоадаптеров.
  /// Описание не совпало с адаптером — берём самую свежую дату среди не-Basic адаптеров; нет таких — null.
  (String?, String?, String?)? _driver(String? adapter) {
    try {
      String norm(String x) => x.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
      (String?, String?, String?)? best;
      DateTime? bestDate;
      for (final sub in WinReg.subKeys(hklm, _videoClass)) {
        if (!RegExp(r'^\d{4}$').hasMatch(sub)) continue;
        final key = '$_videoClass\\$sub';
        final desc = WinReg.readString(hklm, key, 'DriverDesc');
        if (desc == null) continue;
        final item = (WinReg.readString(hklm, key, 'DriverDate'), WinReg.readString(hklm, key, 'ProviderName'), desc);
        if (adapter != null && norm(desc) == norm(adapter)) return item;
        if (norm(desc).contains('basic')) continue;
        final d = parseDriverDate(item.$1);
        if (d == null) continue;
        if (bestDate == null || d.isAfter(bestDate)) {
          bestDate = d;
          best = item;
        }
      }
      return best;
    } catch (_) {
      return null;
    }
  }

  (int, int)? _systemDisk() {
    final root = Platform.environment['SystemDrive'] ?? 'C:';
    final path = '$root\\'.toNativeUtf16();
    final free = calloc<Uint64>();
    final total = calloc<Uint64>();
    final totalFree = calloc<Uint64>();
    try {
      if (_disk(path, free, total, totalFree) == 0) return null;
      return (free.value, total.value);
    } catch (_) {
      return null;
    } finally {
      calloc.free(path);
      calloc.free(free);
      calloc.free(total);
      calloc.free(totalFree);
    }
  }
}
