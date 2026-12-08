import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'audio/audio_handler.dart';
import 'audio/just_audio_engine.dart';
import 'audio/session.dart';
import 'data/crash_log.dart';
import 'data/documents_scanner.dart';
import 'data/scanner.dart';
import 'data/media_store_scanner.dart';
import 'state/library.dart' show scannerProvider;
import 'state/player.dart';
import 'storage/prefs.dart';

Future<void> main() async {
  await runZonedGuarded(_start, (e, s) => crashLog.record('ZONE', e, s));
}

Future<void> _start() async {
  WidgetsFlutterBinding.ensureInitialized();
  crashLog.install();
  final prefs = await SharedPreferences.getInstance();
  final TrackScanner scanner = Platform.isIOS ? DocumentsScanner() : MediaStoreScanner();
  final handler = await AudioService.init(
    builder: () => WolnaAudioHandler(JustAudioEngine(), artwork: scanner.artwork),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.aistudio.pleer.playback',
      androidNotificationChannelName: 'Воспроизведение',
      androidNotificationOngoing: false,
      androidNotificationIcon: 'drawable/ic_notification',
    ),
  );
  await bindAudioSession(handler);
  runApp(
    ProviderScope(
      overrides: [
        scannerProvider.overrideWithValue(scanner),
        audioHandlerProvider.overrideWithValue(handler),
        sharedPrefsProvider.overrideWithValue(prefs),
      ],
      child: const WolnaApp(),
    ),
  );
}
