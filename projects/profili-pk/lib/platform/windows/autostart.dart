import '../apis.dart';
import 'registry.dart';

const _runKey = r'Software\Microsoft\Windows\CurrentVersion\Run';
const _valueName = 'ProfiliPK';

/// Автозапуск: только своё значение в HKCU\...\Run.
class WinAutostart implements AutostartApi {
  @override
  bool isEnabled() => WinReg.readString(hkcu, _runKey, _valueName) != null;

  @override
  void refresh(String exePath) {
    final cur = WinReg.readString(hkcu, _runKey, _valueName);
    if (cur != null && exePath.isNotEmpty && cur != '"$exePath" --tray') {
      WinReg.setString(hkcu, _runKey, _valueName, '"$exePath" --tray');
    }
  }

  @override
  void setEnabled(bool enabled, String exePath) {
    if (enabled) {
      WinReg.setString(hkcu, _runKey, _valueName, '"$exePath" --tray');
    } else {
      WinReg.deleteValue(hkcu, _runKey, _valueName);
    }
  }
}
