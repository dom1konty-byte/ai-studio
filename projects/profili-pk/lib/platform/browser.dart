import 'package:path/path.dart' as p;

import 'apis.dart';
import 'proc_match.dart';
import 'safe_paths.dart';

/// Семейство браузера: от него зависят аргументы «новое окно».
enum BrowserKind { chromium, firefox }

class DefaultBrowser {
  const DefaultBrowser(this.path, this.kind);
  final String path;
  final BrowserKind kind;
}

const _chromium = {'chrome.exe', 'msedge.exe', 'brave.exe', 'browser.exe', 'opera.exe', 'vivaldi.exe'};
const _firefox = {'firefox.exe'};

final _progIdPattern = RegExp(r'^[A-Za-z0-9._-]{1,128}$');

/// Путь к exe из строки команды реестра: в кавычках или до первого «.exe». null — не разобрать.
String? exeFromCommand(String command) {
  final c = command.trim();
  if (c.isEmpty) return null;
  if (c.startsWith('"')) {
    final end = c.indexOf('"', 1);
    if (end <= 1) return null;
    return c.substring(1, end);
  }
  final i = c.toLowerCase().indexOf('.exe');
  if (i <= 0) return null;
  return c.substring(0, i + 4);
}

BrowserKind? browserKindOf(String exePath) {
  final b = p.windows.basename(exePath).toLowerCase();
  if (_chromium.contains(b)) return BrowserKind.chromium;
  if (_firefox.contains(b)) return BrowserKind.firefox;
  return null;
}

/// Браузер по умолчанию (для https) или null: не определён, путь небезопасный или браузер неизвестный.
DefaultBrowser? detectBrowser(BrowserApi api, {Map<String, String>? env}) {
  try {
    final prog = api.defaultProgId();
    if (prog == null || !_progIdPattern.hasMatch(prog)) return null;
    final cmd = api.openCommand(prog);
    if (cmd == null) return null;
    final exe = exeFromCommand(cmd);
    if (exe == null || relaunchPathError(exe, env: env) != null) return null;
    final kind = browserKindOf(exe);
    if (kind == null) return null;
    return DefaultBrowser(exe, kind);
  } catch (_) {
    return null;
  }
}

/// Безопасный адрес для командной строки: прошёл проверку https, после Uri.toString() без пробелов и кавычек.
String? safeBrowserUrl(String url) {
  if (openUrlError(url) != null) return null;
  final u = Uri.tryParse(url);
  if (u == null) return null;
  final s = u.toString();
  if (openUrlError(s) != null || RegExp(r'[\s"\x00-\x1f]').hasMatch(s)) return null;
  return s;
}

/// Аргументы «все адреса в одном новом окне»; небезопасные адреса отбрасываются. null — адресов нет.
List<String>? browserArgs(BrowserKind kind, Iterable<String> urls) {
  final ok = [for (final u in urls) ?safeBrowserUrl(u)];
  if (ok.isEmpty) return null;
  return switch (kind) {
    BrowserKind.chromium => ['--new-window', ...ok],
    BrowserKind.firefox => ['-new-window', ok.first, for (final u in ok.skip(1)) ...['-new-tab', u]],
  };
}

/// Окно браузера нужного exe.
bool sameExe(String a, String b) => a.isNotEmpty && b.isNotEmpty && normPath(a) == normPath(b);
