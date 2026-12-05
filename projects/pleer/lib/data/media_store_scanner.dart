import 'dart:typed_data';

import 'package:on_audio_query_pluse/on_audio_query.dart';

import '../models/track.dart';
import 'scanner.dart';

const unknownArtist = 'Неизвестный исполнитель';
const unknownAlbum = 'Неизвестный альбом';

/// Сканер на системном каталоге Android (MediaStore) через on_audio_query_pluse.
/// Единственное место, где используется этот пакет.
class MediaStoreScanner implements TrackScanner {
  MediaStoreScanner([OnAudioQuery? query]) : _query = query ?? OnAudioQuery();

  final OnAudioQuery _query;
  final Map<int, Uint8List?> _artCache = {};

  @override
  Future<List<Track>> scan() async {
    final songs = await _query.querySongs(
      sortType: SongSortType.TITLE,
      orderType: OrderType.ASC_OR_SMALLER,
      uriType: UriType.EXTERNAL,
      ignoreCase: true,
    );
    return [
      for (final s in songs)
        if (isSupportedAudio(s.data) && (s.duration ?? 0) > 0)
          Track(
            id: s.id,
            title: s.title,
            artist: _clean(s.artist, unknownArtist),
            album: _clean(s.album, unknownAlbum),
            albumId: s.albumId,
            path: s.data,
            durationMs: s.duration ?? 0,
          ),
    ];
  }

  @override
  Future<Uint8List?> artwork(int albumId) async {
    if (_artCache.containsKey(albumId)) return _artCache[albumId];
    Uint8List? bytes;
    try {
      bytes = await _query.queryArtwork(albumId, ArtworkType.ALBUM, format: ArtworkFormat.JPEG, size: 300, quality: 90);
    } catch (_) {
      bytes = null;
    }
    if (bytes != null && bytes.isEmpty) bytes = null;
    return _artCache[albumId] = bytes;
  }

  static String _clean(String? v, String fallback) {
    final s = v?.trim();
    if (s == null || s.isEmpty || s == '<unknown>') return fallback;
    return s;
  }
}
