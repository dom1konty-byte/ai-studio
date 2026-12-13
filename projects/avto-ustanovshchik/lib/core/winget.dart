import 'dart:io';

import 'direct.dart';
import 'models.dart';

class SearchResult {
  const SearchResult(this.name, this.id, this.version);
  final String name;
  final String id;
  final String version;
}

const _noInteract = ['--accept-source-agreements', '--disable-interactivity'];

/// Установлена ли программа: код 0 и в выводе есть id (не зависит от языка Windows).
bool parseWingetList(int code, String out, String id) =>
    code == 0 && out.toLowerCase().contains(id.toLowerCase());

int _width(int rune) =>
    (rune >= 0x1100 && rune <= 0x115F) ||
            (rune >= 0x2E80 && rune <= 0xA4CF) ||
            (rune >= 0xAC00 && rune <= 0xD7A3) ||
            (rune >= 0xF900 && rune <= 0xFAFF) ||
            (rune >= 0xFE30 && rune <= 0xFE6F) ||
            (rune >= 0xFF00 && rune <= 0xFF60) ||
            (rune >= 0x1F300 && rune <= 0x1FAFF)
        ? 2
        : 1;

/// Подстрока по колонкам экрана [from, to) с учётом двойной ширины символов.
String _cols(String line, int from, [int? to]) {
  final b = StringBuffer();
  var col = 0;
  for (final r in line.runes) {
    if (col >= from && (to == null || col < to)) b.writeCharCode(r);
    col += _width(r);
  }
  return b.toString().trim();
}

/// Разбор таблицы `winget search`: колонки Name, Id, Version по строке-заголовку.
List<SearchResult> parseWingetSearch(String out) {
  // Прогресс-мусор перерисовывается через \r: берём последний фрагмент строки.
  final lines = [for (final l in out.split('\n')) l.trimRight().split('\r').last.trimRight()];
  final sep = RegExp(r'^-{3,}$');
  final i = lines.indexWhere((l) => sep.hasMatch(l.trim()));
  if (i < 1) return const [];
  final header = lines[i - 1];
  final starts = <int>[];
  var col = 0;
  var prev = ' ';
  var prev2 = ' ';
  for (final r in header.runes) {
    final ch = String.fromCharCode(r);
    if (ch != ' ' && prev == ' ' && (prev2 == ' ' || starts.isEmpty)) starts.add(col);
    prev2 = prev;
    prev = ch;
    col += _width(r);
  }
  if (starts.length < 2) return const [];
  final res = <SearchResult>[];
  for (final l in lines.skip(i + 1)) {
    if (l.trim().isEmpty) continue;
    final name = _cols(l, starts[0], starts[1]);
    final id = _cols(l, starts[1], starts.length > 2 ? starts[2] : null);
    final ver = starts.length > 2 ? _cols(l, starts[2], starts.length > 3 ? starts[3] : null) : '';
    if (id.isEmpty || id.contains(' ')) continue;
    res.add(SearchResult(name, id, ver));
  }
  return res;
}

class Winget {
  Winget([Runner? run, DirectInstaller? direct])
      : _run = run ?? runProcess,
        _direct = direct ?? DirectInstaller();

  final Runner _run;
  final DirectInstaller _direct;

  Future<bool> available() async {
    try {
      return (await _run('winget', ['--version'])).code == 0;
    } on ProcessException {
      return false;
    }
  }

  Future<bool> isInstalled(String id) async {
    final r = await _run('winget', ['list', '--id', id, '--exact', ..._noInteract]);
    return parseWingetList(r.code, r.out, id);
  }

  Future<List<SearchResult>> search(String query) async {
    final r = await _run('winget', ['search', '--query', query, ..._noInteract]);
    final res = parseWingetSearch(r.out);
    // 0x8A150014 — «ничего не найдено», не ошибка.
    if (res.isEmpty && r.code != 0 && r.code != 0x8A150014) {
      throw InstallException('winget search: код ${r.code}');
    }
    return res;
  }

  Future<InstallOutcome> install(String id) async {
    final ProcResult r;
    try {
      r = await _run('winget', [
        'install', '--id', id, '--exact', '--silent',
        '--accept-package-agreements', ..._noInteract, //
      ]);
    } on ProcessException {
      throw InstallException('winget не найден');
    }
    // 0x8A150061 — уже установлено, 0x8A15002B — обновлений нет, 3010 — нужна перезагрузка.
    if (r.code == 0 || r.code == 3010) return InstallOutcome.installed;
    if (r.code == 0x8A150061 || r.code == 0x8A15002B) return InstallOutcome.alreadyInstalled;
    final tail = r.out.split('\n').map((s) => s.trim()).where((s) => s.length > 3).lastOrNull;
    throw InstallException('winget: код 0x${r.code.toRadixString(16).toUpperCase()}'
        '${tail == null ? '' : ' · $tail'}');
  }

  /// Ставит App Installer (winget) из последнего релиза microsoft/winget-cli.
  Future<void> installWinget() async {
    final text = await _direct.net
        .getText(Uri.https('api.github.com', '/repos/microsoft/winget-cli/releases/latest'));
    final asset = parseReleaseAssets(text)
        .where((a) => a.name.toLowerCase().endsWith('.msixbundle'))
        .firstOrNull;
    if (asset == null) throw InstallException('В релизе нет .msixbundle');
    await _direct.temp.create(recursive: true);
    final file = File('${_direct.temp.path}${Platform.pathSeparator}winget_${DateTime.now().microsecondsSinceEpoch}.msixbundle');
    try {
      await _direct.net.download(Uri.parse(asset.url), file);
      final r = await _run('powershell',
          ['-NoProfile', '-Command', "Add-AppxPackage -Path '${file.path}'"]);
      if (r.code != 0) throw InstallException('Add-AppxPackage: код ${r.code}');
    } finally {
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }
}
