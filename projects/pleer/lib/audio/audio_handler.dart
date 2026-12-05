import 'dart:async';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';

import '../models/track.dart';
import 'player_engine.dart';

/// Сервис воспроизведения: очередь, shuffle/repeat, уведомление и экран блокировки.
class WolnaAudioHandler extends BaseAudioHandler with QueueHandler, SeekHandler {
  WolnaAudioHandler(this._engine, {Random? random}) : _random = random ?? Random() {
    _subs
      ..add(_engine.playingStream.listen((v) {
        _playing = v;
        _broadcast();
      }))
      ..add(_engine.statusStream.listen(_onStatus));
    _broadcast();
  }

  final PlayerEngine _engine;
  final Random _random;
  final _subs = <StreamSubscription<Object?>>[];
  final _failed = StreamController<Track>.broadcast();

  List<Track> _original = [];
  List<Track> _tracks = [];
  int _index = -1;
  bool _playing = false;
  EngineStatus _status = EngineStatus.idle;
  AudioServiceShuffleMode _shuffle = AudioServiceShuffleMode.none;
  AudioServiceRepeatMode _repeat = AudioServiceRepeatMode.none;
  int _loadToken = 0;
  int _consecutiveFailures = 0;
  bool _pausedByInterruption = false;
  double _volume = 1;
  bool _ducked = false;

  /// Сколько мс от начала трека, после которых «назад» перематывает на начало этого же трека.
  static const restartThreshold = Duration(seconds: 3);

  Stream<Duration> get positionStream => _engine.positionStream;
  Duration get position => _engine.position;

  /// Громкость плеера 0..1 (отдельно от системной).
  double get volume => _volume;

  Future<void> setVolume(double value) async {
    _volume = value.clamp(0.0, 1.0);
    await _applyVolume();
  }

  Future<void> _applyVolume() => _engine.setVolume(_ducked ? _volume * 0.4 : _volume);

  /// Треки, которые не удалось открыть (для сообщения пользователю).
  Stream<Track> get failedTracks => _failed.stream;

  List<Track> get tracks => List.unmodifiable(_tracks);
  int get currentIndex => _index;
  Track? get currentTrack => _index >= 0 && _index < _tracks.length ? _tracks[_index] : null;
  AudioServiceShuffleMode get shuffleMode => _shuffle;
  AudioServiceRepeatMode get repeatMode => _repeat;
  bool get hasNext => _index >= 0 && (_index < _tracks.length - 1 || _repeat == AudioServiceRepeatMode.all);
  bool get hasPrevious => _index >= 0;

  // ---------- очередь ----------

  /// Заменяет очередь на [tracks] и начинает играть трек [index].
  Future<void> playTracks(List<Track> tracks, {int index = 0, bool? shuffle}) async {
    if (tracks.isEmpty || index < 0 || index >= tracks.length) return;
    if (shuffle != null) {
      _shuffle = shuffle ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none;
    }
    _original = List.of(tracks);
    final first = tracks[index];
    if (_shuffle == AudioServiceShuffleMode.all) {
      _tracks = [first, ...(List.of(tracks)..removeAt(index))..shuffle(_random)];
      _index = 0;
    } else {
      _tracks = List.of(tracks);
      _index = index;
    }
    _consecutiveFailures = 0;
    _publishQueue();
    await _load(_index, play: true);
  }

  /// Восстанавливает очередь после запуска приложения: трек открыт, звук не включается.
  Future<void> restore(
    List<Track> tracks, {
    required int index,
    Duration position = Duration.zero,
    bool shuffle = false,
    AudioServiceRepeatMode repeat = AudioServiceRepeatMode.none,
  }) async {
    if (tracks.isEmpty || index < 0 || index >= tracks.length) return;
    _shuffle = shuffle ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none;
    _repeat = repeat == AudioServiceRepeatMode.group ? AudioServiceRepeatMode.all : repeat;
    _original = List.of(tracks);
    _tracks = List.of(tracks);
    _consecutiveFailures = 0;
    _publishQueue();
    await _load(index, play: false, position: position);
  }

  /// Переносит трек очереди с места [oldIndex] на [newIndex] (индекс уже после удаления из старого места).
  Future<void> moveQueueItem(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= _tracks.length || newIndex < 0 || newIndex >= _tracks.length || oldIndex == newIndex) return;
    final current = currentTrack;
    final moved = _tracks.removeAt(oldIndex);
    _tracks.insert(newIndex, moved);
    if (current != null) _index = _tracks.indexOf(current);
    if (_shuffle == AudioServiceShuffleMode.none) _original = List.of(_tracks);
    _publishQueue();
    _broadcast();
  }

  /// Вставляет трек сразу после играющего («Играть следующим»). Очередь пуста — начинает играть его.
  Future<void> playNext(Track track) async {
    if (_tracks.isEmpty) {
      await playTracks([track]);
      return;
    }
    final current = currentTrack;
    if (current == null || current == track) return;
    _tracks.remove(track);
    _original.remove(track);
    _tracks.insert(_tracks.indexOf(current) + 1, track);
    if (_shuffle == AudioServiceShuffleMode.none) {
      _original = List.of(_tracks);
    } else {
      _original.add(track);
    }
    _index = _tracks.indexOf(current);
    _publishQueue();
    _broadcast();
  }

  /// Убирает из очереди всё, кроме играющего трека.
  Future<void> clearUpcoming() async {
    final current = currentTrack;
    if (current == null) return;
    _tracks = [current];
    _original = [current];
    _index = 0;
    _publishQueue();
    _broadcast();
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    if (index < 0 || index >= _tracks.length) return;
    _consecutiveFailures = 0;
    await _load(index, play: true);
  }

  @override
  Future<void> skipToNext() async {
    if (_tracks.isEmpty) return;
    if (_index < _tracks.length - 1) {
      await _load(_index + 1, play: true);
    } else if (_repeat == AudioServiceRepeatMode.all) {
      await _load(0, play: true);
    }
  }

  @override
  Future<void> skipToPrevious() async {
    if (_tracks.isEmpty) return;
    if (_engine.position > restartThreshold) {
      await seek(Duration.zero);
    } else if (_index > 0) {
      await _load(_index - 1, play: true);
    } else if (_repeat == AudioServiceRepeatMode.all) {
      await _load(_tracks.length - 1, play: true);
    } else {
      await seek(Duration.zero);
    }
  }

  @override
  Future<void> removeQueueItemAt(int index) async {
    if (index < 0 || index >= _tracks.length) return;
    final removed = _tracks.removeAt(index);
    _original.remove(removed);
    if (_tracks.isEmpty) {
      _index = -1;
      _publishQueue();
      await stop();
      return;
    }
    if (index < _index) {
      _index--;
      _publishQueue();
    } else if (index == _index) {
      _publishQueue();
      final next = _index >= _tracks.length ? 0 : _index;
      await _load(next, play: _playing);
    } else {
      _publishQueue();
    }
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    final on = shuffleMode != AudioServiceShuffleMode.none;
    final was = _shuffle != AudioServiceShuffleMode.none;
    _shuffle = on ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none;
    final current = currentTrack;
    if (current != null && on != was) {
      if (on) {
        _tracks = [current, ...(List.of(_tracks)..removeAt(_index))..shuffle(_random)];
        _index = 0;
      } else {
        _tracks = List.of(_original);
        _index = _tracks.indexOf(current);
      }
      _publishQueue();
    }
    _broadcast();
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    _repeat = repeatMode == AudioServiceRepeatMode.group ? AudioServiceRepeatMode.all : repeatMode;
    _broadcast();
  }

  // ---------- управление ----------

  @override
  Future<void> play() async {
    if (_index < 0) return;
    _pausedByInterruption = false;
    await _engine.play();
  }

  @override
  Future<void> pause() async {
    _pausedByInterruption = false;
    await _engine.pause();
  }

  @override
  Future<void> seek(Duration position) async {
    await _engine.seek(position);
    _broadcast();
  }

  @override
  Future<void> stop() async {
    _loadToken++;
    await _engine.stop();
    mediaItem.add(null);
    _status = EngineStatus.idle;
    _broadcast();
  }

  @override
  Future<void> onTaskRemoved() async => stop();

  // ---------- звуковая сессия ----------

  /// Другое приложение (или звонок) просит/возвращает звук.
  Future<void> handleInterruption(AudioInterruptionEvent event) async {
    if (event.begin) {
      switch (event.type) {
        case AudioInterruptionType.duck:
          _ducked = true;
          await _applyVolume();
        case AudioInterruptionType.pause:
        case AudioInterruptionType.unknown:
          if (_playing) {
            _pausedByInterruption = true;
            await _engine.pause();
          }
      }
    } else {
      switch (event.type) {
        case AudioInterruptionType.duck:
          _ducked = false;
          await _applyVolume();
        case AudioInterruptionType.pause:
          if (_pausedByInterruption) {
            _pausedByInterruption = false;
            await _engine.play();
          }
        case AudioInterruptionType.unknown:
          _pausedByInterruption = false;
      }
    }
  }

  /// Наушники отключили: ставим на паузу.
  Future<void> handleBecomingNoisy() async {
    if (_playing) await pause();
  }

  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
    await _failed.close();
    await _engine.dispose();
  }

  // ---------- внутреннее ----------

  Future<void> _load(int index, {required bool play, Duration position = Duration.zero}) async {
    final token = ++_loadToken;
    _index = index;
    final track = _tracks[index];
    mediaItem.add(_toMediaItem(track));
    _status = EngineStatus.loading;
    _broadcast();
    try {
      await _engine.load(track, position: position);
      if (token != _loadToken) return;
      _consecutiveFailures = 0;
      if (play) await _engine.play();
    } catch (_) {
      if (token != _loadToken) return;
      _failed.add(track);
      _consecutiveFailures++;
      if (play && _consecutiveFailures < _tracks.length && index < _tracks.length - 1) {
        await _load(index + 1, play: true);
      } else {
        _status = EngineStatus.idle;
        await _engine.pause();
        _broadcast();
      }
    }
  }

  void _onStatus(EngineStatus s) {
    _status = s;
    _broadcast();
    if (s == EngineStatus.completed) unawaited(_onCompleted());
  }

  Future<void> _onCompleted() async {
    if (_index < 0) return;
    if (_repeat == AudioServiceRepeatMode.one) {
      await _engine.seek(Duration.zero);
      await _engine.play();
    } else if (_index < _tracks.length - 1) {
      await _load(_index + 1, play: true);
    } else if (_repeat == AudioServiceRepeatMode.all) {
      await _load(0, play: true);
    } else {
      await _engine.pause();
      await _engine.seek(Duration.zero);
    }
  }

  void _publishQueue() => queue.add([for (final t in _tracks) _toMediaItem(t)]);

  MediaItem _toMediaItem(Track t) => MediaItem(
        id: t.id.toString(),
        title: t.title,
        artist: t.artist,
        album: t.album,
        duration: t.duration,
        artUri: t.albumId == null ? null : Uri.parse('content://media/external/audio/albumart/${t.albumId}'),
        extras: {'trackId': t.id, 'albumId': t.albumId},
      );

  void _broadcast() {
    final hasTrack = _index >= 0;
    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          if (_playing) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {MediaAction.seek, MediaAction.skipToNext, MediaAction.skipToPrevious},
        androidCompactActionIndices: const [0, 1, 2],
        processingState: !hasTrack
            ? AudioProcessingState.idle
            : switch (_status) {
                EngineStatus.idle => AudioProcessingState.idle,
                EngineStatus.loading => AudioProcessingState.loading,
                EngineStatus.ready => AudioProcessingState.ready,
                EngineStatus.completed => AudioProcessingState.completed,
              },
        playing: _playing,
        updatePosition: _engine.position,
        speed: 1,
        queueIndex: hasTrack ? _index : null,
        shuffleMode: _shuffle,
        repeatMode: _repeat,
      ),
    );
  }
}
