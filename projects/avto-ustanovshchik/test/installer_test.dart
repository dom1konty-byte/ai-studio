import 'package:avto_ustanovshchik/core/installer.dart';
import 'package:avto_ustanovshchik/core/models.dart';
import 'package:flutter_test/flutter_test.dart';

Program p(String id) => Program(name: id, group: 'g', source: Source.winget, wingetId: id);

class FakeExec implements Executor {
  FakeExec(this.f);
  final Future<InstallOutcome> Function(Program) f;
  final List<String> calls = [];
  @override
  Future<InstallOutcome> install(Program p) {
    calls.add(p.wingetId!);
    return f(p);
  }
}

void main() {
  test('ошибка одной не роняет остальные, итог', () async {
    final ex = FakeExec((x) async {
      if (x.wingetId == 'B') throw InstallException('плохо');
      if (x.wingetId == 'C') return InstallOutcome.alreadyInstalled;
      if (x.wingetId == 'D') throw StateError('неожиданно');
      return InstallOutcome.installed;
    });
    final q = InstallQueue(ex);
    await q.run([p('A'), p('B'), p('C'), p('D'), p('E')]);
    expect(ex.calls, ['A', 'B', 'C', 'D', 'E']);
    expect(q.status['w:A']!.phase, Phase.done);
    expect(q.status['w:B']!.phase, Phase.failed);
    expect(q.status['w:B']!.error, 'плохо');
    expect(q.status['w:C']!.phase, Phase.already);
    expect(q.status['w:D']!.phase, Phase.failed);
    final s = q.summary!;
    expect([s.installed, s.failed, s.already, s.skipped], [2, 2, 1, 0]);
    expect(q.finished, 5);
    expect(q.running, isFalse);
  });

  test('отмена: текущая дожидается, остальные не ставятся', () async {
    late InstallQueue q;
    final ex = FakeExec((x) async {
      if (x.wingetId == 'A') q.cancel();
      return InstallOutcome.installed;
    });
    q = InstallQueue(ex);
    await q.run([p('A'), p('B'), p('C')]);
    expect(ex.calls, ['A']);
    expect(q.summary!.installed, 1);
    expect(q.summary!.skipped, 2);
    expect(q.status.containsKey('w:B'), isFalse);
  });

  test('повтор одной', () async {
    var fail = true;
    final ex = FakeExec((x) async {
      if (fail) throw InstallException('x');
      return InstallOutcome.installed;
    });
    final q = InstallQueue(ex);
    await q.run([p('A')]);
    expect(q.status['w:A']!.phase, Phase.failed);
    fail = false;
    await q.run([p('A')]);
    expect(q.status['w:A']!.phase, Phase.done);
    expect(ex.calls, ['A', 'A']);
  });
}
