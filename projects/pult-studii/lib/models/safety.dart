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

/// Обычное правило, правило установки или точное правило «Всегда» (v1.5).
bool isSafeAnyRule(String rule) =>
    isSafeRule(rule) || isSafeInstallRule(rule) || isSafeExactRule(rule);

// ---------------------------------------------------------------------------
// «Всё с моим разрешением»: классификатор риска и точные правила.

/// Катастрофический список: идёт в `--disallowedTools` на ВСЕХ уровнях.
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
  'Bash(git push --force*)',
  'Bash(git push -f*)',
  'Bash(gh repo delete*)',
  'Bash(gh auth*)',
  'Bash(gh secret*)',
  'Bash(cipher /w*)',
  'Bash(vssadmin*)',
  'AskUserQuestion',
];

/// Какие шаблоны катастрофического списка совпали с командой (для повтора
/// «один раз»: только они убираются из `--disallowedTools`).
List<String> matchingCatastrophic(String tool, Map<String, dynamic> input) {
  if (tool != 'Bash') return const [];
  final cmd = input['command'];
  if (cmd is! String) return const [];
  final parts = [cmd.trim(), ...splitCompound(cmd)]
      .map((s) => s.toLowerCase())
      .toList();
  final res = <String>[];
  for (final pat in catastrophicToolPatterns) {
    if (!pat.startsWith('Bash(') || !pat.endsWith(')')) continue;
    var body = pat.substring(5, pat.length - 1).toLowerCase();
    final star = body.endsWith('*');
    if (star) body = body.substring(0, body.length - 1);
    final hit = parts.any((x) => star ? x.startsWith(body) : x == body);
    if (hit) res.add(pat);
  }
  return res;
}

enum RiskLevel { normal, dangerous, catastrophic }

/// Результат классификации отказа в правах.
class RiskInfo {
  const RiskInfo(this.level, this.what, this.shown,
      {this.why = '', this.onceRule, this.alwaysRule});

  final RiskLevel level;

  /// Простое описание: «установить программу».
  final String what;

  /// Команда или инструмент полностью (моноширинным текстом).
  final String shown;

  /// Что может случиться (для опасных и катастрофических).
  final String why;

  /// Правило для повтора «один раз» (--allowedTools).
  final String? onceRule;

  /// Точное правило для «Всегда» (null — сохранять нельзя).
  final String? alwaysRule;

  /// Тот же отказ, но с другим классом риска («Всегда» только у обычного).
  RiskInfo withLevel(RiskLevel l, {String? why}) => RiskInfo(l, what, shown,
      why: why ?? this.why,
      onceRule: onceRule,
      alwaysRule: l == RiskLevel.normal ? alwaysRule : null);
}

const catastrophicWhy =
    'Это может стереть диск, сломать Windows или стереть доступы. '
    'Вернуть обратно обычно нельзя.';

final _shellSpecial = RegExp('[&|<>^`\r\n]');

/// В команде есть спецсимволы shell: «Всегда» не сохраняется никогда.
bool hasShellSpecial(String cmd) => _shellSpecial.hasMatch(cmd);

final _exactBashBad = RegExp('[&|<>^`\r\n*()"\'\$%!;\x00]');
final _domainRe = RegExp(r'^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$');
final _toolNameRe = RegExp(r'^[A-Za-z][A-Za-z0-9_]*$');
const _writeTools = {'Write', 'Edit', 'MultiEdit', 'NotebookEdit'};
const _fileTools = {
  'Read', 'Write', 'Edit', 'MultiEdit', 'NotebookEdit', 'Glob', 'Grep', //
};

/// Точное правило «Всегда»: Bash(<вся команда>) обычного риска без
/// спецсимволов, WebFetch(domain:<домен>) или имя инструмента.
bool isSafeExactRule(String rule) {
  if (rule.startsWith('Bash(') && rule.endsWith(')')) {
    final inner = rule.substring(5, rule.length - 1);
    if (inner.trim() != inner || inner.isEmpty || inner.length > 500) {
      return false;
    }
    if (_exactBashBad.hasMatch(inner)) return false;
    return classifyRisk('Bash', {'command': inner}).level == RiskLevel.normal;
  }
  if (rule.startsWith('WebFetch(domain:') && rule.endsWith(')')) {
    return _domainRe.hasMatch(rule.substring(16, rule.length - 1));
  }
  return _toolNameRe.hasMatch(rule) &&
      rule != 'Bash' &&
      rule != 'AskUserQuestion' &&
      !_writeTools.contains(rule);
}

/// Правило для повтора «один раз»: мягче, чем для сохранения.
bool isSafeOnceRule(String rule) {
  if (isSafeAnyRule(rule)) return true;
  if (rule.length > 3000 || rule.contains('\x00')) return false;
  if (rule.startsWith('Bash(') && rule.endsWith(')') && rule.length > 6) {
    return true;
  }
  if (rule.startsWith('WebFetch(domain:') && rule.endsWith(')')) {
    return _domainRe.hasMatch(rule.substring(16, rule.length - 1));
  }
  return _toolNameRe.hasMatch(rule) && rule != 'Bash';
}

String _normPath(String p) {
  var n = p.trim().toLowerCase().replaceAll('/', '\\');
  while (n.length > 1 && n.endsWith('\\')) {
    n = n.substring(0, n.length - 1);
  }
  return n;
}

bool _isAbsolute(String n) =>
    RegExp(r'^[a-z]:').hasMatch(n) || n.startsWith('\\');

/// Путь вне папок студии. Пустой список папок — ничего не известно, не вне.
bool _outsideStudio(String path, List<String> dirs) {
  if (dirs.isEmpty) return false;
  final n = _normPath(path);
  if (n.isEmpty) return false;
  if (n.contains('\\..\\') || n.endsWith('\\..') || n.startsWith('..')) {
    return true;
  }
  if (!_isAbsolute(n)) return false;
  for (final d in dirs) {
    final dn = _normPath(d);
    if (n == dn || n.startsWith('$dn\\')) return false;
  }
  return true;
}

final _drivePathRe = RegExp('(?<![A-Za-z])[a-zA-Z]:[\\\\/][^\\s"\']*');

final _rmDirTargets = [
  RegExp('(^|\\s)["\']?[a-z]:[\\\\/]*\\*?["\']?(\\s|\$)'),
  RegExp(r'[a-z]:[\\/]+(windows|program files|programdata)'),
  RegExp('(^|\\s)["\']?(/\\*?|~[\\\\/]?\\*?)["\']?(\\s|\$)'),
  RegExp(r'%(systemroot|windir|systemdrive)%|\$env:(systemroot|windir|systemdrive)'),
];

final _secretPathRe = RegExp(
    r'\.ssh|\.env|id_rsa|credentials|\.git-credentials|\\appdata\\|\.aws');

const _deleteWords = {'rm', 'del', 'erase', 'rmdir', 'rd', 'remove-item', 'ri'};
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

RiskInfo _bashPart(String part, List<String> dirs) {
  final lower = part.toLowerCase();
  final toks = lower.split(RegExp(r'\s+'));
  final w = _firstWord(part);
  final sub = toks.length > 1 ? toks[1] : '';
  RiskInfo cat(String what) =>
      RiskInfo(RiskLevel.catastrophic, what, part, why: catastrophicWhy);
  RiskInfo dan(String what, String why) =>
      RiskInfo(RiskLevel.dangerous, what, part, why: why);
  const svcWhy =
      'Остановка или запуск службы может отключить сеть, защиту или саму систему.';

  if (w == 'format') return cat('форматировать диск');
  if (w == 'diskpart') return cat('управлять дисками и разделами');
  if (w == 'bcdedit') return cat('изменить загрузку Windows');
  if (w == 'vssadmin') return cat('удалить точки восстановления Windows');
  if (w == 'cipher' && toks.any((t) => t.startsWith('/w'))) {
    return cat('стереть свободное место на диске');
  }
  if (w == 'reg' &&
      sub == 'delete' &&
      (lower.contains('hklm') || lower.contains('hkey_local_machine'))) {
    return cat('удалить записи системного реестра');
  }
  if (_deleteWords.contains(w) && _rmDirTargets.any((r) => r.hasMatch(lower))) {
    return cat('удалить весь диск или системные папки');
  }
  if (w == 'gh' && sub == 'repo' && toks.length > 2 && toks[2] == 'delete') {
    return cat('удалить репозиторий на GitHub');
  }
  if (_deleteWords.contains(w)) {
    return dan('удалить файлы или папки',
        'Удалённое может не вернуться: корзину команда обходит.');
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
  if (w == 'cmd') {
    return dan('запустить командную строку',
        'Внутри может быть любая команда, и её не проверить заранее.');
  }
  if (_networkWords.contains(w)) {
    return dan('скачать из интернета или отправить данные',
        'Скачанное может оказаться вредным, а отправленные данные могут утечь.');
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
  if (w == 'git' && sub == 'push' && _dangerousPatterns.first.hasMatch(part)) {
    return dan('принудительно отправить в GitHub',
        'Это перезапишет историю на GitHub: старые и чужие изменения пропадут.');
  }
  if (w == 'gh' && (sub == 'auth' || sub == 'secret')) {
    return dan('изменить вход или секреты GitHub',
        'Это касается доступа к аккаунту и ключей.');
  }
  if (lower.contains(r'$(') || lower.contains('`')) {
    return dan('выполнить команду со вложенной командой',
        'Внутри спрятана ещё одна команда, и её не проверить заранее.');
  }
  if (dirs.isNotEmpty) {
    for (final m in _drivePathRe.allMatches(part)) {
      if (_outsideStudio(m.group(0)!, dirs)) {
        return dan('работать вне папок студии',
            'Директор тронет файлы, которые не относятся к проектам студии.');
      }
    }
  }
  return RiskInfo(RiskLevel.normal, _describeNormal(w, sub), part);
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

/// Классификатор риска отказа в правах. Чистая функция.
/// [studioDirs] — папки студии (пусто: проверка «вне папок» не делается).
RiskInfo classifyRisk(String tool, Map<String, dynamic> input,
    {List<String> studioDirs = const []}) {
  if (tool == 'Bash') {
    final c = input['command'];
    final cmd = c is String ? c.trim() : '';
    if (cmd.isEmpty) {
      return const RiskInfo(RiskLevel.normal, 'выполнить команду', 'Bash');
    }
    var parts = splitCompound(cmd);
    if (parts.isEmpty) parts = [cmd];
    var worst = _bashPart(parts.first, studioDirs);
    for (final part in parts.skip(1)) {
      final r = _bashPart(part, studioDirs);
      if (r.level.index > worst.level.index) worst = r;
    }
    // Вложенные команды: проверяем всю строку целиком.
    if (worst.level == RiskLevel.normal &&
        (cmd.contains(r'$(') || cmd.contains('`'))) {
      worst = _bashPart(cmd, studioDirs);
    }
    final level = worst.level;
    return RiskInfo(level, worst.what, cmd,
        why: worst.why,
        onceRule: 'Bash($cmd)',
        alwaysRule: level == RiskLevel.normal &&
                !hasShellSpecial(cmd) &&
                !_exactBashBad.hasMatch(cmd) &&
                cmd.length <= 500
            ? 'Bash($cmd)'
            : null);
  }
  if (tool == 'WebFetch') {
    final url = input['url'];
    final dom = _domainOf(url is String ? url : null);
    final rule = dom == null ? 'WebFetch' : 'WebFetch(domain:$dom)';
    return RiskInfo(
        RiskLevel.normal,
        dom == null ? 'открыть сайт' : 'открыть сайт $dom',
        '$tool ${url ?? ''}'.trim(),
        onceRule: rule,
        alwaysRule: dom == null ? null : rule);
  }
  if (tool == 'WebSearch') {
    final q = input['query'];
    return RiskInfo(RiskLevel.normal, 'поискать в интернете',
        'WebSearch ${q is String ? q : ''}'.trim(),
        onceRule: 'WebSearch', alwaysRule: 'WebSearch');
  }
  if (_fileTools.contains(tool)) {
    final raw = input['file_path'] ?? input['path'] ?? input['notebook_path'];
    final path = raw is String ? raw : '';
    final shown = '$tool $path'.trim();
    final outside = _outsideStudio(path, studioDirs);
    final write = _writeTools.contains(tool);
    if (_secretPathRe.hasMatch(path.toLowerCase().replaceAll('/', '\\'))) {
      return RiskInfo(
          RiskLevel.dangerous, 'открыть личный или секретный файл', shown,
          why: 'В таких файлах могут лежать пароли и ключи.', onceRule: tool);
    }
    if (write && outside) {
      return RiskInfo(
          RiskLevel.dangerous, 'изменить файл вне папок студии', shown,
          why: 'Директор тронет файл, который не относится к проектам студии.',
          onceRule: tool);
    }
    return RiskInfo(RiskLevel.normal,
        write ? 'изменить файл' : 'прочитать файл или папку', shown,
        onceRule: tool, alwaysRule: write || outside ? null : tool);
  }
  return RiskInfo(RiskLevel.normal, 'использовать инструмент $tool', tool,
      onceRule: _toolNameRe.hasMatch(tool) ? tool : null,
      alwaysRule: isSafeExactRule(tool) ? tool : null);
}
