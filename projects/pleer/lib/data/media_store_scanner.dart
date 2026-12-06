
import 'package:flutter/services.dart';

import '../models/track.dart';
import 'scanner.dart';

const unknownArtist = 'Неизвестный исполнитель';
const unknownAlbum = 'Неизвестный альбом';

/// Канал к нашему Kotlin-коду (MediaStoreChannel.kt).
const mediaChannel = MethodChannel('wolna/media');

/// Сканер на системном каталоге Android (MediaStore) через собственный канал.
class MediaStoreScanner implements TrackScanner {
  MediaStoreScanner([MethodChannel? channel]) : _channel = channel ?? mediaChannel;

  final MethodChannel _channel;
  final Map<int, Uint8List?> _artCache = {};

  @override
  Future<List<Track>> scan() async {
    final rows = await _channel.invokeListMethod<Map<Object?, Object?>>('scan') ?? const [];
    return parseRows(rows);
  }

  /// Разбор строк, пришедших из Kotlin.
  static List<Track> parseRows(List<Map<Object?, Object?>> rows) {
    final tracks = <Track>[];
    for (final r in rows) {
      final id = (r['id'] as num?)?.toInt();
      final data = (r['data'] as String?) ?? '';
      final duration = (r['duration'] as num?)?.toInt() ?? 0;
      if (id == null || duration <= 0 || !isSupportedAudio(data)) continue;
      final title = (r['title'] as String?)?.trim();
      tracks.add(
        Track(
          id: id,
          title: (title == null || title.isEmpty) ? _nameOf(data) : title,
          artist: _clean(r['artist'] as String?, unknownArtist),
          album: _clean(r['album'] as String?, unknownAlbum),
          albumId: (r['albumId'] as num?)?.toInt(),
          path: data,
          durationMs: duration,
        ),
      );
    }
    return tracks;
  }

  @override
  Future<Uint8List?> artwork(int albumId) async {
    if (_artCache.containsKey(albumId)) return _artCache[albumId];
    Uint8List? bytes;
    try {
      bytes = await _channel.invokeMethod<Uint8List>('artwork', {'albumId': albumId, 'size': 300});
    } catch (_) {
      bytes = null;
    }
    if (bytes != null && bytes.isEmpty) bytes = null;
    return _artCache[albumId] = bytes;
  }

  static String _nameOf(String path) {
    final name = path.substring(path.lastIndexOf('/') + 1);
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }

  static String _clean(String? v, String fallback) {
    final s = v?.trim();
    if (s == null || s.isEmpty || s == '<unknown>') return fallback;
    return s;
  }
}
