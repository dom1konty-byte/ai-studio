import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:profili_pk/models/action_config.dart';
import 'package:profili_pk/ui/profile_editor.dart';
import 'package:profili_pk/models/profile.dart';
import 'package:profili_pk/models/templates.dart';

import 'support.dart';

Future<Rig> _pump(WidgetTester t, {String? editId, Size size = const Size(1000, 2400), List<Profile>? profiles}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final rig = Rig(listen: false);
  addTearDown(rig.close);
  rig.c.groups = defaultGroups(withDefaults: false);
  rig.c.profiles = profiles ?? [powerProfile()];
  await t.pumpWidget(MaterialApp(
    home: Builder(
      builder: (ctx) => Scaffold(
        body: TextButton(
          onPressed: () => Navigator.of(ctx).push(MaterialPageRoute<void>(
            builder: (_) => ProfileEditor(controller: rig.c, profile: editId == null ? null : rig.c.byId(editId)),
          )),
          child: const Text('открыть'),
        ),
      ),
    ),
  ));
  await t.tap(find.text('открыть'));
  await t.pumpAndSettle();
  return rig;
}

void main() {
  launcherTests();
  testWidgets('редактор 900x600: прокрутка до «Открыть программы» и звука без overflow', (t) async {
    const p = Profile(id: 'e', name: 'Ред', actions: [
      AudioConfig(volume: 30),
      OpenAppsConfig(apps: [
        OpenEntry(name: 'Очень длинное имя программы для проверки переполнения строки в карточке', kind: OpenKind.url, target: 'https://example.com/'),
        OpenEntry(name: 'Chrome', kind: OpenKind.exe, target: r'C:\a\chrome.exe'),
      ]),
    ]);
    await _pump(t, editId: 'e', size: const Size(900, 600), profiles: [p]);
    final scroll = find.descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable)).first;
    await t.scrollUntilVisible(find.text('Звук'), 200, scrollable: scroll);
    await t.tap(find.text('Звук'));
    await t.pump();
    await t.scrollUntilVisible(find.text('Открыть программы'), 200, scrollable: scroll);
    await t.ensureVisible(find.text('Открыть программы'));
    await t.pump();
    await t.tap(find.text('Открыть программы'));
    await t.pump();
    await t.scrollUntilVisible(find.textContaining('Сайты откроются отдельным окном браузера'), 100, scrollable: scroll);
    await t.scrollUntilVisible(find.textContaining('Закрыть их после'), 100, scrollable: scroll);
    await t.pump();
    expect(t.takeException(), isNull);
    await t.scrollUntilVisible(find.text('Звук'), -100, scrollable: scroll);
    await t.pump();
    expect(t.takeException(), isNull);
  });

  testWidgets('сохранение нового профиля: название, питание, звук', (t) async {
    final rig = await _pump(t);
    await t.enterText(find.byType(TextField).first, 'Кино вечером');
    // Порядок Switch: запуск, экран, питание, закрыть, тяжёлые программы, приоритет, звук, открыть программы, «Не беспокоить».
    await t.tap(find.byType(Switch).at(2));
    await t.pump();
    await t.tap(find.byType(Switch).at(6));
    await t.pump();
    await t.runAsync(() => t.tap(find.text('Сохранить')));
    // Запись файла на Windows медленнее: ждём, пока редактор реально закроется.
    for (var i = 0; i < 100 && find.text('Сохранить').evaluate().isNotEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
    await t.pumpAndSettle();
    final p = rig.c.profiles.last;
    expect(p.name, 'Кино вечером');
    expect(p.actions.whereType<PowerConfig>(), hasLength(1));
    expect(p.actions.whereType<AudioConfig>(), hasLength(1));
    expect(p.actions.whereType<LaunchConfig>(), isEmpty);
    expect(find.text('Сохранить'), findsNothing); // редактор закрылся
    expect(t.takeException(), isNull);
  });

  testWidgets('без названия не сохраняется', (t) async {
    final rig = await _pump(t);
    await t.tap(find.text('Сохранить'));
    await t.pump();
    expect(find.text('Введи название'), findsOneWidget);
    expect(rig.c.profiles, hasLength(1));
  });

  testWidgets('запуск включён без пути: ошибка, профиль не сохранён', (t) async {
    final rig = await _pump(t);
    await t.enterText(find.byType(TextField).first, 'Игра');
    await t.tap(find.byType(Switch).at(0));
    await t.pump();
    await t.tap(find.text('Сохранить'));
    await t.pump();
    expect(find.text('Выбери файл для запуска'), findsOneWidget);
    expect(rig.c.profiles, hasLength(1));
  });

  testWidgets('удаление профиля с подтверждением', (t) async {
    final rig = await _pump(t, editId: 'p1');
    await t.tap(find.text('Удалить'));
    await t.pumpAndSettle();
    expect(find.text('Удалить профиль?'), findsOneWidget);
    await t.tap(find.text('Удалить').last);
    await t.pump(); // диалог закрылся, _delete пошёл дальше
    await t.runAsync(() => until(() => rig.c.profiles.isEmpty));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pumpAndSettle();
    expect(rig.c.profiles, isEmpty);
  });

  testWidgets('дубль сочетания отклоняется', (t) async {
    final rig = await _pump(t);
    rig.c.profiles = [powerProfile(hotkey: 'Ctrl+Alt+1')];
    expect(rig.c.hotkeyConflict('Ctrl+Alt+1'), contains('Работа'));
  });

  testWidgets('обложка: выбор файла, сохранение, «Убрать» удаляет файл', (t) async {
    final rig = await _pump(t, editId: 'p1');
    final src = File('${rig.dir.path}/pic.bin')..writeAsBytesSync(fakePng());
    rig.files.next = src.path;
    await t.ensureVisible(find.text('Выбрать файл…'));
    await t.runAsync(() => t.tap(find.text('Выбрать файл…')));
    // На Windows медленнее: ждём, пока редактор запомнит обложку (кнопка «Убрать» активна).
    bool removeEnabled() =>
        t.widget<TextButton>(find.widgetWithText(TextButton, 'Убрать')).onPressed != null;
    for (var i = 0; i < 120 && !removeEnabled(); i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
    expect(File('${rig.c.covers.dir.path}/p1.new.png').existsSync(), isTrue);
    await t.runAsync(() => t.tap(find.text('Сохранить')));
    for (var i = 0; i < 100 && find.text('Сохранить').evaluate().isNotEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
    await t.pumpAndSettle();
    expect(rig.c.byId('p1')!.cover, 'p1.png');
    expect(File('${rig.c.covers.dir.path}/p1.png').existsSync(), isTrue);
    expect(File('${rig.c.covers.dir.path}/p1.new.png').existsSync(), isFalse);
  });
}

void launcherTests() {
  testWidgets('галочка «Закрыть Steam/Epic» по умолчанию включена и сохраняется', (t) async {
    const p = Profile(id: 's', name: 'Стим', actions: [
      LaunchConfig(kind: LaunchKind.steam, target: '730'),
    ]);
    final rig = await _pump(t, editId: 's', profiles: [p]);
    final box = find.text('Закрыть Steam/Epic после игры, если он открылся ради неё');
    final scroll = find.descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable)).first;
    await t.tap(find.text('Запуск игры или программы'));
    await t.pump();
    await t.scrollUntilVisible(box, 200, scrollable: scroll);
    expect(box, findsOneWidget);
    await t.tap(box);
    await t.pump();
    await t.tap(find.text('Сохранить'));
    for (var i = 0; i < 20; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump();
    }
    expect((rig.c.byId('s')!.launch!).closeLauncher, isFalse);
  });
}
