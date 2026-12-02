import 'package:path/path.dart' as p;

import '../models/action_config.dart';
import '../platform/apis.dart';
import '../platform/safe_paths.dart';
import 'action.dart';

/// Адрес для ShellExecute или null, если данные профиля недопустимы.
String? launchTarget(LaunchConfig c) {
  switch (c.kind) {
    case LaunchKind.steam:
      return RegExp(r'^\d{1,12}$').hasMatch(c.target) ? 'steam://rungameid/${c.target}' : null;
    case LaunchKind.epic:
      return RegExp(r'^(?!.*\.\.)[A-Za-z0-9%:._-]{1,200}$').hasMatch(c.target)
          ? 'com.epicgames.launcher://apps/${c.target}?action=launch&silent=true'
          : null;
    case LaunchKind.exe:
    case LaunchKind.shortcut:
      return c.target.isEmpty ? null : c.target;
  }
}

class LaunchAction implements ProfileAction {
  LaunchAction(this.cfg, this.shell);
  final LaunchConfig cfg;
  final ShellApi shell;

  @override
  Future<Snapshot> capture() async => {};

  @override
  Future<void> apply(Snapshot before) async {
    final t = launchTarget(cfg);
    if (t == null) throw StateError('Не задано, что запускать');
    final isFile = cfg.kind == LaunchKind.exe || cfg.kind == LaunchKind.shortcut;
    if (isFile) {
      final bad = launchPathError(t);
      if (bad != null) throw StateError('$bad: $t');
      if (!shell.fileExists(t)) throw StateError('Файл не найден: $t');
      if (t.toLowerCase().endsWith('.url')) {
        final urlBad = urlShortcutError(shell.readTextFile(t));
        if (urlBad != null) throw StateError(urlBad);
      }
    }
    final dir = cfg.kind == LaunchKind.exe ? p.windows.dirname(t) : '';
    if (!shell.open(t, workDir: dir)) throw StateError('Не удалось запустить: $t');
  }

  // Запуск не откатывается: игра закрывается сама.
  @override
  Future<void> revert(Snapshot before) async {}
}
