import 'dart:convert';
import 'dart:io';

import 'direct.dart';

/// Что переносим у одной программы. Пути — `%ПЕРЕМЕННАЯ%\…` (файл или папка), ключи реестра — полные.
/// ВСЁ НИЖЕ НЕ ПРОВЕРЕНО на живой Windows: пути и ключи взяты по памяти.
class AppSettings {
  const AppSettings(this.id, this.name, {this.paths = const [], this.regKeys = const [], this.codeCmds = const []});
  final String id; // имя папки в бэкапе
  final String name;
  final List<String> paths;
  final List<String> regKeys;

  /// Кандидаты code.cmd (список расширений VS Code): берётся первый существующий.
  final List<String> codeCmds;
}

const settingsApps = [
  AppSettings('vscode', 'VS Code',
      paths: [
        r'%APPDATA%\Code\User\settings.json',
        r'%APPDATA%\Code\User\keybindings.json',
        r'%APPDATA%\Code\User\snippets',
      ],
      codeCmds: [
        r'%LOCALAPPDATA%\Programs\Microsoft VS Code\bin\code.cmd',
        r'%ProgramFiles%\Microsoft VS Code\bin\code.cmd',
      ]),
  AppSettings('git', 'Git', paths: [r'%USERPROFILE%\.gitconfig']),
  AppSettings('windhawk', 'Windhawk',
      paths: [
        r'%PROGRAMDATA%\Windhawk\ModsSource',
        r'%PROGRAMDATA%\Windhawk\Engine\Mods',
        r'%PROGRAMDATA%\Windhawk\Engine\ModsWritable',
      ],
      regKeys: [r'HKLM\SOFTWARE\Windhawk\Engine\Mods']),
  AppSettings('7zip', '7-Zip', regKeys: [r'HKCU\Software\7-Zip']),
  AppSettings('deskpins', 'DeskPins', regKeys: [r'HKCU\Software\Elias Fotinis\DeskPins']),
  AppSettings('lightshot', 'Lightshot', regKeys: [r'HKCU\Software\SkillBrains\Lightshot']),
  AppSettings('memreduct', 'Mem Reduct', paths: [r'%APPDATA%\Henry++\Mem Reduct\memreduct.ini']),
];

final _extId = RegExp(r'^[A-Za-z0-9][\w-]*\.[\w.-]+$');

/// id расширений из вывода `--list-extensions`; плохие строки отбрасываются.
List<String> parseExtensions(String out) =>
    [for (final l in out.split('\n')) l.trim()].where(_extId.hasMatch).toList();

class BackupResult {
  const BackupResult(this.names, this.total);
  final List<String> names; // успешные
  final int total;
  int get ok => names.length;
}

class SettingsBackup {
  SettingsBackup({Runner? run, Map<String, String>? env, void Function(String)? log})
      : _run = run ?? runProcess,
        _env = env ?? Platform.environment,
        _log = log ?? ((_) {});

  final Runner _run;
  final Map<String, String> _env;
  final void Function(String) _log;

  static final _sep = Platform.pathSeparator;
  static final _token = RegExp(r'^%(\w+)%\\(.+)$');

  static String _join(Iterable<String> parts) => parts.join(_sep);

  /// (переменная, остаток пути) → полный путь; null, если переменная не задана.
  String? _full(String token, String rest) {
    final base = _env[token] ?? '';
    if (base.isEmpty) return null;
    return _join([base, ...rest.split(RegExp(r'[\\/]')).where((s) => s.isNotEmpty)]);
  }

  (String, String)? _split(String p) {
    final m = _token.firstMatch(p);
    return m == null ? null : (m.group(1)!, m.group(2)!);
  }

  Future<void> _copyFile(File from, String to) async {
    await File(to).parent.create(recursive: true);
    await from.copy(to);
  }

  /// Копия папки без перехода по ссылкам (junction/symlink). Возвращает число файлов.
  Future<int> _copyDir(Directory from, String to) async {
    var n = 0;
    await Directory(to).create(recursive: true);
    await for (final e in from.list(followLinks: false)) {
      final t = FileSystemEntity.typeSync(e.path, followLinks: false);
      final name = e.uri.pathSegments.where((s) => s.isNotEmpty).last;
      if (t == FileSystemEntityType.link) {
        _log('Настройки: ссылку пропускаю: ${e.path}');
      } else if (t == FileSystemEntityType.directory) {
        n += await _copyDir(Directory(e.path), '$to$_sep$name');
      } else if (t == FileSystemEntityType.file) {
        await _copyFile(File(e.path), '$to$_sep$name');
        n++;
      }
    }
    return n;
  }

  Future<ProcResult> _code(String cmd, List<String> args) =>
      _run(systemTool('cmd.exe'), ['/c', cmd, ...args], timeout: quickTimeout);

  /// Сохраняет настройки в `<dest>\settings\<программа>\…`.
  Future<BackupResult> save(Directory dest) async {
    final done = <String>[];
    for (final a in settingsApps) {
      final dir = Directory(_join([dest.path, 'settings', a.id]));
      final tmp = Directory('${dir.path}.new');
      var any = false;
      try {
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
        any = await _saveApp(a, tmp);
        if (any) {
          if (dir.existsSync()) dir.deleteSync(recursive: true);
          tmp.renameSync(dir.path);
        }
      } catch (e) {
        any = false;
        _log('Настройки: ${a.name}: ошибка: $e');
      }
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      if (any) {
        done.add(a.name);
        _log('Настройки: сохранено ${a.name}');
      } else {
        _log('Настройки: ${a.name}: нечего сохранять, пропуск');
      }
    }
    return BackupResult(done, settingsApps.length);
  }

  Future<bool> _saveApp(AppSettings a, Directory dir) async {
    var any = false;
    for (final p in a.paths) {
      final (token, rest) = _split(p)!;
      final full = _full(token, rest);
      if (full == null) {
        _log('Настройки: нет переменной $token ($p)');
        continue;
      }
      final to = _join([dir.path, 'files', token, ...rest.split(r'\')]);
      try {
        switch (FileSystemEntity.typeSync(full, followLinks: false)) {
          case FileSystemEntityType.file:
            await _copyFile(File(full), to);
            any = true;
          case FileSystemEntityType.directory:
            any = await _copyDir(Directory(full), to) > 0 || any;
          case FileSystemEntityType.link:
            _log('Настройки: ссылку пропускаю: $full');
          default:
            _log('Настройки: ${a.name}: нет $full');
        }
      } catch (e) {
        _log('Настройки: ${a.name}: $full: $e');
      }
    }
    var n = 0;
    for (final key in a.regKeys) {
      final file = _join([dir.path, 'reg', '${n + 1}.reg']);
      try {
        await Directory(File(file).parent.path).create(recursive: true);
        final r = await _run(systemTool('reg.exe'), ['export', key, file, '/y'], timeout: quickTimeout);
        if (r.code == 0 && File(file).existsSync()) {
          n++;
          any = true;
        } else {
          _log('Настройки: ${a.name}: ключа нет или не прочитать: $key (код ${r.code})');
        }
      } catch (e) {
        _log('Настройки: ${a.name}: $key: $e');
      }
    }
    final cmd = _codeCmd(a);
    if (cmd != null) {
      try {
        final r = await _code(cmd, ['--list-extensions']);
        final ids = r.code == 0 ? parseExtensions(r.out) : <String>[];
        if (ids.isNotEmpty) {
          await dir.create(recursive: true);
          await File(_join([dir.path, 'extensions.txt'])).writeAsString('${ids.join('\n')}\n');
          any = true;
        }
      } catch (e) {
        _log('Настройки: ${a.name}: расширения: $e');
      }
    }
    return any;
  }

  String? _codeCmd(AppSettings a) {
    if (a.codeCmds.isEmpty) return null;
    for (final p in a.codeCmds) {
      final (token, rest) = _split(p)!;
      final full = _full(token, rest);
      if (full != null && File(full).existsSync()) return full;
    }
    _log('Настройки: ${a.name}: нет code.cmd, расширения пропущены');
    return null;
  }

  /// Возвращает только то, что есть в `<src>\settings\`. Файлы перезаписываются.
  Future<BackupResult> restore(Directory src) async {
    final done = <String>[];
    var total = 0;
    for (final a in settingsApps) {
      final dir = Directory(_join([src.path, 'settings', a.id]));
      if (!dir.existsSync()) continue;
      total++;
      try {
        if (await _restoreApp(a, dir)) {
          done.add(a.name);
          _log('Настройки: возвращено ${a.name}');
        } else {
          _log('Настройки: ${a.name}: ничего не возвращено');
        }
      } catch (e) {
        _log('Настройки: ${a.name}: ошибка: $e');
      }
    }
    return BackupResult(done, total);
  }

  Future<bool> _restoreApp(AppSettings a, Directory dir) async {
    final f = await _restoreFiles(a, dir);
    final r = await _restoreReg(a, dir);
    final e = await _restoreExtensions(a, dir);
    return f || r || e;
  }

  Future<bool> _restoreFiles(AppSettings a, Directory dir) async {
    var any = false;
    // Только пути из списка программы: чужое из папки флешки не пишем куда попало.
    final allowed = <String>[];
    for (final p in a.paths) {
      final (t, r) = _split(p)!;
      final f = _full(t, r);
      if (f != null) allowed.add(f.toLowerCase());
    }
    final files = Directory(_join([dir.path, 'files']));
    if (!files.existsSync()) return false;
    await for (final e in files.list(recursive: true, followLinks: false)) {
      if (FileSystemEntity.typeSync(e.path, followLinks: false) != FileSystemEntityType.file) continue;
      final rel = e.path.substring(files.path.length + 1).split(_sep);
      final full = rel.length < 2 ? null : _full(rel.first, rel.skip(1).join(r'\'));
      final low = full?.toLowerCase();
      if (full == null || !allowed.any((p) => low == p || low!.startsWith('$p$_sep'))) {
        _log('Настройки: ${a.name}: пропуск ${e.path}');
        continue;
      }
      try {
        await _copyFile(File(e.path), full);
        any = true;
      } catch (err) {
        _log('Настройки: ${a.name}: $full: $err');
      }
    }
    return any;
  }

  Future<bool> _restoreReg(AppSettings a, Directory dir) async {
    var any = false;
    final reg = Directory(_join([dir.path, 'reg']));
    if (!reg.existsSync()) return false;
    final list = reg.listSync(followLinks: false).whereType<File>().where((f) => f.path.endsWith('.reg')).toList()
      ..sort((x, y) => x.path.compareTo(y.path));
    for (final f in list) {
      try {
        if (!_regAllowed(a, f)) {
          _log('Настройки: ${a.name}: ${f.path}: чужие или опасные разделы, пропуск');
          continue;
        }
        final r = await _run(systemTool('reg.exe'), ['import', f.path], timeout: quickTimeout);
        if (r.code == 0) {
          any = true;
        } else {
          _log('Настройки: ${a.name}: reg import ${f.path}: код ${r.code}');
        }
      } catch (e) {
        _log('Настройки: ${a.name}: ${f.path}: $e');
      }
    }
    return any;
  }

  /// .reg разрешён, если все `[разделы]` — ключи программы или их подключи, и нет `[-…]` (удаление).
  bool _regAllowed(AppSettings a, File f) {
    final bytes = f.readAsBytesSync();
    String text;
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      final u = <int>[for (var i = 2; i + 1 < bytes.length; i += 2) bytes[i] | (bytes[i + 1] << 8)];
      text = String.fromCharCodes(u);
    } else {
      text = utf8.decode(bytes, allowMalformed: true);
    }
    final keys = [for (final k in a.regKeys) _normKey(k)];
    var sections = 0;
    for (final line in const LineSplitter().convert(text)) {
      final l = line.trim();
      if (!l.startsWith('[')) continue;
      if (!l.endsWith(']') || l.startsWith('[-')) return false;
      final k = _normKey(l.substring(1, l.length - 1));
      if (!keys.any((a) => k == a || k.startsWith('$a\\'))) return false;
      sections++;
    }
    return sections > 0;
  }

  static String _normKey(String k) => k
      .trim()
      .toLowerCase()
      .replaceFirst('hkey_current_user', 'hkcu')
      .replaceFirst('hkey_local_machine', 'hklm');

  Future<bool> _restoreExtensions(AppSettings a, Directory dir) async {
    var any = false;
    final ext = File(_join([dir.path, 'extensions.txt']));
    final cmd = ext.existsSync() ? _codeCmd(a) : null;
    if (cmd == null) return false;
    for (final id in parseExtensions(await ext.readAsString())) {
      try {
        final r = await _run(systemTool('cmd.exe'), ['/c', cmd, '--install-extension', id],
            timeout: installTimeout);
        if (r.code == 0) {
          any = true;
        } else {
          _log('Настройки: ${a.name}: расширение $id: код ${r.code}');
        }
      } catch (e) {
        _log('Настройки: ${a.name}: расширение $id: $e');
      }
    }
    return any;
  }
}

/// Режим флешки: рядом с exe лежит programs.json.
bool isFlashDir(String dir) => File('$dir${Platform.pathSeparator}programs.json').existsSync();

/// Копия папки программы на флешку. Ссылки не трогаем.
Future<void> copyAppDir(Directory from, Directory to) async {
  await to.create(recursive: true);
  await for (final e in from.list(followLinks: false)) {
    final t = FileSystemEntity.typeSync(e.path, followLinks: false);
    final name = e.uri.pathSegments.where((s) => s.isNotEmpty).last;
    final target = '${to.path}${Platform.pathSeparator}$name';
    if (t == FileSystemEntityType.directory) {
      await copyAppDir(Directory(e.path), Directory(target));
    } else if (t == FileSystemEntityType.file) {
      await File(e.path).copy(target);
    }
  }
}
