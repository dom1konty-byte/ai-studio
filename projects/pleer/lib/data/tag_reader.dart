import 'dart:io';
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';

/// Теги одного файла. Любое поле может быть null.
class FileTags {
  const FileTags({
    this.title,
    this.artist,
    this.album,
    this.durationMs,
    this.cover,
  });

  final String? title;
  final String? artist;
  final String? album;
  final int? durationMs;
  final Uint8List? cover;
}

/// Чтение тегов за интерфейсом: в тестах подставляется фейк.
abstract class TagReader {
  /// Теги файла или null, если прочитать не удалось.
  Future<FileTags?> read(File file, {bool withCover = false});
}

/// Чистый Dart (пакет audio_metadata_reader), работает и на iOS.
class AudioMetadataTagReader implements TagReader {
  const AudioMetadataTagReader();

  @override
  Future<FileTags?> read(File file, {bool withCover = false}) async {
    try {
      final m = readMetadata(file, getImage: withCover);
      return FileTags(
        title: m.title,
        artist: m.artist,
        album: m.album,
        durationMs: m.duration?.inMilliseconds,
        cover: m.pictures.isEmpty ? null : m.pictures.first.bytes,
      );
    } catch (_) {
      return null;
    }
  }
}
