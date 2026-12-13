import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'models.dart';

class ProcResult {
  const ProcResult(this.code, this.out);
  final int code;
  final String out;
}

/// Запуск процесса. Аргументы — списком, без shell. По таймауту процесс убивается.
typedef Runner = Future<ProcResult> Function(String exe, List<String> args,
    {Duration? timeout, String? cwd});

const quickTimeout = Duration(minutes: 2);
const installTimeout = Duration(minutes: 30);

Future<ProcResult> runProcess(String exe, List<String> args,
    {Duration? timeout, String? cwd}) async {
  const dec = Utf8Codec(allowMalformed: true);
  final p = await Process.start(exe, args, workingDirectory: cwd);
  final out = p.stdout.transform(dec.decoder).join();
  final err = p.stderr.transform(dec.decoder).join();
  try {
    final code = await p.exitCode.timeout(timeout ?? quickTimeout);
    return ProcResult(code & 0xFFFFFFFF, '${await out}\n${await err}');
  } on TimeoutException {
    p.kill();
    throw InstallException('время вышло');
  }
}

/// Полный путь к системной программе: %SystemRoot%\System32\[rel], иначе C:\Windows.
String systemTool(String rel) {
  const fallback = r'C:\Windows';
  final root = Platform.environment['SystemRoot'] ?? '';
  final path = '${root.isEmpty ? fallback : root}\\System32\\$rel';
  if (root.isEmpty || File(path).existsSync()) return path;
  return '$fallback\\System32\\$rel';
}

/// Хост GitHub API (список релизов).
const githubApiHosts = {'api.github.com'};

/// Хосты, с которых разрешено качать при GitHub-источнике.
const githubHosts = {
  'github.com',
  'objects.githubusercontent.com',
  'release-assets.githubusercontent.com',
};

class Asset {
  const Asset(this.name, this.url);
  final String name;
  final String url;
}

/// Маска с `*` и `?`, без учёта регистра.
bool globMatch(String mask, String name) {
  final re = mask.split('').map((c) {
    if (c == '*') return '.*';
    if (c == '?') return '.';
    return RegExp.escape(c);
  }).join();
  return RegExp('^$re\$', caseSensitive: false).hasMatch(name);
}

/// Выбор установщика из файлов релиза. null — подходящего нет.
Asset? pickAsset(List<Asset> assets, {String? mask}) {
  final m = mask?.trim() ?? '';
  final ok = assets.where((a) {
    final n = a.name.toLowerCase();
    return n.endsWith('.exe') || n.endsWith('.msi');
  }).toList();
  if (m.isNotEmpty) {
    for (final a in ok) {
      if (globMatch(m, a.name)) return a;
    }
    return null;
  }
  final bad = RegExp(r'arm64|aarch64|\barm\b|portable|sha256|\.sig');
  final good = ok.where((a) => !bad.hasMatch(a.name.toLowerCase())).toList();
  if (good.isEmpty) return null;
  int score(Asset a) {
    final n = a.name.toLowerCase();
    return (RegExp(r'x64|amd64|x86_64|win64').hasMatch(n) ? 2 : 0) +
        (n.endsWith('.exe') ? 1 : 0);
  }

  good.sort((a, b) => score(b).compareTo(score(a)));
  return good.first;
}

/// «owner/repo» для ссылки https://github.com/owner/repo, иначе null.
String? githubRepo(String url) {
  final u = Uri.tryParse(url);
  if (u == null || u.host.toLowerCase() != 'github.com') return null;
  final seg = u.pathSegments.where((s) => s.isNotEmpty).toList();
  final rel = seg.length >= 3 && seg[2] == 'releases' && (seg.length == 3 || seg[3] != 'download');
  if (seg.length != 2 && !rel) return null;
  final repo = seg[1].endsWith('.git') ? seg[1].substring(0, seg[1].length - 4) : seg[1];
  final re = RegExp(r'^[\w.-]+$');
  return re.hasMatch(seg[0]) && re.hasMatch(repo) ? '${seg[0]}/$repo' : null;
}

/// Разбор строки ключей на аргументы (двойные кавычки группируют).
List<String> splitArgs(String s) => [
      for (final m in RegExp(r'"([^"]*)"|(\S+)').allMatches(s)) m.group(1) ?? m.group(2)!,
    ];

List<Asset> parseReleaseAssets(String json) {
  final data = jsonDecode(json);
  final list = data is Map ? data['assets'] : null;
  if (list is! List) return const [];
  return [
    for (final a in list)
      if (a is Map && a['name'] is String && a['browser_download_url'] is String)
        Asset(a['name'] as String, a['browser_download_url'] as String),
  ];
}

abstract class Net {
  Future<String> getText(Uri url, {Set<String>? hosts});

  /// Скачивает файл; [hosts] — разрешённые хосты (включая редиректы). Возвращает итоговую ссылку.
  /// [maxBytes] — предел размера, [onProgress] — (получено, всего; всего -1 если неизвестно).
  Future<Uri> download(Uri url, File to,
      {Set<String>? hosts, int? maxBytes, void Function(int, int)? onProgress});
}

class HttpNet implements Net {
  Future<T> _get<T>(Uri url, Set<String>? hosts, Future<T> Function(HttpClientResponse, Uri) use) async {
    final client = HttpClient()
      ..userAgent = 'AvtoUstanovshchik'
      ..connectionTimeout = const Duration(seconds: 30);
    try {
      var u = url;
      for (var i = 0; i < 8; i++) {
        if (u.scheme != 'https') throw InstallException('Разрешены только ссылки https://');
        if (hosts != null && !hosts.contains(u.host.toLowerCase())) {
          throw InstallException('Хост ${u.host} не разрешён');
        }
        final req = await client.getUrl(u);
        req.followRedirects = false;
        final res = await req.close();
        if (res.isRedirect) {
          final loc = res.headers.value('location');
          await res.drain<void>();
          if (loc == null) break;
          u = u.resolve(loc);
          continue;
        }
        if (res.statusCode != 200) {
          await res.drain<void>();
          throw InstallException('Сервер ответил ${res.statusCode}');
        }
        return await use(res, u);
      }
      throw InstallException('Слишком много перенаправлений');
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<String> getText(Uri url, {Set<String>? hosts}) => _get(url, hosts,
      (r, _) async => utf8.decode(await r.fold<List<int>>([], (a, b) => a..addAll(b))));

  @override
  Future<Uri> download(Uri url, File to,
          {Set<String>? hosts, int? maxBytes, void Function(int, int)? onProgress}) =>
      _get(url, hosts, (res, u) async {
        final sink = to.openWrite();
        var got = 0;
        try {
          await sink.addStream(res.map((c) {
            got += c.length;
            if (maxBytes != null && got > maxBytes) throw InstallException('Файл слишком большой');
            onProgress?.call(got, res.contentLength);
            return c;
          }));
        } finally {
          await sink.close();
        }
        return u;
      });
}

/// Тип установщика и ключи тишины по сигнатурам в байтах (начало + конец файла).
(String, String) detectInstaller(List<int> bytes) {
  final s = latin1.decode(bytes, allowInvalid: true);
  if (s.contains('Inno Setup')) {
    return ('Inno Setup', '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-');
  }
  if (s.contains('Nullsoft')) return ('NSIS', '/S');
  if (s.contains('.wixburn')) return ('WiX Burn', '/quiet /norestart');
  if (s.contains('InstallShield')) return ('InstallShield', '/s /v/qn');
  if (s.contains('Squirrel') || s.contains('--squirrel')) return ('Squirrel', '--silent');
  return ('неизвестный', '/S');
}

String detectSilentArgs(List<int> bytes) => detectInstaller(bytes).$2;

const _headBytes = 2 * 1024 * 1024;
const _tailBytes = 1024 * 1024;

Future<(String, String)> detectInstallerFile(File f) async {
  final raf = await f.open();
  try {
    final len = await raf.length();
    final head = await raf.read(len < _headBytes ? len : _headBytes);
    final tailStart = len - _tailBytes;
    if (tailStart <= head.length) return detectInstaller(head);
    await raf.setPosition(tailStart);
    return detectInstaller([...head, ...await raf.read(_tailBytes)]);
  } finally {
    await raf.close();
  }
}

/// Установка по прямой ссылке или из последнего релиза GitHub.
class DirectInstaller {
  DirectInstaller({Net? net, Runner? run, Directory? temp, this.log})
      : net = net ?? HttpNet(),
        run = run ?? runProcess,
        _parent = temp ?? Directory.systemTemp;

  final Net net;
  final Runner run;
  final Directory _parent;
  final void Function(String)? log;

  /// Новая пустая временная папка (au_…); удаляет вызывающий.
  Future<Directory> newTempDir() async {
    await _parent.create(recursive: true);
    return _parent.createTemp('au_');
  }

  static String? _ext(String name) {
    final n = name.toLowerCase();
    return n.endsWith('.msi') ? 'msi' : (n.endsWith('.exe') ? 'exe' : null);
  }

  /// JSON последнего релиза. Если есть только пред-релизы (beta), releases/latest
  /// отвечает 404 — тогда берём самый свежий не-черновик из списка.
  Future<String> _latestRelease(String repo) async {
    try {
      return await net.getText(Uri.https('api.github.com', '/repos/$repo/releases/latest'),
          hosts: githubApiHosts);
    } on Object {
      final list = jsonDecode(await net.getText(
          Uri.https('api.github.com', '/repos/$repo/releases', {'per_page': '10'}),
          hosts: githubApiHosts));
      if (list is List) {
        for (final r in list) {
          if (r is Map && r['draft'] != true) return jsonEncode(r);
        }
      }
      throw InstallException('У репозитория нет релизов');
    }
  }

  /// Скачивает файл по ссылке или из релиза в новую временную папку; возвращает файл и тип.
  /// Папку (file.parent) удаляет вызывающий.
  Future<(File, String)> fetch(String url, {String? mask}) async {
    var link = url;
    var name = '';
    Set<String>? hosts;
    final repo = githubRepo(url);
    if (repo != null) {
      hosts = githubHosts;
      final asset = pickAsset(parseReleaseAssets(await _latestRelease(repo)), mask: mask);
      if (asset == null) throw InstallException('В релизе нет подходящего .exe/.msi');
      link = asset.url;
      name = asset.name;
    }
    if (!validUrl(link)) throw InstallException('Ссылка должна начинаться с https://');
    final uri = Uri.parse(link);
    if (hosts != null && !hosts.contains(uri.host.toLowerCase())) {
      throw InstallException('Хост ${uri.host} не разрешён');
    }
    if (name.isEmpty && uri.pathSegments.isNotEmpty) name = uri.pathSegments.last;
    final dir = await newTempDir();
    try {
      final tmp = File('${dir.path}${Platform.pathSeparator}setup.download');
      final finalUri = await net.download(uri, tmp, hosts: hosts);
      final ext = _ext(name) ??
          _ext(finalUri.pathSegments.isEmpty ? '' : finalUri.pathSegments.last);
      if (ext == null) throw InstallException('Нужна ссылка на .exe, .msi или репозиторий GitHub');
      return (await tmp.rename('${dir.path}${Platform.pathSeparator}setup.$ext'), ext);
    } catch (_) {
      await _delete(dir);
      rethrow;
    }
  }

  Future<InstallOutcome> install(Program p) async {
    final (file, ext) = await fetch(p.url ?? '', mask: p.assetMask);
    try {
      final ProcResult r;
      if (ext == 'msi') {
        r = await run(systemTool('msiexec.exe'), ['/i', file.path, '/qn', '/norestart'],
            timeout: installTimeout, cwd: file.parent.path);
      } else {
        final String args;
        if (p.silentArgs.trim().isEmpty) {
          final (type, a) = await detectInstallerFile(file);
          args = a;
          log?.call('Установщик ${p.name}: тип $type, ключи $a');
        } else {
          if (!validSilentArgs(p.silentArgs)) throw InstallException('Неверные ключи тишины');
          args = p.silentArgs;
          log?.call('Установщик ${p.name}: ключи заданы: $args');
        }
        r = await run(file.path, splitArgs(args),
            timeout: installTimeout, cwd: file.parent.path);
      }
      if (r.code != 0 && r.code != 3010 && r.code != 1641) {
        throw InstallException('Установщик вернул код ${r.code}');
      }
      return InstallOutcome.installed;
    } on ProcessException catch (e) {
      throw InstallException('Не удалось запустить установщик: ${e.message}');
    } finally {
      await _delete(file.parent);
    }
  }

  Future<void> _delete(Directory d) async {
    try {
      if (await d.exists()) await d.delete(recursive: true);
    } catch (_) {}
  }
}
