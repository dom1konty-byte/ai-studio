/// Один аудиофайл из библиотеки телефона.
class Track {
  const Track({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.albumId,
    required this.path,
    required this.durationMs,
  });

  /// Та же запись с длиной, узнанной проигрывателем (в тегах её не было).
  Track withDuration(int ms) =>
      Track(id: id, title: title, artist: artist, album: album, albumId: albumId, path: path, durationMs: ms);

  final int id;
  final String title;
  final String artist;
  final String album;
  final int? albumId;
  final String path;
  final int durationMs;

  /// Адрес файла в системном каталоге Android (работает без доступа к пути).
  String get uri => 'content://media/external/audio/media/$id';

  Duration get duration => Duration(milliseconds: durationMs);

  /// Папка, в которой лежит файл.
  String get folder {
    final i = path.lastIndexOf('/');
    return i <= 0 ? '/' : path.substring(0, i);
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'title': title,
        'artist': artist,
        'album': album,
        'albumId': albumId,
        'path': path,
        'durationMs': durationMs,
      };

  factory Track.fromJson(Map<String, Object?> json) => Track(
        id: json['id']! as int,
        title: json['title']! as String,
        artist: json['artist']! as String,
        album: json['album']! as String,
        albumId: json['albumId'] as int?,
        path: json['path']! as String,
        durationMs: json['durationMs']! as int,
      );

  @override
  bool operator ==(Object other) => other is Track && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
