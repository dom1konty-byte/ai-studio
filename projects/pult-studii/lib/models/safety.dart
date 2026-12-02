// Проверки безопасности: правила разрешений, id сессии, маскировка секретов,
// классификатор риска («Всё с моим разрешением»).
import 'dart:convert';
import 'dart:io' show File, FileSystemEntity, FileSystemEntityType;

/// Папка данных AI Studio (`%APPDATA%\pult-studii`). Задаётся в main().
/// Директору туда писать нельзя никогда; пусто — не задана.
String studioDataDir = '';

/// Первое слово команды, которое можно разрешить («Всегда» в старой карточке).
/// Интерпретаторов и менеджеров пакетов здесь нет: им «Всегда» нельзя.
const allowedCommandWords = {
  'git', 'gh', 'flutter', 'dart', //
  'ls', 'dir', 'cat', 'type', 'findstr', 'where',
};

/// Эти команды AI Studio не разрешает никогда (в нижнем регистре).
const forbiddenCommandWords = {
  'rm', 'del', 'erase', 'rmdir', 'rd', 'remove-item', 'powershell', 'pwsh', //
  'cmd', 'curl', 'wget', 'iwr', 'invoke-webrequest', 'reg', 'format',
  'taskkill', 'schtasks', 'icacls', 'takeown',
};

/// Обёртки и интерпретаторы: внутри может быть что угодно.
const _wrapperWords = {
  'cmd', 'powershell', 'pwsh', 'bash', 'sh', 'zsh', 'wsl', 'eval', 'start', //
  'wmic', 'mshta', 'rundll32', 'regsvr32', 'msiexec', 'cscript', 'wscript',
  'xargs', 'iex', 'invoke-expression', 'forfiles', 'conhost',
};

const dangerousText = 'Это опасная команда — AI Studio её не разрешает';
const notAllowedText =
    'AI Studio не может разрешить такую команду: её нет в белом списке '
    'или в ней есть кавычки, перенаправление или другие спецсимволы.';

final _ruleRe = RegExp(r'^Bash\([A-Za-z0-9._-]+( [A-Za-z0-9._:/\\ -]*)?\)$');

/// Символы, из-за которых команду нельзя отдать claude правилом: такую
/// команду (после подтверждения) выполняет сама AI Studio.
final _cmdMeta = RegExp('[&|<>^%"\'`!;\$*?()\\[\\]{}\r\n\x00]');

/// Символы, которые в аргументе ломают запуск `.cmd` без кавычек.
final _cmdInject = RegExp('[&|<>^%"\'`!\r\n\x00]');

/// В тексте есть спецсимволы командной строки.
bool hasCmdMeta(String s) => _cmdMeta.hasMatch(s);

/// В аргументе есть символы, опасные для запуска через `.cmd`.
bool hasCmdInjection(String s) => _cmdInject.hasMatch(s);

final _splitRe = RegExp(r'&&|\|\||[;&|\r\n]');

/// Невидимые, пробелоподобные и управляющие символы (кроме \t \n \r):
/// нулевой ширины, bidi, любые пробелы категории Zs кроме обычного (NBSP,
/// U+1680, U+2000–U+200A, U+202F, U+205F, U+3000), «пустые» хангыль и брайль,
/// U+FFA0, U+FFF9–U+FFFB, селекторы вариантов, теги U+E0000–U+E007F.
final _invisibleRe = RegExp(
    '[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F'
    '\u0085\u00A0\u00AD\u034F\u061C\u115F\u1160\u1680\u180E\u2000-\u200F'
    '\u2028\u2029\u202A-\u202F\u205F-\u2069\u2800\u3000\u3164'
    '\uFE00-\uFE0F\uFEFF\uFFA0\uFFF9-\uFFFB\u{E0000}-\u{E007F}]',
    unicode: true);

/// Коды скрытых символов текста (`U+00A0, U+202E`); пусто — их нет.
String hiddenCodes(String s) {
  final seen = <String>[];
  for (final r in s.runes) {
    if (!_invisibleRe.hasMatch(String.fromCharCode(r))) continue;
    final c = 'U+${r.toRadixString(16).toUpperCase().padLeft(4, '0')}';
    if (!seen.contains(c)) seen.add(c);
    if (seen.length >= 12) break;
  }
  return seen.join(', ');
}

/// Текст для показа в плитке: без невидимых символов, табы — видимой стрелкой.
String sanitizeForDisplay(String s) => s
    .replaceAll(_invisibleRe, '')
    .replaceAll('\r\n', '\n')
    .replaceAll('\r', '\n')
    .replaceAll('\t', '→');

/// Обрезать текст до [max] символов (с многоточием).
String clipText(String s, int max) =>
    s.length <= max ? s : '${s.substring(0, max - 1)}…';

/// Синтаксис правила `Bash(...)` (точное, без `*`) и отсутствие спецсимволов.
bool isValidRule(String rule) {
  // Скобки самого `Bash(...)` — не спецсимволы: проверяем только содержимое.
  if (!rule.startsWith('Bash(') || !rule.endsWith(')')) return false;
  final inner = rule.substring(5, rule.length - 1);
  return !_cmdMeta.hasMatch(inner) && _ruleRe.hasMatch(rule);
}

/// Нормализация для проверок: без невидимых символов, в нижнем регистре,
/// без кавычек и `^`, пробелы сжаты.
String normalizeCommand(String cmd) {
  var s = cmd.replaceAll(_invisibleRe, '').toLowerCase();
  s = s.replaceAll(RegExp('["\'^]'), '');
  s = s.replaceAll(RegExp(r'[ \t]+'), ' ');
  s = s.replaceAll(RegExp(r' ?[\r\n]+ ?'), '\n');
  return s.trim();
}

/// Пути Git Bash `/c/Users` → `c:/Users`.
String _winPaths(String s) => s.replaceAllMapped(
    RegExp(r'(^|[\s=(])/([a-z])(?=[/\\])', caseSensitive: false),
    (m) => '${m[1]}${m[2]}:');

String _winTok(String s) => s.replaceAllMapped(
    RegExp(r'(^|[=(])/([a-z])(?=[/\\])', caseSensitive: false),
    (m) => '${m[1]}${m[2]}:');

/// Цепочка слитных флагов cmd: `/s/q`, `/f/s/q`, `/y`, `/s:x`.
final _flagChainRe = RegExp(r'^(/[a-z0-9?](:[^/\s]*)?)+$');

/// Слова-приставки: за ними идёт настоящая команда.
const _prefixWords = {
  'call', 'command', 'exec', 'nohup', 'time', 'env', 'sudo', 'timeout', //
  'nice', 'if', 'for', 'do', 'not', 'exist', 'else', '',
};

/// Приставки, у которых есть свои числа и флаги (`timeout 5`, `nice -n 10`).
const _optArgPrefixWords = {'timeout', 'nice', 'sudo', 'env'};

final _envAssignRe = RegExp(r'^[a-z_][a-z0-9_]*=', caseSensitive: false);
final _prefixArgRe = RegExp(r'^(-{1,2}[a-z][a-z-]*|/[a-z?]+|\d+(\.\d+)?[smhd]?)$',
    caseSensitive: false);

/// Токен — путь (а не слово команды со слитными флагами `rd/s/q`).
bool _isPathTok(String x) {
  if (x.startsWith('/') ||
      x.startsWith('.') ||
      x.startsWith('~') ||
      x.contains('\\')) {
    return true;
  }
  final slash = x.indexOf('/');
  final colon = x.indexOf(':');
  return colon >= 0 && (slash < 0 || colon < slash);
}

String _bareTok(String tok) =>
    tok.toLowerCase().replaceFirst(RegExp(r'^[(@]+'), '');

/// Слово команды: без пути, `.exe/.cmd/.bat/.com`, скобок, в нижнем регистре.
/// Слитные флаги (`shutdown/s/t`) отрезаются по первому `/`.
String _wordOf(String tok) {
  var w = _bareTok(tok);
  if (_isPathTok(w)) {
    w = w.split(RegExp(r'[\\/]')).last;
  } else {
    final s = w.indexOf('/');
    if (s > 0) w = w.substring(0, s);
  }
  return w.replaceFirst(RegExp(r'\.(exe|cmd|bat|com)$'), '');
}

int _headIndex(List<String> t) {
  var i = 0;
  while (i < t.length - 1) {
    final tok = t[i];
    if (_envAssignRe.hasMatch(tok)) {
      i++;
      continue;
    }
    final w = _wordOf(tok);
    if (w == 'start' && t[i + 1].toLowerCase() == '/b') {
      i += 2;
      continue;
    }
    if (!_prefixWords.contains(w)) break;
    i++;
    if (_optArgPrefixWords.contains(w)) {
      while (i < t.length - 1 && _prefixArgRe.hasMatch(t[i])) {
        i++;
      }
    }
  }
  return i;
}

List<String> _tokens(String part) =>
    part.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();

/// Слова cmd: их `/x` — флаги, а не пути Git Bash.
const _nativeWords = {
  'rd', 'rmdir', 'del', 'erase', 'format', 'shutdown', 'cipher', 'reg', //
  'sc', 'net', 'attrib', 'dir', 'taskkill', 'schtasks',
};

/// Часть команды в каноническом виде: первое слово без пути и `.exe`,
/// слитные флаги отделены пробелом (`shutdown/s/t 0` → `shutdown /s/t 0`).
String _canonPart(String part) {
  final t = _tokens(part);
  if (t.isEmpty) return '';
  final i = _headIndex(t);
  final w = _wordOf(t[i]);
  final rest = <String>[];
  final bare = _bareTok(t[i]);
  if (!_isPathTok(bare)) {
    final s = bare.indexOf('/');
    if (s > 0) rest.add(bare.substring(s));
  }
  rest.addAll(t.skip(i + 1));
  final native = _nativeWords.contains(w);
  return [
    w,
    for (final x in rest) native && _flagChainRe.hasMatch(x) ? x : _winTok(x),
  ].join(' ');
}

/// Все части составной команды в каноническом виде (для проверок).
List<String> _canonParts(String cmd) =>
    splitCompound(normalizeCommand(cmd))
        .map(_canonPart)
        .where((s) => s.isNotEmpty)
        .toList();

/// Результат проверки: либо правила, либо причина отказа.
class RuleDecision {
  const RuleDecision.allowed(this.rules)
      : refusal = null,
        dangerous = false;
  const RuleDecision.refused(this.refusal, {this.dangerous = false})
      : rules = const [];

  /// Точные правила `Bash(...)` — по одному на каждую часть команды.
  final List<String> rules;
  final String? refusal;
  final bool dangerous;

  bool get canAllow => refusal == null && rules.isNotEmpty;
}

/// Части составной команды (`&&`, `||`, `;`, `|`, `&`, перевод строки).
List<String> splitCompound(String cmd) => cmd
    .split(_splitRe)
    .map((s) => s.trim())
    .where((s) => s.isNotEmpty)
    .toList();

/// Можно ли разрешить команду (старая карточка). Каждая часть составной
/// команды должна пройти; правила точные, без `*`.
RuleDecision decideCommand(String cmd) {
  final parts = splitCompound(cmd);
  if (parts.isEmpty) return const RuleDecision.refused(notAllowedText);
  final canon = _canonParts(cmd);
  for (final part in canon) {
    final w = part.split(' ').first;
    if (forbiddenCommandWords.contains(w) ||
        _wrapperWords.contains(w) ||
        _matchCat(part)) {
      return const RuleDecision.refused(dangerousText, dangerous: true);
    }
  }
  if (classifyRisk('Bash', {'command': cmd}, pathCheck: false).level ==
      RiskLevel.catastrophic) {
    return const RuleDecision.refused(dangerousText, dangerous: true);
  }
  final rules = <String>[];
  for (final part in parts) {
    final first = part.split(RegExp(r'\s+')).first.toLowerCase();
    final rule = 'Bash($part)';
    if (!allowedCommandWords.contains(first) ||
        !isValidRule(rule) ||
        classifyRisk('Bash', {'command': part}, pathCheck: false).alwaysRule !=
            rule) {
      return const RuleDecision.refused(notAllowedText);
    }
    if (!rules.contains(rule)) rules.add(rule);
  }
  return RuleDecision.allowed(rules);
}

/// Правило можно сохранить и передать в `--allowedTools`.
bool isSafeRule(String rule) {
  if (!isValidRule(rule)) return false;
  final inner = rule.substring(5, rule.length - 1);
  final d = decideCommand(inner);
  return d.canAllow && d.rules.length == 1 && d.rules.single == rule;
}

final _sessionRe = RegExp(r'^[0-9a-fA-F-]{36}$');
bool isValidSessionId(String? id) => id != null && _sessionRe.hasMatch(id);

final _secretRe = RegExp(
  r'(ghp_|gho_|ghu_|ghs_|ghr_|github_pat_|sk-ant-)[A-Za-z0-9_-]*'
  r'|Bearer\s+[^\s"' "'" r']+'
  r'|token=[^\s&"' "'" r']*',
  caseSensitive: false,
);

/// Заменяет токены и ключи на `***` (перед записью истории на диск).
String maskSecrets(String text) => text.replaceAll(_secretRe, '***');

final _launchBad = RegExp(r'[&|<>^%"' "'" r'`!;,=\r\n\x00]');

/// Путь можно передать `cmd /c start …` без кавычек и подстановок.
bool isSafeLaunchPath(String path) =>
    path.isNotEmpty &&
    path == path.trim() &&
    path.length <= 400 &&
    !path.startsWith('-') &&
    !_launchBad.hasMatch(path);

/// Уровень доступа директора (v1.5).
enum AccessLevel { normal, install }

/// Разобранная команда установки.
class InstallRequest {
  const InstallRequest(this.what, this.command, this.rule,
      {this.canAlways = true});

  /// Что ставим (для показа и для текста отказа).
  final String what;

  /// Нормализованная команда (аргументы через один пробел).
  final String command;

  /// Точное правило `Bash(<команда>)` — без `*`.
  final String rule;

  /// «Всегда» можно (нельзя для npm, pip, python, winget: пакеты ставят
  /// и запускают чужой код).
  final bool canAlways;
}

final _installBad = RegExp('[&|;<>^%"\'`!,\\\\\r\n\x00\$(){}*?~#]');
final _wingetWord = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*$');
final _npmPkg = RegExp(
    r'^(@[a-z0-9][a-z0-9._-]*/)?[a-z0-9][a-z0-9._-]*(@[A-Za-z0-9][A-Za-z0-9._-]*)?$',
    caseSensitive: false);
final _pipPkg = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*(==[A-Za-z0-9][A-Za-z0-9._-]*)?$');
final _pubPkg = RegExp(r'^[a-z][a-z0-9_]*$');

const _wingetFlags = {
  '-e',
  '--exact',
  '--silent',
  '--accept-source-agreements',
  '--accept-package-agreements',
};

/// Менеджеры пакетов и интерпретаторы: «Всегда» им нельзя.
const _noAlwaysWords = {
  'python', 'python3', 'py', 'node', 'npm', 'npx', 'pip', 'pip3', 'pnpm', //
  'yarn', 'deno', 'bun', 'ruby', 'perl', 'php', 'winget',
};

InstallRequest? _make(String what, List<String> tokens) {
  final command = tokens.join(' ');
  return InstallRequest(what, command, 'Bash($command)',
      canAlways: !_noAlwaysWords.contains(tokens.first));
}

InstallRequest? _parseWinget(List<String> t) {
  if (t.length < 3 || (t[1] != 'install' && t[1] != 'upgrade')) return null;
  String? target;
  var byId = false;
  var i = 2;
  while (i < t.length) {
    final a = t[i];
    if (_wingetFlags.contains(a)) {
      i++;
    } else if (a == '--id') {
      if (byId || target != null || i + 1 >= t.length) return null;
      final v = t[i + 1];
      if (!_wingetWord.hasMatch(v)) return null;
      target = v;
      byId = true;
      i += 2;
    } else if (a == '--scope') {
      if (i + 1 >= t.length || t[i + 1] != 'user') return null;
      i += 2;
    } else if (!a.startsWith('-') && target == null && _wingetWord.hasMatch(a)) {
      target = a;
      i++;
    } else {
      return null;
    }
  }
  return target == null ? null : _make(target, t);
}

/// `npm install` без пакетов (запускает скрипты проекта) сюда не попадает:
/// это «опасно» с галочкой.
InstallRequest? _parseNpm(List<String> t) {
  const verbs = {'install', 'i', 'ci', 'uninstall'};
  if (t.length < 2 || !verbs.contains(t[1])) return null;
  const flags = {'-g', '--save-dev', '-D'};
  final pkgs = <String>[];
  for (final a in t.skip(2)) {
    if (flags.contains(a)) continue;
    if (a.startsWith('-') || !_npmPkg.hasMatch(a)) return null;
    pkgs.add(a);
  }
  if (pkgs.isEmpty) return null;
  return _make(pkgs.join(' '), t);
}

InstallRequest? _parsePip(List<String> t, int verbAt) {
  if (t.length <= verbAt + 1 || t[verbAt] != 'install') return null;
  const flags = {'--user', '-U'};
  final pkgs = <String>[];
  for (final a in t.skip(verbAt + 1)) {
    if (flags.contains(a)) continue;
    if (a.startsWith('-') || !_pipPkg.hasMatch(a)) return null;
    pkgs.add(a);
  }
  return pkgs.isEmpty ? null : _make(pkgs.join(' '), t);
}

InstallRequest? _parsePub(List<String> t) {
  if (t.length < 3 || t[1] != 'pub') return null;
  final verb = t[2];
  if (verb != 'get' && verb != 'add' && verb != 'upgrade') return null;
  final pkgs = t.skip(3).toList();
  if (verb == 'get' && pkgs.isNotEmpty) return null;
  if (verb == 'add' && pkgs.isEmpty) return null;
  if (pkgs.any((a) => !_pubPkg.hasMatch(a))) return null;
  return _make(pkgs.isEmpty ? 'пакеты проекта (${t[0]} pub $verb)' : pkgs.join(' '), t);
}

/// Разбор команды установки по белому списку. Без shell: одна команда,
/// никаких кавычек, перенаправлений, адресов и путей. Иначе null.
/// `npx` и `npm install` без пакетов — не установка (уровень «опасно»).
InstallRequest? parseInstall(String cmd) {
  if (cmd.trim().isEmpty || _installBad.hasMatch(cmd)) return null;
  final t = cmd.trim().split(RegExp(r'\s+'));
  t[0] = t[0].toLowerCase();
  switch (t[0]) {
    case 'winget':
      return _parseWinget(t);
    case 'npm':
      return _parseNpm(t);
    case 'pip':
    case 'pip3':
      return _parsePip(t, 1);
    case 'python':
    case 'python3':
    case 'py':
      if (t.length < 4 || t[1] != '-m' || t[2] != 'pip') return null;
      return _parsePip(t, 3);
    case 'flutter':
    case 'dart':
      return _parsePub(t);
  }
  return null;
}

/// Правило установки `Bash(<команда>)` (точное, без `*`).
bool isSafeInstallRule(String rule) {
  if (!rule.startsWith('Bash(') || !rule.endsWith(')')) return false;
  final inner = rule.substring(5, rule.length - 1);
  if (inner.contains('*')) return false;
  final r = parseInstall(inner);
  return r != null && r.rule == rule;
}

/// Правило, которое можно СОХРАНИТЬ («Всегда»): точное, без `*`, без голых
/// имён инструментов, без интерпретаторов и менеджеров пакетов.
bool isSafeAnyRule(String rule) {
  if (rule.contains('*')) return false;
  if (isSafeRule(rule) || isSafeExactRule(rule)) return true;
  if (isSafeInstallRule(rule)) {
    final inner = rule.substring(5, rule.length - 1);
    return parseInstall(inner)?.canAlways ?? false;
  }
  return false;
}

// ---------------------------------------------------------------------------
// «Всё с моим разрешением»: классификатор риска и точные правила.

/// Катастрофический список: идёт в `--disallowedTools` на ВСЕХ уровнях.
/// Эти команды директор не выполняет никогда: после «ДА» их выполняет
/// сама AI Studio (одну, без снятия запретов).
const catastrophicToolPatterns = [
  'Bash(format*)',
  'Bash(diskpart*)',
  'Bash(bcdedit*)',
  'Bash(reg delete*)',
  'Bash(reg add*)',
  'Bash(rm -rf /*)',
  'Bash(rm -rf ~*)',
  'Bash(rm -rf C:*)',
  'Bash(del /s*)',
  'Bash(rd /s*)',
  'Bash(rmdir /s*)',
  'Bash(Remove-Item -Recurse*)',
  'Bash(shutdown*)',
  'Bash(git push * --force*)',
  'Bash(git push * -f*)',
  'Bash(git push --force*)',
  'Bash(git push -f*)',
  'Bash(git push * +*)',
  'Bash(git push --mirror*)',
  'Bash(git push * --mirror*)',
  'Bash(git push --delete*)',
  'Bash(git push * --delete*)',
  'Bash(git clean*)',
  'Bash(git reset --hard*)',
  'Bash(gh repo delete*)',
  'Bash(gh release delete*)',
  'Bash(gh api * -X DELETE*)',
  'Bash(gh api -X DELETE*)',
  'Bash(gh api * --method DELETE*)',
  'Bash(gh api --method DELETE*)',
  'Bash(gh api * --method=DELETE*)',
  'Bash(gh auth*)',
  'Bash(gh secret*)',
  'Bash(cipher /w*)',
  'Bash(vssadmin*)',
  // git: запись файлов, чужие программы, смена настроек, потеря работы
  'Bash(git * --output*)',
  'Bash(git * --no-index*)',
  'Bash(git * --upload-pack*)',
  'Bash(git * --receive-pack*)',
  'Bash(git * -c *)',
  'Bash(git -c *)',
  'Bash(git -*)',
  'Bash(git stash drop*)',
  'Bash(git stash clear*)',
  'Bash(git reflog expire*)',
  'Bash(git filter-branch*)',
  'Bash(git filter-repo*)',
  'Bash(gh repo archive*)',
  'Bash(gh repo rename*)',
  'Bash(gh repo edit*)',
  'Bash(gh ssh-key*)',
  'Bash(gh gpg-key*)',
  'Bash(git commit * --*)',
  // git commit: подстановки и склейка команд в тексте сообщения
  r'Bash(git commit*$(*)',
  'Bash(git commit*`*)',
  'Bash(git commit*;*)',
  'Bash(git commit*&*)',
  'Bash(git commit*|*)',
  'Bash(git commit*>*)',
  'Bash(git branch * -D*)',
  'Bash(git branch -D*)',
  'Bash(git checkout -f*)',
  'Bash(git checkout * -f*)',
  'Bash(git switch --discard*)',
  'Bash(git switch * --discard*)',
  'Bash(gh run download * -D*)',
  'Bash(gh run download * --dir*)',
  'AskUserQuestion',
];

RegExp _globRe(String g) {
  final body = g.split('*').map(RegExp.escape).join('.*');
  return RegExp('^$body${g.endsWith('*') ? '' : r'$'}', dotAll: true);
}

final _catRegexes = <String, RegExp>{
  for (final pat in catastrophicToolPatterns)
    if (pat.startsWith('Bash(') && pat.endsWith(')'))
      pat: _globRe(pat.substring(5, pat.length - 1).toLowerCase()),
};

bool _matchCat(String canonPart) =>
    _catRegexes.values.any((re) => re.hasMatch(canonPart));

/// Какие шаблоны катастрофического списка совпали с командой. Матчинг после
/// нормализации (пробелы, кавычки, `^`, `.exe`, регистр, пути Git Bash).
List<String> matchingCatastrophic(String tool, Map<String, dynamic> input) {
  if (tool != 'Bash') return const [];
  final cmd = input['command'];
  if (cmd is! String) return const [];
  final parts = _canonParts(cmd);
  return [
    for (final e in _catRegexes.entries)
      if (parts.any(e.value.hasMatch)) e.key,
  ];
}

enum RiskLevel { normal, dangerous, catastrophic }

/// Результат классификации отказа в правах.
class RiskInfo {
  const RiskInfo(this.level, this.what, this.shown,
      {this.why = '',
      this.onceRule,
      this.alwaysRule,
      this.execCommand,
      this.refusal});

  final RiskLevel level;

  /// Простое описание: «установить программу».
  final String what;

  /// Команда или инструмент полностью (моноширинным текстом, очищено).
  final String shown;

  /// Что может случиться (для опасных и катастрофических).
  final String why;

  /// Правило для повтора «один раз» (--allowedTools). null — правила нет.
  final String? onceRule;

  /// Точное правило для «Всегда» (null — сохранять нельзя).
  final String? alwaysRule;

  /// Команду выполнит сама AI Studio (cmd /c) после подтверждения; вывод
  /// уйдёт директору. Только для Bash: катастрофа или спецсимволы.
  final String? execCommand;

  /// Выполнить нельзя вообще (плитка показывает причину, кнопка «один раз»
  /// не работает).
  final String? refusal;

  bool get direct => execCommand != null;
}

const quotesRefusalText =
    'AI Studio не выполняет команды с кавычками: попроси директора '
    'написать команду без кавычек.';

const catastrophicWhy =
    'Это может стереть диск, сломать Windows или стереть доступы. '
    'Вернуть обратно обычно нельзя.';

final _shellSpecial = RegExp('[&|<>^`\r\n]');

/// В команде есть спецсимволы shell: «Всегда» не сохраняется никогда.
bool hasShellSpecial(String cmd) => _shellSpecial.hasMatch(cmd);

final _domainRe = RegExp(r'^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$');
final _toolNameRe = RegExp(r'^[A-Za-z][A-Za-z0-9_.-]*$');
const _writeTools = {'Write', 'Edit', 'MultiEdit', 'NotebookEdit'};
const _fileTools = {
  'Read', 'Write', 'Edit', 'MultiEdit', 'NotebookEdit', 'Glob', 'Grep', //
};

/// Голые имена, которые правилом быть не могут.
const _noBareRule = {
  'Bash', 'AskUserQuestion', 'WebFetch', 'WebSearch', //
  ..._fileTools,
};

final _pathRuleRe = RegExp(r'^(Read|Edit)\(//([A-Za-z])/([^()]+)\)$');
final _badRulePath = RegExp('[*?\\[\\]{}<>|"\x00-\x1f]');

/// Правило с путём: `Read(//c/ai/a.txt)` / `Edit(//c/ai/a.txt)`.
/// [once]: для «один раз» допустимо читать данные AI Studio (не писать).
bool _isSafePathRule(String rule, {required bool once}) {
  final m = _pathRuleRe.firstMatch(rule);
  if (m == null) return false;
  final rest = m[3]!;
  if (_badRulePath.hasMatch(rest) || rest.trim() != rest) return false;
  final segs = rest.split('/');
  if (segs.any((s) => s.isEmpty || s == '.' || s == '..')) return false;
  final win = '${m[2]!.toLowerCase()}:\\${rest.replaceAll('/', '\\').toLowerCase()}';
  final inData = _inDataDir(win);
  final attach = _inAttachments(win);
  if (inData && (m[1] == 'Edit' || !once || !attach)) return false;
  if (!once && !attach && _secretPathRe.hasMatch(win)) return false;
  return true;
}

bool _inDataDir(String path) =>
    studioDataDir.trim().isNotEmpty && isPathInside(path, studioDataDir);

bool _inAttachments(String path) =>
    studioDataDir.trim().isNotEmpty &&
    isPathInside(path, '$studioDataDir\\attachments');

/// Точное правило «Всегда»: Bash(<вся команда>) обычного риска без
/// спецсимволов, WebFetch(domain:<домен>) или Read/Edit(<путь>).
/// Голые имена инструментов — никогда.
bool isSafeExactRule(String rule) {
  if (rule.startsWith('Bash(') && rule.endsWith(')')) {
    final inner = rule.substring(5, rule.length - 1);
    if (inner.trim() != inner ||
        inner.isEmpty ||
        inner.length > 500 ||
        inner.contains('\t') ||
        _cmdMeta.hasMatch(inner)) {
      return false;
    }
    return classifyRisk('Bash', {'command': inner}, pathCheck: false)
            .alwaysRule ==
        rule;
  }
  if (rule.startsWith('WebFetch(domain:') && rule.endsWith(')')) {
    return _domainRe.hasMatch(rule.substring(16, rule.length - 1));
  }
  if (rule.startsWith('Read(') || rule.startsWith('Edit(')) {
    return _isSafePathRule(rule, once: false);
  }
  return false;
}

/// Правило для повтора «один раз»: мягче, чем для сохранения, но тоже
/// без `*`, без голых имён файловых инструментов и без катастрофы.
bool isSafeOnceRule(String rule) {
  if (rule.length > 3100 || rule.contains('\x00') || rule.contains('*')) {
    return false;
  }
  if (isSafeAnyRule(rule) || isSafeInstallRule(rule)) return true;
  if (rule == 'WebSearch') return true;
  if (rule.startsWith('Bash(') && rule.endsWith(')') && rule.length > 6) {
    final inner = rule.substring(5, rule.length - 1);
    if (inner.trim() != inner ||
        inner.contains('\t') ||
        _cmdMeta.hasMatch(inner)) {
      return false;
    }
    return classifyRisk('Bash', {'command': inner}, pathCheck: false).level !=
        RiskLevel.catastrophic;
  }
  if (rule.startsWith('WebFetch(domain:') && rule.endsWith(')')) {
    return _domainRe.hasMatch(rule.substring(16, rule.length - 1));
  }
  if (rule.startsWith('Read(') || rule.startsWith('Edit(')) {
    return _isSafePathRule(rule, once: true);
  }
  return _toolNameRe.hasMatch(rule) && !_noBareRule.contains(rule);
}

/// Превращает путь в настоящий: без 8.3-имён, ссылок и junction.
typedef PathResolver = String Function(String path);

String _realPath(String p) {
  try {
    var cur = p;
    final tail = <String>[];
    for (var n = 0; n < 40; n++) {
      if (FileSystemEntity.typeSync(cur) != FileSystemEntityType.notFound) {
        final real = File(cur).resolveSymbolicLinksSync();
        return tail.isEmpty ? real : '$real\\${tail.reversed.join('\\')}';
      }
      final i = cur.lastIndexOf('\\') > cur.lastIndexOf('/')
          ? cur.lastIndexOf('\\')
          : cur.lastIndexOf('/');
      if (i < 3) return p; // дошли до корня диска
      tail.add(cur.substring(i + 1));
      cur = cur.substring(0, i);
    }
  } catch (_) {}
  return p;
}

/// Резолвер путей. Тесты подменяют его своим.
PathResolver pathResolver = _realPath;

/// Путь [path] внутри папки [dir]: и как написано, и по настоящим путям
/// (через [resolve], по умолчанию [pathResolver]). Регистр не важен.
bool isPathInside(String path, String dir, {PathResolver? resolve}) {
  bool inside(String a, String b) {
    final n = _normPath(a);
    final d = _normPath(b);
    return d.isNotEmpty && (n == d || n.startsWith('$d\\'));
  }

  if (inside(path, dir)) return true;
  final r = resolve ?? pathResolver;
  String safe(String x) {
    try {
      return r(x);
    } catch (_) {
      return x;
    }
  }

  return inside(safe(path), safe(dir));
}

String _normPath(String p) {
  var n = p.trim().toLowerCase().replaceAll('/', '\\');
  while (n.length > 1 && n.endsWith('\\')) {
    n = n.substring(0, n.length - 1);
  }
  return n;
}

bool _insideAny(String path, List<String> dirs) =>
    dirs.any((d) => d.trim().isNotEmpty && isPathInside(path, d));

final _drivePathRe = RegExp('(?<![A-Za-z])[a-zA-Z]:[\\\\/][^\\s"\']*');
final _cmdFlagRe = RegExp(r'^/[a-z0-9?:=,.-]{1,12}$');
final _envVarRe = RegExp(r'%[^%\s]+%');
final _envRefRe = RegExp(
    r'\$\{?(home|env:|userprofile|appdata|localappdata|temp|systemroot|windir)');

final _rmDirTargets = [
  RegExp('(^|\\s)["\']?[a-z]:[\\\\/]*\\*?["\']?(\\s|\$)'),
  RegExp(r'[a-z]:[\\/]+(windows|program files|programdata)'),
  RegExp('(^|\\s)["\']?(/\\*?|~[\\\\/]?\\*?)["\']?(\\s|\$)'),
  RegExp(r'%(systemroot|windir|systemdrive)%|\$env:(systemroot|windir|systemdrive)'),
];

final _secretPathRe = RegExp(r'\.ssh|\.env\b|id_rsa|id_ed25519|credentials'
    r'|\.git-credentials|\\appdata\\|\.aws|\.npmrc|\.netrc|\.gnupg|\.kube\b'
    r'|\\gh\\hosts\.yml');

/// Удаление, форматирование и правка системы внутри обёрток.
final _wrapDangerRe = RegExp(
    r'(^|[\s;&|(=\\/])(rm|del|erase|rmdir|rd|remove-item|ri|format|format-volume|clear-disk|remove-partition|initialize-disk|set-partition|diskpart|shutdown|reg|bcdedit|vssadmin|cipher)(\.exe)?(?=$|[\s;&|)/])'
    r'|(^|[\s;&|(\\/])reg(\.exe)?\s+(delete|add)\b'
    r'|robocopy\b[^;&|]*\s/(mir|purge)\b'
    r'|\s-(enc\w*|ec)(\s|$)'
    r'|rmtree|rmdirsync|rmsync|unlinksync|shutil\.|os\.remove|os\.system');

const _deleteWords = {'rm', 'del', 'erase', 'rmdir', 'rd', 'remove-item', 'ri'};
const _diskWords = {
  'format-volume', 'clear-disk', 'remove-partition', 'initialize-disk', //
  'set-partition',
};

/// Команды, которые пишут или удаляют файлы.
const _writeWords = {
  'copy', 'move', 'del', 'erase', 'rd', 'rmdir', 'rm', 'cp', 'mv', 'xcopy', //
  'robocopy', 'ren', 'rename', 'remove-item', 'ri', 'set-content', 'tee',
  'add-content', 'out-file', 'new-item',
};

/// Путь, который нельзя проверить: `..`, `%`, `$`, 8.3-имя (`~1`).
final _suspectPathRe = RegExp(r'(^|[\s\\/>])\.\.($|[\s\\/])|%|\$|~\d');
const _networkWords = {
  'curl', 'wget', 'iwr', 'invoke-webrequest', 'irm', 'invoke-restmethod', //
  'bitsadmin', 'certutil',
};
const _serviceWords = {
  'set-service', 'stop-service', 'start-service', 'restart-service', //
  'new-service', 'remove-service',
};
const _netDanger = {
  'start', 'stop', 'pause', 'continue', 'user', 'localgroup', 'use', 'share', //
};

/// Флаг рекурсии: `-r`, `-rf`, `--recursive`, `-Recurse`, `/s`, `/q/s`,
/// `/f/s/q` (слитные флаги cmd разбираются по частям).
bool _isRecursiveFlag(String t) {
  if (t == '--recursive' ||
      t == '-r' ||
      t.startsWith('-rec') ||
      (RegExp(r'^-[a-z]{1,4}$').hasMatch(t) && t.contains('r'))) {
    return true;
  }
  if (t.startsWith('/')) {
    return t.substring(1).split('/').any((x) => x == 's' || x.startsWith('s:'));
  }
  return false;
}

/// Аргументы-пути (без флагов).
List<String> _pathTokens(Iterable<String> toks) {
  final out = <String>[];
  for (final t in toks) {
    if (t.isEmpty) continue;
    if (t.startsWith('-')) {
      final eq = t.indexOf('=');
      if (eq > 0 && eq < t.length - 1) out.add(t.substring(eq + 1));
      continue;
    }
    if (_cmdFlagRe.hasMatch(t) || _flagChainRe.hasMatch(t)) continue;
    out.add(t);
  }
  return out;
}

/// 0 — путь обычный, 1 — `..`, UNC, `~`, переменная; 2 — вне папок студии.
int _pathKind(String t, List<String> dirs, bool pathCheck,
    {bool strict = false}) {
  final x = t.trim();
  if (x.isEmpty) return 0;
  // 8.3-имена (`DAMIR~1`) и `$`/`%` прячут настоящий путь. Для Bash смотрим
  // только то, что похоже на путь (`HEAD~1`, `%h` — не путь).
  final pathLike = strict ||
      x.contains('\\') ||
      x.contains('/') ||
      RegExp(r'^[a-z]:', caseSensitive: false).hasMatch(x);
  if (x.startsWith(r'\\') ||
      x.startsWith('//') ||
      x.startsWith('~') ||
      _envRefRe.hasMatch(x) ||
      _envVarRe.hasMatch(x) ||
      (pathLike &&
          (x.contains(r'$') || x.contains('%') || RegExp(r'~\d').hasMatch(x))) ||
      x.split(RegExp(r'[\\/]')).contains('..')) {
    return 1;
  }
  if (!pathCheck) return 0;
  final abs = RegExp(r'^[a-z]:([\\/]|$)', caseSensitive: false).hasMatch(x) ||
      x.startsWith('/') ||
      x.startsWith('\\');
  if (!abs) return 0;
  return _insideAny(x, dirs) ? 0 : 2;
}

/// Цель удаления вне папок студии (пустые папки студии — всегда «вне»).
bool _deleteTargetOutside(String t, List<String> dirs) {
  if (dirs.isEmpty) return true;
  return _pathKind(t, dirs, true) != 0;
}

bool _isWrapperPart(List<String> toks) {
  final w = toks.first;
  if (_wrapperWords.contains(w)) return true;
  final sub = toks.length > 1 ? toks[1] : '';
  if ((w == 'python' || w == 'python3' || w == 'py') &&
      toks.skip(1).any((t) => t == '-c')) {
    return true;
  }
  if (w == 'node' && toks.skip(1).any((t) => t == '-e' || t == '--eval' || t == '-p')) {
    return true;
  }
  if (w == 'npm' && sub == 'exec') return true;
  if (toks.contains('-delete')) return true;
  if (w == 'find' && toks.contains('-exec')) return true;
  return false;
}

bool _pipBad(List<String> toks) {
  final w = toks.first;
  var i = -1;
  if (w == 'pip' || w == 'pip3') {
    i = 1;
  } else if ((w == 'python' || w == 'python3' || w == 'py') &&
      toks.length > 3 &&
      toks[1] == '-m' &&
      toks[2] == 'pip') {
    i = 3;
  }
  if (i < 0 || toks.length <= i || toks[i] != 'install') return false;
  return toks.skip(i + 1).any((t) =>
      t == '-i' ||
      t == '-f' ||
      t.startsWith('--index-url') ||
      t.startsWith('--extra-index-url') ||
      t.startsWith('--find-links') ||
      t.startsWith('git+') ||
      t.contains('http') ||
      t.contains('://'));
}

/// «Всегда» таким командам нельзя: интерпретаторы, менеджеры пакетов,
/// `flutter run`, `dart run`, `git config`, `gh alias`.
bool _noAlways(List<String> canonParts) {
  for (final part in canonParts) {
    final t = part.split(' ');
    final w = t.first;
    final sub = t.length > 1 ? t[1] : '';
    if (_noAlwaysWords.contains(w)) return true;
    if ((w == 'flutter' || w == 'dart') &&
        (sub == 'run' || t.skip(1).contains('run'))) {
      return true;
    }
    if (w == 'git' && sub == 'config') return true;
    if (w == 'gh' && sub == 'alias') return true;
  }
  return false;
}

const _gitSubs = {
  'status', 'diff', 'log', 'show', 'add', 'commit', 'fetch', 'pull', 'merge', //
  'switch', 'checkout', 'branch', 'worktree',
};

/// Флаги git, которые пишут файлы, запускают чужие программы или меняют
/// настройки.
const _gitBadFlags = [
  '--output', '--no-index', '--upload-pack', '--receive-pack', '--exec', //
  '--config', '--ext-diff', '--textconv', '--git-dir', '--work-tree',
  '--open-files-in-pager',
];

const _gitBranchBadLong = [
  '--delete', '--move', '--copy', '--force', '--set-upstream', //
  '--unset-upstream', '--edit-description',
];

final _gitBranchBad = RegExp(r'^-[a-zA-Z]*[dDmMcCf][a-zA-Z]*$');
final _gitCommitFlag = RegExp(r'^-[mqa]+$');
final _gitNumFlag = RegExp(r'^-\d+$');

/// Флаги git, которые не поднимают уровень выше «обычного». Любой другой
/// флаг — минимум «опасно».
const _gitFlagsOk = {
  '--oneline', '--stat', '-m', '-qm', '-q', '-a', '-u', '--ff-only', //
  '--no-edit', '--show-current', '-n', '--',
};

bool _gitSafe(List<String> t) {
  if (t.length < 2 || !_gitSubs.contains(t[1])) return false;
  final sub = t[1];
  final args = t.skip(2).toList();
  for (var i = 0; i < args.length; i++) {
    final a = args[i];
    if (a == '-c' || _gitBadFlags.any(a.startsWith)) return false;
    if (a.startsWith('-')) {
      final ok = _gitFlagsOk.contains(a) ||
          _gitNumFlag.hasMatch(a) ||
          (sub == 'commit' && _gitCommitFlag.hasMatch(a));
      if (!ok) return false;
      // после -m идёт текст сообщения: он не флаг
      if (sub == 'commit' && a.endsWith('m') && i + 1 < args.length) i++;
      continue;
    }
    if ((sub == 'fetch' || sub == 'pull' || sub == 'merge') &&
        (a.contains('::') ||
            a.contains('://') ||
            (a.contains('@') && a.contains(':')))) {
      return false;
    }
  }
  switch (sub) {
    case 'commit':
      // только -m / -q / -a; после -m идёт текст сообщения
      for (var i = 0; i < args.length; i++) {
        final a = args[i];
        if (!a.startsWith('-')) continue;
        if (!_gitCommitFlag.hasMatch(a)) return false;
        if (a.endsWith('m') && i + 1 < args.length) i++;
      }
      return true;
    case 'add':
      return !args.any((a) => a == '-f' || a == '--force');
    case 'branch':
      return !args.any((a) =>
          _gitBranchBadLong.any(a.startsWith) ||
          (!a.startsWith('--') && _gitBranchBad.hasMatch(a)));
    case 'checkout':
    case 'switch':
      return !args.any((a) =>
          a == '-f' ||
          a == '--force' ||
          a == '-b' || // команда уже в нижнем регистре: и -B
          a == '-c' || // и -C
          a == '--force-create' ||
          a == '--orphan' ||
          a.startsWith('--discard') ||
          a == '--' ||
          a == '.' ||
          a == '--theirs' ||
          a == '--ours' ||
          a == '-p' ||
          a == '--patch');
    case 'worktree':
      return args.isNotEmpty && (args.first == 'list' || args.first == 'add');
  }
  return true;
}

const _studioScripts = {
  'scripts/ci_status.py', 'scripts/status.py', 'scripts/lessons.py', //
};

const _findBad = {
  '-delete', '-exec', '-execdir', '-ok', '-okdir', '-fprint', '-fprint0', //
  '-fprintf', '-fls',
};

/// Известная безопасная команда (п. 6): всё остальное — «опасно».
bool _isKnownSafe(List<String> t) {
  final w = t.first;
  final sub = t.length > 1 ? t[1] : '';
  switch (w) {
    case 'ls':
    case 'dir':
    case 'cat':
    case 'type':
    case 'echo':
    case 'where':
    case 'findstr':
    case 'head':
    case 'tail':
    case 'wc':
    case 'pwd':
    case 'cd':
    case 'tree':
      return true;
    case 'find':
      return !t.skip(1).any(_findBad.contains);
    case 'git':
      return _gitSafe(t);
    case 'gh':
      return t.length >= 3 &&
          (sub == 'run' || sub == 'pr') &&
          (t[2] == 'list' || t[2] == 'view');
    case 'flutter':
      return sub == 'analyze' ||
          sub == 'test' ||
          (sub == 'pub' && t.length == 3 && t[2] == 'get');
    case 'dart':
      return sub == 'analyze' || sub == 'format' || sub == 'test';
    case 'npm':
      return (t.length == 2 && sub == 'test') ||
          (t.length == 3 && sub == 'run' && t[2] == 'build');
    case 'python':
    case 'python3':
    case 'py':
      return t.length == 2 && _studioScripts.contains(sub.replaceAll('\\', '/'));
  }
  return false;
}

/// Длинный флаг `--name[=v]` совпадает с одним из [names] или с его началом
/// (git принимает сокращения: `--forc`, `--del`).
bool _longOptIn(String a, List<String> names) {
  if (!a.startsWith('--')) return false;
  final eq = a.indexOf('=');
  final n = a.substring(2, eq < 0 ? a.length : eq);
  return n.isNotEmpty && names.any((x) => x.startsWith(n) || n.startsWith(x));
}

final _shortWithF = RegExp(r'^-[a-z]*f[a-z]*$');
final _shortWithFD = RegExp(r'^-[a-z]*[fd][a-z]*$');
final _shortWithDFM = RegExp(r'^-[a-z]*[dfm][a-z]*$');
final _shortWithD = RegExp(r'^-[a-z]*d[a-z]*$');

/// Структурные правила для git и gh (команда уже в нижнем регистре, `-M` и
/// `-m` не различить: оба считаются опасными). Возвращает описание или null.
String? _gitGhCatastrophe(List<String> t) {
  if (t.length < 2) return null;
  final sub = t[1];
  final args = t.skip(2).toList();
  if (t[0] == 'git') {
    if (sub.startsWith('-')) return 'запустить git с глобальными флагами';
    switch (sub) {
      case 'push':
        final bad = args.any((a) =>
            _shortWithFD.hasMatch(a) ||
            _longOptIn(a, const ['force', 'mirror', 'delete', 'prune']) ||
            (!a.startsWith('-') && (a.startsWith('+') || a.contains(':'))));
        return bad
            ? 'принудительно отправить или удалить ветку на GitHub'
            : null;
      case 'reset':
        return args.any((a) => _longOptIn(a, const ['hard', 'merge', 'keep']))
            ? 'сбросить рабочую папку и стереть изменения'
            : null;
      case 'clean':
        return 'стереть неотслеживаемые файлы';
      case 'checkout':
      case 'switch':
        return args.any((a) =>
                _shortWithF.hasMatch(a) ||
                _longOptIn(a, const ['force', 'discard-changes']))
            ? 'переключить ветку, стерев изменения'
            : null;
      case 'branch':
        return args.any((a) =>
                _shortWithDFM.hasMatch(a) ||
                _longOptIn(a, const ['delete', 'force', 'move']))
            ? 'удалить, переименовать или перезаписать ветку'
            : null;
      case 'stash':
        return args.isNotEmpty && (args.first == 'drop' || args.first == 'clear')
            ? 'стереть отложенные изменения'
            : null;
      case 'reflog':
        return args.any((a) => a == 'expire' || a == 'delete')
            ? 'стереть журнал git'
            : null;
      case 'gc':
        return args.any((a) => _longOptIn(a, const ['prune']))
            ? 'безвозвратно очистить объекты git'
            : null;
      case 'update-ref':
        return args.any((a) =>
                _shortWithD.hasMatch(a) || _longOptIn(a, const ['delete']))
            ? 'удалить ссылку git'
            : null;
      case 'filter-branch':
      case 'filter-repo':
        return 'переписать всю историю git';
    }
    return null;
  }
  if (t[0] == 'gh') {
    final sub2 = args.isNotEmpty ? args.first : '';
    switch (sub) {
      case 'repo':
        return const {'delete', 'archive', 'rename', 'edit'}.contains(sub2)
            ? 'изменить или удалить репозиторий на GitHub'
            : null;
      case 'release':
        return sub2 == 'delete' ? 'удалить релиз на GitHub' : null;
      case 'secret':
      case 'auth':
      case 'ssh-key':
      case 'gpg-key':
        return 'изменить вход, ключи или секреты GitHub';
      case 'api':
        final rest = t.skip(2).toList();
        for (var i = 0; i < rest.length; i++) {
          final a = rest[i];
          String next() => i + 1 < rest.length ? rest[i + 1] : '';
          if (a.startsWith('--')) {
            final eq = a.indexOf('=');
            final name = eq < 0 ? a : a.substring(0, eq);
            if (name == '--field' ||
                name == '--raw-field' ||
                name == '--input') {
              return 'отправить данные в GitHub API';
            }
            if (name.startsWith('--method')) {
              final v = eq >= 0 ? a.substring(eq + 1) : next();
              if (v != 'get') return 'изменить данные через GitHub API';
            }
          } else if (a.startsWith('-') && a.length > 1) {
            if (a.contains('f')) return 'отправить данные в GitHub API';
            final x = a.indexOf('x');
            if (x >= 0) {
              var v = a.substring(x + 1);
              if (v.startsWith('=')) v = v.substring(1);
              if (v.isEmpty) v = next();
              if (v != 'get') return 'изменить данные через GitHub API';
            }
          }
        }
        return null;
    }
  }
  return null;
}

RiskInfo _bashPart(String part, List<String> dirs, bool pathCheck) {
  final toks = part.split(' ');
  final w = toks.first;
  final sub = toks.length > 1 ? toks[1] : '';
  RiskInfo cat(String what) =>
      RiskInfo(RiskLevel.catastrophic, what, part, why: catastrophicWhy);
  RiskInfo dan(String what, String why) =>
      RiskInfo(RiskLevel.dangerous, what, part, why: why);
  const svcWhy =
      'Остановка или запуск службы может отключить сеть, защиту или саму систему.';
  const innerWhy =
      'Внутри может быть любая команда, и её не проверить заранее.';
  final redirected = part.contains('>') || part.contains('<');
  final known = !redirected && _isKnownSafe(toks);

  final gg = _gitGhCatastrophe(toks);
  if (gg != null) return cat(gg);
  if (w == 'format') return cat('форматировать диск');
  if (w == 'diskpart' || _diskWords.contains(w)) {
    return cat('управлять дисками и разделами');
  }
  if ((redirected || _writeWords.contains(w)) &&
      _suspectPathRe.hasMatch(toks.skip(1).join(' '))) {
    return cat('записать или удалить файлы по непроверяемому пути');
  }
  if (w == 'robocopy' &&
      toks.skip(1).any((t) => t.startsWith('/mir') || t == '/purge')) {
    final tg = _pathTokens(toks.skip(1));
    if (tg.isEmpty || tg.any((t) => _deleteTargetOutside(t, dirs))) {
      return cat('зеркалировать папку вне папок студии (лишнее удаляется)');
    }
    return dan('зеркалировать папку',
        'Всё лишнее в целевой папке будет удалено.');
  }
  if (w == 'bcdedit') return cat('изменить загрузку Windows');
  if (w == 'vssadmin') return cat('удалить точки восстановления Windows');
  if (w == 'cipher' && toks.any((t) => t.startsWith('/w'))) {
    return cat('стереть свободное место на диске');
  }
  if (w == 'reg' && sub == 'delete') return cat('удалить записи реестра');
  if (_deleteWords.contains(w)) {
    if (_rmDirTargets.any((r) => r.hasMatch(part))) {
      return cat('удалить весь диск или системные папки');
    }
    final targets = _pathTokens(toks.skip(1));
    if (targets.any((t) =>
        (t.contains('*') || t.contains('?')) && _deleteTargetOutside(t, dirs))) {
      return cat('удалить файлы по маске вне папок студии');
    }
    if (toks.skip(1).any(_isRecursiveFlag) &&
        (targets.isEmpty ||
            targets.any((t) => _deleteTargetOutside(t, dirs)))) {
      return cat('рекурсивно удалить файлы вне папок студии');
    }
    return dan('удалить файлы или папки',
        'Удалённое может не вернуться: корзину команда обходит.');
  }
  if (w == 'gh' && sub == 'repo' && toks.length > 2 && toks[2] == 'delete') {
    return cat('удалить репозиторий на GitHub');
  }
  if (w == 'git' &&
      sub == 'push' &&
      toks.skip(2).any((t) =>
          t.startsWith('+') || t.startsWith(':') || t.contains(':+'))) {
    return cat('принудительно отправить или удалить ветку на GitHub');
  }
  if (w == 'reg') {
    return dan('изменить реестр Windows',
        'Неверная запись в реестре может сломать Windows или программы.');
  }
  if (w == 'sc' && sub != 'query' && sub != 'queryex' && sub != 'qc') {
    return dan('изменить службу Windows', svcWhy);
  }
  if (w == 'net' && _netDanger.contains(sub)) {
    return dan('изменить службы, пользователей или сетевые папки', svcWhy);
  }
  if (_serviceWords.contains(w)) {
    return dan('изменить службу Windows', svcWhy);
  }
  if (w == 'powershell' || w == 'pwsh') {
    return dan(
        'запустить PowerShell',
        'PowerShell может сделать на компьютере почти что угодно, '
            'и по тексту команды трудно понять, что именно.');
  }
  if (w == 'cmd') return dan('запустить командную строку', innerWhy);
  if (_isWrapperPart(toks)) {
    return dan('запустить вложенную команду или код', innerWhy);
  }
  if (_networkWords.contains(w)) {
    return dan('скачать из интернета или отправить данные',
        'Скачанное может оказаться вредным, а отправленные данные могут утечь.');
  }
  if (w == 'npx') {
    return dan('скачать и запустить пакет npm',
        'Пакет выполнит любой код на компьютере.');
  }
  if (w == 'npm' &&
      (sub == 'install' || sub == 'i' || sub == 'ci' || sub == 'add') &&
      toks.skip(2).every((t) => t.startsWith('-'))) {
    return dan('поставить зависимости проекта (npm)',
        'При установке запускаются скрипты из пакетов.');
  }
  if (_pipBad(toks)) {
    return dan('поставить пакет Python не из обычного источника',
        'Пакет с чужого адреса может выполнить любой код.');
  }
  if (w == 'takeown' || w == 'icacls' || w == 'cacls') {
    return dan('изменить права доступа к файлам',
        'Можно закрыть себе доступ к файлам или открыть их всем.');
  }
  if (w == 'schtasks') {
    return dan('изменить задания по расписанию',
        'Задание может запускаться само, без твоего ведома.');
  }
  if (w == 'taskkill' || w == 'stop-process' || w == 'kill') {
    return dan(
        'принудительно закрыть программу',
        'Несохранённые данные пропадут, а остановка системного процесса '
            'может зависнуть Windows.');
  }
  if (w == 'shutdown' || w == 'restart-computer' || w == 'stop-computer') {
    return dan('выключить или перезагрузить компьютер',
        'Всё несохранённое на компьютере пропадёт.');
  }
  if (w == 'gh' && (sub == 'auth' || sub == 'secret')) {
    return dan('изменить вход или секреты GitHub',
        'Это касается доступа к аккаунту и ключей.');
  }
  // Удалитель, format, shutdown или reg в любой позиции (`if exist x del y`,
  // `x del /s y`): минимум «опасно», с рекурсией или путём вне студии —
  // «катастрофа».
  if (!known && _wrapDangerRe.hasMatch(part)) {
    final rest = toks.skip(1);
    if (rest.any(_isRecursiveFlag) ||
        _pathTokens(rest).any((t) => _deleteTargetOutside(t, dirs))) {
      return cat('удалить или сломать файлы вне папок студии');
    }
    return dan('удалить, форматировать или выключить',
        'Внутри есть команда удаления, форматирования или выключения.');
  }
  if (part.contains(r'$(') || part.contains('`')) {
    return dan('выполнить команду со вложенной командой', innerWhy);
  }
  final cands = [
    ..._pathTokens(toks.skip(1)),
    ..._drivePathRe.allMatches(part).map((m) => m.group(0)!),
  ];
  for (final t in cands) {
    final k = _pathKind(t, dirs, pathCheck);
    if (k == 1) {
      return dan('обратиться к пути с «..», «~», сетевой папкой или переменной',
          'Такой путь может вести за пределы проекта или в чужие папки.');
    }
    if (k == 2) {
      return dan('работать вне папок студии',
          'Директор тронет файлы, которые не относятся к проектам студии.');
    }
  }
  if (redirected) {
    return dan('записать вывод в файл или читать ввод из файла',
        'Команда может перезаписать любой файл, до которого дотянется.');
  }
  if (!known) {
    return dan('выполнить незнакомую команду',
        'AI Studio не знает эту команду и не может проверить заранее, '
            'что она сделает.');
  }
  return RiskInfo(RiskLevel.normal, _describeNormal(w, sub), part);
}

RiskInfo _worse(RiskInfo a, RiskInfo? b) =>
    b != null && b.level.index > a.level.index ? b : a;

// --- «Чистая» команда: маскировка не может дать «опасно» с галочкой ---------

/// Разделители частей, которые cmd и Git Bash понимают одинаково.
/// `;` сюда не входит: в cmd это пробел, а не конец команды.
final _cleanSplitRe = RegExp(r'&&|\|\||[&|\r\n]');

final _cleanTokRe = RegExp(r'^[A-Za-z0-9._:/\\@+_\u0400-\u04FF-]+$');
final _cleanFlagRe =
    RegExp(r'^--[A-Za-z0-9-]+=[A-Za-z0-9._:/\\@+_\u0400-\u04FF-]+$');
final _driveExeRe =
    RegExp(r'^[a-z]:\\\S*\.(exe|cmd|bat)$', caseSensitive: false);

/// Первые слова, у которых допустимы значения флагов `--x=y`.
const _flagValueWords = {'git', 'flutter', 'npm'};

/// Команда записана просто: каждый токен из безопасных символов, обычные
/// пробелы, первое слово без `\` (кроме пути к .exe/.cmd/.bat с диском),
/// нет невидимых символов, `%`, `$`, `,`, `;`, `=` и подобного.
bool _isClean(String raw) {
  if (_invisibleRe.hasMatch(raw) || raw.contains('\t')) return false;
  for (final part in raw.split(_cleanSplitRe)) {
    final toks = part.split(' ').where((x) => x.isNotEmpty).toList();
    if (toks.isEmpty) continue;
    final head = toks.first;
    if (head.contains('\\') && !_driveExeRe.hasMatch(head)) return false;
    final flagOk = _flagValueWords.contains(head.toLowerCase());
    for (final t in toks) {
      if (_cleanTokRe.hasMatch(t)) continue;
      if (flagOk && _cleanFlagRe.hasMatch(t)) continue;
      return false;
    }
  }
  return true;
}

final _assignLeadRe = RegExp(r'^(\s*(?:[A-Za-z_][A-Za-z0-9_]*=\S*\s+)*)');
final _headTokRe = RegExp(r'^(\s*)(\S+)');

/// `,` `;` `=` cmd читает как пробелы (ведущие `X=1` не трогаем).
String _spaceSeps(String p) {
  final m = _assignLeadRe.firstMatch(p)!;
  return m[1]! + p.substring(m.end).replaceAll(RegExp('[,;=]'), ' ');
}

/// Из первого слова удалены `\`: `r\m` → `rm`.
String _noHeadBackslash(String p) {
  final m = _headTokRe.firstMatch(p);
  if (m == null || _driveExeRe.hasMatch(m[2]!)) return p;
  return m[1]! + m[2]!.replaceAll('\\', '') + p.substring(m.end);
}

/// Как cmd мог бы прочитать нечистую команду на самом деле.
List<String> _maskVariants(String cmd) {
  final sp = cmd.splitMapJoin(_cleanSplitRe, onNonMatch: _spaceSeps);
  final out = <String>{
    sp,
    cmd.splitMapJoin(_cleanSplitRe, onNonMatch: _noHeadBackslash),
    sp.splitMapJoin(_cleanSplitRe, onNonMatch: _noHeadBackslash),
  }..remove(cmd);
  return out.toList();
}

const maskedWhy =
    'Команда записана необычно (скрытые символы, подстановки, лишние '
    'разделители), и по тексту не понять, что она сделает. '
    'Это может стереть диск или сломать Windows.';

RiskInfo _classifyBash(String raw, List<String> dirs, bool pathCheck,
    {bool variant = false}) {
  final cmd = raw.trim();
  final codes = hiddenCodes(raw); // до trim: он съедает NBSP по краям
  final hidden = codes.isNotEmpty;
  final shown = hidden
      ? '${sanitizeForDisplay(cmd)}\n⚠ скрытые символы в команде: $codes'
      : sanitizeForDisplay(cmd);
  final nFull = _winPaths(normalizeCommand(cmd));
  final nBack = nFull.replaceAll('/', '\\');
  final parts = _canonParts(cmd);
  final list = parts.isEmpty ? [_canonPart(nFull)] : parts;

  RiskInfo? best;
  var wrapper = false;
  var encoded = false;
  for (final part in list) {
    if (part.isEmpty) continue;
    final r = _bashPart(part, dirs, pathCheck);
    if (best == null || r.level.index > best.level.index) best = r;
    final toks = part.split(' ');
    if (_isWrapperPart(toks)) wrapper = true;
    if ((toks.first == 'powershell' || toks.first == 'pwsh') &&
        toks.skip(1).any((t) => t == '-e' || t == '-ec' || t.startsWith('-enc'))) {
      encoded = true;
    }
  }
  var worst = best ?? RiskInfo(RiskLevel.normal, 'выполнить команду', shown);
  if (hidden) {
    worst = _worse(
        worst,
        RiskInfo(RiskLevel.dangerous, 'выполнить команду со скрытыми символами',
            shown,
            why: 'Невидимые символы ($codes) могут прятать настоящий смысл '
                'команды: то, что видно, может быть не тем, что выполнится.'));
  }

  RiskInfo cat(String what, [String why = catastrophicWhy]) =>
      RiskInfo(RiskLevel.catastrophic, what, shown, why: why);
  RiskInfo dan(String what, String why) =>
      RiskInfo(RiskLevel.dangerous, what, shown, why: why);

  final dd = _normPath(studioDataDir);
  var scrub = nBack;
  var dataTouched = false;
  if (dd.isNotEmpty) {
    scrub = scrub.replaceAll('$dd\\attachments', '');
    dataTouched = scrub.contains(dd);
    if (!dataTouched) {
      // 8.3-имена, ссылки и junction: сравниваем настоящие пути
      for (final m in _drivePathRe.allMatches(nFull)) {
        final pth = m.group(0)!;
        if (_inDataDir(pth) && !_inAttachments(pth)) {
          dataTouched = true;
          break;
        }
      }
    }
  }
  if (RegExp(r'appdata\S*pult-studii').hasMatch(scrub)) dataTouched = true;
  if (dataTouched) {
    worst = _worse(
        worst,
        cat('трогать данные AI Studio',
            'Там настройки, права и история программы. Директору туда нельзя.'));
  }
  if (matchingCatastrophic('Bash', {'command': cmd}).isNotEmpty) {
    worst = _worse(
        worst,
        worst.level == RiskLevel.catastrophic
            ? null
            : cat('выполнить очень опасную команду'));
  }
  if (wrapper && (encoded || _wrapDangerRe.hasMatch(nFull))) {
    worst = _worse(
        worst, cat('запустить вложенную команду, которая удаляет или ломает'));
  }
  if (_secretPathRe.hasMatch(scrub)) {
    worst = _worse(
        worst,
        dan('открыть личный или секретный файл',
            'В таких файлах могут лежать пароли и ключи.'));
  }
  if (_envVarRe.hasMatch(nFull) || _envRefRe.hasMatch(nFull)) {
    worst = _worse(
        worst,
        dan('использовать переменные окружения в команде',
            'Что именно подставится, заранее не видно.'));
  }

  // Нечистая команда не может быть «опасно» с галочкой: либо обычная из
  // белого списка, либо катастрофа (ввод «ДА»).
  if (!variant && !_isClean(raw)) {
    for (final v in _maskVariants(cmd)) {
      final r = _classifyBash(v, dirs, pathCheck, variant: true);
      if (r.level.index > worst.level.index) {
        worst = RiskInfo(r.level, r.what, shown, why: r.why);
      }
    }
    if (worst.level == RiskLevel.dangerous) {
      worst = cat('выполнить необычно записанную команду', maskedWhy);
    }
  }

  final level = worst.level;
  final multiline = cmd.contains('\n') || cmd.contains('\r');
  final direct = level == RiskLevel.catastrophic ||
      hidden ||
      cmd.contains('\t') ||
      _cmdMeta.hasMatch(cmd);
  var exec = direct && !multiline && cmd.isNotEmpty
      ? cmd.replaceAll(_invisibleRe, '').replaceAll('\t', ' ')
      : null;
  // Кавычки ломаются при передаче в cmd.exe (экранирование Dart): не выполняем.
  String? refusal;
  if (exec != null && exec.contains('"')) {
    exec = null;
    refusal = quotesRefusalText;
  }
  return RiskInfo(level, worst.what, shown,
      why: worst.why,
      refusal: refusal,
      onceRule: !direct && cmd.length <= 3000 ? 'Bash($cmd)' : null,
      alwaysRule: level == RiskLevel.normal &&
              !direct &&
              cmd.length <= 500 &&
              !_noAlways(list)
          ? 'Bash($cmd)'
          : null,
      execCommand: exec);
}

String _describeNormal(String w, String sub) {
  switch (w) {
    case 'git':
      return 'работа с git';
    case 'gh':
      return 'работа с GitHub';
    case 'flutter':
    case 'dart':
      return 'команда $w';
    case 'npm':
    case 'npx':
    case 'node':
    case 'python':
    case 'python3':
    case 'py':
      return 'запустить $w';
    case 'winget':
      return sub == 'install' || sub == 'upgrade'
          ? 'установить программу'
          : 'работа с winget';
    case 'ls':
    case 'dir':
      return 'посмотреть список файлов';
    case 'cat':
    case 'type':
      return 'прочитать файл';
    case 'findstr':
    case 'where':
    case 'grep':
    case 'find':
      return 'найти что-то в файлах';
    case 'mkdir':
    case 'md':
      return 'создать папку';
    case 'copy':
    case 'cp':
    case 'xcopy':
    case 'robocopy':
      return 'скопировать файлы';
    case 'move':
    case 'mv':
    case 'ren':
    case 'rename':
      return 'переместить или переименовать файлы';
    case 'sc':
    case 'get-service':
    case 'get-process':
    case 'tasklist':
      return 'посмотреть службы или процессы Windows';
  }
  return 'выполнить команду';
}

String? _domainOf(String? url) {
  if (url == null) return null;
  final host = Uri.tryParse(url.trim())?.host.toLowerCase() ?? '';
  return _domainRe.hasMatch(host) ? host : null;
}

/// Полный путь Windows без `.`/`..`; относительный — от первой папки студии.
/// null — путь не годится (UNC, корень без диска, выход выше корня).
String? _absWin(String path, List<String> dirs) {
  var x = path.trim().replaceAll('/', '\\');
  if (x.isEmpty) return null;
  if (!RegExp(r'^[A-Za-z]:\\').hasMatch(x)) {
    if (x.startsWith('\\') || RegExp(r'^[A-Za-z]:').hasMatch(x)) return null;
    if (dirs.isEmpty) return null;
    x = '${dirs.first}\\$x'.replaceAll('/', '\\');
  }
  final segs = x.split('\\');
  final out = <String>[];
  for (final s in segs.skip(1)) {
    if (s.isEmpty || s == '.') continue;
    if (s == '..') {
      if (out.isEmpty) return null;
      out.removeLast();
    } else {
      out.add(s);
    }
  }
  if (out.isEmpty) return null;
  final res = '${segs.first}\\${out.join('\\')}';
  return RegExp(r'^[A-Za-z]:\\').hasMatch(res) ? res : null;
}

/// Путь для правила claude: `C:\ai\a.txt` → `//c/ai/a.txt`. null — нельзя.
String? _ruleForm(String win) {
  if (_badRulePath.hasMatch(win)) return null;
  return '//${win[0].toLowerCase()}/${win.substring(3).replaceAll('\\', '/')}';
}

RiskInfo _classifyFile(String tool, Map<String, dynamic> input,
    List<String> dirs, bool pathCheck) {
  final raw = input['file_path'] ?? input['path'] ?? input['notebook_path'];
  var path = raw is String ? _winPaths(raw.trim()) : '';
  if (path.isEmpty && dirs.isNotEmpty && (tool == 'Glob' || tool == 'Grep')) {
    path = dirs.first;
  }
  final write = _writeTools.contains(tool);
  final shown = sanitizeForDisplay('$tool ${raw is String ? raw : ''}'.trim());
  final win = _absWin(path, dirs);
  final lower = _normPath(win ?? path);
  final inData = win != null && _inDataDir(win);
  final attach = inData && _inAttachments(win);
  if (inData && write) {
    return RiskInfo(
        RiskLevel.catastrophic, 'менять данные AI Studio', shown,
        why: 'Там настройки, права и история программы. Директору туда '
            'писать нельзя.');
  }
  final ruleP = win == null ? null : _ruleForm(win);
  final rule = ruleP == null ? null : '${write ? 'Edit' : 'Read'}($ruleP)';
  final secret = !attach && _secretPathRe.hasMatch(lower);
  final special = path.isNotEmpty &&
      (_pathKind(path, dirs, false, strict: true) == 1 || win == null);
  final outside = pathCheck && (win == null || !_insideAny(win, dirs));
  final what = write ? 'изменить файл' : 'прочитать файл или папку';
  if (inData && !attach) {
    return RiskInfo(
        RiskLevel.catastrophic, 'прочитать данные AI Studio', shown,
        why: 'Там настройки, права и история программы. Читать их '
            'директору нельзя.');
  }
  if (secret) {
    return RiskInfo(
        RiskLevel.dangerous, 'открыть личный или секретный файл', shown,
        why: 'В таких файлах могут лежать пароли и ключи.', onceRule: rule);
  }
  if (special) {
    return RiskInfo(RiskLevel.dangerous,
        'обратиться к пути с «..», «~» или сетевой папкой', shown,
        why: 'Такой путь может вести за пределы проекта или в чужие папки.',
        onceRule: rule);
  }
  if (write && outside) {
    return RiskInfo(RiskLevel.dangerous, 'изменить файл вне папок студии', shown,
        why: 'Директор тронет файл, который не относится к проектам студии.',
        onceRule: rule);
  }
  return RiskInfo(RiskLevel.normal, what, shown,
      onceRule: rule, alwaysRule: outside || inData ? null : rule);
}

String _jsonShown(String tool, Map<String, dynamic> input) {
  String j;
  try {
    j = jsonEncode(input);
  } catch (_) {
    j = '$input';
  }
  final cut = j.length > 1500;
  return sanitizeForDisplay(
      '$tool\n${cut ? j.substring(0, 1500) : j}${cut ? '\n… показано не полностью' : ''}');
}

/// Классификатор риска отказа в правах. Чистая функция.
/// [studioDirs] — папки студии (пусто: любой абсолютный путь — «вне»).
/// [pathCheck] false — проверка «вне папок студии» не делается (для
/// проверки правил, сохранённых в state.json).
RiskInfo classifyRisk(String tool, Map<String, dynamic> input,
    {List<String> studioDirs = const [], bool pathCheck = true}) {
  if (tool == 'Bash') {
    final c = input['command'];
    final cmd = c is String ? c : '';
    if (cmd.trim().isEmpty) {
      return const RiskInfo(RiskLevel.normal, 'выполнить команду', 'Bash');
    }
    return _classifyBash(cmd, studioDirs, pathCheck);
  }
  if (tool == 'WebFetch') {
    final url = input['url'];
    final dom = _domainOf(url is String ? url : null);
    final rule = dom == null ? null : 'WebFetch(domain:$dom)';
    return RiskInfo(
        RiskLevel.normal,
        dom == null ? 'открыть сайт' : 'открыть сайт $dom',
        sanitizeForDisplay('$tool ${url ?? ''}'.trim()),
        onceRule: rule,
        alwaysRule: rule);
  }
  if (tool == 'WebSearch') {
    final q = input['query'];
    return RiskInfo(RiskLevel.normal, 'поискать в интернете',
        sanitizeForDisplay('WebSearch ${q is String ? q : ''}'.trim()),
        onceRule: 'WebSearch');
  }
  if (_fileTools.contains(tool)) {
    return _classifyFile(tool, input, studioDirs, pathCheck);
  }
  // Task, mcp__*, прочие: показываем весь ввод; только с галочкой, «Всегда» нет.
  return RiskInfo(RiskLevel.dangerous, 'использовать инструмент $tool',
      _jsonShown(tool, input),
      why: 'Инструмент может запустить другого агента или внешнюю программу, '
          'и заранее не видно, что именно он сделает.',
      onceRule: _toolNameRe.hasMatch(tool) && !_noBareRule.contains(tool)
          ? tool
          : null);
}
