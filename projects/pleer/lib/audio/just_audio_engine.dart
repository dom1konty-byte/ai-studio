import 'dart:async';
import 'dart:io';

import 'package:just_audio/just_audio.dart';

import '../models/track.dart';
import 'player_engine.dart';

/// Движок на just_audio. Фокус звука и наушники обрабатывает наш код
/// (см. session.dart), поэтому встроенная обработка прерываний выключена.
class JustAudioEngine implements PlayerEngine {
  JustAudioEngine([AudioPlayer? player]) : _player = player ?? AudioPlayer(handleInterruptions: false);

  final AudioPlayer _player;

  @override
  Stream<bool> get playingStream => _player.playingStream;

  @override
  Stream<EngineStatus> get statusStream => _player.processingStateStream.map(
        (s) => switch (s) {
          ProcessingState.idle => EngineStatus.idle,
          ProcessingState.loading || ProcessingState.buffering => EngineStatus.loading,
          ProcessingState.ready => EngineStatus.ready,
          ProcessingState.completed => EngineStatus.completed,
        },
      );

  @override
  Stream<Duration> get positionStream => _player.positionStream;

  @override
  Duration get position => _player.position;

  @override
  Duration? get duration => _player.duration;

  @override
  Future<void> load(Track track, {Duration position = Duration.zero}) async {
    await _player.setAudioSource(AudioSource.uri(Platform.isIOS ? Uri.file(track.path) : Uri.parse(track.uri)), initialPosition: position);
  }

  // Future от just_audio play() завершается только при паузе/конце трека, поэтому не ждём его.
  @override
  Future<void> play() async => unawaited(_player.play());

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);

  @override
  Future<void> dispose() => _player.dispose();
}
