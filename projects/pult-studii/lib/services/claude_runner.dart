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

  static const defaultAllowedTools = [
    'Bash(git *)',
    'Bash(gh *)',
    'Bash(python *)',
    'Bash(python3 *)',
    'Bash(flutter *)',
    'Bash(dart *)',
    'Bash(npm *)',
    'Bash(node *)',
  ];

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

  /// Катастрофический список (диски, реестр, массовое удаление, токены):
  /// идёт в --disallowedTools на ВСЕХ уровнях, даже сохранённое «Всегда» его
  /// не открывает. Снимается только на один повтор после «ДА».
  static const catastrophicTools = catastrophicToolPatterns;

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
    List<String> unblock = const [],
  }) {
    final full = level == AccessLevel.full;
    // normal: как в 1.4 (весь список). install и full: жёстких запретов нет,
    // только катастрофический список (и AskUserQuestion).
    final denied = <String>{
      if (level == AccessLevel.normal) ...disallowedTools,
      ...catastrophicTools,
    }..removeAll(unblock);
    return [
      '-p',
      if (prompt != null) prompt.startsWith('-') ? ' $prompt' : prompt,
      if (isValidSessionId(sessionId)) ...['--resume', sessionId!],
      '--output-format',
      'stream-json',
      '--verbose',
      '--include-partial-messages',
      '--permission-mode',
      full ? 'bypassPermissions' : 'acceptEdits',
      // Папка вложений: директор открывает файлы инструментом Read.
      for (final d in addDirs.where(isSafeAddDir)) ...['--add-dir', d],
      '--disallowedTools',
      ...denied,
      if (!full) ...['--allowedTools', ...allowedTools],
    ];
  }

  Future<ClaudeTurn> start({
    required String prompt,
    required String cwd,
    String? sessionId,
    List<String> extraTools = const [],
    List<String> addDirs = const [],
    AccessLevel level = AccessLevel.install,
    List<String> onceTools = const [],
    List<String> unblock = const [],
  }) async {
    final exe = await _proc.resolveExecutable('claude');
    if (exe == null) throw ToolNotFound('claude');
    final viaStdin = isShellScript(exe);
    final tools = <String>{
      ...defaultAllowedTools,
      ...extraTools.where(isSafeAnyRule),
      ...onceTools.where(isSafeOnceRule),
    }.toList();
    final args = buildArgs(
      prompt: viaStdin ? null : prompt,
      sessionId: sessionId,
      allowedTools: tools,
      addDirs: addDirs,
      level: level,
      unblock: unblock,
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
