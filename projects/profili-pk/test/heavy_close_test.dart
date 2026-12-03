import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:profili_pk/platform/heavy_apps.dart';
import 'package:profili_pk/ui/heavy_dialog.dart';

void main() {
  final nav = GlobalKey<NavigatorState>();

  Future<void> pumpHome(WidgetTester t, {double w = 900}) async {
    t.view.physicalSize = Size(w, 600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(navigatorKey: nav, home: const Scaffold(body: Text('home'))));
  }

  Future<void> pushOther() async {
    nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('other'))));
  }

  const apps = [HeavyApp(name: 'a.exe', path: r'C:\a.exe', pids: [1], memBytes: 900 * 1024 * 1024, cpuPercent: 1)];

  testWidgets('ответ кнопкой, потом другой экран, потом closeWhen: экран остаётся', (t) async {
    await pumpHome(t);
    final gate = Completer<void>();
    final res = showHeavyDialog(nav.currentContext!,
        load: Future.value(apps), yes: 'Да', no: 'Нет', closeWhen: gate.future);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('heavy-no')));
    await t.pumpAndSettle();
    expect(await res, isNull);
    await pushOther();
    await t.pumpAndSettle();
    gate.complete();
    await t.pumpAndSettle();
    expect(find.text('other'), findsOneWidget);
  });

  testWidgets('тайм-аут закрывает диалог, экран под ним остаётся', (t) async {
    await pumpHome(t);
    await pushOther();
    await t.pumpAndSettle();
    final gate = Completer<void>();
    final res = showHeavyDialog(nav.currentContext!,
        load: Future.value(apps), yes: 'Да', no: 'Нет', closeWhen: gate.future);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('heavy-yes')), findsOneWidget);
    gate.complete();
    await t.pumpAndSettle();
    expect(await res, isNull);
    expect(find.byKey(const Key('heavy-yes')), findsNothing);
    expect(find.text('other'), findsOneWidget);
  });

  testWidgets('окно 560 px: без переполнения', (t) async {
    await pumpHome(t, w: 560);
    showHeavyDialog(nav.currentContext!,
        load: Future.value(apps), yes: 'Закрыть и играть', no: 'Играть так', note: 'Заметка ' * 10);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.byKey(const Key('heavy-yes')), findsOneWidget);
  });
}
