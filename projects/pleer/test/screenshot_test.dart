// Снимки экранов для проверки вида (сборка на GitHub и локально).
// Запуск: flutter test --update-goldens --dart-define=SCREENSHOTS=true test/screenshot_test.dart
// Обычный `flutter test` его пропускает. Картинки: build/shots/*.png и build/telegram/screenshot.png
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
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

const _enabled = bool.fromEnvironment('SCREENSHOTS');

/// Путь к корню пакета из .dart_tool/package_config.json (шрифт значков лежит в pub cache).
String? _packageRoot(String name) {
  final cfg = jsonDecode(File('.dart_tool/package_config.json').readAsStringSync()) as Map<String, dynamic>;
  for (final p in cfg['packages'] as List) {
    if (p['name'] == name) {
      final uri = Uri.parse(p['rootUri'] as String);
      return uri.isAbsolute ? uri.toFilePath() : Directory('.dart_tool').uri.resolveUri(uri).toFilePath();
    }
  }
  return null;
}

Future<void> _load(String family, File file) async {
  if (!file.existsSync()) return;
  final loader = FontLoader(family)..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
  await loader.load();
}

Future<void> _loadFonts() async {
  // Все три начертания Inter в одном семействе: движок выбирает по жирности из самих файлов.
  final inter = FontLoader('Inter');
  for (final w in ['Regular', 'Medium', 'Bold']) {
    inter.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Inter-$w.otf').readAsBytesSync())));
  }
  await inter.load();
  final symbols = _packageRoot('material_symbols_icons');
  if (symbols != null) {
    await _load('packages/material_symbols_icons/MaterialSymbolsSharp', File('$symbols/lib/fonts/MaterialSymbolsSharp.ttf'));
  }
  final root = Platform.environment['FLUTTER_ROOT'] ?? '';
  await _load('MaterialIcons', File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'));
}

/// Цветная картинка-обложка 200x200 (чтобы видеть ч/б фильтр).
Future<Uint8List> _makeArt() async {
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec);
  const rect = Rect.fromLTWH(0, 0, 200, 200);
  canvas.drawRect(
    rect,
    Paint()
      ..shader = ui.Gradient.linear(Offset.zero, const Offset(200, 200), const [Color(0xFFE0457B), Color(0xFF2B6CD9), Color(0xFFF2C14E)], const [0, 0.5, 1]),
  );
  canvas.drawCircle(const Offset(100, 100), 50, Paint()..color = const Color(0xFF1B1B1B));
  final img = await rec.endRecording().toImage(200, 200);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

class _ArtScanner extends FakeScanner {
  _ArtScanner(super.tracks, this.art);

  final Uint8List art;

  @override
  Future<Uint8List?> artwork(int albumId) async => albumId == 1 ? art : null;
}

void main() {
  testWidgets('снимки: главный, альбомы, плеер, очередь, настройки', skip: !_enabled, (tester) async {
    await _loadFonts();
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final handler = WolnaAudioHandler(FakePlayerEngine());
    final art = (await tester.runAsync(_makeArt))!;
    final tracks = [
      makeTrack(1, title: 'Утренний свет', artist: 'Ника', album: 'Сад', albumId: 1),
      makeTrack(2, title: 'Берег', artist: 'Олег', album: 'Море', albumId: 2),
      makeTrack(3, title: 'Волна, которая пришла издалека и не ушла', artist: 'Олег', album: 'Море', albumId: 2),
      makeTrack(4, title: 'Ночной город', artist: 'Ника', album: 'Сад', albumId: 1),
      makeTrack(5, title: 'Night Drive', artist: 'The Midnight Machine Orchestra', album: 'Highway', albumId: 3),
      makeTrack(6, title: 'Эхо', artist: 'Олег', album: 'Море', albumId: 2),
      makeTrack(7, title: 'Лето', artist: 'Ника', album: 'Сад', albumId: 1),
      makeTrack(8, title: 'Дождь', artist: 'Ника', album: 'Сад', albumId: 1),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          permissionServiceProvider.overrideWithValue(FakePermissionService(AccessStatus.granted)),
          scannerProvider.overrideWithValue(_ArtScanner(tracks, art)),
          audioHandlerProvider.overrideWithValue(handler),
          animationsEnabledProvider.overrideWithValue(false),
          sharedPrefsProvider.overrideWithValue(prefs),
        ],
        child: const WolnaApp(),
      ),
    );
    Future<void> settle() async {
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pumpAndSettle();
    }

    Future<void> shot(String name) => expectLater(find.byType(WolnaApp), matchesGoldenFile('../build/shots/$name.png'));

    await settle();
    await handler.playTracks(tracks, index: 2);
    await tester.pump(const Duration(milliseconds: 800));
    await settle();
    await shot('home');
    // Картинка для сообщения в Telegram (её ждёт workflow сборки).
    await expectLater(find.byType(WolnaApp), matchesGoldenFile('../build/telegram/screenshot.png'));

    await tester.tap(find.text('АЛЬБОМЫ'));
    await settle();
    await shot('albums');

    await tester.ensureVisible(find.text('Сад'));
    await tester.pump();
    await tester.tap(find.text('Сад'));
    await settle();
    await shot('collection');
    await tester.tap(find.byIcon(Symbols.arrow_back_sharp));
    await settle();

    await tester.tap(find.byType(Hero).first);
    await settle();
    await shot('player');

    await tester.tap(find.byIcon(Symbols.queue_music_sharp));
    await settle();
    await shot('queue');
    await tester.tapAt(const Offset(180, 20));
    await settle();
    await tester.tap(find.byIcon(Symbols.expand_more_sharp));
    await settle();

    await tester.tap(find.byIcon(Symbols.settings_sharp));
    await settle();
    await shot('settings');
    await tester.tap(find.byIcon(Symbols.arrow_back_sharp));
    await settle();
    await tester.tap(find.text('ТРЕКИ'));
    await settle();

    // Крупный системный шрифт (1.5 зажимается до 1.3) и узкий экран 320dp.
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await settle();
    await shot('home-textscale');
    tester.view.physicalSize = const Size(640, 1136);
    await settle();
    await shot('home-320dp');
    await tester.tap(find.text('Волна, которая пришла издалека и не ушла').last);
    await settle();
    await shot('player-320dp');
  });
}
