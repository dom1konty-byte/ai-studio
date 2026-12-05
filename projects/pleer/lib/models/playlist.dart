/// Плейлист: имя и ID треков (сами треки берём из библиотеки).
class Playlist {
  const Playlist({required this.id, required this.name, this.trackIds = const []});

  final String id;
  final String name;
  final List<int> trackIds;

  Playlist copyWith({String? name, List<int>? trackIds}) =>
      Playlist(id: id, name: name ?? this.name, trackIds: trackIds ?? this.trackIds);

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'trackIds': trackIds};

  factory Playlist.fromJson(Map<String, Object?> json) => Playlist(
        id: json['id']! as String,
        name: json['name']! as String,
        trackIds: [for (final v in json['trackIds']! as List) v as int],
      );
}
