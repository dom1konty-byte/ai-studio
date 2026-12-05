import 'package:audio_session/audio_session.dart';

import 'audio_handler.dart';

/// Настраивает звуковую сессию Android: «музыка», фокус звука,
/// пауза при отключении наушников, тише/пауза при звонке.
Future<void> bindAudioSession(WolnaAudioHandler handler) async {
  final session = await AudioSession.instance;
  await session.configure(const AudioSessionConfiguration.music());
  // Подписки хранит хендлер и отменяет в dispose().
  handler.addSubscription(session.interruptionEventStream.listen(handler.handleInterruption));
  handler.addSubscription(session.becomingNoisyEventStream.listen((_) => handler.handleBecomingNoisy()));
}
