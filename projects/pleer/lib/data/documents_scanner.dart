import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/track.dart';
import 'media_store_scanner.dart' show unknownAlbum, unknownArtist;
import 'scanner.dart';
import 'tag_reader.dart';

/// Форматы, которые iOS не играет (ogg), пропускаем.
const iosSkippedExtensions = {'ogg'};

/// Стабильное число из строки (первые 6 байт md5): один и тот же путь даёт один и тот же id.
int stableHash(String s) {
  final d = md5.convert(utf8.encode(s)).bytes;
  var v = 0;
  for (var i = 0; i < 6; i++) {
    v = (v << 8) | d[i];
  }
  return v;
}

/// Сканер iPhone: рекурсивно обходит папку «Документы» приложения
/// (она же «Файлы → На iPhone → Волна»).
class DocumentsScanner implements TrackScanner {
  DocumentsScanner({Future<Directory> Function()? root, TagReader? tags})
    : _root = root ?? getApplicationDocumentsDirectory,
      _tags = tags ?? const AudioMetadataTagReader();

  final Future<Directory> Function() _root;
  final TagReader _tags;
  final Map<int, String> _albumFiles = {};
  final Map<int, Uint8List?> _artCache = {};

  @override
  Future<List<Track>> scan() async {
    final root = await _root();
    _albumFiles.clear();
    _artCache.clear();
    if (!await root.exists()) return const [];
    final files = <File>[];
    await for (final e in root.list(recursive: true, followLinks: false)) {
      if (e is! File) continue;
      final rel = p.relative(e.path, from: root.path);
      if (p.split(rel).any((s) => s.startsWith('.'))) continue;
      if (!isSupportedAudio(e.path)) continue;
      final ext = p.extension(e.path).substring(1).toLowerCase();
      if (iosSkippedExtensions.contains(ext)) continue;
      files.add(e);
    }
    files.sort((a, b) => a.path.compareTo(b.path));
    final tracks = <Track>[];
    for (final f in files) {
      final rel = p.relative(f.path, from: root.path);
      final tags = await _tags.read(f);
      // Нет тегов, но имя файла «Исполнитель - Название» — берём оттуда.
      final fromName = splitFileName(p.basenameWithoutExtension(f.path));
      final tagTitle = tags?.title?.trim();
      final title = (tagTitle == null || tagTitle.isEmpty) ? fromName.$2 : tagTitle;
      final tagArtist = tags?.artist?.trim();
      final artist = _clean((tagArtist == null || tagArtist.isEmpty || tagArtist == '<unknown>') ? fromName.$1 : tagArtist, unknownArtist);
      final album = _clean(tags?.album, unknownAlbum);
      final albumId = stableHash('$artist\n$album');
      _albumFiles.putIfAbsent(albumId, () => f.path);
      tracks.add(
        Track(
          id: stableHash(rel),
          title: title,
          artist: artist,
          album: album,
          albumId: albumId,
          path: f.path,
          durationMs: tags?.durationMs ?? 0,
        ),
      );
    }
    return tracks;
  }

  @override
  Future<Uint8List?> artwork(int albumId) async {
    if (_artCache.containsKey(albumId)) return _artCache[albumId];
    Uint8List? bytes;
    final path = _albumFiles[albumId];
    if (path != null) {
      bytes = (await _tags.read(File(path), withCover: true))?.cover;
    }
    if (bytes != null && bytes.isEmpty) bytes = null;
    return _artCache[albumId] = bytes;
  }

  static String _clean(String? v, String fallback) {
    final s = v?.trim();
    return (s == null || s.isEmpty) ? fallback : s;
  }
}

/// «BTS - Sea» → (BTS, Sea); без « - » → (null, имя целиком).
(String?, String) splitFileName(String name) {
  final m = RegExp(r'^(.+?)\s+[-–—]\s+(.+)$').firstMatch(name.trim());
  if (m == null) return (null, name.trim());
  return (m.group(1)!.trim(), m.group(2)!.trim());
}
