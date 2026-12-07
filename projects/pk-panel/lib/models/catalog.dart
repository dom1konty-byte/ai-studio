import 'dart:convert';
import 'dart:typed_data';

enum TileKind { steam, app, url, folder, other }

TileKind tileKindFrom(Object? v) => switch (v) {
  'steam' => TileKind.steam,
  'app' || 'store' => TileKind.app,
  'url' => TileKind.url,
  'folder' => TileKind.folder,
  _ => TileKind.other,
};

class Tile {
  const Tile({
    required this.id,
    required this.name,
    required this.kind,
    this.icon,
    this.available = true,
  });

  final String id;
  final String name;
  final TileKind kind;
  final Uint8List? icon;

  /// false — файл не найден на ПК («нет на ПК»). Поле необязательное.
  final bool available;
}

class AudioDevice {
  const AudioDevice({required this.id, required this.name});

  final String id;
  final String name;
}

class AudioState {
  const AudioState({
    this.devices = const [],
    this.current,
    this.volume = 0,
    this.muted = false,
  });

  final List<AudioDevice> devices;
  final String? current;
  final int volume;
  final bool muted;

  AudioState copyWith({int? volume, bool? muted}) => AudioState(
    devices: devices,
    current: current,
    volume: volume ?? this.volume,
    muted: muted ?? this.muted,
  );

  /// Разбор `{devices:[{id,name}], current, volume, muted}` (внутри catalog.audio и само сообщение audio).
  factory AudioState.fromJson(Map<Object?, Object?> a) {
    final devs = <AudioDevice>[];
    final raw = a['devices'];
    if (raw is List) {
      for (final d in raw) {
        if (d is Map && d['id'] is String && d['name'] is String) {
          devs.add(
            AudioDevice(id: d['id'] as String, name: d['name'] as String),
          );
        }
      }
    }
    final vol = a['volume'];
    return AudioState(
      devices: devs,
      current: a['current'] is String ? a['current'] as String : null,
      volume: vol is num ? vol.round().clamp(0, 100) : 0,
      muted: a['muted'] == true,
    );
  }

  String? get currentName {
    for (final d in devices) {
      if (d.id == current) return d.name;
    }
    return null;
  }
}

class Catalog {
  const Catalog({this.tiles = const [], this.audio = const AudioState()});

  final List<Tile> tiles;
  final AudioState audio;

  factory Catalog.fromJson(Map<String, Object?> j) {
    final tiles = <Tile>[];
    final rawTiles = j['tiles'];
    if (rawTiles is List) {
      for (final t in rawTiles) {
        if (t is! Map) continue;
        final id = t['id'];
        final name = t['name'];
        if (id is! String || name is! String) continue;
        Uint8List? icon;
        final png = t['iconPng'];
        if (png is String && png.isNotEmpty) {
          try {
            icon = base64Decode(png);
          } on FormatException {
            icon = null;
          }
        }
        tiles.add(
          Tile(
            id: id,
            name: name,
            kind: tileKindFrom(t['kind']),
            icon: icon,
            available: t['available'] != false,
          ),
        );
      }
    }
    final a = j['audio'];
    final audio = a is Map ? AudioState.fromJson(a) : const AudioState();
    return Catalog(tiles: tiles, audio: audio);
  }
}
