import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pleer/app/app.dart';
import 'package:pleer/audio/audio_handler.dart';
import 'package:pleer/state/favorites.dart';
import 'package:pleer/state/library.dart';
import 'package:pleer/state/permission.dart';
import 'package:pleer/state/player.dart';
import 'package:pleer/state/playlists.dart';
import 'package:pleer/state/settings.dart';
import 'package:pleer/storage/prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes/fakes.dart';

void main() {
  late FakePlayerEngine engine;
  late WolnaAudioHandler handler;
  late SharedPreferences prefs;
  late ProviderContainer container;

  Future<void> start(WidgetTester tester) async {
    final scanner = FakeScanner([
      makeTrack(1, title: 'Берег', artist: 'Олег', album: 'Море'),
      makeTrack(2, title: 'Сад', artist: 'Ника', album: 'Лето'),
      makeTrack(3, title: 'Ночь', artist: 'Ника', album: 'Лето'),
    ]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          permissionServiceProvider.overrideWithValue(FakePermissionService(AccessStatus.granted)),
          scannerProvider.overrideWithValue(scanner),
          audioHandlerProvider.overrideWithValue(handler),
          sharedPrefsProvider.overrideWithValue(prefs),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return const WolnaApp();
          },
        ),
      ),
    );
    // Анимации выключаем через настоящую настройку, чтобы тесты шли быстро и проверяли её же.
    container.read(animationsSettingProvider.notifier).set(false);
    await tester.pumpAndSettle();
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    engine = FakePlayerEngine();
    handler = WolnaAudioHandler(engine, random: Random(1));
  });

  testWidgets('поиск: результаты после паузы 200 мс, по исполнителю; пустой результат', (tester) async {
    await start(tester);
    await tester.tap(find.byIcon(Symbols.search_sharp));
    await tester.pumpAndSettle();
    expect(find.text('Введи название'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'ника');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Введи название'), findsOneWidget, reason: 'до 200 мс результаты не появляются');
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
    expect(find.text('Берег'), findsNothing);
    expect(find.text('Сад'), findsOneWidget);
    expect(find.text('Ночь'), findsOneWidget);

    await tester.enterText(find.byType(EditableText), 'яяя');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(find.text('Ничего не найдено'), findsOneWidget);
  });

  testWidgets('плейлисты: создать из вкладки, добавить трек из долгое нажатие, открыть', (tester) async {
    await start(tester);
    await tester.tap(find.text('Плейлисты').last);
    await tester.pumpAndSettle();
    expect(find.text('Плейлистов ещё нет'), findsOneWidget);

    await tester.tap(find.text('+ Новый плейлист'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'Дорога');
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Создать')));
    await tester.pumpAndSettle();
    expect(find.text('Дорога'), findsOneWidget);
    expect(find.text('0 треков'), findsOneWidget);

    await tester.tap(find.text('Музыка'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Берег'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Добавить в плейлист'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Дорога'));
    await tester.pumpAndSettle();
    expect(container.read(playlistsProvider).single.trackIds, hasLength(1));
  });

  testWidgets('избранное: «В избранное» из меню трека, список на вкладке', (tester) async {
    await start(tester);
    expect(container.read(favoritesProvider), isEmpty);
    await tester.longPress(find.text('Берег'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('В избранное'));
    await tester.pumpAndSettle();
    expect(container.read(favoritesProvider), hasLength(1));

    await tester.tap(find.text('Избранное').last);
    await tester.pumpAndSettle();
    expect(find.text('Избранное пусто'), findsNothing);
  });

  testWidgets('очередь: шторка из плеера, тап играет, удаление', (tester) async {
    await start(tester);
    await tester.tap(find.text('Сад'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Сад').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Symbols.queue_music_sharp));
    await tester.pumpAndSettle();
    expect(find.text('Дальше'), findsOneWidget);
    expect(find.text('Ночь'), findsOneWidget);

    await tester.tap(find.text('Ночь'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(engine.currentId, 3);

    await tester.tap(find.text('Очистить'));
    await tester.pumpAndSettle();
    expect(handler.tracks.map((t) => t.id), [3]);
  });

  testWidgets('настройки: «Анимации» и «Цветные обложки» сохраняются', (tester) async {
    await start(tester);
    await tester.tap(find.byIcon(Symbols.settings_sharp));
    await tester.pumpAndSettle();
    expect(prefs.getBool('animations'), isFalse, reason: 'выключили в start()');
    expect(container.read(colorCoversProvider), isFalse);
    await tester.tap(find.byType(Switch).first);
    await tester.pump();
    expect(prefs.getBool('animations'), isTrue);
    expect(find.text('Анимации'), findsOneWidget);
    expect(find.text('Пересканировать музыку'), findsOneWidget);
    expect(find.textContaining(appVersion), findsOneWidget);
    await tester.tap(find.byType(Switch).first);
    await tester.pump();
    expect(prefs.getBool('animations'), isFalse);
    expect(container.read(animationsEnabledProvider), isFalse);

    await tester.tap(find.byType(Switch).last);
    await tester.pump();
    expect(find.text('Цветные обложки'), findsOneWidget);
    expect(prefs.getBool('color_covers'), isTrue);
    expect(container.read(colorCoversProvider), isTrue);
  });
}
