import 'package:avto_ustanovshchik/core/catalog.dart';
import 'package:avto_ustanovshchik/core/installer.dart';
import 'package:avto_ustanovshchik/core/models.dart';
import 'package:avto_ustanovshchik/core/storage.dart';
import 'package:avto_ustanovshchik/core/winget.dart';
import 'package:avto_ustanovshchik/main.dart';
import 'package:avto_ustanovshchik/ui/home_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class FakeWinget extends Winget {
  @override
  Future<bool> available() async => true;
  @override
  Future<bool> isInstalled(String id) async => id == 'Git.Git' || id == 'Valve.Steam';
}

class MemStorage extends Storage {
  @override
  Future<List<Program>> load() async => [];
  @override
  Future<void> save(List<Program> list) async {}
}

class NoExec implements Executor {
  @override
  Future<InstallOutcome> install(Program p) async => InstallOutcome.installed;
}

void main() {
  testWidgets('группы видны, «Установить (N)» считает N', (tester) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(App(
      home: HomePage(
        winget: FakeWinget(),
        storage: MemStorage(),
        queue: InstallQueue(NoExec()),
        openLog: () async => false,
      ),
    ));
    await tester.pumpAndSettle();

    for (final g in catalogGroups) {
      expect(find.text(g.substring(g.indexOf(' ') + 1)), findsOneWidget);
    }
    expect(find.text('Helium'), findsOneWidget);
    // Git и Steam уже стоят — галочки сняты.
    expect(find.text('Установить (${catalog.length - 2})'), findsOneWidget);
    expect(find.text('уже стоит'), findsNWidgets(2));

    await tester.tap(find.text('Выбрать всё'));
    await tester.pump();
    expect(find.text('Установить (${catalog.length})'), findsOneWidget);

    await tester.tap(find.text('Снять всё'));
    await tester.pump();
    expect(find.text('Установить (0)'), findsOneWidget);

    await tester.tap(find.text('Helium'));
    await tester.pump();
    expect(find.text('Установить (1)'), findsOneWidget);
  });
}
