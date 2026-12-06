import 'dart:convert';
import 'dart:typed_data';

/// «Что играет» на ПК. Нет объекта — тишина.
class MediaState {
  const MediaState({
    this.title = '',
    this.artist = '',
    this.app = '',
    this.playing = false,
    this.position,
    this.duration,
    this.canPrev = false,
    this.canNext = false,
    this.canPlayPause = false,
    this.canSeek = false,
    this.cover,
  });

  final String title;
  final String artist;

  /// Программа-источник (Spotify, браузер…).
  final String app;
  final bool playing;

  /// Секунды.
  final double? position;
  final double? duration;
  final bool canPrev;
  final bool canNext;
  final bool canPlayPause;
  final bool canSeek;
  final Uint8List? cover;

  MediaState withCover(Uint8List? c) => MediaState(
        title: title,
        artist: artist,
        app: app,
        playing: playing,
        position: position,
        duration: duration,
        canPrev: canPrev,
        canNext: canNext,
        canPlayPause: canPlayPause,
        canSeek: canSeek,
        cover: c,
      );

  /// «Исполнитель · программа», пустые части пропускаются.
  String get subtitle => [artist, app].where((s) => s.isNotEmpty).join(' · ');

  static MediaState? fromJson(Map<String, Object?> j) {
    if (j['none'] == true) return null;
    Uint8List? cover;
    final png = j['coverPng'];
    if (png is String && png.isNotEmpty) {
      try {
        cover = base64Decode(png);
      } on FormatException {
        cover = null;
      }
    }
    String str(Object? v) => v is String ? v : '';
    double? num_(Object? v) => v is num ? v.toDouble() : null;
    return MediaState(
      title: str(j['title']),
      artist: str(j['artist']),
      app: str(j['app']),
      playing: j['playing'] == true,
      position: num_(j['position']),
      duration: num_(j['duration']),
      canPrev: j['canPrev'] == true,
      canNext: j['canNext'] == true,
      canPlayPause: j['canPlayPause'] == true,
      canSeek: j['canSeek'] == true,
      cover: cover,
    );
  }
}
