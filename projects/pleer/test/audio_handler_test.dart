import 'dart:async';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pleer/audio/audio_handler.dart';
import 'package:pleer/models/track.dart';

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

  group('позиция при открытии трека', () {
    test('restore: пока трек открывается, position и снимок отдают сохранённую позицию', () async {
      engine.loadGate = Completer<void>();
      final done = handler.restore(tracks, index: 1, position: const Duration(seconds: 65));
      await pumpEvents();
      expect(handler.isLoading, isTrue);
      expect(handler.position, const Duration(seconds: 65));
      engine.loadGate!.complete();
      expect(await done, isTrue);
      expect(handler.isLoading, isFalse);
      expect(engine.position, const Duration(seconds: 65));
    });

    test('смена трека: позиция прошлого трека не просачивается', () async {
      await handler.playTracks(tracks);
      engine.position = const Duration(seconds: 100);
      engine.loadGate = Completer<void>();
      final next = handler.skipToNext();
      await pumpEvents();
      expect(handler.position, Duration.zero);
      engine.loadGate!.complete();
      await next;
    });
  });

  group('громкость при ducking', () {
    test('конец любого прерывания и play() возвращают громкость', () async {
      await handler.playTracks(tracks);
      await handler.handleInterruption(AudioInterruptionEvent(true, AudioInterruptionType.duck));
      expect(engine.volume, closeTo(0.4, 1e-9));
      await handler.handleInterruption(AudioInterruptionEvent(false, AudioInterruptionType.pause));
      expect(engine.volume, 1);

      await handler.handleInterruption(AudioInterruptionEvent(true, AudioInterruptionType.duck));
      await handler.handleInterruption(AudioInterruptionEvent(true, AudioInterruptionType.unknown));
      expect(engine.volume, 1, reason: 'пауза от другого приложения снимает приглушение');

      await handler.handleInterruption(AudioInterruptionEvent(true, AudioInterruptionType.duck));
      await handler.play();
      expect(engine.volume, 1);
    });
  });

  group('play и закрытие задачи', () {
    test('play() после stop() открывает трек заново', () async {
      await handler.playTracks(tracks, index: 1);
      await handler.stop();
      expect(handler.mediaItem.value, isNull);
      await handler.play();
      expect(handler.mediaItem.value?.id, '2');
      expect(engine.currentId, 2);
      expect(engine.playing, isTrue);
    });

    test('onTaskRemoved: играет — продолжает, на паузе — останавливает', () async {
      await handler.playTracks(tracks);
      await pumpEvents();
      await handler.onTaskRemoved();
      expect(handler.mediaItem.value, isNotNull);
      expect(engine.playing, isTrue);
      await handler.pause();
      await pumpEvents();
      await handler.onTaskRemoved();
      expect(handler.mediaItem.value, isNull);
    });
  });

  group('restore: ошибка открытия', () {
    test('очередь сбрасывается тихо, без события «не открылся»', () async {
      engine.failIds.add(2);
      final failed = <int>[];
      handler.failedTracks.listen((t) => failed.add(t.id));
      final ok = await handler.restore(tracks, index: 1);
      await pumpEvents();
      expect(ok, isFalse);
      expect(failed, isEmpty);
      expect(handler.currentIndex, -1);
      expect(handler.currentTrack, isNull);
      expect(handler.mediaItem.value, isNull);
      expect(handler.tracks, isEmpty);
    });
  });

  test('системная очередь — окно вокруг текущего, полный список остаётся в tracks', () async {
    final big = [for (var i = 1; i <= 500; i++) makeTrack(i)];
    await handler.playTracks(big, index: 250);
    expect(handler.tracks.length, 500);
    expect(handler.queue.value.length, 101);
    expect(handler.queue.value[handler.playbackState.value.queueIndex!].id, '251');
    expect(handler.currentIndex, 250);
  });

  test('длины нет в тегах — берётся у проигрывателя', () async {
    final t = Track(id: 9, title: 'Sea', artist: 'BTS', album: 'A', albumId: 1, path: '/x/9.mp3', durationMs: 0);
    engine.duration = const Duration(minutes: 3, seconds: 41);
    await handler.playTracks([t], index: 0);
    await pumpEvents();
    expect(handler.mediaItem.value?.duration, const Duration(minutes: 3, seconds: 41));
    expect(handler.currentTrack?.durationMs, 221000);
  });
}
