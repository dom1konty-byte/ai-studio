import 'package:flutter_test/flutter_test.dart';
import 'package:pleer/data/media_store_scanner.dart';

void main() {
  test('разбор строк из MediaStore: пустые поля, неподдерживаемые и нулевые треки', () {
    final tracks = MediaStoreScanner.parseRows([
      {'id': 1, 'title': 'А', 'artist': '<unknown>', 'album': null, 'albumId': 5, 'duration': 1000, 'data': '/m/a.mp3'},
      {'id': 2, 'title': 'Б', 'duration': 1000, 'data': '/m/b.aac'},
      {'id': 3, 'title': 'В', 'duration': 0, 'data': '/m/c.mp3'},
      {'id': 4, 'title': ' ', 'duration': 1000, 'data': '/m/Песня.flac'},
    ]);
    expect(tracks.map((t) => t.id), [1, 4]);
    expect(tracks[0].artist, unknownArtist);
    expect(tracks[0].album, unknownAlbum);
    expect(tracks[1].title, 'Песня');
    expect(tracks[0].uri, 'content://media/external/audio/media/1');
  });
}
