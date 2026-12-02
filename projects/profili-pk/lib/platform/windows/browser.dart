import '../apis.dart';
import 'registry.dart';

/// Браузер по умолчанию: только чтение реестра.
class WinBrowser implements BrowserApi {
  static final _progId = RegExp(r'^[A-Za-z0-9._-]{1,128}$');

  @override
  String? defaultProgId() => WinReg.readString(hkcu,
      r'Software\Microsoft\Windows\Shell\Associations\UrlAssociations\https\UserChoice', 'ProgId');

  @override
  String? openCommand(String progId) {
    if (!_progId.hasMatch(progId)) return null;
    return WinReg.readString(hkcr, '$progId\\shell\\open\\command', '');
  }
}
