import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pleer/app/app.dart';
import 'package:pleer/audio/audio_handler.dart';
import 'package:pleer/state/library.dart';
import 'package:pleer/state/permission.dart';
import 'package:pleer/state/player.dart';
import 'package:pleer/storage/prefs.dart';
import 'package:pleer/ui/widgets/dot_text.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes/fakes.dart';

/// Точечный заголовок (DotMatrixText) с нужным текстом.
Finder findDot(String text) => find.byWidgetPredicate((w) => w is DotMatrixText && w.text == text);

Widget buildApp({
  required FakePermissionService permission,
  required FakeScanner scanner,
  required WolnaAudioHandler handler,
  required SharedPreferences prefs,
}) {
  return ProviderScope(
    overrides: [
      permissionServiceProvider.overrideWithValue(permission),
      scannerProvider.overrideWithValue(scanner),
      audioHandlerProvider.overrideWithValue(handler),
      animationsEnabledProvider.overrideWithValue(false),
      sharedPrefsProvider.overrideWithValue(prefs),
    ],
    child: const WolnaApp(),
  );
}

void main() {
  late FakePlayerEngine engine;
  late WolnaAudioHandler handler;

  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    engine = FakePlayerEngine();
    handler = WolnaAudioHandler(engine);
  });

  testWidgets('нет доступа: экран разрешения; после «Разрешить» виден список', (tester) async {
    final permission = FakePermissionService(AccessStatus.denied);
    final scanner = FakeScanner([makeTrack(1, title: 'Первая песня'), makeTrack(2, title: 'Вторая песня')]);
    await tester.pumpWidget(buildApp(permission: permission, scanner: scanner, handler: handler, prefs: prefs));
    await tester.pumpAndSettle();

    expect(find.text('БЕЗ ДОСТУПА ВОЛНА НЕ НАЙДЁТ МУЗЫКУ'), findsOneWidget);
    expect(find.text('ПОПРОБОВАТЬ СНОВА'), findsOneWidget);
    expect(find.text('ОТКРЫТЬ НАСТРОЙКИ'), findsOneWidget);

    await tester.tap(find.text('ПОПРОБОВАТЬ СНОВА'));
    await tester.pumpAndSettle();

    expect(permission.requests, 1);
    expect(findDot('ВОЛНА'), findsOneWidget);
    expect(find.text('Первая песня'), findsOneWidget);
    expect(find.text('Вторая песня'), findsOneWidget);
  });

  testWidgets('первый запуск: просит доступ, потом сканирует', (tester) async {
    final permission = FakePermissionService(AccessStatus.denied);
    // Статус «не выдан и не отказан» эмулируем отказом до запроса: кнопка «Разрешить» видна при unknown.
    final scanner = FakeScanner([makeTrack(1)]);
    await tester.pumpWidget(buildApp(permission: permission, scanner: scanner, handler: handler, prefs: prefs));
    await tester.pumpAndSettle();
    expect(scanner.scans, 0);
    await tester.tap(find.text('ПОПРОБОВАТЬ СНОВА'));
    await tester.pumpAndSettle();
    expect(scanner.scans, 1);
  });

  testWidgets('идёт сканирование: скелет и подпись; потом список', (tester) async {
    final scanner = FakeScanner([makeTrack(1, title: 'Песня')], delay: const Duration(seconds: 2));
    await tester.pumpWidget(buildApp(permission: FakePermissionService(AccessStatus.granted), scanner: scanner, handler: handler, prefs: prefs));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('СКАНИРУЮ…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Песня'), findsOneWidget);
  });

  testWidgets('музыки нет: пустое состояние и «Сканировать заново»', (tester) async {
    final scanner = FakeScanner([]);
    await tester.pumpWidget(buildApp(permission: FakePermissionService(AccessStatus.granted), scanner: scanner, handler: handler, prefs: prefs));
    await tester.pumpAndSettle();
    expect(find.text('НЕТ ТРЕКОВ'), findsOneWidget);
    scanner.tracks = [makeTrack(1, title: 'Нашлась')];
    await tester.tap(find.text('СКАНИРОВАТЬ ЗАНОВО'));
    await tester.pumpAndSettle();
    expect(find.text('Нашлась'), findsOneWidget);
    expect(scanner.scans, 2);
  });

  testWidgets('переключатель разделов: альбомы, исполнители, папки', (tester) async {
    final scanner = FakeScanner([
      makeTrack(1, title: 'Песня', artist: 'Ника', album: 'Сад', path: '/sd/Music/Rock/1.mp3'),
    ]);
    await tester.pumpWidget(buildApp(permission: FakePermissionService(AccessStatus.granted), scanner: scanner, handler: handler, prefs: prefs));
    await tester.pumpAndSettle();

    await tester.tap(find.text('АЛЬБОМЫ'));
    await tester.pumpAndSettle();
    expect(find.text('САД'), findsOneWidget);

    await tester.tap(find.text('АРТИСТЫ'));
    await tester.pumpAndSettle();
    expect(find.text('НИКА'), findsOneWidget);
    expect(find.text('1 ТРЕК'), findsOneWidget);

    await tester.tap(find.text('ПАПКИ'));
    await tester.pumpAndSettle();
    expect(find.text('Rock'), findsOneWidget);
  });

  testWidgets('тап по треку включает его, появляется мини-плеер; тап открывает плеер', (tester) async {
    final scanner = FakeScanner([makeTrack(1, title: 'Песня А'), makeTrack(2, title: 'Песня Б')]);
    await tester.pumpWidget(buildApp(permission: FakePermissionService(AccessStatus.granted), scanner: scanner, handler: handler, prefs: prefs));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Песня Б'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(engine.currentId, 2);
    expect(engine.playing, isTrue);
    // название в списке (текст) и в мини-плеере (точки)
    expect(find.text('Песня Б'), findsOneWidget);
    expect(findDot('Песня Б'), findsOneWidget);

    await tester.tap(find.byType(AnimatedIcon).first);
    await tester.pump();
    expect(engine.playing, isFalse);

    await tester.tap(findDot('Песня Б'));
    await tester.pumpAndSettle();
    expect(find.text('ИГРАЕТ СЕЙЧАС'), findsOneWidget);
    expect(find.byIcon(Symbols.skip_previous_sharp), findsOneWidget);

    await tester.tap(find.byIcon(Symbols.skip_previous_sharp));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(engine.currentId, 1, reason: 'на втором треке в начале «назад» идёт на первый');

    await tester.tap(find.byIcon(Symbols.expand_more_sharp));
    await tester.pumpAndSettle();
    expect(find.text('ИГРАЕТ СЕЙЧАС'), findsNothing);
  });
}
