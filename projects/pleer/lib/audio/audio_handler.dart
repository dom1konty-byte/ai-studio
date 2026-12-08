import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';

import '../models/track.dart';
import 'player_engine.dart';

/// Сервис воспроизведения: очередь, shuffle/repeat, уведомление и экран блокировки.
class WolnaAudioHandler extends BaseAudioHandler with QueueHandler, SeekHandler {
  WolnaAudioHandler(this._engine, {Random? random, this.artwork}) : _random = random ?? Random() {
    _subs
      ..add(
        _engine.playingStream.listen((v) {
          _playing = v;
          _broadcast();
        }),
      )
      ..add(_engine.statusStream.listen(_onStatus));
    _broadcast();
  }

  final PlayerEngine _engine;

  /// Откуда брать обложку альбома (байты). Нужна, чтобы показать её в уведомлении.
  final Future<Uint8List?> Function(int albumId)? artwork;
  final Random _random;
  final _subs = <StreamSubscription<Object?>>[];
  final _failed = StreamController<Track>.broadcast();
  final _structure = StreamController<void>.broadcast();
  final _view = StreamController<void>.broadcast();
  final _artUris = <int, Uri>{};
  final _artPending = <int>{};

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

  /// Позиция, которую нужно вернуть, пока трек ещё открывается (restore / смена трека).
  Duration? _pendingPosition;

  /// Сколько треков вокруг текущего отдаём в системную очередь (MediaSession).
  static const queueWindow = 50;

  /// Сколько мс от начала трека, после которых «назад» перематывает на начало этого же трека.
  static const restartThreshold = Duration(seconds: 3);

  Stream<Duration> get positionStream => _engine.positionStream.where((_) => _pendingPosition == null);

  /// Пока трек открывается, отдаём ожидаемую позицию, а не позицию прошлого трека.
  Duration get position => _pendingPosition ?? _engine.position;

  /// Трек ещё открывается: позицию в хранилище писать рано.
  bool get isLoading => _pendingPosition != null;

  /// Очередь изменилась по составу или порядку (не при смене трека).
  Stream<void> get queueStructureChanges => _structure.stream;

  /// Изменилась очередь или текущий индекс (для экрана очереди).
  Stream<void> get queueViewChanges => _view.stream;

  /// Подписки внешних источников (например, audio_session): отменяются в [dispose].
  void addSubscription(StreamSubscription<Object?> s) => _subs.add(s);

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

  /// Исходный порядок (до перемешивания).
  List<Track> get originalTracks => List.unmodifiable(_original);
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
  /// Возвращает false, если ничего не восстановлено (в том числе когда файл не открылся).
  Future<bool> restore(
    List<Track> tracks, {
    required int index,
    Duration position = Duration.zero,
    bool shuffle = false,
    AudioServiceRepeatMode repeat = AudioServiceRepeatMode.none,
    List<Track>? original,
  }) async {
    if (tracks.isEmpty || index < 0 || index >= tracks.length) return false;
    _shuffle = shuffle ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none;
    _repeat = repeat == AudioServiceRepeatMode.group ? AudioServiceRepeatMode.all : repeat;
    _tracks = List.of(tracks);
    final ids = {for (final t in tracks) t.id};
    final sameSet = original != null && original.length == tracks.length && original.every((t) => ids.contains(t.id));
    _original = shuffle && sameSet ? List.of(original) : List.of(tracks);
    _consecutiveFailures = 0;
    _index = index;
    _publishQueue();
    return _load(index, play: false, position: position, restoring: true);
  }

  /// Переносит трек очереди с места [oldIndex] на [newIndex] (индекс уже после удаления из старого места).
  Future<void> moveQueueItem(int oldIndex, int newIndex) async {
    if (oldIndex < 0 ||
        oldIndex >= _tracks.length ||
        newIndex < 0 ||
        newIndex >= _tracks.length ||
        oldIndex == newIndex) {
      return;
    }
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
    if (position > restartThreshold) {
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
    if (_index < 0 || _index >= _tracks.length) return;
    _pausedByInterruption = false;
    if (_ducked) {
      _ducked = false;
      await _applyVolume();
    }
    if (mediaItem.value == null) {
      // После stop() или неудачной загрузки: открываем трек заново.
      _consecutiveFailures = 0;
      await _load(_index, play: true);
      return;
    }
    await _engine.play();
  }

  @override
  Future<void> pause() async {
    _pausedByInterruption = false;
    await _engine.pause();
  }

  @override
  Future<void> seek(Duration position) async {
    if (_pendingPosition != null) _pendingPosition = position;
    await _engine.seek(position);
    _broadcast();
  }

  @override
  Future<void> stop() async {
    _loadToken++;
    _pendingPosition = null;
    await _engine.stop();
    mediaItem.add(null);
    _status = EngineStatus.idle;
    _broadcast();
  }

  @override
  Future<void> onTaskRemoved() async {
    // Играет: фоновая игра продолжается. На паузе: сервис останавливаем.
    if (!_playing) await stop();
  }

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
          if (_ducked) {
            _ducked = false;
            await _applyVolume();
          }
          if (_playing) {
            _pausedByInterruption = true;
            await _engine.pause();
          }
      }
    } else {
      if (_ducked) {
        _ducked = false;
        await _applyVolume();
      }
      switch (event.type) {
        case AudioInterruptionType.duck:
          break;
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
    await _structure.close();
    await _view.close();
    await _engine.dispose();
  }

  // ---------- внутреннее ----------

  /// В тегах не было длины (часто на iPhone) — берём её у проигрывателя после открытия.
  void _fixDuration(int index, Track track) {
    final d = _engine.duration;
    if (track.durationMs > 0 || d == null || d <= Duration.zero) return;
    final fixed = track.withDuration(d.inMilliseconds);
    _tracks[index] = fixed;
    final oi = _original.indexWhere((t) => t.id == track.id);
    if (oi >= 0) _original[oi] = fixed;
    mediaItem.add(_toMediaItem(fixed));
  }

  Future<bool> _load(int index, {required bool play, Duration position = Duration.zero, bool restoring = false}) async {
    final token = ++_loadToken;
    _index = index;
    final track = _tracks[index];
    _pendingPosition = position;
    _publishQueue(structural: false);
    mediaItem.add(_toMediaItem(track));
    _resolveArt(track);
    _status = EngineStatus.loading;
    _broadcast();
    try {
      await _engine.load(track, position: position);
      if (token != _loadToken) return false;
      _pendingPosition = null;
      _consecutiveFailures = 0;
      _fixDuration(index, track);
      if (play) await _engine.play();
      _broadcast();
      return true;
    } catch (_) {
      if (token != _loadToken) return false;
      _pendingPosition = null;
      if (restoring) {
        // Не открылся последний трек при запуске: тихо сбрасываем очередь.
        _tracks = [];
        _original = [];
        _index = -1;
        mediaItem.add(null);
        _status = EngineStatus.idle;
        _publishQueue();
        _broadcast();
        return false;
      }
      _failed.add(track);
      _consecutiveFailures++;
      if (play && _consecutiveFailures < _tracks.length && index < _tracks.length - 1) {
        return _load(index + 1, play: true);
      } else {
        _status = EngineStatus.idle;
        await _engine.pause();
        _broadcast();
      }
      return false;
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

  /// В системную очередь отдаём окно ±[queueWindow] вокруг текущего, полный список — через [tracks].
  void _publishQueue({bool structural = true}) {
    final start = _windowStart();
    final end = min(_tracks.length, start + 2 * queueWindow + 1);
    queue.add([for (var i = start; i < end; i++) _toMediaItem(_tracks[i])]);
    if (structural) _structure.add(null);
    _view.add(null);
  }

  int _windowStart() => _index < 0 ? 0 : max(0, _index - queueWindow);

  MediaItem _toMediaItem(Track t) => MediaItem(
    id: t.id.toString(),
    title: t.title,
    artist: t.artist,
    album: t.album,
    duration: t.duration,
    artUri: t.albumId == null ? null : _artUris[t.albumId],
    extras: {'trackId': t.id, 'albumId': t.albumId},
  );

  /// Пишет обложку во временный файл (один на альбом) и обновляет MediaItem с file://-адресом.
  void _resolveArt(Track track) {
    final albumId = track.albumId;
    final loader = artwork;
    if (albumId == null || loader == null || _artUris.containsKey(albumId) || !_artPending.add(albumId)) return;
    unawaited(() async {
      try {
        final dir = Directory('${Directory.systemTemp.path}/pleer_art');
        final file = File('${dir.path}/$albumId.jpg');
        if (!await file.exists()) {
          final bytes = await loader(albumId);
          if (bytes == null || bytes.isEmpty) return;
          await dir.create(recursive: true);
          await file.writeAsBytes(bytes, flush: true);
        }
        _artUris[albumId] = Uri.file(file.path);
        final current = currentTrack;
        if (current != null && current.albumId == albumId) {
          mediaItem.add(_toMediaItem(current));
          _publishQueue(structural: false);
        }
      } catch (_) {
        // Нет обложки в уведомлении — не страшно.
      } finally {
        _artPending.remove(albumId);
      }
    }());
  }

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
        updatePosition: position,
        speed: 1,
        queueIndex: hasTrack ? _index - _windowStart() : null,
        shuffleMode: _shuffle,
        repeatMode: _repeat,
      ),
    );
  }
}
