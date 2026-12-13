import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'direct.dart';
import 'models.dart';

/// Версия программы (совпадает с version в pubspec.yaml; проверяется тестом).
const appVersion = '1.0.0';

const releaseTagPrefix = 'avto-ustanovshchik-v';
const releaseDownloadPrefix = 'https://github.com/dom1konty-byte/ai-studio/releases/download/';
final releasesApiUrl =
    Uri.parse('https://api.github.com/repos/dom1konty-byte/ai-studio/releases?per_page=30');
const maxZipBytes = 300 * 1024 * 1024;
const maxChecksumBytes = 1024;
const maxUnpackedBytes = 1024 * 1024 * 1024;

/// «1.10.0» → [1, 10, 0]; мусор — null.
List<int>? parseVersion(String v) {
  final parts = v.trim().split('+').first.split('.');
  if (parts.length != 3) return null;
  final nums = [for (final s in parts) int.tryParse(s)];
  return nums.any((n) => n == null || n < 0) ? null : nums.cast<int>();
}

/// Сравнение версий: <0, 0, >0. Непонятная версия считается 0.0.0.
int compareVersions(String a, String b) {
  final x = parseVersion(a) ?? const [0, 0, 0];
  final y = parseVersion(b) ?? const [0, 0, 0];
  for (var i = 0; i < 3; i++) {
    if (x[i] != y[i]) return x[i].compareTo(y[i]);
  }
  return 0;
}

class UpdateInfo {
  const UpdateInfo(this.version, this.zipUrl, this.checksumUrl, [this.zipDigest]);
  final String version;
  final Uri zipUrl;
  final Uri checksumUrl;

  /// sha256 из поля `digest` ассета GitHub (если есть), нижний регистр.
  final String? zipDigest;
}

/// «sha256:<64 hex>» → hex в нижнем регистре; иное — null.
String? parseDigest(Object? raw) {
  if (raw is! String) return null;
  return RegExp(r'^sha256:([0-9a-fA-F]{64})$').firstMatch(raw.trim())?.group(1)!.toLowerCase();
}

/// Первый sha256 (64 hex) из файла «<хеш>  имя»; нет — null.
String? parseSha256(String text) =>
    RegExp(r'^\s*([0-9a-fA-F]{64})(?:\s|$)').firstMatch(text)?.group(1)!.toLowerCase();

/// Самый свежий релиз: тег `avto-ustanovshchik-vX.Y.Z`, не draft, не prerelease,
/// есть zip и .sha256 с адресами этого релиза. Иначе null.
UpdateInfo? pickLatestRelease(Object? json) {
  if (json is! List) return null;
  UpdateInfo? best;
  for (final r in json) {
    if (r is! Map || r['draft'] == true || r['prerelease'] == true) continue;
    final tag = r['tag_name'];
    if (tag is! String || !tag.startsWith(releaseTagPrefix)) continue;
    final v = tag.substring(releaseTagPrefix.length);
    if (parseVersion(v) == null || v.contains('+')) continue;
    final assets = r['assets'];
    if (assets is! List) continue;
    final zipName = 'AvtoUstanovshchik-$v.zip';
    final zip = _asset(assets, zipName, tag);
    final sum = _asset(assets, '$zipName.sha256', tag);
    if (zip == null || sum == null) continue;
    String? digest;
    if (zip.digest != null) {
      digest = parseDigest(zip.digest);
      if (digest == null) continue;
    }
    if (best == null || compareVersions(v, best.version) > 0) {
      best = UpdateInfo(v, zip.url, sum.url, digest);
    }
  }
  return best;
}

({Uri url, Object? digest})? _asset(List assets, String name, String tag) {
  for (final a in assets) {
    if (a is! Map || a['name'] != name) continue;
    final s = a['browser_download_url'];
    if (s is! String || s != '$releaseDownloadPrefix$tag/$name') return null;
    return (url: Uri.parse(s), digest: a['digest']);
  }
  return null;
}

/// Безопасный относительный путь из архива; `..`, абсолютные и с диском — null.
String? safeEntryPath(String name) {
  final n = name.replaceAll('\\', '/');
  if (n.isEmpty || n.startsWith('/') || n.contains(':')) return null;
  final segs = n.split('/').where((s) => s.isNotEmpty && s != '.').toList();
  if (segs.isEmpty || segs.contains('..')) return null;
  return segs.join('/');
}

/// Распаковка zip в [to]; небезопасное имя — [InstallException], ничего не пишем.
void extractZip(List<int> bytes, Directory to, {int maxBytes = maxUnpackedBytes}) {
  final files = ZipDecoder().decodeBytes(bytes).where((e) => e.isFile).toList();
  final total = files.fold<int>(0, (a, f) => a + f.size);
  if (total > maxBytes) throw InstallException('Архив слишком большой после распаковки');
  final paths = [
    for (final f in files)
      safeEntryPath(f.name) ?? (throw InstallException('Небезопасный путь в архиве: ${f.name}')),
  ];
  for (var i = 0; i < files.length; i++) {
    final out = File(p.join(to.path, paths[i]));
    out.parent.createSync(recursive: true);
    out.writeAsBytesSync(files[i].content);
  }
}

/// В кавычки; `%` удваивается, завершающий `\` (корень диска) убирается: `\"` ломает разбор.
String _q(String path) {
  var s = path.replaceAll('%', '%%');
  while (s.length > 2 && s.endsWith('\\')) {
    s = s.substring(0, s.length - 1);
  }
  return '"$s"';
}

const waitAttempts = 60;

/// Скрипт: ждёт выхода процесса [pid], копирует [src] поверх [dst], запускает [exe], чистит [work].
String buildUpdateScript(
    {required int pid, required String src, required String dst, required String exe, required String work, required String logPath}) {
  return [
    '@echo off',
    // Файл в UTF-8: без этого кириллица в путях (имя пользователя) ломается.
    'chcp 65001 >NUL',
    r'cd /d "%SystemRoot%\System32"',
    'set /a n=0',
    ':wait',
    'tasklist /FI "PID eq $pid" /NH 2>NUL | find " $pid " >NUL',
    'if errorlevel 1 goto copy',
    'set /a n+=1',
    'if %n% GEQ $waitAttempts (',
    '  echo %DATE% %TIME% Обновление: программа не закрылась за $waitAttempts с >> ${_q(logPath)}',
    '  exit /b 1',
    ')',
    'timeout /t 1 /nobreak >NUL',
    'goto wait',
    ':copy',
    'robocopy ${_q(src)} ${_q(dst)} /E /R:5 /W:1 /NFL /NDL /NJH /NJS >NUL',
    'if errorlevel 8 (',
    '  echo %DATE% %TIME% Обновление: robocopy завершился с ошибкой, программа не запущена >> ${_q(logPath)}',
    '  exit /b 1',
    ')',
    'start "" /D ${_q(dst)} ${_q(exe)}',
    '(goto) 2>NUL & rmdir /S /Q ${_q(work)}',
    '',
  ].join('\r\n');
}

typedef Launcher = Future<void> Function(String exe, List<String> args, String cwd);

Future<void> _detached(String exe, List<String> args, String cwd) =>
    Process.start(exe, args, mode: ProcessStartMode.detached, workingDirectory: cwd);

class Updater {
  Updater({Net? net, Launcher? launch, void Function(int)? quit, Directory? temp, String? exePath, int? pid, Runner? run, this.log, this.logPath = ''})
      : _run = run ?? runProcess,
        net = net ?? HttpNet(),
        _launch = launch ?? _detached,
        _quit = quit ?? exit,
        _temp = temp ?? Directory.systemTemp,
        _exe = exePath ?? Platform.resolvedExecutable,
        _pid = pid ?? pidOf();

  final Net net;
  final Launcher _launch;
  final void Function(int) _quit;
  final Directory _temp;
  final String _exe;
  final int _pid;
  final void Function(String)? log;
  final Runner _run;
  final String logPath;

  static int pidOf() => pid;

  /// Свежая версия новее [current] или null. Ошибки сети — исключение (вызывающий решает, что показать).
  Future<UpdateInfo?> check([String current = appVersion]) async {
    final info = pickLatestRelease(jsonDecode(await net.getText(releasesApiUrl, hosts: githubApiHosts)));
    log?.call('Обновления: на GitHub ${info?.version ?? 'нет релизов'}, у нас $current');
    return info != null && compareVersions(info.version, current) > 0 ? info : null;
  }

  /// Качает, проверяет, распаковывает, запускает скрипт замены и завершает программу.
  Future<void> apply(UpdateInfo info, {void Function(int, int)? onProgress}) async {
    final work = await _temp.createTemp('avto_update');
    try {
      // Сначала закрываем папку от обычного пользователя, потом кладём в неё файлы.
      final acl = await _run(systemTool('icacls.exe'),
          [work.path, '/inheritance:r', '/grant:r', '*S-1-5-32-544:(OI)(CI)F', '*S-1-5-18:(OI)(CI)F'],
          timeout: quickTimeout);
      if (acl.code != 0) throw InstallException('Не удалось закрыть папку обновления (icacls ${acl.code})');
      final zip = File(p.join(work.path, 'update.zip'));
      final sumFile = File(p.join(work.path, 'update.sha256'));
      await net.download(info.checksumUrl, sumFile, hosts: githubHosts, maxBytes: maxChecksumBytes);
      final expected = parseSha256(await sumFile.readAsString());
      if (expected == null) throw InstallException('Нет контрольной суммы');
      await net.download(info.zipUrl, zip, hosts: githubHosts, maxBytes: maxZipBytes, onProgress: onProgress);
      final bytes = await zip.readAsBytes();
      final actual = sha256.convert(bytes).toString();
      if (actual != expected || (info.zipDigest != null && actual != info.zipDigest)) {
        throw InstallException('Контрольная сумма не совпала');
      }
      final fresh = Directory(p.join(work.path, 'new'))..createSync();
      extractZip(bytes, fresh);
      if (!File(p.join(fresh.path, p.basename(_exe))).existsSync()) {
        throw InstallException('В архиве нет ${p.basename(_exe)}');
      }
      File(p.join(work.path, 'update.cmd'))
        .writeAsStringSync(buildUpdateScript(
            pid: _pid, src: fresh.path, dst: p.dirname(_exe), exe: _exe, work: work.path, logPath: logPath));
      log?.call('Обновление ${info.version}: запускаю замену файлов');
      // Имя относительно work (рабочая папка процесса): путь не нужно экранировать.
      await _launch(systemTool('cmd.exe'), ['/c', 'update.cmd'], work.path);
    } catch (_) {
      try {
        work.deleteSync(recursive: true);
      } catch (_) {}
      rethrow;
    }
    _quit(0);
  }
}
