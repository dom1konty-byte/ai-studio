// Проверки безопасности: правила разрешений, id сессии, маскировка секретов.

/// Первое слово команды, которое можно разрешить.
const allowedCommandWords = {
  'git', 'gh', 'flutter', 'dart', 'python', 'python3', 'py', 'npm', 'node', //
  'ls', 'dir', 'cat', 'type', 'findstr', 'where',
};

/// Эти команды AI Studio не разрешает никогда (в нижнем регистре).
const forbiddenCommandWords = {
  'rm', 'del', 'erase', 'rmdir', 'rd', 'remove-item', 'powershell', 'pwsh', //
  'cmd', 'curl', 'wget', 'iwr', 'invoke-webrequest', 'reg', 'format',
  'taskkill', 'schtasks', 'icacls', 'takeown',
};

const dangerousText = 'Это опасная команда — AI Studio её не разрешает';
const notAllowedText =
    'AI Studio не может разрешить такую команду: её нет в белом списке '
    'или в ней есть кавычки, перенаправление или другие спецсимволы.';

final _ruleRe = RegExp(r'^Bash\([A-Za-z0-9._-]+( [A-Za-z0-9._:/\\ *-]*)?\)$');
final _badChars = RegExp('[&|<>^%"\'`\r\n]');
final _splitRe = RegExp(r'&&|\|\||[;&|\r\n]');
final _dangerousPatterns = [
  RegExp(r'^git\s+push\b.*(--force|\s-f\b)', caseSensitive: false),
  RegExp(r'^gh\s+repo\s+delete\b', caseSensitive: false),
  RegExp(r'^gh\s+(auth|secret)\b', caseSensitive: false),
];

/// Синтаксис правила `Bash(...)` и отсутствие запрещённых символов.
bool isValidRule(String rule) =>
    !_badChars.hasMatch(rule) && _ruleRe.hasMatch(rule);

String _firstWord(String part) {
  var w = part.trim().split(RegExp(r'\s+')).first.toLowerCase();
  w = w.split(RegExp(r'[\\/]')).last;
  return w.replaceFirst(RegExp(r'\.(exe|cmd|bat|com)$'), '');
}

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

/// Можно ли разрешить команду. Каждая часть составной команды должна пройти.
RuleDecision decideCommand(String cmd) {
  final parts = splitCompound(cmd);
  if (parts.isEmpty) return const RuleDecision.refused(notAllowedText);
  for (final part in parts) {
    if (forbiddenCommandWords.contains(_firstWord(part)) ||
        _dangerousPatterns.any((re) => re.hasMatch(part))) {
      return const RuleDecision.refused(dangerousText, dangerous: true);
    }
  }
  final rules = <String>[];
  for (final part in parts) {
    final first = part.split(RegExp(r'\s+')).first.toLowerCase();
    final rule = 'Bash($part)';
    if (!allowedCommandWords.contains(first) || !isValidRule(rule)) {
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
enum AccessLevel { normal, install, full }

/// Разобранная команда установки.
class InstallRequest {
  const InstallRequest(this.what, this.command, this.rule);

  /// Что ставим (для показа и для текста отказа).
  final String what;

  /// Нормализованная команда (аргументы через один пробел).
  final String command;

  /// Точное правило `Bash(<команда>*)`.
  final String rule;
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

InstallRequest? _make(String what, List<String> tokens) {
  final command = tokens.join(' ');
  return InstallRequest(what, command, 'Bash($command*)');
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
  return _make(pkgs.isEmpty ? 'зависимости проекта (npm)' : pkgs.join(' '), t);
}

InstallRequest? _parseNpx(List<String> t) {
  String? pkg;
  for (final a in t.skip(1)) {
    if (a == '--yes' || a == '-y') continue;
    if (pkg != null || a.startsWith('-') || !_npmPkg.hasMatch(a)) return null;
    pkg = a;
  }
  return pkg == null ? null : _make(pkg, t);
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
InstallRequest? parseInstall(String cmd) {
  if (cmd.trim().isEmpty || _installBad.hasMatch(cmd)) return null;
  final t = cmd.trim().split(RegExp(r'\s+'));
  t[0] = t[0].toLowerCase();
  switch (t[0]) {
    case 'winget':
      return _parseWinget(t);
    case 'npm':
      return _parseNpm(t);
    case 'npx':
      return _parseNpx(t);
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

/// Правило установки `Bash(<команда>*)` можно сохранить и передать claude.
bool isSafeInstallRule(String rule) {
  if (!rule.startsWith('Bash(') || !rule.endsWith('*)')) return false;
  final inner = rule.substring(5, rule.length - 2);
  final r = parseInstall(inner);
  return r != null && r.rule == rule;
}

/// Обычное правило или правило установки.
bool isSafeAnyRule(String rule) => isSafeRule(rule) || isSafeInstallRule(rule);
