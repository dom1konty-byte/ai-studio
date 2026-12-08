import 'dart:async';
import 'dart:typed_data';

import 'package:pleer/audio/player_engine.dart';
import 'package:pleer/data/scanner.dart';
import 'package:pleer/models/track.dart';
import 'package:pleer/state/permission.dart';

Track makeTrack(
  int id, {
  String? title,
  String artist = 'Исполнитель',
  String album = 'Альбом',
  int? albumId = 1,
  String? path,
}) => Track(
  id: id,
  title: title ?? 'Трек $id',
  artist: artist,
  album: album,
  albumId: albumId,
  path: path ?? '/storage/emulated/0/Music/$id.mp3',
  durationMs: 180000,
);

class FakeScanner implements TrackScanner {
  FakeScanner(this.tracks, {this.delay = Duration.zero, this.error});

  List<Track> tracks;
  final Duration delay;
  final Object? error;
  int scans = 0;

  @override
  Future<List<Track>> scan() async {
    scans++;
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    if (error != null) throw error!;
    return tracks;
  }

  @override
  Future<Uint8List?> artwork(int albumId) async => null;
}

class FakePlayerEngine implements PlayerEngine {
  final _playing = StreamController<bool>.broadcast();
  final _status = StreamController<EngineStatus>.broadcast();
  final _pos = StreamController<Duration>.broadcast();

  final loaded = <int>[];
  final failIds = <int>{};

  /// Если задан, load() ждёт его завершения (трек «открывается»).
  Completer<void>? loadGate;
  bool playing = false;
  double volume = 1;
  @override
  Duration position = Duration.zero;

  @override
  Duration? duration;

  @override
  Stream<bool> get playingStream => _playing.stream;
  @override
  Stream<EngineStatus> get statusStream => _status.stream;
  @override
  Stream<Duration> get positionStream => _pos.stream;

  int? get currentId => loaded.isEmpty ? null : loaded.last;

  @override
  Future<void> load(Track track, {Duration position = Duration.zero}) async {
    final gate = loadGate;
    if (gate != null) await gate.future;
    if (failIds.contains(track.id)) throw Exception('не открылся');
    loaded.add(track.id);
    this.position = position;
    _status.add(EngineStatus.ready);
  }

  @override
  Future<void> play() async {
    playing = true;
    _playing.add(true);
  }

  @override
  Future<void> pause() async {
    playing = false;
    _playing.add(false);
  }

  @override
  Future<void> stop() async {
    playing = false;
    _playing.add(false);
    _status.add(EngineStatus.idle);
  }

  @override
  Future<void> seek(Duration position) async => this.position = position;

  @override
  Future<void> setVolume(double v) async => volume = v;

  @override
  Future<void> dispose() async {}

  /// Трек доиграл до конца.
  void complete() => _status.add(EngineStatus.completed);
}

/// Даёт событиям из потоков дойти до слушателей.
Future<void> pumpEvents() => Future<void>.delayed(Duration.zero);

class FakePermissionService implements PermissionService {
  FakePermissionService(this.current, {this.afterRequest = AccessStatus.granted});

  AccessStatus current;
  final AccessStatus afterRequest;
  int requests = 0;

  @override
  Future<AccessStatus> status() async => current;

  @override
  Future<AccessStatus> request() async {
    requests++;
    return current = afterRequest;
  }

  @override
  Future<void> openSettings() async {}
}
