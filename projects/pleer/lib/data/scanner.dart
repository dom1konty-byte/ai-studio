import 'dart:typed_data';

import '../models/track.dart';

/// Источник треков. Настоящий — [MediaStoreScanner], в тестах — фейк.
abstract class TrackScanner {
  /// Находит все поддерживаемые аудиофайлы.
  Future<List<Track>> scan();

  /// Обложка альбома или null, если её нет.
  Future<Uint8List?> artwork(int albumId);
}

const supportedExtensions = {'mp3', 'm4a', 'flac', 'wav', 'ogg'};

/// Подходит ли файл по расширению (mp3/m4a/flac/wav/ogg).
bool isSupportedAudio(String path) {
  final dot = path.lastIndexOf('.');
  if (dot < 0 || dot == path.length - 1) return false;
  return supportedExtensions.contains(path.substring(dot + 1).toLowerCase());
}
