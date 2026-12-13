import 'dart:convert';
import 'dart:io';

import 'models.dart';

class ProcResult {
  const ProcResult(this.code, this.out);
  final int code;
  final String out;
}

/// Запуск процесса. Аргументы — списком, без shell.
typedef Runner = Future<ProcResult> Function(String exe, List<String> args);

Future<ProcResult> runProcess(String exe, List<String> args) async {
  const dec = Utf8Codec(allowMalformed: true);
  final r = await Process.run(exe, args, stdoutEncoding: dec, stderrEncoding: dec);
  return ProcResult(r.exitCode & 0xFFFFFFFF, '${r.stdout}\n${r.stderr}');
}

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
  if (seg.length != 2) return null;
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
  Future<String> getText(Uri url);
  Future<void> download(Uri url, File to);
}

class HttpNet implements Net {
  Future<HttpClientResponse> _open(Uri url) async {
    final client = HttpClient()..userAgent = 'AvtoUstanovshchik';
    var u = url;
    for (var i = 0; i < 8; i++) {
      if (u.scheme != 'https') throw InstallException('Разрешены только ссылки https://');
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
      return res;
    }
    throw InstallException('Слишком много перенаправлений');
  }

  @override
  Future<String> getText(Uri url) async =>
      utf8.decode(await _open(url).then((r) => r.fold<List<int>>([], (a, b) => a..addAll(b))));

  @override
  Future<void> download(Uri url, File to) async {
    final res = await _open(url);
    final sink = to.openWrite();
    await res.pipe(sink);
  }
}

/// Установка по прямой ссылке или из последнего релиза GitHub.
class DirectInstaller {
  DirectInstaller({Net? net, Runner? run, Directory? temp})
      : net = net ?? HttpNet(),
        run = run ?? runProcess,
        temp = temp ??
            Directory('${Directory.systemTemp.path}${Platform.pathSeparator}AvtoUstanovshchik');

  final Net net;
  final Runner run;
  final Directory temp;

  /// Скачивает файл по ссылке или из релиза; возвращает файл и его тип.
  Future<(File, String)> fetch(String url, {String? mask}) async {
    var link = url;
    var name = '';
    final repo = githubRepo(url);
    if (repo != null) {
      final text = await net.getText(Uri.https('api.github.com', '/repos/$repo/releases/latest'));
      final asset = pickAsset(parseReleaseAssets(text), mask: mask);
      if (asset == null) throw InstallException('В релизе нет подходящего .exe/.msi');
      link = asset.url;
      name = asset.name;
    }
    final uri = Uri.tryParse(link);
    if (uri == null || uri.scheme != 'https') {
      throw InstallException('Ссылка должна начинаться с https://');
    }
    if (name.isEmpty && uri.pathSegments.isNotEmpty) name = uri.pathSegments.last;
    final lower = name.toLowerCase();
    final ext = lower.endsWith('.msi') ? 'msi' : (lower.endsWith('.exe') ? 'exe' : null);
    if (ext == null) throw InstallException('Нужна ссылка на .exe, .msi или репозиторий GitHub');
    await temp.create(recursive: true);
    final file = File(
        '${temp.path}${Platform.pathSeparator}setup_${DateTime.now().microsecondsSinceEpoch}.$ext');
    try {
      await net.download(uri, file);
    } catch (_) {
      await _delete(file);
      rethrow;
    }
    return (file, ext);
  }

  Future<InstallOutcome> install(Program p) async {
    final (file, ext) = await fetch(p.url ?? '', mask: p.assetMask);
    try {
      final r = ext == 'msi'
          ? await run('msiexec', ['/i', file.path, '/qn', '/norestart'])
          : await run(file.path, splitArgs(p.silentArgs));
      if (r.code != 0 && r.code != 3010 && r.code != 1641) {
        throw InstallException('Установщик вернул код ${r.code}');
      }
      return InstallOutcome.installed;
    } on ProcessException catch (e) {
      throw InstallException('Не удалось запустить установщик: ${e.message}');
    } finally {
      await _delete(file);
    }
  }

  Future<void> _delete(File f) async {
    try {
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}
