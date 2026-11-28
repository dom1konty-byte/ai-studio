// Версия 1.5: уровни доступа директора.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pult_studii/app/app.dart';
import 'package:pult_studii/models/models.dart';
import 'package:pult_studii/models/safety.dart';
import 'package:pult_studii/services/app_storage.dart';
import 'package:pult_studii/services/claude_runner.dart';
import 'package:pult_studii/services/git_service.dart';
import 'package:pult_studii/services/process_runner.dart';
import 'package:pult_studii/services/remote_control.dart';
import 'package:pult_studii/state/app_controller.dart';
import 'package:pult_studii/state/chat_controller.dart';

import 'fakes.dart';

const _alphaReadme = '''
| Имя | Папка | Тип | Этап | Ветка | Создан |
|---|---|---|---|---|---|
| Альфа | [`alpha`](alpha/) | Сайт | Разработка | `alpha` | 2026-11-01 |
''';

const _sid = '11111111-2222-3333-4444-555555555555';
const _init = '{"type":"system","subtype":"init","session_id":"$_sid"}';
const _resultInstall =
    '{"type":"result","subtype":"success","is_error":false,"result":"Нужен Git","session_id":"$_sid","permission_denials":[{"tool_name":"Bash","tool_input":{"command":"winget install --id Git.Git -e"}}]}';
const _resultOk =
    '{"type":"result","subtype":"success","is_error":false,"result":"ok","session_id":"$_sid"}';

final _wt = p.join(p.dirname('C:\\ai'), 'ai-studio-wt', 'alpha');

ProcResult _handler(String exe, List<String> args, String? cwd) {
  final k = args.join(' ');
  if (args.length == 1 && args.first == '--version') {
    return ProcResult(0, '$exe version 1.0\n');
  }
  if (k == 'auth status') return const ProcResult(0);
  if (k == 'remote get-url origin') {
    return const ProcResult(0, 'https://github.com/dom/ai-studio.git\n');
  }
  if (k.startsWith('branch -r')) {
    return const ProcResult(0, 'origin/main\norigin/alpha\n');
  }
  if (k == 'show origin/main:projects/README.md') {
    return const ProcResult(0, sampleReadme);
  }
  if (k == 'show origin/alpha:projects/README.md') {
    return const ProcResult(0, _alphaReadme);
  }
  if (k.startsWith('show ')) return const ProcResult(128, '', 'fatal');
  if (k == 'branch --show-current') return const ProcResult(0, 'alpha\n');
  if (k.startsWith('rev-parse --verify --quiet origin/')) {
    return const ProcResult(0, 'fff0000\n');
  }
  if (k.startsWith('api ')) {
    return const ProcResult(1, '', 'gh: Not Found (HTTP 404)');
  }
  return const ProcResult(0);
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 20; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

Future<(ChatController, FakeProc, StateRepo)> _makeChat() async {
  final storage = MemoryStorage(
    state: {'repoPath': 'C:\\ai'},
    readme: sampleReadme,
  );
  final proc = FakeProc((exe, args, cwd) {
    final k = args.join(' ');
    if (k == 'worktree list --porcelain') {
      return ProcResult(
          0,
          'worktree C:\\ai\nHEAD aaa\nbranch refs/heads/ai-office\n\n'
          'worktree $_wt\nHEAD bbb\nbranch refs/heads/alpha\n\n');
    }
    if (k == 'rev-parse HEAD') return const ProcResult(0, 'eee0000\n');
    if (k == 'rev-parse --verify --quiet origin/alpha') {
      return const ProcResult(0, 'fff0000\n');
    }
    return const ProcResult(0);
  });
  final state = StateRepo(storage);
  await state.load();
  final git = GitService(proc, storage)..repoPath = 'C:\\ai';
  final chat = ChatController(
    slug: 'alpha',
    title: 'Альфа',
    rc: RemoteControl(proc),
    git: git,
    claude: ClaudeRunner(proc),
    state: state,
    storage: storage,
    onTurnDone: () async {},
  );
  await chat.open();
  return (chat, proc, state);
}

Future<(AppController, MemoryStorage)> _startApp(
  WidgetTester tester,
  Size size, {
  Map<String, dynamic>? extra,
  DateTime Function()? clock,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final storage = MemoryStorage(
      state: {'repoPath': 'C:\\ai-studio', ...?extra}, readme: _alphaReadme);
  final controller = AppController(
      proc: FakeProc(_handler),
      storage: storage,
      downloadsDir: 'C:\\Downloads',
      autoRefresh: null,
      accessEvery: null,
      clock: clock);
  await tester.pumpWidget(RubkaApp(controller: controller));
  controller.init();
  await _settle(tester);
  return (controller, storage);
}

void main() {
  group('parseInstall', () {
    test('проходят команды из белого списка', () {
      for (final c in [
        'winget install --id Git.Git -e',
        'winget install Git.Git --silent --scope user',
        'npm i left-pad',
        'npm install -g @scope/pkg@1.2.3',
        'npx create-foo',
        'npx --yes create-foo',
        'py -m pip install requests',
        'pip install requests==2.0 --user',
        'python -m pip install -U requests',
        'flutter pub add http',
        'flutter pub get',
        'dart pub upgrade',
      ]) {
        expect(parseInstall(c), isNotNull, reason: c);
      }
    });

    test('не проходят составные, кавычки, адреса, пути, лишние флаги', () {
      for (final c in [
        'winget install x && del /s c:',
        'winget install x; del y',
        'winget install x | more',
        'winget install "x"',
        "winget install 'x'",
        'winget install x > out.txt',
        'winget install x < in.txt',
        'winget install x\nrm -rf y',
        'winget install --id Git.Git --source evil',
        'winget install --scope machine x',
        'npm install http://evil.com/x.tgz',
        'npm install git:evil/x',
        'npm install file:../x',
        'npm install ./local',
        'npm install --foo x',
        'npx create-foo --evil',
        'pip install -r req.txt',
        'pip install --index-url http://x y',
        'pip install C:\\x\\y.whl',
        'python -m pip install https://x/y.whl',
        'flutter pub add ../path',
        'flutter pub get extra',
        'dart pub add',
        'rm -rf build',
        'curl http://x',
        '',
      ]) {
        expect(parseInstall(c), isNull, reason: c);
      }
    });

    test('правило: точное, проходит проверку', () {
      final r = parseInstall('winget  install --id Git.Git')!;
      expect(r.command, 'winget install --id Git.Git');
      expect(r.rule, 'Bash(winget install --id Git.Git*)');
      expect(r.what, 'Git.Git');
      expect(isSafeInstallRule(r.rule), isTrue);
      expect(isSafeInstallRule('Bash(rm *)'), isFalse);
      expect(isSafeInstallRule('Bash(winget install x && del y*)'), isFalse);
      expect(isSafeInstallRule('Bash(winget install *)'), isFalse);
    });
  });

  group('StateRepo: уровень доступа', () {
    final now = DateTime(2026, 11, 28, 12);

    Future<StateRepo> repo(Map<String, dynamic> s) async {
      final r = StateRepo(MemoryStorage(state: s), () => now);
      await r.load();
      return r;
    }

    test('нет поля после обновления -> install', () async {
      final r = await repo({});
      expect(r.accessLevel, AccessLevel.install);
      expect(r.fullUntil, isNull);
    });

    test('мусор -> install; normal читается', () async {
      expect((await repo({'accessLevel': 'root'})).accessLevel,
          AccessLevel.install);
      expect((await repo({'accessLevel': 'normal'})).accessLevel,
          AccessLevel.normal);
    });

    test('full без срока или с истёкшим сроком -> install', () async {
      expect((await repo({'accessLevel': 'full'})).accessLevel,
          AccessLevel.install);
      final past = now.subtract(const Duration(minutes: 1));
      final r = await repo(
          {'accessLevel': 'full', 'fullUntil': past.toIso8601String()});
      expect(r.accessLevel, AccessLevel.install);
      expect(r.fullExpired, isTrue);
    });

    test('full со сроком в будущем действует', () async {
      final next = now.add(const Duration(hours: 1));
      final r = await repo(
          {'accessLevel': 'full', 'fullUntil': next.toIso8601String()});
      expect(r.accessLevel, AccessLevel.full);
      expect(r.fullUntil, next);
    });
  });

  group('ClaudeRunner.buildArgs', () {
    test('full: bypassPermissions, нет --allowedTools', () {
      final a = ClaudeRunner.buildArgs(
          prompt: 'hi', allowedTools: ['Bash(git *)'], level: AccessLevel.full);
      expect(a, containsAllInOrder(['--permission-mode', 'bypassPermissions']));
      expect(a, isNot(contains('--allowedTools')));
      expect(a, isNot(contains('--dangerously-skip-permissions')));
      expect(a, isNot(contains('acceptEdits')));
      expect(a, contains('--disallowedTools'));
      for (final t in ClaudeRunner.catastrophicTools) {
        expect(a, contains(t));
      }
      expect(a, isNot(contains('Bash(rm *)')));
    });

    test('install и normal: acceptEdits, --allowedTools, запреты', () {
      for (final l in [AccessLevel.install, AccessLevel.normal]) {
        final a = ClaudeRunner.buildArgs(
            prompt: 'hi', allowedTools: ['Bash(git *)'], level: l);
        expect(a, containsAllInOrder(['--permission-mode', 'acceptEdits']));
        expect(a, contains('--allowedTools'));
        expect(a, contains('--disallowedTools'));
        expect(a, isNot(contains('bypassPermissions')));
      }
    });
  });

  group('плитка установки (контроллер)', () {
    test('install: отказ на установку -> MsgKind.install', () async {
      final (chat, proc, _) = await _makeChat();
      proc.queue.add(FakeRunning([_init, _resultInstall]));
      await chat.send('поставь git');
      final m = chat.messages.last;
      expect(m.kind, MsgKind.install);
      expect(m.install!.what, 'Git.Git');
    });

    test('normal: обычная карточка отказа', () async {
      final (chat, proc, state) = await _makeChat();
      await state.setAccessLevel(AccessLevel.normal);
      proc.queue.add(FakeRunning([_init, _resultInstall]));
      await chat.send('поставь git');
      expect(chat.messages.last.kind, MsgKind.denial);
    });

    test('«Разрешить»: правило только на этот ход', () async {
      final (chat, proc, state) = await _makeChat();
      proc.queue.add(FakeRunning([_init, _resultInstall]));
      await chat.send('поставь git');
      final m = chat.messages.last;
      proc.queue.add(FakeRunning(const [_init, _resultOk]));
      await chat.allowInstallOnce(m);
      expect(proc.started.last,
          contains('Bash(winget install --id Git.Git -e*)'));
      expect(state.allowedTools('alpha'), isEmpty);
      expect(m.resolved, isTrue);
    });

    test('«Всегда»: правило сохраняется', () async {
      final (chat, proc, state) = await _makeChat();
      proc.queue.add(FakeRunning([_init, _resultInstall]));
      await chat.send('поставь git');
      final m = chat.messages.last;
      proc.queue.add(FakeRunning(const [_init, _resultOk]));
      await chat.allowInstallAlways(m);
      expect(state.allowedTools('alpha'),
          ['Bash(winget install --id Git.Git -e*)']);
      expect(proc.started.last,
          contains('Bash(winget install --id Git.Git -e*)'));
    });

    test('«Отказать»: директору уходит текст отказа', () async {
      final (chat, proc, state) = await _makeChat();
      proc.queue.add(FakeRunning([_init, _resultInstall]));
      await chat.send('поставь git');
      final m = chat.messages.last;
      proc.queue.add(FakeRunning(const [_init, _resultOk]));
      await chat.denyInstall(m);
      expect(proc.started.last[2], 'Установку не разрешаю: Git.Git');
      expect(state.allowedTools('alpha'), isEmpty);
      expect(m.resolved, isTrue);
      expect(m.outcome, 'Отказано');
    });

    test('запуск claude на уровне full', () async {
      final (chat, proc, state) = await _makeChat();
      await state.setAccessLevel(AccessLevel.full,
          until: DateTime.now().add(const Duration(hours: 1)));
      proc.queue.add(FakeRunning(const [_init, _resultOk]));
      await chat.send('привет');
      final a = proc.started.single;
      expect(a, contains('bypassPermissions'));
      expect(a, isNot(contains('--allowedTools')));
    });
  });

  group('истечение полного доступа', () {
    test('запуск с уже истёкшим fullUntil -> install и тост', () async {
      final now = DateTime(2026, 11, 28, 12);
      final storage = MemoryStorage(state: {
        'repoPath': 'C:\\ai-studio',
        'accessLevel': 'full',
        'fullUntil':
            now.subtract(const Duration(minutes: 5)).toIso8601String(),
      }, readme: _alphaReadme);
      final c = AppController(
          proc: FakeProc(_handler),
          storage: storage,
          downloadsDir: 'C:\\Downloads',
          autoRefresh: null,
          accessEvery: null,
          clock: () => now);
      final toasts = <String>[];
      final sub = c.toasts.listen(toasts.add);
      await c.init();
      await Future<void>.delayed(Duration.zero);
      expect(c.accessLevel, AccessLevel.install);
      expect(storage.state['accessLevel'], 'install');
      expect(storage.state.containsKey('fullUntil'), isFalse);
      expect(toasts.any((t) => t.contains('Полный доступ закончился')), isTrue);
      await sub.cancel();
      c.dispose();
    });

    test('включили на час -> через час install', () async {
      var now = DateTime(2026, 11, 28, 12);
      final storage = MemoryStorage(
          state: {'repoPath': 'C:\\ai-studio'}, readme: _alphaReadme);
      final c = AppController(
          proc: FakeProc(_handler),
          storage: storage,
          downloadsDir: 'C:\\Downloads',
          autoRefresh: null,
          accessEvery: null,
          clock: () => now);
      await c.init();
      expect(c.accessLevel, AccessLevel.install);
      await c.enableFull(const Duration(hours: 1));
      expect(c.accessLevel, AccessLevel.full);
      expect(c.fullUntil, DateTime(2026, 11, 28, 13));
      await c.checkAccessExpiry();
      expect(c.accessLevel, AccessLevel.full);
      now = DateTime(2026, 11, 28, 13, 0, 1);
      await c.checkAccessExpiry();
      expect(c.accessLevel, AccessLevel.install);
      expect(storage.state['accessLevel'], 'install');
      c.dispose();
    });
  });

  group('интерфейс на 960x600', () {
    testWidgets('плитка установки: три кнопки, без переполнения',
        (tester) async {
      final (c, _) = await _startApp(tester, const Size(960, 600));
      await tester.tap(find.byKey(const Key('project-alpha')));
      await _settle(tester);
      final chat = c.chats['alpha']!;
      final proc = c.proc as FakeProc;
      proc.queue.add(FakeRunning(const [_init, _resultInstall]));
      unawaited(chat.send('поставь git'));
      await _settle(tester);
      expect(find.byKey(const Key('install-tile')), findsOneWidget);
      expect(find.byKey(const Key('install-once')), findsOneWidget);
      expect(find.byKey(const Key('install-always')), findsOneWidget);
      expect(find.byKey(const Key('install-deny')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('карточки доступа, диалог full и плашка', (tester) async {
      final (c, storage) = await _startApp(tester, const Size(960, 600));
      await tester.tap(find.byKey(const Key('btn-setup')));
      await _settle(tester);
      await tester.tap(find.byKey(const Key('step-4')));
      await _settle(tester);
      await tester.ensureVisible(find.byKey(const Key('access-full')));
      await _settle(tester);
      expect(find.byKey(const Key('access-normal')), findsOneWidget);
      expect(find.byKey(const Key('access-install')), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const Key('access-full')));
      await _settle(tester);
      expect(find.byKey(const Key('full-dialog')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('full-enable')));
      await _settle(tester);

      expect(c.accessLevel, AccessLevel.full);
      expect(storage.state['accessLevel'], 'full');
      final until = c.fullUntil!;
      final left = until.difference(DateTime.now());
      expect(left.inMinutes, inInclusiveRange(58, 60)); // по умолчанию 1 ч
      expect(find.byKey(const Key('full-banner')), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const Key('full-off')));
      await _settle(tester);
      expect(c.accessLevel, AccessLevel.install);
      expect(find.byKey(const Key('full-banner')), findsNothing);
    });
  });

  group('classifyRisk', () {
    const dirs = ['C:\\ai', 'C:\\ai-studio-wt'];
    RiskLevel bash(String c) =>
        classifyRisk('Bash', {'command': c}, studioDirs: dirs).level;

    test('обычные команды', () {
      for (final c in [
        'git status',
        'flutter test',
        'ls build',
        'dir',
        'Get-Service',
        'sc query wuauserv',
        'winget install --id Git.Git -e',
        'mkdir out',
        'npm run build',
        'type C:\\ai\\README.md',
        'git clone https://github.com/x/y',
      ]) {
        expect(bash(c), RiskLevel.normal, reason: c);
      }
    });

    test('опасные команды', () {
      for (final c in [
        'rm -rf build',
        'del foo.txt',
        'reg add HKCU\\Software\\x /v a',
        'sc stop wuauserv',
        'net start spooler',
        'powershell -c ls',
        'pwsh x.ps1',
        'curl http://x',
        'iwr http://x',
        'takeown /f x',
        'icacls x /grant a:F',
        'schtasks /query',
        'taskkill /im x.exe',
        'git push --force origin x',
        'gh auth login',
        'gh secret set X',
        'Stop-Service foo',
        'type C:\\Users\\me\\x.txt',
        'git commit -m x && del y',
        'echo \$(whoami)',
      ]) {
        expect(bash(c), RiskLevel.dangerous, reason: c);
      }
    });

    test('катастрофические команды', () {
      for (final c in [
        'format c:',
        'diskpart',
        'bcdedit /set x y',
        'rm -rf /',
        'del /s /q C:\\',
        'rd /s /q C:\\Windows',
        'vssadmin delete shadows /all',
        'cipher /w:C:',
        'reg delete HKLM\\Software\\x /f',
        'Remove-Item -Recurse -Force C:\\',
        'gh repo delete x',
        'dir && format d:',
      ]) {
        expect(bash(c), RiskLevel.catastrophic, reason: c);
      }
    });

    test('описание простыми словами', () {
      final r = classifyRisk('Bash', {'command': 'sc stop foo'});
      expect(r.what, 'изменить службу Windows');
      expect(r.why, isNotEmpty);
      expect(r.shown, 'sc stop foo');
      expect(classifyRisk('Bash', {'command': 'git status'}).what,
          'работа с git');
    });

    test('другие инструменты', () {
      final web = classifyRisk('WebFetch', {'url': 'https://pub.dev/packages/x'});
      expect(web.level, RiskLevel.normal);
      expect(web.alwaysRule, 'WebFetch(domain:pub.dev)');
      expect(web.onceRule, 'WebFetch(domain:pub.dev)');
      expect(classifyRisk('WebSearch', {'query': 'flutter'}).alwaysRule,
          'WebSearch');
      final inside = classifyRisk('Read', {'file_path': 'C:\\ai\\a.txt'},
          studioDirs: dirs);
      expect(inside.level, RiskLevel.normal);
      expect(inside.alwaysRule, 'Read');
      final outsideRead = classifyRisk('Read', {'file_path': 'D:\\x\\a.txt'},
          studioDirs: dirs);
      expect(outsideRead.level, RiskLevel.normal);
      expect(outsideRead.alwaysRule, isNull);
      expect(
          classifyRisk('Write', {'file_path': 'D:\\x\\a.txt'}, studioDirs: dirs)
              .level,
          RiskLevel.dangerous);
      expect(
          classifyRisk('Read', {'file_path': 'C:\\Users\\me\\.ssh\\id_rsa'},
                  studioDirs: dirs)
              .level,
          RiskLevel.dangerous);
      expect(classifyRisk('Foo', const {}).alwaysRule, 'Foo');
    });

    test('точное правило «Всегда»', () {
      expect(classifyRisk('Bash', {'command': 'git status'}).alwaysRule,
          'Bash(git status)');
      for (final c in ['dir > out.txt', 'echo a & echo b', 'dir | more', 'dir ^x']) {
        expect(hasShellSpecial(c), isTrue, reason: c);
        expect(classifyRisk('Bash', {'command': c}).alwaysRule, isNull,
            reason: c);
      }
      expect(classifyRisk('Bash', {'command': 'rm -rf x'}).alwaysRule, isNull);
      expect(isSafeAnyRule('Bash(git status)'), isTrue);
      expect(isSafeAnyRule('Bash(del x)'), isFalse);
      expect(isSafeAnyRule('Bash(dir > x)'), isFalse);
      expect(isSafeAnyRule('WebFetch(domain:pub.dev)'), isTrue);
      expect(isSafeAnyRule('WebFetch(domain:a b)'), isFalse);
    });

    test('matchingCatastrophic', () {
      expect(matchingCatastrophic('Bash', {'command': 'format d:'}),
          ['Bash(format*)']);
      expect(matchingCatastrophic('Bash', {'command': 'git status'}), isEmpty);
      expect(matchingCatastrophic('Read', {'file_path': 'x'}), isEmpty);
    });
  });

  group('buildArgs: катастрофический список на всех уровнях', () {
    test('install и normal, повтор без шаблона', () {
      for (final l in AccessLevel.values) {
        final a = ClaudeRunner.buildArgs(
            prompt: 'hi', allowedTools: ['Bash(git *)'], level: l);
        for (final t in ClaudeRunner.catastrophicTools) {
          expect(a, contains(t), reason: '$l $t');
        }
        final b = ClaudeRunner.buildArgs(
            prompt: 'hi',
            allowedTools: ['Bash(git *)'],
            level: l,
            unblock: ['Bash(format*)']);
        expect(b, isNot(contains('Bash(format*)')));
        expect(b, contains('Bash(diskpart*)'));
      }
      final inst = ClaudeRunner.buildArgs(
          prompt: 'hi', allowedTools: [], level: AccessLevel.install);
      expect(inst, isNot(contains('Bash(rm *)')));
      final norm = ClaudeRunner.buildArgs(
          prompt: 'hi', allowedTools: [], level: AccessLevel.normal);
      expect(norm, contains('Bash(rm *)'));
    });
  });

  group('плитка «Директор хочет» (контроллер)', () {
    String denial(String tool, Map<String, dynamic> input) =>
        '{"type":"result","subtype":"success","is_error":false,"result":"x",'
        '"session_id":"$_sid","permission_denials":'
        '[{"tool_name":"$tool","tool_input":${jsonEncode(input)}}]}';

    Future<(ChatController, FakeProc, StateRepo)> asked(String tool,
        Map<String, dynamic> input,
        {AccessLevel level = AccessLevel.install}) async {
      final (chat, proc, state) = await _makeChat();
      if (level == AccessLevel.full) {
        await state.setAccessLevel(level,
            until: DateTime.now().add(const Duration(hours: 1)));
      } else {
        await state.setAccessLevel(level);
      }
      proc.queue.add(FakeRunning([_init, denial(tool, input)]));
      await chat.send('сделай');
      return (chat, proc, state);
    }

    test('обычный: один раз, Всегда, Отказать', () async {
      final (chat, proc, state) = await asked('Bash', {'command': 'ls build'});
      final m = chat.messages.last;
      expect(m.kind, MsgKind.ask);
      expect(m.risk!.level, RiskLevel.normal);
      proc.queue.add(FakeRunning(const [_init, _resultOk]));
      await chat.allowAskOnce(m);
      expect(proc.started.last, contains('Bash(ls build)'));
      expect(state.allowedTools('alpha'), isEmpty);
      expect(m.resolved, isTrue);

      final (chat2, proc2, state2) =
          await asked('Bash', {'command': 'ls build'});
      final m2 = chat2.messages.last;
      proc2.queue.add(FakeRunning(const [_init, _resultOk]));
      await chat2.allowAskAlways(m2);
      expect(state2.allowedTools('alpha'), ['Bash(ls build)']);
      expect(proc2.started.last, contains('Bash(ls build)'));

      final (chat3, proc3, _) = await asked('Bash', {'command': 'ls build'});
      proc3.queue.add(FakeRunning(const [_init, _resultOk]));
      await chat3.denyAsk(chat3.messages.last);
      expect(proc3.started.last[2], startsWith('Не разрешаю'));
      expect(chat3.messages.any((x) => x.outcome == 'Отказано'), isTrue);
    });

    test('«Всегда» не сохраняет правило со спецсимволами', () async {
      final (chat, proc, state) =
          await asked('Bash', {'command': 'dir > out.txt'});
      final m = chat.messages.last;
      expect(m.kind, MsgKind.ask);
      final before = proc.started.length;
      await chat.allowAskAlways(m);
      expect(state.allowedTools('alpha'), isEmpty);
      expect(m.resolved, isFalse);
      expect(m.text, isNotEmpty);
      expect(proc.started.length, before);
      // «один раз» допустимо
      proc.queue.add(FakeRunning(const [_init, _resultOk]));
      await chat.allowAskOnce(m);
      expect(proc.started.last, contains('Bash(dir > out.txt)'));
      expect(state.allowedTools('alpha'), isEmpty);
    });

    test('опасный: только после галочки, «Всегда» нельзя', () async {
      final (chat, proc, state) =
          await asked('Bash', {'command': 'sc stop foo'});
      final m = chat.messages.last;
      expect(m.risk!.level, RiskLevel.dangerous);
      final before = proc.started.length;
      await chat.allowAskOnce(m);
      expect(proc.started.length, before);
      await chat.allowAskAlways(m);
      expect(state.allowedTools('alpha'), isEmpty);
      expect(m.resolved, isFalse);
      proc.queue.add(FakeRunning(const [_init, _resultOk]));
      await chat.allowAskOnce(m, ack: true);
      expect(proc.started.last, contains('Bash(sc stop foo)'));
      expect(state.allowedTools('alpha'), isEmpty);
    });

    test('катастрофический: «ДА» и шаблон снят только на этот запуск',
        () async {
      final (chat, proc, state) =
          await asked('Bash', {'command': 'format d:'});
      final m = chat.messages.last;
      expect(m.risk!.level, RiskLevel.catastrophic);
      expect(proc.started.last, contains('Bash(format*)'));
      final before = proc.started.length;
      await chat.allowAskOnce(m, ack: true, typed: 'нет');
      await chat.allowAskOnce(m, ack: true);
      expect(proc.started.length, before);
      proc.queue.add(FakeRunning(const [_init, _resultOk]));
      await chat.allowAskOnce(m, typed: 'ДА');
      final a = proc.started.last;
      expect(a, contains('Bash(format d:)'));
      expect(a, isNot(contains('Bash(format*)')));
      expect(a, contains('Bash(diskpart*)'));
      expect(state.allowedTools('alpha'), isEmpty);
      // следующий ход снова с шаблоном
      proc.queue.add(FakeRunning(const [_init, _resultOk]));
      await chat.send('дальше');
      expect(proc.started.last, contains('Bash(format*)'));
      expect(proc.started.last, isNot(contains('Bash(format d:)')));
    });

    test('WebFetch: правило по домену', () async {
      final (chat, proc, state) =
          await asked('WebFetch', {'url': 'https://pub.dev/packages/http'});
      final m = chat.messages.last;
      expect(m.risk!.alwaysRule, 'WebFetch(domain:pub.dev)');
      proc.queue.add(FakeRunning(const [_init, _resultOk]));
      await chat.allowAskAlways(m);
      expect(state.allowedTools('alpha'), ['WebFetch(domain:pub.dev)']);
      expect(proc.started.last, contains('WebFetch(domain:pub.dev)'));
    });

    test('full: force-push спрашивает «ДА», нет --allowedTools', () async {
      final (chat, proc, _) = await asked(
          'Bash', {'command': 'git push --force origin x'},
          level: AccessLevel.full);
      final m = chat.messages.last;
      expect(m.kind, MsgKind.ask);
      expect(m.risk!.level, RiskLevel.catastrophic);
      expect(proc.started.last, contains('Bash(git push --force*)'));
      proc.queue.add(FakeRunning(const [_init, _resultOk]));
      await chat.allowAskOnce(m, typed: 'да');
      final a = proc.started.last;
      expect(a, isNot(contains('Bash(git push --force*)')));
      expect(a, contains('Bash(git push -f*)'));
      expect(a, contains('bypassPermissions'));
    });
  });

  group('плитка «Директор хочет» на 960x600', () {
    String denial(String cmd) =>
        '{"type":"result","subtype":"success","is_error":false,"result":"x",'
        '"session_id":"$_sid","permission_denials":'
        '[{"tool_name":"Bash","tool_input":${jsonEncode({'command': cmd})}}]}';

    Future<void> open(WidgetTester tester, String cmd) async {
      final (c, _) = await _startApp(tester, const Size(960, 600));
      await tester.tap(find.byKey(const Key('project-alpha')));
      await _settle(tester);
      final proc = c.proc as FakeProc;
      proc.queue.add(FakeRunning([_init, denial(cmd)]));
      unawaited(c.chats['alpha']!.send('сделай'));
      await _settle(tester);
      expect(find.byKey(const Key('ask-tile')), findsOneWidget);
    }

    bool onceEnabled(WidgetTester t) =>
        t.widget<FilledButton>(find.byKey(const Key('ask-once'))).onPressed !=
        null;

    testWidgets('обычный', (tester) async {
      await open(tester, 'ls build');
      expect(find.byKey(const Key('ask-title-normal')), findsOneWidget);
      expect(onceEnabled(tester), isTrue);
      expect(find.byKey(const Key('ask-always')), findsOneWidget);
      expect(find.byKey(const Key('ask-deny')), findsOneWidget);
      expect(find.byKey(const Key('ask-ack')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('опасный: галочка «Понимаю риск»', (tester) async {
      await open(tester, 'sc stop foo');
      expect(find.byKey(const Key('ask-title-dangerous')), findsOneWidget);
      expect(find.byKey(const Key('ask-always')), findsNothing);
      expect(onceEnabled(tester), isFalse);
      await tester.tap(find.byKey(const Key('ask-ack')));
      await _settle(tester);
      expect(onceEnabled(tester), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('катастрофический: слово ДА', (tester) async {
      await open(tester, 'rd /s /q C:\\Windows');
      expect(find.byKey(const Key('ask-title-catastrophic')), findsOneWidget);
      expect(find.byKey(const Key('ask-always')), findsNothing);
      expect(onceEnabled(tester), isFalse);
      await tester.enterText(find.byKey(const Key('ask-yes-field')), 'ДА');
      await _settle(tester);
      expect(onceEnabled(tester), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('длинная команда со спецсимволами: без переполнения',
        (tester) async {
      await open(tester,
          'powershell -Command "Get-ChildItem C:\\Users | Out-File C:\\x\\out.txt" && echo ${'очень-длинный-аргумент ' * 12}');
      expect(find.byKey(const Key('ask-ack')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('карточки доступа: новые названия', (tester) async {
      await _startApp(tester, const Size(960, 600));
      await tester.tap(find.byKey(const Key('btn-setup')));
      await _settle(tester);
      await tester.tap(find.byKey(const Key('step-4')));
      await _settle(tester);
      await tester.ensureVisible(find.byKey(const Key('access-full')));
      await _settle(tester);
      expect(find.text('Обычный'), findsWidgets);
      expect(find.text('Всё с моим разрешением (советую)'), findsOneWidget);
      expect(find.text('Полный доступ на время'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
