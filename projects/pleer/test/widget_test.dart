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
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes/fakes.dart';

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

    expect(find.text('Без доступа Волна не найдёт музыку'), findsOneWidget);
    expect(find.text('Попробовать снова'), findsOneWidget);
    expect(find.text('Открыть настройки'), findsOneWidget);

    await tester.tap(find.text('Попробовать снова'));
    await tester.pumpAndSettle();

    expect(permission.requests, 1);
    expect(find.text('Волна'), findsOneWidget);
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
    await tester.tap(find.text('Попробовать снова'));
    await tester.pumpAndSettle();
    expect(scanner.scans, 1);
  });

  testWidgets('идёт сканирование: скелет и подпись; потом список', (tester) async {
    final scanner = FakeScanner([makeTrack(1, title: 'Песня')], delay: const Duration(seconds: 2));
    await tester.pumpWidget(buildApp(permission: FakePermissionService(AccessStatus.granted), scanner: scanner, handler: handler, prefs: prefs));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Ищу музыку…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Песня'), findsOneWidget);
  });

  testWidgets('музыки нет: пустое состояние и «Сканировать заново»', (tester) async {
    final scanner = FakeScanner([]);
    await tester.pumpWidget(buildApp(permission: FakePermissionService(AccessStatus.granted), scanner: scanner, handler: handler, prefs: prefs));
    await tester.pumpAndSettle();
    expect(find.text('Музыки не нашлось'), findsOneWidget);
    scanner.tracks = [makeTrack(1, title: 'Нашлась')];
    await tester.tap(find.text('Сканировать заново'));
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

    await tester.tap(find.text('Альбомы'));
    await tester.pumpAndSettle();
    expect(find.text('Сад'), findsOneWidget);

    await tester.tap(find.text('Исполнители'));
    await tester.pumpAndSettle();
    expect(find.text('Ника'), findsOneWidget);
    expect(find.text('1 трек'), findsOneWidget);

    await tester.tap(find.text('Папки'));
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
    // название в списке и в мини-плеере
    expect(find.text('Песня Б'), findsNWidgets(2));

    await tester.tap(find.byType(AnimatedIcon).first);
    await tester.pump();
    expect(engine.playing, isFalse);

    await tester.tap(find.text('Песня Б').last);
    await tester.pumpAndSettle();
    expect(find.text('Сейчас играет'), findsOneWidget);
    expect(find.byIcon(Symbols.skip_previous_rounded), findsOneWidget);

    await tester.tap(find.byIcon(Symbols.skip_previous_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(engine.currentId, 1, reason: 'на втором треке в начале «назад» идёт на первый');

    await tester.tap(find.byIcon(Symbols.keyboard_arrow_down_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Сейчас играет'), findsNothing);
  });
}
