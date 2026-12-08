import '../models/track.dart';

enum EngineStatus { idle, loading, ready, completed }

/// Тонкая обёртка над проигрывателем. Играет ОДИН трек за раз;
/// очередью, shuffle и repeat управляет [WolnaAudioHandler].
/// В тестах вместо настоящего движка — фейк.
abstract class PlayerEngine {
  Stream<bool> get playingStream;
  Stream<EngineStatus> get statusStream;
  Stream<Duration> get positionStream;
  Duration get position;

  /// Длина открытого трека (null — неизвестна).
  Duration? get duration;

  /// Открывает трек (не запуская воспроизведение). Бросает исключение, если файл не открылся.
  Future<void> load(Track track, {Duration position = Duration.zero});
  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> seek(Duration position);
  Future<void> setVolume(double volume);
  Future<void> dispose();
}
