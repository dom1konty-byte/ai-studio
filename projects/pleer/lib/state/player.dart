import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../audio/audio_handler.dart';
import '../models/track.dart';
import 'settings.dart';

/// Подменяется в main.dart (настоящий сервис) и в тестах (с фейковым движком).
final audioHandlerProvider = Provider<WolnaAudioHandler>(
  (ref) => throw UnimplementedError('audioHandlerProvider не задан'),
);

final mediaItemProvider = StreamProvider<MediaItem?>((ref) => ref.watch(audioHandlerProvider).mediaItem);
final playbackStateProvider = StreamProvider<PlaybackState>((ref) => ref.watch(audioHandlerProvider).playbackState);

/// Полная очередь для экранов (системная [queueProvider] — только окно вокруг текущего трека).
class QueueView {
  const QueueView(this.tracks, this.index);
  final List<Track> tracks;
  final int index;
}

final queueViewProvider = StreamProvider<QueueView>((ref) async* {
  final handler = ref.watch(audioHandlerProvider);
  yield QueueView(handler.tracks, handler.currentIndex);
  await for (final _ in handler.queueViewChanges) {
    yield QueueView(handler.tracks, handler.currentIndex);
  }
});

final queueProvider = StreamProvider<List<MediaItem>>((ref) => ref.watch(audioHandlerProvider).queue);
final positionProvider = StreamProvider<Duration>((ref) => ref.watch(audioHandlerProvider).positionStream);

/// Играет ли сейчас (для значков play/pause).
final isPlayingProvider = Provider<bool>((ref) => ref.watch(playbackStateProvider).value?.playing ?? false);

/// Треки, которые не удалось открыть (для снэкбара).
final failedTrackProvider = StreamProvider<Track>((ref) => ref.watch(audioHandlerProvider).failedTracks);

/// Выключатель «Анимации». Выключен: фон и свечение стоят, переходы мгновенные.
final animationsEnabledProvider = Provider<bool>((ref) => ref.watch(animationsSettingProvider));
