import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:profili_pk/core/accent.dart';
import 'package:profili_pk/models/action_config.dart';
import 'package:profili_pk/models/profile.dart';
import 'package:profili_pk/models/group.dart';
import 'package:profili_pk/models/templates.dart';
import 'package:profili_pk/platform/window_mode.dart';
import 'package:profili_pk/state/accent_decoder.dart';
import 'package:profili_pk/state/cover_service.dart';
import 'package:profili_pk/ui/app.dart';
import 'package:profili_pk/ui/backgrounds.dart';
import 'package:profili_pk/ui/mini_panel.dart';

import 'support.dart';

Profile _pr(String id, String name, {String group = gamesGroupId, String bg = '', bool pinned = false, int color = 0xFF3D7BFF}) => Profile(
      id: id,
      name: name,
      icon: '🎮',
      color: color,
      groupId: group,
      background: bg,
      pinned: pinned,
      actions: const [PowerConfig(guid: highPower)],
    );

Uint8List _rgba(List<(int, int, int, int)> px) {
  final b = Uint8List(px.length * 4);
  for (final (i, e) in px.indexed) {
    b[i * 4] = e.$1;
    b[i * 4 + 1] = e.$2;
    b[i * 4 + 2] = e.$3;
    b[i * 4 + 3] = e.$4;
  }
  return b;
}

Future<void> _dialogClosed(WidgetTester t) async {
  await _until(t, () => find.text('Фон профиля').evaluate().isEmpty || (t.binding.hasScheduledFrame && false));
}

Future<void> _until(WidgetTester t, bool Function() cond) async {
  for (var i = 0; i < 400 && !cond(); i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await t.pump(const Duration(milliseconds: 20));
  }
  expect(cond(), isTrue, reason: 'условие не выполнилось');
}

class FakeCompact implements CompactWindowApi {
  final calls = <String>[];
  @override
  Future<void> enterCompact() async => calls.add('enter');
  @override
  Future<void> leaveCompact() async => calls.add('leave');
  @override
  Future<void> showFull() async => calls.add('full');
  @override
  Future<void> hide() async => calls.add('hide');
}

Future<Rig> _pump(WidgetTester t, Size size, List<Profile> profiles, {WindowMode? mode}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final rig = Rig(listen: false);
  addTearDown(rig.close);
  rig.c.profiles = profiles;
  await t.pumpWidget(ProfiliApp(controller: rig.c, mode: mode));
  await t.pump();
  return rig;
}

void main() {
  group('акцент по картинке', () {
    test('доминирующий цвет: красный перевешивает синий и серый', () {
      final px = [
        for (var i = 0; i < 700; i++) (200, 30, 30, 255),
        for (var i = 0; i < 200; i++) (30, 30, 200, 255),
        for (var i = 0; i < 124; i++) (128, 128, 128, 255),
      ];
      final a = dominantAccent(_rgba(px), 32, 32)!;
      final r = (a >> 16) & 255, g = (a >> 8) & 255, b = a & 255;
      expect(r, greaterThan(g * 2));
      expect(r, greaterThan(b * 2));
      expect(r, greaterThanOrEqualTo(190)); // яркость поднята
      expect(a >> 24, 0xFF);
    });

    test('серая, прозрачная и пустая картинки: акцента нет', () {
      expect(dominantAccent(_rgba([for (var i = 0; i < 64; i++) (90, 90, 90, 255)]), 8, 8), isNull);
      expect(dominantAccent(_rgba([for (var i = 0; i < 64; i++) (255, 0, 0, 0)]), 8, 8), isNull);
      expect(dominantAccent(Uint8List(0), 0, 0), isNull);
    });

    test('контраст текста на любом акценте ≥ 4.5', () {
      final colors = [...profileColorsForTest, ...builtinAccents.values, 0xFFFFFFFF, 0xFF000000, 0xFF808080, 0xFF767676, 0xFFFFE600];
      for (final c in colors) {
        expect(contrastRatio(c, onAccent(c)), greaterThanOrEqualTo(4.5), reason: c.toRadixString(16));
      }
      expect(onAccent(0xFFFFE600), 0xFF000000); // светлый акцент -> тёмный текст
      expect(onAccent(0xFF1F2A8F), 0xFFFFFFFF); // тёмный акцент -> светлый текст
    });

    test('профиль: акцент считается по картинке, сохраняется и переживает перезапуск; без картинки — цвет профиля', () async {
      final r = Rig();
      addTearDown(r.close);
      r.c.accentDecoder = (f) async => RgbaImage(_rgba([for (var i = 0; i < 100; i++) (30, 200, 60, 255)]), 10, 10);
      await r.c.saveProfile(_pr('a', 'Игра'));
      expect(r.c.accentOf(r.c.byId('a')!), const Color(0xFF3D7BFF)); // нет картинки
      await r.c.setCoverFromFile('a', await _writeFile(r.dir, 'c.jpg', fakeJpeg()));
      await r.c.saveProfile(r.c.byId('a')!.copyWith(cover: 'a.jpg'));
      await until(() => r.c.byId('a')!.accent != 0);
      final acc = r.c.byId('a')!.accent;
      expect((acc >> 8) & 255, greaterThan(150)); // зелёный
      expect(r.c.accentOf(r.c.byId('a')!), Color(acc));
      await r.settle();
      final r2 = Rig(dir: r.dir);
      addTearDown(r2.c.dispose);
      await r2.c.init();
      expect(r2.c.byId('a')!.accent, acc);
      // Картинку убрали: снова цвет профиля.
      await r2.c.removeCoverFile('a', 'a.jpg');
      await r2.c.saveProfile(r2.c.byId('a')!.copyWith(cover: ''));
      await until(() => r2.c.byId('a')!.accent == 0);
      expect(r2.c.accentOf(r2.c.byId('a')!), const Color(0xFF3D7BFF));
    });
  });

  group('фоны', () {
    test('имя фона: только builtin:<известный id> или id.bg.ext', () {
      expect(safeBackground('builtin:space'), 'builtin:space');
      expect(safeBackground('builtin:nope'), '');
      expect(safeBackground('a1.bg.jpg'), 'a1.bg.jpg');
      expect(safeBackground('../a.bg.jpg'), '');
      expect(safeBackground(r'C:\x.bg.png'), '');
      expect(safeBackground('a.jpg'), '');
      expect(safeBackground(5), '');
      expect(builtinBackgrounds.length, 6);
      final j = _pr('x', 'X', bg: 'builtin:cinema').toJson();
      expect(Profile.fromJson(j).background, 'builtin:cinema');
      j['background'] = '../../evil.bg.jpg';
      expect(Profile.fromJson(j).background, '');
    });

    test('встроенный фон: ставится вместе с акцентом; неизвестный id — ошибка; «Убрать фон»', () async {
      final r = Rig();
      addTearDown(r.close);
      await r.c.saveProfile(_pr('a', 'Игра'));
      await r.c.setBuiltinBackground('a', 'space');
      expect(r.c.byId('a')!.background, 'builtin:space');
      expect(r.c.byId('a')!.accent, builtinAccents['space']);
      expect(r.c.builtinBackgroundId(r.c.byId('a')!), 'space');
      expect(r.c.backgroundFile(r.c.byId('a')!), isNull);
      expect(() => r.c.setBuiltinBackground('a', 'x/../y'), throwsA(isA<CoverException>()));
      await r.c.clearBackground('a');
      expect(r.c.byId('a')!.background, '');
      await until(() => r.c.byId('a')!.accent == 0);
    });

    test('свой фон: проверки файла, атомарная запись, замена и удаление только своих', () async {
      final r = Rig();
      addTearDown(r.close);
      await r.c.saveProfile(_pr('a', 'Игра'));
      await r.c.saveProfile(_pr('b', 'Вторая'));
      Future<String> w(String n, List<int> b) => _writeFile(r.dir, n, b);
      // Не картинка, пустой, слишком большой, слишком широкий.
      await expectLater(r.c.setBackgroundFromFile('a', await w('t.jpg', 'hello'.codeUnits)), throwsA(isA<CoverException>()));
      await expectLater(r.c.setBackgroundFromFile('a', await w('e.jpg', const [])), throwsA(isA<CoverException>()));
      final big = Uint8List(maxUserCoverBytes + 1)..setAll(0, fakeJpeg());
      await expectLater(r.c.setBackgroundFromFile('a', await w('big.jpg', big)), throwsA(isA<CoverException>()));
      await expectLater(r.c.setBackgroundFromFile('a', await w('wide.jpg', fakeJpeg(20, 5000, 100))), throwsA(isA<CoverException>()));
      await expectLater(r.c.setBackgroundFromFile('a', p.join(r.dir.path, 'нет.jpg')), throwsA(isA<CoverException>()));
      expect(r.c.byId('a')!.background, '');
      // Хороший файл.
      await r.c.setBackgroundFromFile('a', await w('ok.jpg', fakeJpeg()));
      expect(r.c.byId('a')!.background, 'a.bg.jpg');
      final f = r.c.backgroundFile(r.c.byId('a')!)!;
      expect(p.equals(f.path, p.join(r.c.covers.dir.path, 'a.bg.jpg')), isTrue);
      expect(f.existsSync(), isTrue);
      expect(r.c.covers.dir.listSync().where((e) => e.path.endsWith('.tmp')), isEmpty);
      // Свой фон у другого профиля, потом PNG вместо JPEG: старый файл уходит, чужой остаётся.
      await r.c.setBackgroundFromFile('b', await w('ok2.jpg', fakeJpeg()));
      await r.c.setBackgroundFromFile('a', await w('ok.png', fakePng()));
      expect(r.c.byId('a')!.background, 'a.bg.png');
      expect(f.existsSync(), isFalse);
      expect(File(p.join(r.c.covers.dir.path, 'b.bg.jpg')).existsSync(), isTrue);
      // Чужой файл не удаляется.
      await r.c.covers.deleteBackground('a', 'b.bg.jpg');
      expect(File(p.join(r.c.covers.dir.path, 'b.bg.jpg')).existsSync(), isTrue);
      // Встроенный фон поверх своего удаляет свой файл.
      await r.c.setBuiltinBackground('a', 'cinema');
      expect(File(p.join(r.c.covers.dir.path, 'a.bg.png')).existsSync(), isFalse);
      // Удаление профиля убирает его фон.
      await r.c.deleteProfile('b');
      expect(File(p.join(r.c.covers.dir.path, 'b.bg.jpg')).existsSync(), isFalse);
    });

    testWidgets('приоритет фона героя: свой/встроенный → hero Steam → обложка → градиент', (t) async {
      final r = await _pump(t, const Size(1280, 800), [
        _pr('own', 'Свой', bg: 'builtin:space'),
        _pr('hero', 'Герой'),
        _pr('cover', 'Обложка').copyWith(cover: 'cover.jpg'),
        _pr('none', 'Пусто'),
      ]);
      final dir = r.c.covers.dir..createSync(recursive: true);
      File(p.join(dir.path, 'own.hero.jpg')).writeAsBytesSync(fakeJpeg());
      File(p.join(dir.path, 'hero.hero.jpg')).writeAsBytesSync(fakeJpeg());
      File(p.join(dir.path, 'cover.jpg')).writeAsBytesSync(fakeJpeg());
      Future<void> show(String id) async {
        r.c.settings = r.c.settings.copyWith(lastGroupId: gamesGroupId);
        await t.tap(find.byKey(ValueKey('card-$id')));
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
      }

      await show('own');
      expect(find.descendant(of: find.byKey(const Key('hero')), matching: find.byType(BuiltinBackground)), findsOneWidget);
      expect(find.byWidgetPredicate((w) => w.key is ValueKey && (w.key as ValueKey).value.toString().startsWith('hero-img')), findsNothing);
      await show('hero');
      expect(find.byWidgetPredicate((w) => w.key is ValueKey && (w.key as ValueKey).value.toString().startsWith('hero-img')), findsOneWidget);
      await show('cover');
      expect(find.byWidgetPredicate((w) => w.key is ValueKey && (w.key as ValueKey).value.toString().startsWith('hero-cover')), findsOneWidget);
      await show('none');
      expect(find.descendant(of: find.byKey(const Key('hero')), matching: find.byType(BuiltinBackground)), findsNothing);
      expect(find.byWidgetPredicate((w) => w.key is ValueKey && (w.key as ValueKey).value.toString().startsWith('hero-')
          && (w.key as ValueKey).value.toString().contains('img')), findsNothing);
    });

    testWidgets('диалог «Сменить фон»: встроенный, «Отмена», «Своё фото…», без переполнения 900×600', (t) async {
      final r = await _pump(t, const Size(900, 600), [_pr('a', 'Игра')]);
      await t.tap(find.byKey(const Key('home-bg')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Фон профиля'), findsOneWidget);
      for (final n in builtinBackgrounds.values) {
        expect(find.text(n), findsOneWidget);
      }
      expect(find.text('📁 Своё фото…'), findsOneWidget);
      await t.tap(find.byKey(const Key('bg-space')));
      await t.tap(find.byKey(const Key('bg-cancel')));
      await t.pump(const Duration(milliseconds: 300));
      expect(r.c.byId('a')!.background, '');
      await t.tap(find.byKey(const Key('home-bg')));
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.byKey(const Key('bg-city-neon')));
      await t.tap(find.byKey(const Key('bg-done')));
      await _until(t, () => r.c.byId('a')!.background == 'builtin:city-neon');
      await t.pump(const Duration(milliseconds: 300));
      await _dialogClosed(t);
      await t.pump(const Duration(milliseconds: 300));
      // Своё фото.
      r.files.next = await _writeFile(r.dir, 'photo.jpg', fakeJpeg());
      await t.tap(find.byKey(const Key('home-bg')));
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.byKey(const Key('bg-own')));
      await t.pump();
      await t.tap(find.byKey(const Key('bg-done')));
      await _until(t, () => r.c.byId('a')!.background == 'a.bg.jpg');
      await t.pump(const Duration(milliseconds: 300));
      await _dialogClosed(t);
    });

    test('шаблоны «Работа» и «Кино» с фонами; существующим назначаются один раз', () async {
      final tpl = profileTemplates();
      expect(tpl.firstWhere((e) => e.id == 'tpl-work').background, 'builtin:desk-night');
      expect(tpl.firstWhere((e) => e.id == 'tpl-movie').background, 'builtin:cinema');
      expect(tpl.firstWhere((e) => e.id == 'tpl-game').background, '');
      final r = Rig();
      addTearDown(r.close);
      await r.c.saveProfile(_pr('w', 'Работа', group: workGroupId));
      await r.c.saveProfile(_pr('k', 'кино ', group: movieGroupId));
      await r.c.saveProfile(_pr('g', 'Игра'));
      await r.c.saveProfile(_pr('m', 'Работа два', bg: 'builtin:minimal'));
      Rig again() {
        final x = Rig(dir: r.dir);
        addTearDown(x.c.dispose);
        return x;
      }

      final r2 = again();
      await r2.c.init();
      expect(r2.c.byId('w')!.background, 'builtin:desk-night');
      expect(r2.c.byId('k')!.background, 'builtin:cinema');
      expect(r2.c.byId('w')!.accent, builtinAccents['desk-night']);
      expect(r2.c.byId('g')!.background, '');
      expect(r2.c.byId('m')!.background, 'builtin:minimal');
      expect(r2.c.settings.bgMigrated, isTrue);
      // Пользователь убрал фон — после перезапуска он не возвращается.
      await r2.c.clearBackground('w');
      final r3 = again();
      await r3.c.init();
      expect(r3.c.byId('w')!.background, '');
      expect(r3.c.byId('k')!.background, 'builtin:cinema');
    });
  });

  group('порядок и закрепление', () {
    List<String> ids(Rig r) => [for (final e in r.c.profilesIn(gamesGroupId)) e.id];

    test('перестановка сохраняется; закреплённые всегда первые', () async {
      final r = Rig();
      addTearDown(r.close);
      for (final id in ['a', 'b', 'c', 'd']) {
        await r.c.saveProfile(_pr(id, id.toUpperCase()));
      }
      await r.c.saveProfile(_pr('w', 'Работа два', group: workGroupId));
      expect(ids(r), ['a', 'b', 'c', 'd']);
      await r.c.moveProfile('d', 0);
      expect(ids(r), ['d', 'a', 'b', 'c']);
      await r.c.moveProfile('d', 4); // в конец (вставка после последней)
      expect(ids(r), ['a', 'b', 'c', 'd']);
      await r.c.moveProfile('a', 3); // между c и d
      expect(ids(r), ['b', 'c', 'a', 'd']);
      await r.c.moveProfile('a', 2); // на то же место
      expect(ids(r), ['b', 'c', 'a', 'd']);
      // Закрепить первой.
      await r.c.togglePin('c');
      expect(ids(r), ['c', 'b', 'a', 'd']);
      await r.c.togglePin('a');
      expect(ids(r), ['a', 'c', 'b', 'd']);
      // Обычная не заходит в закреплённые; закреплённая не уходит из начала.
      await r.c.moveProfile('d', 0);
      expect(ids(r), ['a', 'c', 'd', 'b']);
      await r.c.moveProfile('a', 4);
      expect(ids(r), ['c', 'a', 'd', 'b']);
      // Другая вкладка не задета.
      expect([for (final e in r.c.profilesIn(workGroupId)) e.id], ['w']);
      // Перезапуск: порядок и закрепление на месте.
      final r2 = Rig(dir: r.dir);
      addTearDown(r2.c.dispose);
      await r2.c.init();
      expect(ids(r2), ['c', 'a', 'd', 'b']);
      expect(r2.c.byId('a')!.pinned, isTrue);
      expect(r2.c.byId('d')!.pinned, isFalse);
      // Открепить.
      await r2.c.togglePin('c');
      await r2.c.togglePin('a');
      expect(ids(r2).toSet(), {'a', 'b', 'c', 'd'});
      expect(r2.c.profiles.where((e) => e.pinned), isEmpty);
    });

    testWidgets('перетаскивание карточки меняет порядок; значок 📌 и меню карточки', (t) async {
      final r = await _pump(t, const Size(1280, 800), [_pr('a', 'Альфа'), _pr('b', 'Бета'), _pr('c', 'Гамма')]);
      final from = t.getCenter(find.byKey(const ValueKey('card-a')));
      final target = t.getCenter(find.byKey(const ValueKey('card-c')));
      final g = await t.startGesture(from, kind: PointerDeviceKind.mouse);
      await g.moveBy(const Offset(20, 0));
      await t.pump();
      await g.moveTo(target + const Offset(50, 0)); // правая половина «Гаммы»
      await t.pump();
      expect(find.byKey(const Key('insert-bar')), findsOneWidget);
      await g.up();
      await t.pump();
      await _until(t, () => r.c.profilesIn(gamesGroupId).first.id == 'b');
      expect([for (final e in r.c.profilesIn(gamesGroupId)) e.id], ['b', 'c', 'a']);
      expect(find.byKey(const Key('insert-bar')), findsNothing);
      // Правый клик -> «Закрепить первой».
      final m = await t.startGesture(t.getCenter(find.byKey(const ValueKey('card-a'))), kind: PointerDeviceKind.mouse, buttons: kSecondaryMouseButton);
      await m.up();
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.text('📌 Закрепить первой'));
      await _until(t, () => r.c.byId('a')!.pinned && find.byKey(const Key('card-pin')).evaluate().isNotEmpty);
      expect(r.c.profilesIn(gamesGroupId).first.id, 'a');
      expect(find.byKey(const Key('card-pin')), findsOneWidget);
    });
  });

  group('плавные переходы и подсказка', () {
    testWidgets('выключатель: без анимаций длительности нулевые', (t) async {
      final r = await _pump(t, const Size(1280, 800), [_pr('a', 'Альфа'), _pr('b', 'Бета')]);
      Duration scaleDur() => t.widget<AnimatedScale>(find.byKey(const Key('card-scale')).first).duration;
      Duration heroDur() => t.widget<AnimatedSwitcher>(find.descendant(of: find.byKey(const Key('hero')), matching: find.byType(AnimatedSwitcher))).duration;
      expect(r.c.settings.smoothTransitions, isTrue);
      expect(scaleDur().inMilliseconds, inInclusiveRange(1, 120));
      expect(heroDur().inMilliseconds, inInclusiveRange(1, 150));
      await t.runAsync(() => r.c.setSmoothTransitions(false));
      await t.pump();
      expect(scaleDur(), Duration.zero);
      expect(heroDur(), Duration.zero);
      // Сохраняется.
      final j = jsonDecode(File(p.join(r.dir.path, 'settings.json')).readAsStringSync()) as Map;
      expect(j['smoothTransitions'], isFalse);
    });

    testWidgets('наведение: карточка растёт до 1.06; подсказка показывается не больше 3 раз', (t) async {
      final r = await _pump(t, const Size(1280, 800), [_pr('a', 'Альфа'), _pr('b', 'Бета')]);
      final g = await t.createGesture(kind: PointerDeviceKind.mouse);
      await g.addPointer(location: Offset.zero);
      await g.moveTo(t.getCenter(find.byKey(const ValueKey('card-a'))));
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      final sc = t.widget<AnimatedScale>(find.descendant(of: find.byKey(const ValueKey('card-a')), matching: find.byKey(const Key('card-scale'))));
      expect(sc.scale, 1.06);
      expect(t.widget<AnimatedOpacity>(find.ancestor(of: find.byKey(const Key('drag-hint')), matching: find.byType(AnimatedOpacity))).opacity, 1);
      expect(find.text('Двойной клик — играть · перетащи, чтобы поменять место'), findsOneWidget);
      expect(r.c.settings.hintShown, 1);
      await t.pumpWidget(const SizedBox()); // убрали экран (таймер подсказки отменяется)
      // Счётчик: всего 3.
      await t.runAsync(() async {
        await r.c.markHintShown();
        await r.c.markHintShown();
        expect(r.c.hintDue, isFalse);
        await r.c.markHintShown();
      });
      expect(r.c.settings.hintShown, 3);
    });
  });

  group('мини-панель: режим окна', () {
    test('открыть, «Открыть», потеря фокуса, Esc', () async {
      var now = DateTime(2026, 1, 1, 12);
      final api = FakeCompact();
      final m = WindowMode(api, clock: () => now);
      await m.onTrayClick();
      expect(m.compact, isTrue);
      expect(api.calls, ['enter']);
      // Потеря фокуса сразу после показа — не закрывает.
      await m.onBlur();
      expect(m.compact, isTrue);
      now = now.add(const Duration(seconds: 2));
      await m.onBlur();
      expect(m.compact, isFalse);
      expect(api.calls, ['enter', 'hide', 'leave']);
      // Снова открыть и «Открыть» (большое окно).
      now = now.add(const Duration(seconds: 2));
      await m.onTrayClick();
      expect(m.compact, isTrue);
      await m.openFull();
      expect(m.compact, isFalse);
      expect(api.calls.sublist(3), ['enter', 'leave', 'full']);
      // Esc.
      now = now.add(const Duration(seconds: 2));
      await m.openCompact();
      await m.closeCompact();
      expect(m.compact, isFalse);
      expect(api.calls.sublist(6), ['enter', 'hide', 'leave']);
      // Blur в обычном режиме ничего не делает.
      final n = api.calls.length;
      await m.onBlur();
      expect(api.calls.length, n);
    });

    test('двойной клик по трею — большое окно; клик, закрывший панель потерей фокуса, не открывает её заново', () async {
      var now = DateTime(2026, 1, 1, 12);
      final api = FakeCompact();
      final m = WindowMode(api, clock: () => now);
      await m.onTrayClick();
      now = now.add(const Duration(milliseconds: 200));
      await m.onTrayClick();
      expect(m.compact, isFalse);
      expect(api.calls.last, 'full');
      // Закрылась от blur, и тут же пришёл тот же клик.
      now = now.add(const Duration(seconds: 5));
      await m.onTrayClick();
      now = now.add(const Duration(seconds: 1));
      await m.onBlur();
      final n = api.calls.length;
      now = now.add(const Duration(milliseconds: 100));
      await m.onTrayClick();
      expect(api.calls.length, n);
      expect(m.compact, isFalse);
    });

    test('место панели: над трей справа снизу; панель задач сверху/слева; не выходит за экран', () {
      const screen = Rect.fromLTWH(0, 0, 1920, 1080);
      final bottom = compactOrigin(screen: screen, work: const Rect.fromLTRB(0, 0, 1920, 1040));
      expect(bottom, const Offset(1920 - 360 - 12, 1040 - 460 - 12));
      final top = compactOrigin(screen: screen, work: const Rect.fromLTRB(0, 40, 1920, 1080));
      expect(top, const Offset(1920 - 360 - 12, 52));
      final left = compactOrigin(screen: screen, work: const Rect.fromLTRB(60, 0, 1920, 1080));
      expect(left, const Offset(72, 1080 - 460 - 12));
      final tiny = compactOrigin(screen: const Rect.fromLTWH(0, 0, 300, 300), work: const Rect.fromLTWH(0, 0, 300, 300));
      expect(tiny, Offset.zero);
    });

    testWidgets('панель в окне: плитки, «Открыть», Esc, без переполнения 360×460', (t) async {
      var now = DateTime(2026, 1, 1, 12);
      final api = FakeCompact();
      final mode = WindowMode(api, clock: () => now);
      Future<void> size(Size s) async {
        t.view.physicalSize = s;
        await t.pump();
      }

      final r = await _pump(t, const Size(900, 600), [
        for (var i = 0; i < 8; i++) _pr('p$i', 'Очень длинное название профиля $i', pinned: i == 5),
      ], mode: mode);
      expect(find.byType(MiniPanel), findsNothing);
      await mode.openCompact();
      await size(const Size(360, 460));
      expect(find.byType(MiniPanel), findsOneWidget);
      expect(find.text('Профили ПК', findRichText: true), findsNothing); // заголовок с эмодзи
      expect(find.text('🖥 Профили ПК'), findsOneWidget);
      expect(find.byKey(const Key('mini-open')), findsOneWidget);
      expect(find.byKey(const Key('mini-revert')), findsOneWidget);
      expect(find.byKey(const Key('mini-status')), findsOneWidget);
      // Закреплённый — первый в сетке.
      expect(t.getTopLeft(find.byKey(const ValueKey('mini-tile-p5'))).dx, lessThan(t.getTopLeft(find.byKey(const ValueKey('mini-tile-p0'))).dx));
      // Активный профиль: кнопка «Вернуть» оживает.
      await t.tap(find.byKey(const ValueKey('mini-tile-p1')));
      await _until(t, () => r.c.activeId == 'p1');
      await t.pump();
      expect(find.text('Активен: Очень длинное название профиля 1'), findsOneWidget);
      // Esc закрывает панель.
      now = now.add(const Duration(seconds: 1));
      await size(const Size(900, 600));
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      expect(mode.compact, isFalse);
      expect(api.calls, containsAllInOrder(['enter', 'hide', 'leave']));
      expect(find.byType(MiniPanel), findsNothing);
      // «Открыть» возвращает большое окно.
      await mode.openCompact();
      await size(const Size(360, 460));
      await size(const Size(900, 600));
      await t.tap(find.byKey(const Key('mini-open')));
      await t.pump();
      expect(mode.compact, isFalse);
      expect(api.calls.last, 'full');
      expect(find.byType(MiniPanel), findsNothing);
      // Потеря фокуса.
      await mode.openCompact();
      await size(const Size(360, 460));
      await size(const Size(900, 600));
      now = now.add(const Duration(seconds: 1));
      await mode.onBlur();
      await t.pump();
      expect(find.byType(MiniPanel), findsNothing);
    });
  });

  group('без переполнения', () {
    for (final size in const [Size(900, 600), Size(1280, 800)]) {
      testWidgets('главная ${size.width.toInt()}x${size.height.toInt()}: фон, закрепление, подсказка', (t) async {
        final r = await _pump(t, size, [
          _pr('a', 'Очень длинное название игры один', bg: 'builtin:cinema', pinned: true),
          _pr('b', 'Очень длинное название игры два', bg: 'builtin:mountains'),
          _pr('c', 'Ещё', bg: 'builtin:city-neon'),
          for (var i = 0; i < 6; i++) _pr('x$i', 'Игра $i'),
        ]);
        expect(find.byKey(const Key('home-bg')), findsOneWidget);
        expect(find.byKey(const Key('hero-glow')), findsOneWidget);
        final g = await t.createGesture(kind: PointerDeviceKind.mouse);
        await g.addPointer(location: Offset.zero);
        await g.moveTo(t.getCenter(find.byKey(const ValueKey('card-b'))));
        await t.pump(const Duration(milliseconds: 300));
        expect(r.c.profilesIn(gamesGroupId).first.id, 'a');
        await t.pumpWidget(const SizedBox());
      });
    }
  });
}

const profileColorsForTest = <int>[0xFF00E5FF, 0xFFFF6A00, 0xFFB026FF, 0xFFFF2D75, 0xFF4CFF8A, 0xFFFFE600, 0xFF3D7BFF, 0xFF9AA3D6];

Future<String> _writeFile(Directory dir, String name, List<int> bytes) async {
  final f = File(p.join(dir.path, name));
  f.writeAsBytesSync(bytes);
  return f.path;
}

