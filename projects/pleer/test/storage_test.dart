import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pleer/audio/audio_handler.dart';
import 'package:pleer/data/library_repository.dart';
import 'package:pleer/state/favorites.dart';
import 'package:pleer/state/playlists.dart';
import 'package:pleer/state/recent.dart';
import 'package:pleer/state/session.dart';
import 'package:pleer/storage/prefs.dart';
import 'package:pleer/storage/resume_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes/fakes.dart';

ProviderContainer makeContainer(SharedPreferences prefs) {
  final c = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
  addTearDown(c.dispose);
  return c;
}

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  group('плейлисты', () {
    test('создать, переименовать, удалить', () {
      final c = makeContainer(prefs);
      final n = c.read(playlistsProvider.notifier);
      final a = n.create('  Дорога ');
      n.create('Спорт');
      expect(c.read(playlistsProvider).map((p) => p.name), ['Дорога', 'Спорт']);
      n.rename(a.id, 'Дальняя дорога');
      expect(c.read(playlistsProvider).first.name, 'Дальняя дорога');
      n.rename(a.id, '   ');
      expect(c.read(playlistsProvider).first.name, 'Дальняя дорога', reason: 'пустое имя не принимаем');
      n.delete(a.id);
      expect(c.read(playlistsProvider).map((p) => p.name), ['Спорт']);
    });

    test('добавить трек без дублей, убрать, порядок', () {
      final c = makeContainer(prefs);
      final n = c.read(playlistsProvider.notifier);
      final p = n.create('Тест');
      expect(n.addTrack(p.id, 1), isTrue);
      expect(n.addTrack(p.id, 2), isTrue);
      expect(n.addTrack(p.id, 3), isTrue);
      expect(n.addTrack(p.id, 2), isFalse);
      expect(c.read(playlistsProvider).first.trackIds, [1, 2, 3]);
      n.reorder(p.id, 0, 2);
      expect(c.read(playlistsProvider).first.trackIds, [2, 3, 1]);
      n.reorder(p.id, 2, 0);
      expect(c.read(playlistsProvider).first.trackIds, [1, 2, 3]);
      n.removeTrack(p.id, 2);
      expect(c.read(playlistsProvider).first.trackIds, [1, 3]);
    });

    test('сохраняются и загружаются при новом запуске', () async {
      final first = makeContainer(prefs);
      final n = first.read(playlistsProvider.notifier);
      final p = n.create('Вечер');
      n.addTrack(p.id, 7);
      n.addTrack(p.id, 5);
      await pumpEvents();

      final second = makeContainer(prefs);
      final loaded = second.read(playlistsProvider);
      expect(loaded.single.name, 'Вечер');
      expect(loaded.single.trackIds, [7, 5]);
    });

    test('пропавшие треки выкидываются после скана', () {
      final c = makeContainer(prefs);
      final n = c.read(playlistsProvider.notifier);
      final p = n.create('П');
      n.addTrack(p.id, 1);
      n.addTrack(p.id, 2);
      n.pruneMissing({2});
      expect(c.read(playlistsProvider).single.trackIds, [2]);
    });
  });

  test('избранное: переключение, свежие сверху, сохранение', () async {
    final c = makeContainer(prefs);
    final n = c.read(favoritesProvider.notifier);
    n.toggle(1);
    n.toggle(2);
    expect(c.read(favoritesProvider), [2, 1]);
    n.toggle(2);
    expect(c.read(favoritesProvider), [1]);
    n.toggle(3);
    await pumpEvents();
    expect(makeContainer(prefs).read(favoritesProvider), [3, 1]);
  });

  test('недавнее: без дублей, не больше 50, очистка, сохранение', () async {
    final c = makeContainer(prefs);
    final n = c.read(recentProvider.notifier);
    for (var i = 1; i <= 60; i++) {
      n.add(i);
    }
    expect(c.read(recentProvider).length, 50);
    expect(c.read(recentProvider).first, 60);
    expect(c.read(recentProvider).last, 11);
    n.add(30);
    expect(c.read(recentProvider).length, 50);
    expect(c.read(recentProvider).first, 30);
    expect(c.read(recentProvider).where((v) => v == 30).length, 1);
    await pumpEvents();
    expect(makeContainer(prefs).read(recentProvider).length, 50);
    n.clear();
    expect(c.read(recentProvider), isEmpty);
  });

  group('последний трек', () {
    final tracks = [for (var i = 1; i <= 5; i++) makeTrack(i)];

    test('ResumeStore: запись и чтение', () async {
      final store = ResumeStore(prefs);
      expect(store.load(), isNull);
      await store.save(const ResumeData(queueIds: [3, 1, 2], index: 1, positionMs: 42000, shuffle: true, repeat: AudioServiceRepeatMode.one));
      final d = ResumeStore(prefs).load()!;
      expect(d.queueIds, [3, 1, 2]);
      expect(d.index, 1);
      expect(d.positionMs, 42000);
      expect(d.shuffle, isTrue);
      expect(d.repeat, AudioServiceRepeatMode.one);
    });

    test('восстановление: очередь, трек и позиция вернулись, звук не включён', () async {
      final engine = FakePlayerEngine();
      final handler = WolnaAudioHandler(engine);
      const data = ResumeData(queueIds: [1, 2, 3, 4], index: 2, positionMs: 65000, shuffle: false, repeat: AudioServiceRepeatMode.all);
      final ok = await restoreSession(handler, LibraryRepository(tracks), data);
      await pumpEvents();
      expect(ok, isTrue);
      expect(handler.currentTrack?.id, 3);
      expect(handler.tracks.map((t) => t.id), [1, 2, 3, 4]);
      expect(engine.currentId, 3);
      expect(engine.position, const Duration(seconds: 65));
      expect(engine.playing, isFalse);
      expect(handler.repeatMode, AudioServiceRepeatMode.all);
      expect(handler.mediaItem.value?.title, 'Трек 3');
    });

    test('восстановление: удалённые треки пропускаются; если пропал текущий, начинаем с начала очереди', () async {
      final handler = WolnaAudioHandler(FakePlayerEngine());
      const data = ResumeData(queueIds: [1, 9, 3], index: 1, positionMs: 5000, shuffle: false, repeat: AudioServiceRepeatMode.none);
      await restoreSession(handler, LibraryRepository(tracks), data);
      expect(handler.tracks.map((t) => t.id), [1, 3]);
      expect(handler.currentTrack?.id, 1);
      expect(handler.position, Duration.zero);
    });

    test('восстановление: библиотека без этих треков ничего не делает', () async {
      final handler = WolnaAudioHandler(FakePlayerEngine());
      const data = ResumeData(queueIds: [99], index: 0, positionMs: 0, shuffle: false, repeat: AudioServiceRepeatMode.none);
      expect(await restoreSession(handler, LibraryRepository(tracks), data), isFalse);
      expect(handler.currentTrack, isNull);
    });

    test('snapshotOf отдаёт текущее состояние плеера', () async {
      final handler = WolnaAudioHandler(FakePlayerEngine());
      expect(snapshotOf(handler), isNull);
      await handler.playTracks(tracks, index: 3);
      final d = snapshotOf(handler)!;
      expect(d.queueIds, [1, 2, 3, 4, 5]);
      expect(d.index, 3);
    });
  });

  group('очередь', () {
    final tracks = [for (var i = 1; i <= 5; i++) makeTrack(i)];
    late WolnaAudioHandler handler;

    setUp(() async {
      handler = WolnaAudioHandler(FakePlayerEngine());
      await handler.playTracks(tracks, index: 1); // играет трек 2
    });

    test('перетащить: порядок меняется, играющий трек остаётся тем же', () async {
      await handler.moveQueueItem(3, 0); // 4 в начало
      expect(handler.tracks.map((t) => t.id), [4, 1, 2, 3, 5]);
      expect(handler.currentTrack?.id, 2);
      expect(handler.currentIndex, 2);
      await handler.moveQueueItem(2, 4); // играющий в конец
      expect(handler.tracks.map((t) => t.id), [4, 1, 3, 5, 2]);
      expect(handler.currentTrack?.id, 2);
      expect(handler.currentIndex, 4);
      await pumpEvents();
      expect(handler.queue.value.map((m) => m.id), ['4', '1', '3', '5', '2']);
      expect(handler.playbackState.value.queueIndex, 4);
    });

    test('удалить трек до, после и вместо играющего', () async {
      await handler.removeQueueItemAt(0);
      expect(handler.currentTrack?.id, 2);
      await handler.removeQueueItemAt(3); // трек 5
      expect(handler.tracks.map((t) => t.id), [2, 3, 4]);
      await handler.removeQueueItemAt(0); // играющий: переходим на следующий
      expect(handler.currentTrack?.id, 3);
    });

    test('«играть следующим» и «очистить»', () async {
      await handler.playNext(tracks[4]);
      expect(handler.tracks.map((t) => t.id), [1, 2, 5, 3, 4]);
      expect(handler.currentTrack?.id, 2);
      await handler.clearUpcoming();
      expect(handler.tracks.map((t) => t.id), [2]);
      expect(handler.currentIndex, 0);
    });

    test('громкость плеера доходит до движка и ограничена 0..1', () async {
      final engine = FakePlayerEngine();
      final h = WolnaAudioHandler(engine);
      await h.setVolume(0.3);
      expect(engine.volume, 0.3);
      await h.setVolume(5);
      expect(engine.volume, 1);
    });
  });
}
