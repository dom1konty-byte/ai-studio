// Скриншот главного экрана для сообщения в Telegram (сборка на GitHub).
// Запуск: flutter test --update-goldens --dart-define=SCREENSHOTS=true test/screenshot_test.dart
// Обычный `flutter test` его пропускает. Картинка: build/telegram/screenshot.png
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pleer/app/app.dart';
import 'package:pleer/audio/audio_handler.dart';
import 'package:pleer/state/library.dart';
import 'package:pleer/state/permission.dart';
import 'package:pleer/state/player.dart';
import 'package:pleer/storage/prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes/fakes.dart';

const _enabled = bool.fromEnvironment('SCREENSHOTS');

Future<void> _loadFonts() async {
  final dir = Directory('${Platform.environment['FLUTTER_ROOT'] ?? ''}/bin/cache/artifacts/material_fonts');
  if (!dir.existsSync()) return;
  Future<void> load(String family, Iterable<File> files) async {
    final loader = FontLoader(family);
    for (final f in files) {
      loader.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
    }
    await loader.load();
  }

  final files = dir.listSync().whereType<File>();
  await load('Roboto', files.where((f) => f.path.contains('Roboto-')));
  await load('MaterialIcons', files.where((f) => f.path.endsWith('MaterialIcons-Regular.otf')));
}

void main() {
  testWidgets('скриншот главного экрана', skip: !_enabled, (tester) async {
    await _loadFonts();
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final handler = WolnaAudioHandler(FakePlayerEngine());
    final tracks = [
      makeTrack(1, title: 'Утренний свет', artist: 'Ника', album: 'Сад'),
      makeTrack(2, title: 'Берег', artist: 'Олег', album: 'Море'),
      makeTrack(3, title: 'Волна', artist: 'Олег', album: 'Море'),
      makeTrack(4, title: 'Ночной город', artist: 'Ника', album: 'Сад'),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          permissionServiceProvider.overrideWithValue(FakePermissionService(AccessStatus.granted)),
          scannerProvider.overrideWithValue(FakeScanner(tracks)),
          audioHandlerProvider.overrideWithValue(handler),
          animationsEnabledProvider.overrideWithValue(false),
          sharedPrefsProvider.overrideWithValue(prefs),
        ],
        child: const WolnaApp(),
      ),
    );
    await tester.pumpAndSettle();
    await handler.playTracks(tracks.sublist(0, 2), index: 1);
    await tester.pump(const Duration(milliseconds: 800));
    await expectLater(find.byType(WolnaApp), matchesGoldenFile('../build/telegram/screenshot.png'));
  });
}
