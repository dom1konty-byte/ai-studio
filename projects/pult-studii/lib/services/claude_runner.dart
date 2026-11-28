import '../models/safety.dart';
import 'attachments.dart';
import 'process_runner.dart';
import 'stream_json.dart';

class ClaudeTurn {
  ClaudeTurn(this.events, this.exitCode, this.stderr, this.stop);

  /// События; поток закрывается, когда процесс закончил вывод.
  final Stream<ClaudeEvent> events;
  final Future<int> exitCode;
  final Future<String> stderr;
  final Future<void> Function() stop;
}

class ClaudeRunner {
  ClaudeRunner(this._proc);

  final ProcessRunner _proc;

  /// Базовые разрешения: только ТОЧНЫЕ команды (без `*`, кроме текста
  /// сообщения коммита). Подкоманды с опасными флагами (`--output`,
  /// `--upload-pack`, `-c`, `-D`, `-f`…) сюда не попадают. Остальное — через
  /// плитку. Тесты и сборка проекта (`flutter test`, `npm test`,
  /// `npm run build`) выполняют код проекта: риск принят (architecture.md).
  static const defaultAllowedTools = [
    // скрипты студии (merge_pr.py и new_project.py — только через плитку)
    'Bash(python scripts/ci_status.py)',
    'Bash(python3 scripts/ci_status.py)',
    'Bash(py scripts/ci_status.py)',
    'Bash(python scripts/status.py)',
    'Bash(python3 scripts/status.py)',
    'Bash(py scripts/status.py)',
    'Bash(python scripts/lessons.py)',
    'Bash(python3 scripts/lessons.py)',
    'Bash(py scripts/lessons.py)',
    // git
    'Bash(git status)',
    'Bash(git diff)',
    'Bash(git diff --stat)',
    'Bash(git log --oneline -20)',
    'Bash(git add -A)',
    'Bash(git add .)',
    'Bash(git commit -m *)',
    'Bash(git commit -qm *)',
    'Bash(git fetch origin)',
    'Bash(git pull --ff-only)',
    'Bash(git merge --no-edit origin/main)',
    'Bash(git branch --show-current)',
    'Bash(git worktree list)',
    // gh: только чтение
    'Bash(gh run list)',
    'Bash(gh run list --limit 5)',
    'Bash(gh pr list)',
    // flutter / dart / npm
    'Bash(flutter analyze)',
    'Bash(flutter test)',
    'Bash(flutter pub get)',
    'Bash(dart analyze)',
    'Bash(dart format .)',
    'Bash(dart test)',
    'Bash(npm test)',
    'Bash(npm run build)',
  ];

  static final _branchRe = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*$');

  /// `git push origin <ветка>` и `git push -u origin <ветка>` — только точные
  /// правила для текущей ветки (без `+`, `-f`, `--force`, `--mirror`, `--delete`).
  static List<String> pushRules(String? branch) {
    if (branch == null || !_branchRe.hasMatch(branch) || branch.contains('..')) {
      return const [];
    }
    return [
      'Bash(git push origin $branch)',
      'Bash(git push -u origin $branch)',
    ];
  }

  /// Всегда запрещено (побеждает любое разрешение).
  static const disallowedTools = [
    'AskUserQuestion',
    'Bash(rm *)',
    'Bash(del *)',
    'Bash(rmdir *)',
    'Bash(Remove-Item*)',
    'Bash(powershell*)',
    'Bash(pwsh*)',
    'Bash(cmd *)',
    'Bash(curl *)',
    'Bash(wget *)',
    'Bash(git push --force*)',
    'Bash(git push -f*)',
    'Bash(git push * --force*)',
    'Bash(gh repo delete*)',
    'Bash(gh auth *)',
    'Bash(gh secret *)',
  ];

  /// Катастрофический список (диски, реестр, массовое удаление, токены,
  /// опасный git и gh): идёт в --disallowedTools на ВСЕХ уровнях и НИКОГДА
  /// не снимается. «Один раз» такую команду выполняет сама AI Studio.
  static const catastrophicTools = catastrophicToolPatterns;

  /// Запрет записи в папку данных AI Studio (все формы пути) и любых
  /// Bash-команд с этим путём.
  static List<String> dataDirDenied(String dir) {
    final d = dir.trim();
    if (d.isEmpty) return const [];
    final fwd = d.replaceAll('\\', '/');
    final drive = RegExp(r'^([A-Za-z]):/(.*)$').firstMatch(fwd);
    final forms = <String>{
      fwd,
      if (drive != null) '//${drive[1]!.toLowerCase()}/${drive[2]}',
    };
    return [
      for (final f in forms) ...['Write($f/**)', 'Edit($f/**)'],
      'Bash(*$fwd*)',
    ];
  }

  /// Аргументы ровно по architecture.md. Каждый — отдельный элемент списка.
  /// [prompt] == null → запрос пойдёт через stdin (для claude.cmd).
  /// Флаги со списками (--disallowedTools, --allowedTools) идут в конце,
  /// чтобы не «съесть» текст запроса.
  static List<String> buildArgs({
    String? prompt,
    String? sessionId,
    required List<String> allowedTools,
    List<String> addDirs = const [],
    AccessLevel level = AccessLevel.install,
    String? dataDir,
  }) {
    // normal: как в 1.4 (весь список). install: жёстких запретов нет,
    // только катастрофический список, папка данных и AskUserQuestion.
    final denied = <String>{
      if (level == AccessLevel.normal) ...disallowedTools,
      ...catastrophicTools,
      ...dataDirDenied(dataDir ?? studioDataDir),
    };
    return [
      '-p',
      if (prompt != null) prompt.startsWith('-') ? ' $prompt' : prompt,
      if (isValidSessionId(sessionId)) ...['--resume', sessionId!],
      '--output-format',
      'stream-json',
      '--verbose',
      '--include-partial-messages',
      '--permission-mode',
      'acceptEdits',
      // Папка вложений: директор открывает файлы инструментом Read.
      for (final d in addDirs.where(isSafeAddDir)) ...['--add-dir', d],
      '--disallowedTools',
      ...denied,
      '--allowedTools',
      ...allowedTools,
    ];
  }

  /// Одна команда, которую после подтверждения выполняет сама AI Studio:
  /// `cmd.exe /d /s /c <команда>` в папке проекта. Вывод — не больше
  /// [maxOutput] символов.
  Future<String> runCommand(String command,
      {required String cwd, int maxOutput = 4000}) async {
    // Кавычки ломаются при экранировании аргумента: не выполняем.
    if (command.contains('"')) return quotesRefusalText;
    final r = await _proc.run(sys32('cmd.exe'), ['/d', '/s', '/c', command],
        cwd: cwd);
    final out = [r.stdout, r.stderr]
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .join('\n');
    final text = '${r.exitCode == 0 ? '' : '(код выхода ${r.exitCode}) '}'
        '${out.isEmpty ? '(вывода нет)' : out}';
    // секреты маскируем до обрезки (ключ на границе не должен остаться)
    return clipText(maskSecrets(text), maxOutput);
  }

  Future<ClaudeTurn> start({
    required String prompt,
    required String cwd,
    String? sessionId,
    List<String> extraTools = const [],
    List<String> addDirs = const [],
    AccessLevel level = AccessLevel.install,
    List<String> onceTools = const [],
    String? branch,
  }) async {
    final exe = await _proc.resolveExecutable('claude');
    if (exe == null) throw ToolNotFound('claude');
    final viaStdin = isShellScript(exe);
    final tools = <String>{
      ...defaultAllowedTools,
      ...pushRules(branch),
      ...extraTools.where(isSafeAnyRule),
      ...onceTools.where(isSafeOnceRule),
    }.toList();
    final args = buildArgs(
      prompt: viaStdin ? null : prompt,
      sessionId: sessionId,
      allowedTools: tools,
      addDirs: addDirs,
      level: level,
    );
    final proc =
        await _proc.start(exe, args, cwd: cwd, stdin: viaStdin ? prompt : null);
    return ClaudeTurn(
      proc.stdoutLines.expand(parseStreamLine),
      proc.exitCode,
      proc.stderrText,
      proc.kill,
    );
  }
}

/// Понятный текст ошибки; если похоже на отсутствие входа — подсказка.
String friendlyError(String raw) {
  final t = raw.trim();
  if (RegExp(r'log ?in|authenticat|api key|credential|not logged|unauthorized|401',
          caseSensitive: false)
      .hasMatch(t)) {
    return 'Claude Code не вошёл в аккаунт. Открой терминал, введи `claude` '
        'и войди аккаунтом.\n\n$t';
  }
  if (RegExp(r'no conversation found', caseSensitive: false).hasMatch(t)) {
    return 'Прежний разговор не найден. Нажми «Новый чат» и начни заново.\n\n$t';
  }
  return t;
}
