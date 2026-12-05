import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pleer/audio/audio_handler.dart';

import 'fakes/fakes.dart';

void main() {
  late FakePlayerEngine engine;
  late WolnaAudioHandler handler;
  final tracks = [for (var i = 1; i <= 4; i++) makeTrack(i)];

  setUp(() {
    engine = FakePlayerEngine();
    handler = WolnaAudioHandler(engine, random: Random(1));
  });

  test('playTracks запускает выбранный трек и публикует очередь и MediaItem', () async {
    await handler.playTracks(tracks, index: 2);
    await pumpEvents();
    expect(engine.currentId, 3);
    expect(engine.playing, isTrue);
    expect(handler.queue.value.map((m) => m.id), ['1', '2', '3', '4']);
    expect(handler.mediaItem.value?.title, 'Трек 3');
    expect(handler.playbackState.value.queueIndex, 2);
    expect(handler.playbackState.value.playing, isTrue);
  });

  test('следующий и предыдущий; на краях без повтора ничего не ломается', () async {
    await handler.playTracks(tracks, index: 3);
    await handler.skipToNext();
    expect(engine.currentId, 4, reason: 'после последнего трека без repeat остаёмся на нём');
    await handler.skipToPrevious();
    expect(engine.currentId, 3);
    await handler.playTracks(tracks);
    await handler.skipToPrevious();
    expect(engine.currentId, 1, reason: 'на первом треке «назад» перематывает на начало');
    expect(engine.position, Duration.zero);
  });

  test('«назад» после 3 секунд перематывает на начало текущего', () async {
    await handler.playTracks(tracks, index: 2);
    engine.position = const Duration(seconds: 10);
    await handler.skipToPrevious();
    expect(handler.currentIndex, 2);
    expect(engine.position, Duration.zero);
  });

  test('repeat all: с последнего на первый и с первого на последний', () async {
    await handler.setRepeatMode(AudioServiceRepeatMode.all);
    await handler.playTracks(tracks, index: 3);
    await handler.skipToNext();
    expect(handler.currentIndex, 0);
    await handler.skipToPrevious();
    expect(handler.currentIndex, 3);
  });

  test('repeat one: трек доигрался, играет заново', () async {
    await handler.setRepeatMode(AudioServiceRepeatMode.one);
    await handler.playTracks(tracks);
    engine.position = const Duration(seconds: 100);
    engine.complete();
    await pumpEvents();
    expect(handler.currentIndex, 0);
    expect(engine.position, Duration.zero);
    expect(engine.playing, isTrue);
  });

  test('трек доигрался: идёт следующий; в конце очереди без repeat пауза и перемотка', () async {
    await handler.playTracks(tracks, index: 2);
    engine.complete();
    await pumpEvents();
    expect(handler.currentIndex, 3);
    engine.complete();
    await pumpEvents();
    expect(handler.currentIndex, 3);
    expect(engine.playing, isFalse);
    expect(engine.position, Duration.zero);
  });

  test('shuffle: текущий трек остаётся первым, состав очереди тот же; выключение возвращает порядок', () async {
    await handler.playTracks(tracks, index: 2);
    await handler.setShuffleMode(AudioServiceShuffleMode.all);
    expect(handler.currentTrack?.id, 3);
    expect(handler.currentIndex, 0);
    expect(handler.tracks.map((t) => t.id).toSet(), {1, 2, 3, 4});
    await handler.setShuffleMode(AudioServiceShuffleMode.none);
    expect(handler.tracks.map((t) => t.id), [1, 2, 3, 4]);
    expect(handler.currentTrack?.id, 3);
    expect(handler.currentIndex, 2);
    expect(engine.loaded, [3], reason: 'смена shuffle не перезапускает трек');
  });

  test('удаление из очереди: до текущего сдвигает индекс, текущего переключает на следующий', () async {
    await handler.playTracks(tracks, index: 2);
    await handler.removeQueueItemAt(0);
    expect(handler.currentIndex, 1);
    expect(handler.currentTrack?.id, 3);
    await handler.removeQueueItemAt(1);
    expect(handler.currentTrack?.id, 4);
    expect(engine.currentId, 4);
    await handler.removeQueueItemAt(0);
    expect(handler.tracks.map((t) => t.id), [4]);
    await handler.removeQueueItemAt(0);
    expect(handler.queue.value, isEmpty);
    expect(handler.mediaItem.value, isNull);
  });

  test('трек не открылся: сообщаем и пропускаем к следующему', () async {
    engine.failIds.add(2);
    final failed = <int>[];
    handler.failedTracks.listen((t) => failed.add(t.id));
    await handler.playTracks(tracks);
    await handler.skipToNext();
    await pumpEvents();
    expect(failed, [2]);
    expect(engine.currentId, 3);
    expect(handler.currentIndex, 2);
  });

  test('быстрые нажатия «вперёд»: играет последний выбранный', () async {
    await handler.playTracks(tracks);
    await Future.wait([handler.skipToNext(), handler.skipToNext()]);
    expect(handler.currentIndex, 2);
    expect(engine.currentId, 3);
  });

  test('звонок: пауза и возобновление; другое приложение с «тише»: громкость', () async {
    await handler.playTracks(tracks);
    await pumpEvents();
    await handler.handleInterruption(AudioInterruptionEvent(true, AudioInterruptionType.pause));
    expect(engine.playing, isFalse);
    await handler.handleInterruption(AudioInterruptionEvent(false, AudioInterruptionType.pause));
    expect(engine.playing, isTrue);

    await handler.handleInterruption(AudioInterruptionEvent(true, AudioInterruptionType.duck));
    expect(engine.volume, lessThan(1));
    await handler.handleInterruption(AudioInterruptionEvent(false, AudioInterruptionType.duck));
    expect(engine.volume, 1);
  });

  test('пауза пользователем во время звонка не возобновляется сама', () async {
    await handler.playTracks(tracks);
    await pumpEvents();
    await handler.pause();
    await pumpEvents();
    await handler.handleInterruption(AudioInterruptionEvent(true, AudioInterruptionType.pause));
    await handler.handleInterruption(AudioInterruptionEvent(false, AudioInterruptionType.pause));
    expect(engine.playing, isFalse);
  });

  test('наушники отключили: пауза', () async {
    await handler.playTracks(tracks);
    await pumpEvents();
    await handler.handleBecomingNoisy();
    expect(engine.playing, isFalse);
  });
}
