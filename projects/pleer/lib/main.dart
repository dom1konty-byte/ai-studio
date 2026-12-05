import 'package:audio_service/audio_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'audio/audio_handler.dart';
import 'audio/just_audio_engine.dart';
import 'audio/session.dart';
import 'state/player.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final handler = await AudioService.init(
    builder: () => WolnaAudioHandler(JustAudioEngine()),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.aistudio.pleer.playback',
      androidNotificationChannelName: 'Воспроизведение',
      androidNotificationOngoing: false,
    ),
  );
  await bindAudioSession(handler);
  runApp(ProviderScope(overrides: [audioHandlerProvider.overrideWithValue(handler)], child: const WolnaApp()));
}
