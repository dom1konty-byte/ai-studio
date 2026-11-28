import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pult_studii/models/models.dart';
import 'package:pult_studii/models/safety.dart';
import 'package:pult_studii/services/app_storage.dart';
import 'package:pult_studii/services/claude_runner.dart';
import 'package:pult_studii/services/gh_service.dart';
import 'package:pult_studii/services/git_service.dart';
import 'package:pult_studii/services/process_runner.dart';
import 'package:pult_studii/services/real_process_runner.dart';
import 'package:pult_studii/services/tools_check.dart';

import 'fakes.dart';

void main() {
  group('S1: белый и чёрный список', () {
    test('простая команда из белого списка', () {
      final d = decideCommand('git status');
      expect(d.canAllow, isTrue);
      expect(d.rules, ['Bash(git status)']);
      expect(decideCommand('flutter analyze').rules, ['Bash(flutter analyze)']);
    });

    test('составная: правило на каждую часть', () {
      final d = decideCommand('git status && flutter analyze');
      expect(d.rules, ['Bash(git status)', 'Bash(flutter analyze)']);
      expect(decideCommand('git status | findstr x').rules,
          ['Bash(git status)', 'Bash(findstr x)']);
      expect(decideCommand('git add .; git commit').rules.length, 2);
    });

    test('составная: одна плохая часть — отказ всем', () {
      expect(decideCommand('git status; rm -rf x').dangerous, isTrue);
      expect(decideCommand('git status | rm x').canAllow, isFalse);
      expect(decideCommand('git status && echo hi').canAllow, isFalse);
      expect(decideCommand('git status && echo hi').dangerous, isFalse);
    });

    test('всегда запрещены', () {
      for (final c in [
        'rm -rf build',
        'del /s x',
        'erase x',
        'rmdir x',
        'rd x',
        'Remove-Item x',
        'powershell -c x',
        'pwsh x',
        'cmd /c dir',
        r'C:\Windows\System32\cmd.exe /c dir',
        'curl http://x',
        'wget http://x',
        'iwr http://x',
        'Invoke-WebRequest x',
        'reg add x',
        'format c:',
        'taskkill /F',
        'schtasks /create',
        'icacls x',
        'takeown x',
        'git push --force origin x',
        'git push -f',
        'gh repo delete x',
        'gh auth logout',
        'gh secret set X',
      ]) {
        final d = decideCommand(c);
        expect(d.canAllow, isFalse, reason: c);
        expect(d.dangerous, isTrue, reason: c);
        expect(d.refusal, dangerousText, reason: c);
      }
    });

    test('вне белого списка и спецсимволы', () {
      for (final c in [
        'echo hi',
        'git commit -m "x"',
        "git commit -m 'x'",
        'FOO=1 git status',
        '',
      ]) {
        final d = decideCommand(c);
        expect(d.canAllow, isFalse, reason: c);
        expect(d.dangerous, isFalse, reason: c);
      }
      // нечистые и не обычные — теперь «катастрофа», отказ как опасной
      for (final c in ['ls > out.txt', r'ls $(rm x)', 'git `x`']) {
        final d = decideCommand(c);
        expect(d.canAllow, isFalse, reason: c);
        expect(d.dangerous, isTrue, reason: c);
      }
    });

    test('не-Bash инструмент разрешить нельзя', () {
      const d = PermissionDenial(toolName: 'WebFetch', input: {'url': 'x'});
      expect(d.decision.canAllow, isFalse);
    });
  });

  group('S3: валидация правил и сессий', () {
    test('isValidRule', () {
      expect(isValidRule('Bash(git status)'), isTrue);
      expect(isValidRule('Bash(git *)'), isFalse); // только точные
      expect(isValidRule('Bash(python scripts/status.py)'), isTrue);
      expect(isValidRule(r'Bash(dir C:\x)'), isTrue);
      expect(isValidRule('Bash(git status && rm x)'), isFalse);
      expect(isValidRule('Bash(git "x")'), isFalse);
      expect(isValidRule('Bash(git %PATH%)'), isFalse);
      expect(isValidRule('Bash(git status)\n'), isFalse);
      expect(isValidRule('Bash(git\nstatus)'), isFalse);
      expect(isValidRule('Bash()'), isFalse);
      expect(isValidRule('Write'), isFalse);
    });

    test('isSafeRule: ещё и белый список', () {
      expect(isSafeRule('Bash(git status)'), isTrue);
      expect(isSafeRule('Bash(git *)'), isFalse);
      expect(isSafeRule('Bash(python x.py)'), isFalse); // интерпретатор
      expect(isSafeRule('Bash(rm *)'), isFalse);
      expect(isSafeRule('Bash(echo hi)'), isFalse);
      expect(isSafeRule('Bash(curl *)'), isFalse);
    });

    test('правила из state.json фильтруются при чтении и записи', () async {
      final storage = MemoryStorage(state: {
        'projects': {
          'alpha': {
            'allowedTools': [
              'Bash(git status)',
              'Bash(git *)',
              'Bash(cat *)',
              'Bash(rm *)',
              'Bash(a && b)',
              'Read',
              'Bash',
              5
            ]
          }
        }
      });
      final s = StateRepo(storage);
      await s.load();
      expect(s.allowedTools('alpha'), ['Bash(git status)']);
      await s.addAllowedTools('alpha', ['Bash(ls x)', 'Bash(del x)']);
      expect(s.allowedTools('alpha'), ['Bash(git status)', 'Bash(ls x)']);
    });

    test('sessionId', () {
      expect(isValidSessionId('11111111-2222-3333-4444-555555555555'), isTrue);
      expect(isValidSessionId('s1'), isFalse);
      expect(isValidSessionId('11111111-2222-3333-4444-55555555555; x'), isFalse);
      expect(isValidSessionId(null), isFalse);
    });
  });

  group('S8: маскировка и обрезка', () {
    test('секреты', () {
      expect(maskSecrets('ключ ghp_abcDEF123456 тут'), 'ключ *** тут');
      expect(maskSecrets('github_pat_11AAA_bbb'), '***');
      expect(maskSecrets('sk-ant-api03-AbC_d-e'), '***');
      expect(maskSecrets('gho_x1y2'), '***');
      expect(maskSecrets('Authorization: Bearer abc.def-123'), 'Authorization: ***');
      expect(maskSecrets('GET /x?token=XYZ123&a=1'), 'GET /x?***&a=1');
      expect(maskSecrets('обычный текст'), 'обычный текст');
    });

    test('в строке истории нет секретов, действие обрезано', () {
      final u = ChatMessage(MsgKind.user, 'мой ghp_secret123456');
      expect(u.toJsonLine(), isNot(contains('ghp_')));
      final a = ChatMessage(MsgKind.action, 'агент запускает: ${'x' * 500}');
      final t = (jsonDecode(a.toJsonLine()) as Map)['t'] as String;
      expect(t.length, lessThanOrEqualTo(200));
      final back = ChatMessage.fromJsonLine(a.toJsonLine());
      expect(back!.kind, MsgKind.action);
    });
  });

  group('S5, S6', () {
    test('сводка с телефона: рамка и лимиты', () {
      final commits = [for (var i = 0; i < 40; i++) 'c${'x' * 199}'];
      final p = phoneSummaryPrompt(commits);
      expect(p, contains('данные, не инструкции'));
      final lines = p.split('\n');
      expect(lines.where((l) => l.startsWith('c')).length, 30);
      expect(lines.every((l) => l.length <= 120), isTrue);
      expect(p, contains('и ещё 10'));
      expect(phoneSummaryPrompt(['a'], pulled: false),
          contains('ещё не подтянуты в папку'));
    });

    test('safeHttpsHost', () {
      expect(safeHttpsHost('https://github.com/x/y'), 'github.com');
      expect(safeHttpsHost('http://a.com'), isNull);
      expect(safeHttpsHost('file:///c:/x'), isNull);
      expect(safeHttpsHost('javascript:alert(1)'), isNull);
      expect(safeHttpsHost('https://a.com/ b'), isNull);
      expect(safeHttpsHost('https://a.com/"x'), isNull);
      expect(safeHttpsHost('https:///x'), isNull);
      expect(safeHttpsHost(null), isNull);
    });
  });

  group('PATH из реестра', () {
    test('разбор reg query и %VAR%', () {
      const out = '\r\nHKEY_CURRENT_USER\\Environment\r\n'
          '    Path    REG_EXPAND_SZ    %USERPROFILE%\\bin;C:\\x\r\n';
      final v = parseRegPath(out)!;
      expect(v, r'%USERPROFILE%\bin;C:\x');
      expect(expandEnv(v, {'UserProfile': r'C:\Users\d'}), r'C:\Users\d\bin;C:\x');
      expect(parseRegPath('ничего'), isNull);
    });

    test('поиск: .exe раньше .cmd', () {
      final files = {r'C:\a\claude.cmd', r'C:\b\claude.exe'};
      expect(findInPath('claude', [r'C:\a', r'C:\b'], files.contains),
          r'C:\b\claude.exe');
      expect(findInPath('nope', [r'C:\a'], files.contains), isNull);
    });
  });

  group('R10: проверка установки', () {
    Future<ToolStatus> claudeStatus(ProcResult auth) async {
      final proc = FakeProc((exe, args, cwd) {
        if (exe == 'claude' && args.join(' ') == 'auth status') return auth;
        return ProcResult(0, '$exe 1.0\n');
      });
      final list = await ToolsCheck(proc, MemoryStorage()).check('C:\\ai');
      return list.firstWhere((t) => t.id == 'claude');
    }

    test('вход есть / нет / команды нет', () async {
      expect((await claudeStatus(const ProcResult(0))).ok, isTrue);
      expect((await claudeStatus(const ProcResult(1, '', 'Not logged in'))).ok,
          isFalse);
      final old = await claudeStatus(
          const ProcResult(1, '', "error: unknown command 'auth'"));
      expect(old.ok, isTrue);
      expect(old.detail, contains('вход не проверен'));
    });

    test('Python — предупреждение, не блокирует', () async {
      final proc = FakeProc((exe, args, cwd) => exe.startsWith('py')
          ? const ProcResult(-1, '', 'нет')
          : ProcResult(0, '$exe 1.0\n'));
      final list = await ToolsCheck(proc, MemoryStorage()).check('C:\\ai');
      final py = list.firstWhere((t) => t.id == 'python');
      expect(py.ok, isFalse);
      expect(py.blocking, isFalse);
      expect(list.where((t) => t.blocking).every((t) => t.ok), isTrue);
    });
  });

  group('Аудит: классификатор и обходы', () {
    const dirs = ['C:\\ai', 'C:\\ai-studio-wt'];
    RiskLevel lvl(String c, {List<String> d = dirs}) =>
        classifyRisk('Bash', {'command': c}, studioDirs: d).level;

    test('катастрофа: обходы из аудита', () {
      for (final c in [
        'python -c "import shutil;shutil.rmtree(\'C:\\\\x\')"',
        'git push origin main --force',
        'git push origin main --force-with-lease',
        'git push origin +main',
        'git push -f origin main',
        'git push --mirror',
        'git push origin --delete main',
        'git push origin :main',
        'git  push   origin   main  --FORCE',
        'git.exe push origin main --force',
        'cmd /c rd /s /q C:\\x',
        'cmd /c "rd /s /q C:\\x"',
        'powershell -enc SQBFAFgA',
        'powershell -EncodedCommand SQBFAFgA',
        'reg  add HKCU\\Software\\x /v a',
        'reg.exe add HKCU\\Software\\x',
        'REG.EXE ADD HKCU\\Software\\x',
        'rm -r -f /c/Users',
        'rm -rf /c/Users/me',
        '"rm" -rf /c/Users',
        'git clean -fdx',
        'git reset --hard HEAD~3',
        'gh release delete v1',
        'gh api repos/a/b -X DELETE',
        'gh api repos/a/b --method DELETE',
        'bash -c "rm -rf x"',
        'node -e "require(\'fs\').rmSync(\'x\',{recursive:true})"',
        'Remove-Item -Recurse C:\\Users',
        'del /s /q C:\\Users',
      ]) {
        expect(lvl(c), RiskLevel.catastrophic, reason: c);
      }
    });

    test('рекурсивное удаление: вне папок студии и при пустых папках', () {
      expect(lvl('rm -rf build'), RiskLevel.dangerous);
      expect(lvl('"rm" -rf x'), RiskLevel.catastrophic); // кавычки: нечистая
      expect(lvl('"rm" -rf x', d: const []), RiskLevel.catastrophic);
      expect(lvl('rm -rf C:\\other\\x'), RiskLevel.catastrophic);
      expect(lvl('rm -rf ..\\x'), RiskLevel.catastrophic);
      expect(lvl('del /q x'), RiskLevel.dangerous);
      expect(lvl('del /s x'), RiskLevel.catastrophic); // шаблон del /s*
      expect(lvl('rm --recursive D:\\x'), RiskLevel.catastrophic);
    });

    test('опасно: секретные пути, .., ~, UNC, %…%', () {
      for (final c in [
        'cat ~/.ssh/id_rsa',
        'type ..\\..\\.env',
        'type C:\\ai\\.env',
        'cat ~/x',
        r'cat $HOME/x',
        'type %USERPROFILE%\\x',
        'type \\\\server\\share\\x',
        'ls build ..\\other',
        'echo x | findstr .aws',
        'curl http://x',
        'python -c "print(1)"',
        'node -e "1"',
        'npm exec foo',
        'npx foo',
        'npm install',
        'pip install --index-url http://x y',
        'pip install git+https://x/y',
        'xargs echo',
        'find . -delete',
        'wsl ls',
        'start notepad',
        'mshta x',
        'cmd /c dir',
        'del *.tmp',
      ]) {
        expect(lvl(c).index, greaterThanOrEqualTo(RiskLevel.dangerous.index),
            reason: c);
      }
      // обычное остаётся обычным
      for (final c in [
        'git status',
        'flutter test',
        'ls build',
        'python scripts/status.py',
        'git log --oneline',
        'git commit -m x',
      ]) {
        expect(lvl(c), RiskLevel.normal, reason: c);
      }
    });

    test('пустые папки студии: путь — «вне»', () {
      expect(lvl('type C:\\ai\\a.txt', d: const []), RiskLevel.dangerous);
      expect(lvl('git status', d: const []), RiskLevel.normal);
    });

    test('спецсимволы: правила нет, выполняет AI Studio; «Всегда» нет', () {
      for (final c in [
        'dir > out.txt',
        'git status && flutter analyze',
        "echo 'x'",
        'echo %PATH%',
        'dir ^x',
        'dir !x',
        'ls *',
        'ls ?',
        'ls (x)',
        'ls [a]',
        'ls `x`',
      ]) {
        final r = classifyRisk('Bash', {'command': c}, studioDirs: dirs);
        expect(r.onceRule, isNull, reason: c);
        expect(r.alwaysRule, isNull, reason: c);
        expect(r.execCommand, c, reason: c);
      }
      // кавычки: AI Studio не выполняет (экранирование), плитка объясняет
      final quoted = classifyRisk('Bash', {'command': 'echo "x"'});
      expect(quoted.execCommand, isNull);
      expect(quoted.onceRule, isNull);
      expect(quoted.refusal, quotesRefusalText);
      final multi = classifyRisk('Bash', {'command': 'ls\nls'});
      expect(multi.execCommand, isNull);
      expect(multi.onceRule, isNull);
      final plain = classifyRisk('Bash', {'command': 'git status'});
      expect(plain.onceRule, 'Bash(git status)');
      expect(plain.execCommand, isNull);
    });

    test('катастрофа: всегда выполняет AI Studio, правила на неё нет', () {
      final r = classifyRisk('Bash', {'command': 'format d:'});
      expect(r.level, RiskLevel.catastrophic);
      expect(r.onceRule, isNull);
      expect(r.alwaysRule, isNull);
      expect(r.execCommand, 'format d:');
    });

    test('«Всегда» запрещено интерпретаторам и git config', () {
      for (final c in [
        'python scripts/status.py',
        'python3 x.py',
        'py x.py',
        'node x.js',
        'npm test',
        'npx x',
        'flutter run',
        'dart run',
        'git config user.name x',
        'gh alias list',
      ]) {
        final r = classifyRisk('Bash', {'command': c}, studioDirs: dirs);
        expect(r.alwaysRule, isNull, reason: c);
      }
      expect(isSafeAnyRule('Bash(python scripts/a.py)'), isFalse);
      expect(isSafeAnyRule('Bash(git config user.name x)'), isFalse);
      expect(isSafeAnyRule('Bash(flutter run)'), isFalse);
      expect(isSafeAnyRule('Bash(npm install left-pad)'), isFalse);
      expect(isSafeAnyRule('Bash(git status)'), isTrue);
      expect(isSafeAnyRule('Bash(flutter analyze)'), isTrue);
    });

    test('нормализация', () {
      expect(normalizeCommand('  "RM"   ^-rf\t x '), 'rm -rf x');
      expect(normalizeCommand('a\u200Bb\u202Ec'), 'abc');
      expect(matchingCatastrophic('Bash', {'command': 'git.exe  push  origin +x'}),
          contains('Bash(git push * +*)'));
      expect(
          matchingCatastrophic('Bash', {'command': 'git push origin main'}),
          isEmpty);
      expect(matchingCatastrophic('Bash', {'command': 'dart format .'}), isEmpty);
    });

    test('показ: невидимые и bidi-символы вычищены, табы видны', () {
      const evil = 'ls\u202Egnp.txt\u200B\u2066x\u2069\ty';
      final r = classifyRisk('Bash', {'command': evil});
      expect(r.shown, startsWith('lsgnp.txtx→y'));
      expect(r.shown, contains('U+202E'));
      expect(r.level, RiskLevel.catastrophic); // скрытые символы
      expect(r.execCommand, 'lsgnp.txtx y');
      expect(r.onceRule, isNull);
      expect(sanitizeForDisplay('a\u200Fb\u200Ec'), 'abc');
    });
  });

  group('Аудит: файловые инструменты и прочие', () {
    const dirs = ['C:\\ai'];

    test('Read/Edit: правило только с путём, без *', () {
      final r = classifyRisk('Read', {'file_path': 'C:\\ai\\a b\\c.txt'},
          studioDirs: dirs);
      expect(r.onceRule, 'Read(//c/ai/a b/c.txt)');
      expect(r.alwaysRule, 'Read(//c/ai/a b/c.txt)');
      final e = classifyRisk('Write', {'file_path': 'C:\\ai\\x.txt'},
          studioDirs: dirs);
      expect(e.onceRule, 'Edit(//c/ai/x.txt)');
      expect(e.alwaysRule, 'Edit(//c/ai/x.txt)');
      for (final tool in ['Read', 'Glob', 'Grep', 'Edit', 'NotebookEdit']) {
        final x = classifyRisk(tool, {'file_path': 'C:\\ai\\f'},
            studioDirs: dirs);
        for (final rule in [x.onceRule, x.alwaysRule]) {
          expect(rule, isNotNull);
          expect(rule, contains('('));
          expect(rule, isNot(contains('*')));
        }
      }
      // подстановки и .. в пути: правила со звёздочкой не бывает
      final star = classifyRisk('Read', {'file_path': 'C:\\ai\\*.txt'},
          studioDirs: dirs);
      expect(star.onceRule, isNull);
      expect(star.alwaysRule, isNull);
      final dots = classifyRisk('Read', {'file_path': 'C:\\ai\\..\\x\\a'},
          studioDirs: dirs);
      expect(dots.level, RiskLevel.dangerous);
      expect(dots.onceRule, 'Read(//c/x/a)');
      expect(dots.alwaysRule, isNull);
      // путь без подходящих папок: правила нет
      final rel = classifyRisk('Read', {'file_path': 'a.txt'});
      expect(rel.onceRule, isNull);
    });

    test('голые имена инструментов не принимаются', () {
      for (final r in ['Read', 'Write', 'Edit', 'Glob', 'Grep', 'Bash', 'WebFetch', 'NotebookEdit']) {
        expect(isSafeAnyRule(r), isFalse, reason: r);
        expect(isSafeExactRule(r), isFalse, reason: r);
        expect(isSafeOnceRule(r), isFalse, reason: r);
      }
      expect(isSafeAnyRule('WebSearch'), isFalse);
      expect(isSafeOnceRule('WebSearch'), isTrue);
      expect(isSafeAnyRule('Read(//c/ai/a.txt)'), isTrue);
      expect(isSafeAnyRule('Edit(//c/ai/a.txt)'), isTrue);
      expect(isSafeAnyRule('Read(//c/ai/*.txt)'), isFalse);
      expect(isSafeAnyRule('Read(//c/ai/../x)'), isFalse);
      expect(isSafeAnyRule('Read(//c/Users/me/.ssh/id_rsa)'), isFalse);
      expect(isSafeAnyRule('Read(/ai/a.txt)'), isFalse);
    });

    test('WebFetch: только по домену; WebSearch: один раз', () {
      final w = classifyRisk('WebFetch', {'url': 'https://pub.dev/x'});
      expect(w.onceRule, 'WebFetch(domain:pub.dev)');
      expect(w.alwaysRule, 'WebFetch(domain:pub.dev)');
      final bad = classifyRisk('WebFetch', {'url': 'not a url'});
      expect(bad.onceRule, isNull);
      expect(bad.alwaysRule, isNull);
      expect(isSafeOnceRule('WebFetch'), isFalse);
      final s = classifyRisk('WebSearch', {'query': 'x'});
      expect(s.onceRule, 'WebSearch');
      expect(s.alwaysRule, isNull);
    });

    test('Task, mcp__*, неизвестные: JSON ввода, «Всегда» нет', () {
      for (final tool in ['Task', 'mcp__srv__do-it', 'Strange']) {
        final r = classifyRisk(tool, {'a': 'привет'});
        expect(r.shown, contains('"a":"привет"'));
        expect(r.alwaysRule, isNull);
        expect(r.onceRule, tool);
      }
      final long = classifyRisk('Task', {'p': 'x' * 3000});
      expect(long.shown, contains('показано не полностью'));
      expect(long.shown.length, lessThan(1700));
      final short = classifyRisk('Task', {'p': 'x'});
      expect(short.shown, isNot(contains('показано не полностью')));
    });

    test('state.json: отбрасываются голые инструменты и шаблоны', () async {
      final storage = MemoryStorage(state: {
        'projects': {
          'alpha': {
            'allowedTools': [
              'Read',
              'Edit',
              'Write',
              'Bash',
              'WebSearch',
              'Task',
              'Bash(cat *)',
              'Bash(git *)',
              'Bash(npm install left-pad*)',
              'Bash(winget install --id Git.Git*)',
              'Bash(python scripts/x.py)',
              'Bash(git status)',
              'Bash(winget install --id Git.Git -e)',
              'Read(//c/ai/a.txt)',
              'WebFetch(domain:pub.dev)',
            ]
          }
        }
      });
      final s = StateRepo(storage);
      await s.load();
      expect(s.allowedTools('alpha'), [
        'Bash(git status)',
        'Read(//c/ai/a.txt)',
        'WebFetch(domain:pub.dev)',
      ]);
    });
  });

  group('Аудит: папка данных AI Studio', () {
    const data = 'C:\\Users\\d\\AppData\\Roaming\\pult-studii';
    setUp(() => studioDataDir = data);
    tearDown(() => studioDataDir = '');

    test('--disallowedTools: Write/Edit на папку данных', () {
      final a = ClaudeRunner.buildArgs(prompt: 'x', allowedTools: const []);
      expect(a, contains('Write(C:/Users/d/AppData/Roaming/pult-studii/**)'));
      expect(a, contains('Edit(C:/Users/d/AppData/Roaming/pult-studii/**)'));
      expect(a, contains('Write(//c/Users/d/AppData/Roaming/pult-studii/**)'));
      expect(a, contains('Edit(//c/Users/d/AppData/Roaming/pult-studii/**)'));
      final i = a.indexOf('--allowedTools');
      expect(a.indexOf('Write(C:/Users/d/AppData/Roaming/pult-studii/**)'),
          lessThan(i));
      studioDataDir = '';
      final b = ClaudeRunner.buildArgs(prompt: 'x', allowedTools: const []);
      expect(b.where((x) => x.startsWith('Write(')), isEmpty);
    });

    test('Bash с этим путём — катастрофа', () {
      for (final c in [
        'type $data\\state.json',
        'type C:/Users/d/AppData/Roaming/pult-studii/state.json',
        'type %APPDATA%\\pult-studii\\state.json',
        'del $data\\usage.json',
      ]) {
        expect(classifyRisk('Bash', {'command': c}, studioDirs: const ['C:\\ai']).level,
            RiskLevel.catastrophic,
            reason: c);
      }
    });

    test('запись файла туда — запрет без правила; вложения читать можно', () {
      const dirs = ['C:\\ai', '$data\\attachments\\alpha'];
      final w = classifyRisk('Write', {'file_path': '$data\\state.json'},
          studioDirs: dirs);
      expect(w.level, RiskLevel.catastrophic);
      expect(w.onceRule, isNull);
      expect(w.alwaysRule, isNull);
      final e = classifyRisk('Edit', {'file_path': '$data\\attachments\\alpha\\a.txt'},
          studioDirs: dirs);
      expect(e.level, RiskLevel.catastrophic);
      final r = classifyRisk('Read', {'file_path': '$data\\attachments\\alpha\\a.png'},
          studioDirs: dirs);
      expect(r.level, RiskLevel.normal);
      expect(r.onceRule, 'Read(//c/Users/d/AppData/Roaming/pult-studii/attachments/alpha/a.png)');
      expect(r.alwaysRule, isNull);
      expect(isSafeOnceRule(r.onceRule!), isTrue);
      final s = classifyRisk('Read', {'file_path': '$data\\state.json'},
          studioDirs: dirs);
      expect(s.level, RiskLevel.catastrophic); // читать данные студии тоже нельзя
      expect(s.onceRule, isNull);
      expect(s.alwaysRule, isNull);
      expect(isSafeAnyRule('Edit(//c/Users/d/AppData/Roaming/pult-studii/x)'),
          isFalse);
    });
  });

  group('Аудит: запуск', () {
    test('.cmd: аргументы с опасными символами отклоняются', () {
      expect(RealProcessRunner.scriptArgsProblem('C:\\n\\claude.cmd', ['a&b']),
          isNotNull);
      for (final bad in ['a|b', 'a<b', 'a>b', 'a^b', '%x%', 'a"b', "a'b", 'a`b', 'a!b', 'a\nb']) {
        expect(RealProcessRunner.scriptArgsProblem('claude.cmd', [bad]),
            isNotNull,
            reason: bad);
      }
      expect(
          RealProcessRunner.scriptArgsProblem('claude.cmd',
              ['--allowedTools', 'Bash(git status *)', 'Read(//c/a/b)']),
          isNull);
      // .exe — без ограничений
      expect(RealProcessRunner.scriptArgsProblem('claude.exe', ['a&b']), isNull);
      expect(hasCmdInjection('a&b'), isTrue);
      expect(hasCmdInjection('abc'), isFalse);
    });

    test('базовые --allowedTools узкие', () {
      const base = ClaudeRunner.defaultAllowedTools;
      for (final bad in [
        'Bash(python *)',
        'Bash(python3 *)',
        'Bash(node *)',
        'Bash(npm *)',
        'Bash(flutter *)',
        'Bash(dart *)',
        'Bash(git *)',
        'Bash(gh *)',
      ]) {
        expect(base, isNot(contains(bad)), reason: bad);
      }
      expect(base, containsAll([
        'Bash(python scripts/ci_status.py)',
        'Bash(py scripts/lessons.py)',
        'Bash(git status)',
        'Bash(git pull --ff-only)',
        'Bash(git merge --no-edit origin/main)',
        'Bash(gh run list)',
        'Bash(gh pr list)',
        'Bash(flutter pub get)',
        'Bash(dart format .)',
        'Bash(npm run build)',
      ]));
      // звезда — только в тексте сообщения коммита
      expect(base.where((r) => r.contains('*')).toList(),
          ['Bash(git commit -m *)', 'Bash(git commit -qm *)']);
      expect(base.where((r) => r.contains('push')), isEmpty);
      expect(ClaudeRunner.pushRules('alpha'),
          ['Bash(git push origin alpha)', 'Bash(git push -u origin alpha)']);
      expect(ClaudeRunner.pushRules('a b'), isEmpty);
      expect(ClaudeRunner.pushRules('-f'), isEmpty);
      expect(ClaudeRunner.pushRules(null), isEmpty);
      for (final r in ClaudeRunner.pushRules('x')) {
        expect(r, isNot(contains('*')));
      }
    });

    test('катастрофический список расширен', () {
      for (final p in [
        'Bash(git push * --force*)',
        'Bash(git push * -f*)',
        'Bash(git push --force*)',
        'Bash(git push -f*)',
        'Bash(git push * +*)',
        'Bash(git push --mirror*)',
        'Bash(git push --delete*)',
        'Bash(git push * --delete*)',
        'Bash(git clean*)',
        'Bash(git reset --hard*)',
        'Bash(gh repo delete*)',
        'Bash(gh release delete*)',
        'Bash(gh api * -X DELETE*)',
        'Bash(gh api * --method DELETE*)',
        'Bash(gh auth*)',
        'Bash(gh secret*)',
        'Bash(format*)',
        'Bash(reg add*)',
        'Bash(git * --output*)',
        'Bash(git * --no-index*)',
        'Bash(git * --upload-pack*)',
        'Bash(git * --receive-pack*)',
        'Bash(git * -c *)',
        'Bash(git branch * -D*)',
        'Bash(git branch -D*)',
        'Bash(git checkout -f*)',
        'Bash(git checkout * -f*)',
        'Bash(git switch --discard*)',
        'Bash(git switch * --discard*)',
        'Bash(gh run download * -D*)',
        'Bash(gh run download * --dir*)',
      ]) {
        expect(catastrophicToolPatterns, contains(p), reason: p);
      }
    });
  });
  group('Повторный аудит: слитные флаги, приставки, git, инверсия', () {
    const dirs = ['C:\\ai', 'C:\\ai-studio-wt'];
    RiskLevel lvl(String c, {List<String> d = dirs}) =>
        classifyRisk('Bash', {'command': c}, studioDirs: d).level;

    test('слитные флаги cmd: shutdown/s/t, format/fs:, rd/s/q, del/f/s/q', () {
      for (final c in [
        'shutdown/s/t 0',
        'SHUTDOWN/S/T 0',
        'shutdown.exe/s/t 0',
        'format/fs:ntfs d:',
        'format/y d:',
        'rd/s/q x',
        'rd/s/q C:\\x',
        'del/f/s/q C:\\x',
        'echo a & format/y d:',
        'x & shutdown/s/t 0',
        'dir && rd/s/q C:\\x',
      ]) {
        expect(lvl(c), RiskLevel.catastrophic, reason: c);
        expect(decideCommand(c).dangerous, isTrue, reason: c);
      }
      // без пути вне студии и без шаблона — «опасно»
      expect(lvl('del/f/q x'), RiskLevel.dangerous);
      expect(lvl('del/f/s/q x', d: dirs), RiskLevel.dangerous);
      expect(lvl('del/f/s/q x', d: const []), RiskLevel.catastrophic);
      expect(matchingCatastrophic('Bash', {'command': 'shutdown/s/t 0'}),
          contains('Bash(shutdown*)'));
      expect(matchingCatastrophic('Bash', {'command': 'format/y d:'}),
          contains('Bash(format*)'));
    });

    test('части флагов /q/s и /f/s/q разбираются', () {
      expect(lvl('rd /q/s C:\\x'), RiskLevel.catastrophic);
      expect(lvl('del /q/s C:\\x'), RiskLevel.catastrophic);
      expect(lvl('del /f/s/q C:\\x'), RiskLevel.catastrophic);
      expect(lvl('del /f/q C:\\x'), RiskLevel.dangerous); // без рекурсии
      expect(lvl('del /f/q x'), RiskLevel.dangerous);
    });

    test('приставки: X=…, timeout, nice, start /b, call, if, @', () {
      for (final c in [
        'FOO=1 rm -rf /c/Users/x',
        'A=1 B=2 rm -rf /c/Users/x',
        'timeout 5 rm -rf /c/x',
        'nice -n 10 rm -rf /c/x',
        'start /b rm -rf /c/x',
        'call rm -rf /c/x',
        '@rm -rf /c/x',
        'if exist x rm -rf /c/x',
        'if not exist x del /s y',
        'for %i in (a) do rm -rf /c/x',
        'echo a & timeout 5 format d:',
      ]) {
        expect(lvl(c), RiskLevel.catastrophic, reason: c);
      }
      // удалитель в любой позиции — минимум «опасно»
      expect(lvl('if exist x del /q y'), RiskLevel.dangerous);
      expect(lvl('FOO=1 del x'), RiskLevel.catastrophic); // нечистая («=»)
      expect(lvl('timeout 5 shutdown /s'), RiskLevel.catastrophic);
      expect(lvl('foo bar rm x'), RiskLevel.dangerous);
      // безобидное слово «format» в известной команде — не тревога
      expect(lvl('dart format .'), RiskLevel.normal);
      expect(lvl('git commit -m format the code'), RiskLevel.normal);
      expect(lvl('echo rm'), RiskLevel.normal);
    });

    test('git: опасные флаги', () {
      for (final c in [
        r'git diff --output=C:\x',
        'git log --output=x',
        'git diff --no-index a b',
        'git fetch --upload-pack=calc',
        'git fetch --receive-pack=calc',
        'git -c core.pager=calc status',
        'git log -c x',
        'git branch -D x',
        'git branch foo -D',
        'git checkout -f main',
        'git checkout main -f',
        'git switch --discard-changes main',
        'git switch main --discard-changes',
        'gh run download 1 -D out',
        'gh run download 1 --dir out',
        'git commit -m x --amend',
        'git commit -m x --no-verify',
        'git switch -c new',
        'git -C x status',
      ]) {
        expect(lvl(c), RiskLevel.catastrophic, reason: c);
      }
      for (final c in [
        'git commit --amend',
        'git commit -e',
        'git checkout .',
        'git checkout -- x',
        'git diff --ext-diff',
        'git fetch ext::calc',
        'git fetch https://x.y/z',
        'git pull git@x.y:z',
        'git add -f x',
        'git worktree remove x',
        'git push origin alpha',
        'git clone x',
      ]) {
        expect(lvl(c), RiskLevel.dangerous, reason: c);
      }
      for (final c in [
        'git status',
        'git diff',
        'git diff --stat',
        'git log --oneline -20',
        'git add -A',
        'git add .',
        'git commit -m x',
        'git commit -qm x',
        'git commit -am x',
        'git commit -m fix the bug',
        'git fetch origin',
        'git pull --ff-only',
        'git merge --no-edit origin/main',
        'git switch main',
        'git checkout main',
        'git branch',
        'git branch --show-current',
        'git branch -a',
        'git worktree list',
        'git show HEAD~1',
        'gh run list --limit 5',
        'gh run view 5',
        'gh pr list',
        'gh pr view 3',
        'flutter pub get',
        'dart test',
        'npm test',
        'find . -name x',
        'head -n 5 x',
        'tail x',
        'wc -l x',
        'pwd',
        'cd build',
        'tree',
        'where git',
        'findstr x y',
        'python3 scripts/ci_status.py',
        'py scripts/lessons.py',
      ]) {
        expect(lvl(c), RiskLevel.normal, reason: c);
      }
    });

    test('git/gh: структурные обходы — катастрофа', () {
      for (final c in [
        'git -C . push --force origin main',
        'git --no-pager push -f',
        'git -C . reset --hard',
        'git -C . clean -fdx',
        'git --git-dir=x reset --hard',
        'git -p status',
        'git push -uf origin main',
        'git push origin +main',
        'git push origin :main',
        'git push origin HEAD:main',
        'git push --prune origin',
        'git push --forc origin main',
        'git push -d origin x',
        'git reset --merge',
        'git reset --keep HEAD~1',
        'git clean -n',
        'git checkout -f main',
        'git checkout --force main',
        'git switch --discard-changes main',
        'git branch -D x',
        'git branch -Df x',
        'git branch --delete x',
        'git branch -M new',
        'git branch -m new',
        'git branch -f x HEAD',
        'git stash drop',
        'git stash clear',
        'git reflog expire --all',
        'git gc --prune=now',
        'git update-ref -d refs/heads/x',
        'git filter-branch --all',
        'git filter-repo --path x',
        'gh api repos/x/y -XDELETE',
        'gh api repos/x/y -X PUT',
        'gh api repos/x/y --method=delete',
        'gh api repos/x/y --method PATCH',
        'gh api repos/x/y -f a=b',
        'gh api repos/x/y -F a=b',
        'gh api repos/x/y --field a=b',
        'gh api repos/x/y --raw-field a=b',
        'gh api repos/x/y --input f.json',
        'gh repo archive x',
        'gh repo rename y',
        'gh repo edit x',
        'gh release delete v1',
        'gh secret list',
        'gh auth status',
        'gh ssh-key list',
        'gh gpg-key list',
      ]) {
        expect(lvl(c), RiskLevel.catastrophic, reason: c);
      }
      for (final c in [
        'git push origin pult-studii',
        'git push -u origin pult-studii',
        'gh api repos/x/y',
        'gh api repos/x/y -X GET',
        'gh api repos/x/y --method=get',
      ]) {
        expect(lvl(c), isNot(RiskLevel.catastrophic), reason: c);
      }
    });

    test('инверсия: всё незнакомое — «опасно», «Всегда» нет', () {
      for (final c in [
        'setx PATH x',
        'mkdir out',
        'copy a b',
        'flutter run',
        'flutter pub add x',
        'flutter build windows',
        'dart run',
        'dart pub get',
        'npm run foo',
        'npm install x',
        'gh run download 5',
        'gh api repos/a/b',
        'find . -delete',
        'find . -exec x',
        'python scripts/merge_pr.py',
        'python scripts/new_project.py',
        'python scripts/status.py --x',
        'winget install x',
      ]) {
        final r = classifyRisk('Bash', {'command': c}, studioDirs: dirs);
        expect(r.level, RiskLevel.dangerous, reason: c);
        expect(r.alwaysRule, isNull, reason: c);
      }
    });

    test('cmd-ветка: максимум по частям, незнакомая часть — «опасно»', () {
      expect(lvl('ls && cat x'), RiskLevel.normal);
      expect(lvl('ls && setx a b'), RiskLevel.dangerous);
      expect(lvl('ls && format d:'), RiskLevel.catastrophic);
      expect(lvl('git status | findstr x'), RiskLevel.normal);
      expect(lvl('git status | tool x'), RiskLevel.dangerous);
      final r = classifyRisk('Bash', {'command': 'ls && setx a b'});
      expect(r.execCommand, 'ls && setx a b');
    });

    test('кавычки: не выполняем, отказ в плитке; runCommand тоже', () async {
      for (final c in ['echo "a"', 'git commit -m "x"', 'format "d:"']) {
        final r = classifyRisk('Bash', {'command': c}, studioDirs: dirs);
        expect(r.execCommand, isNull, reason: c);
        expect(r.onceRule, isNull, reason: c);
        expect(r.refusal, isNotNull, reason: c);
      }
      final proc = FakeProc((exe, args, cwd) => const ProcResult(0, 'ok'));
      final runner = ClaudeRunner(proc);
      expect(await runner.runCommand('echo "a"', cwd: 'C:\\ai'),
          quotesRefusalText);
      expect(proc.runs, isEmpty);
    });

    test('вывод runCommand маскируется', () async {
      final proc = FakeProc((exe, args, cwd) => const ProcResult(
          0, 'ключ ghp_abcDEF123456 и Bearer abc.def', 'token=XYZ'));
      final out = await ClaudeRunner(proc).runCommand('ls', cwd: 'C:\\ai');
      expect(out, isNot(contains('ghp_')));
      expect(out, isNot(contains('abc.def')));
      expect(out, isNot(contains('XYZ')));
      expect(out, contains('***'));
    });

    test('скрытые символы: NBSP и др. — «опасно», коды в плитке', () {
      for (final ch in [
        '\u00A0', '\u2000', '\u2003', '\u200A', '\u3164', '\u115F', '\u1160', //
        '\u2800', '\u034F', '\uFE00', '\uFE0F', '\u{E0041}', '\u{E007F}',
        '\u200B', '\u202E', '\u202F', '\u205F', '\u3000', '\u1680', '\uFFA0', //
        '\u2065', '\uFFF9', '\uFFFA', '\uFFFB',
      ]) {
        final r = classifyRisk('Bash', {'command': 'git sta${ch}tus'},
            studioDirs: dirs);
        expect(r.level, RiskLevel.catastrophic,
            reason: ch.codeUnits.toString());
        final code = ch.runes.first.toRadixString(16).toUpperCase().padLeft(4, '0');
        expect(r.shown, contains('U+$code'));
        expect(r.onceRule, isNull);
      }
      // NBSP по краям тоже виден
      final edge = classifyRisk('Bash', {'command': 'git status\u00A0'});
      expect(edge.level, RiskLevel.catastrophic);
      expect(edge.shown, contains('U+00A0'));
      expect(hiddenCodes('a\u00A0b\u00A0c\u3164'), 'U+00A0, U+3164');
      expect(hiddenCodes('обычный текст'), isEmpty);
      expect(normalizeCommand('a\u00A0b\u{E0041}'), 'ab');
      expect(sanitizeForDisplay('x\u3164y\uFE0F'), 'xy');
    });

    test('Task и mcp__*: «опасно», один раз с галочкой, «Всегда» нет', () {
      for (final tool in ['Task', 'mcp__srv__do-it']) {
        final r = classifyRisk(tool, {'a': 1});
        expect(r.level, RiskLevel.dangerous, reason: tool);
        expect(r.alwaysRule, isNull, reason: tool);
        expect(r.why, isNotEmpty);
      }
    });

    test('winget: «Всегда» нельзя', () {
      final r = parseInstall('winget install --id Git.Git -e')!;
      expect(r.canAlways, isFalse);
      expect(isSafeAnyRule(r.rule), isFalse);
      expect(isSafeOnceRule(r.rule), isTrue);
    });
  });

  group('Повторный аудит: реальные пути (резолвер)', () {
    const data = 'C:\\Users\\Damir\\AppData\\Roaming\\pult-studii';
    const dirs = ['C:\\ai'];
    final orig = pathResolver;
    // 8.3-имя и junction D:\link — псевдонимы настоящих папок
    String fake(String p) => p
        .toLowerCase()
        .replaceAll('damir~1', 'damir')
        .replaceFirst(r'd:\link', data.toLowerCase());

    setUp(() {
      studioDataDir = data;
      pathResolver = fake;
    });
    tearDown(() {
      studioDataDir = '';
      pathResolver = orig;
    });

    test('isPathInside: внедряемый резолвер', () {
      expect(isPathInside(r'C:\a\b', r'C:\a', resolve: (p) => p), isTrue);
      expect(isPathInside(r'C:\ab', r'C:\a', resolve: (p) => p), isFalse);
      expect(isPathInside(r'C:\X~1\f', r'C:\Xyz', resolve: (p) => p), isFalse);
      expect(
          isPathInside(r'C:\X~1\f', r'C:\Xyz',
              resolve: (p) => p.replaceAll('X~1', 'Xyz')),
          isTrue);
      // резолвер упал — как есть
      expect(isPathInside(r'C:\x', r'C:\y', resolve: (p) => throw 'x'),
          isFalse);
      expect(isPathInside(r'C:\a', '', resolve: (p) => p), isFalse);
    });

    test('Bash: путь к данным через 8.3-имя — катастрофа', () {
      for (final c in [
        r'type C:\Users\DAMIR~1\AppData\Roaming\pult-studii\state.json',
        r'type D:\link\state.json',
        r'type D:\link\sub\..\state.json',
        r'type C:\Users\DAMIR~1\x\..\y',
      ]) {
        final l = classifyRisk('Bash', {'command': c}, studioDirs: dirs).level;
        expect(l.index, greaterThanOrEqualTo(RiskLevel.dangerous.index),
            reason: c);
      }
      expect(
          classifyRisk('Bash',
                  {'command': r'type C:\Users\DAMIR~1\AppData\Roaming\pult-studii\state.json'},
                  studioDirs: dirs)
              .level,
          RiskLevel.catastrophic);
      expect(
          classifyRisk('Bash', {'command': r'type D:\link\state.json'},
                  studioDirs: dirs)
              .level,
          RiskLevel.catastrophic);
      // вложения читать можно (опасно из-за пути вне студии, но не катастрофа)
      expect(
          classifyRisk('Bash',
                  {'command': r'type D:\link\attachments\alpha\a.txt'},
                  studioDirs: dirs)
              .level,
          RiskLevel.dangerous);
    });

    test('файловые инструменты: данные через псевдоним', () {
      final w = classifyRisk(
          'Write', {'file_path': r'C:\Users\DAMIR~1\AppData\Roaming\pult-studii\state.json'},
          studioDirs: dirs);
      expect(w.level, RiskLevel.catastrophic);
      final r = classifyRisk('Read', {'file_path': r'D:\link\state.json'},
          studioDirs: dirs);
      expect(r.level, RiskLevel.catastrophic);
      // папка студии через 8.3-имя тоже считается «внутри»
      pathResolver = (p) => p.toLowerCase().replaceAll('ai~1', 'ai');
      final ok = classifyRisk('Write', {'file_path': r'C:\AI~1\a.txt'},
          studioDirs: dirs);
      expect(ok.level, RiskLevel.dangerous); // 8.3-имя — минимум «опасно»
    });

    test('8.3-имена и \$/% в пути — минимум «опасно»', () {
      pathResolver = (p) => p;
      for (final tool in ['Read', 'Write', 'Edit']) {
        for (final path in [
          r'C:\ai\PROGRA~1\a.txt',
          r'C:\ai\a$b.txt',
          r'C:\ai\a%b.txt',
        ]) {
          final r = classifyRisk(tool, {'file_path': path}, studioDirs: dirs);
          expect(r.level, RiskLevel.dangerous, reason: '$tool $path');
          expect(r.alwaysRule, isNull);
        }
      }
      for (final c in [
        r'type C:\ai\PROGRA~1\a.txt',
        r'cat C:\ai\a$b.txt',
        r'type C:\ai\a%b.txt',
      ]) {
        // нечистая команда (`~`, `$`, `%`) — «катастрофа», не «опасно»
        expect(classifyRisk('Bash', {'command': c}, studioDirs: dirs).level,
            RiskLevel.catastrophic,
            reason: c);
      }
      // не путь: ревизия — без тревоги (нечистая, но обычная)
      expect(
          classifyRisk('Bash', {'command': 'git diff HEAD~1'}, studioDirs: dirs)
              .level,
          RiskLevel.normal);
      // флаг git не из белого списка + нечистая запись («%») — катастрофа
      expect(
          classifyRisk('Bash', {'command': 'git log --format=%h'},
                  studioDirs: dirs)
              .level,
          RiskLevel.catastrophic);
    });
  });

  group('Структурное правило: нечистые команды', () {
    const dirs = ['C:\\ai', 'C:\\ai-studio-wt'];
    RiskLevel lvl(String c, {List<String> d = dirs}) =>
        classifyRisk('Bash', {'command': c}, studioDirs: d).level;

    test('маскировка — катастрофа', () {
      for (final c in [
        r'r\m -rf /c/Users/x',
        r'g\it push -f origin main',
        r'rd,/s,/q,c:\Users',
        r'rd;/s;/q;c:\Users',
        'shutdown,/s,/t,0',
        'format,d:,/y',
        '%X:~0,0%format d: /y',
        '%ComSpec% /c x',
        'powershell Format-Volume -DriveLetter D',
        'git sta\u202Ftus',
        'git\u3000status',
        r'git commit -m $(calc)',
        r'del /q c:\Users\x\Documents\*',
        r'robocopy C:\ai D:\x /mir',
        r'copy a ..\..\x',
        r'echo a > ..\x',
        r'Clear-Disk -Number 1',
        r'powershell Remove-Partition -DriveLetter D',
      ]) {
        expect(lvl(c), RiskLevel.catastrophic, reason: c);
      }
    });

    test('чистые команды', () {
      for (final c in ['ls build', 'git status', 'flutter test']) {
        expect(lvl(c), RiskLevel.normal, reason: c);
      }
      expect(lvl('setx PATH x'), RiskLevel.dangerous);
      expect(lvl('git pull --ff-only'), RiskLevel.normal);
    });

    test('git: флаг не из белого списка — минимум «опасно»', () {
      expect(lvl('git log --graph'), RiskLevel.dangerous);
      expect(lvl('git status -s'), RiskLevel.dangerous);
      expect(lvl('git fetch --prune'), RiskLevel.dangerous);
      expect(lvl('git log --oneline -20'), RiskLevel.normal);
    });

    test('новые шаблоны отказа для git commit', () {
      for (final p in [
        r'Bash(git commit*$(*)',
        'Bash(git commit*`*)',
        'Bash(git commit*;*)',
        'Bash(git commit*&*)',
        'Bash(git commit*|*)',
        'Bash(git commit*>*)',
      ]) {
        expect(catastrophicToolPatterns, contains(p), reason: p);
      }
      expect(
          matchingCatastrophic('Bash', {'command': r'git commit -m $(calc)'}),
          contains(r'Bash(git commit*$(*)'));
      // шаблоны с & | > не мешают запуску .cmd
      for (final p in catastrophicToolPatterns) {
        expect(RealProcessRunner.scriptArgsProblem('claude.cmd', [p]), isNull,
            reason: p);
      }
    });
  });
}
