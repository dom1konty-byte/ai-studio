import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../audio/audio_handler.dart';
import '../data/library_repository.dart';
import '../storage/prefs.dart';
import '../storage/resume_store.dart';
import 'library.dart';
import 'player.dart' show audioHandlerProvider;
import 'recent.dart';

/// Возвращает очередь и позицию из [data]. Треки, которых больше нет в библиотеке, пропускаются.
/// Звук не включается. Возвращает true, если что-то восстановлено.
Future<bool> restoreSession(WolnaAudioHandler handler, LibraryRepository repo, ResumeData data) async {
  if (handler.currentTrack != null) return false;
  final tracks = repo.byIds(data.queueIds);
  if (tracks.isEmpty) return false;
  final original = data.shuffle ? repo.byIds(data.originalIds) : null;
  final wantedId = data.index >= 0 && data.index < data.queueIds.length ? data.queueIds[data.index] : null;
  var index = tracks.indexWhere((t) => t.id == wantedId);
  var position = Duration(milliseconds: data.positionMs);
  if (index < 0) {
    index = 0;
    position = Duration.zero;
  }
  return handler.restore(
    tracks,
    index: index,
    position: position,
    shuffle: data.shuffle,
    repeat: data.repeat,
    original: original,
  );
}

ResumeData? snapshotOf(WolnaAudioHandler handler) {
  if (handler.currentTrack == null) return null;
  return ResumeData(
    queueIds: [for (final t in handler.tracks) t.id],
    originalIds: [for (final t in handler.originalTracks) t.id],
    index: handler.currentIndex,
    positionMs: handler.position.inMilliseconds,
    shuffle: handler.shuffleMode != AudioServiceShuffleMode.none,
    repeat: handler.repeatMode,
  );
}

/// Следит за плеером: пишет «недавнее» и «последний трек», при запуске восстанавливает очередь.
class SessionSync {
  SessionSync(this.ref) {
    final handler = ref.read(audioHandlerProvider);
    final store = ResumeStore(ref.read(sharedPrefsProvider));

    // Маленький ключ: индекс, позиция, режимы.
    void saveState() {
      final data = snapshotOf(handler);
      if (data != null) unawaited(store.saveState(data));
    }

    // Большой ключ: очередь, только когда она изменилась.
    void saveQueue() {
      final data = snapshotOf(handler);
      if (data == null) return;
      unawaited(store.saveQueue(data));
      unawaited(store.saveState(data));
    }

    // Слушаем потоки плеера напрямую (не через providers): так экраны не зависят от этих подписок.
    _subs.add(
      handler.mediaItem.listen((item) {
        final id = item?.extras?['trackId'] as int?;
        if (id == null) return;
        if (id == _restoredId) {
          _restoredId = null; // восстановленный трек в «недавнее» не пишем
        } else {
          ref.read(recentProvider.notifier).add(id);
        }
        saveState();
      }),
    );
    // Очередь поменялась (удаление, порядок).
    _subs.add(handler.queueStructureChanges.listen((_) => saveQueue()));
    // Пауза, режимы повтора и перемешивания.
    _subs.add(
      handler.playbackState
          .map((s) => (s.playing, s.shuffleMode, s.repeatMode))
          .distinct()
          .skip(1)
          .listen((_) => saveState()),
    );
    // Позиция: не чаще раза в 5 секунд, и не пока трек открывается.
    _subs.add(
      handler.positionStream.listen((_) {
        if (handler.isLoading) return;
        final now = DateTime.now();
        if (_lastSave == null || now.difference(_lastSave!) >= const Duration(seconds: 5)) {
          _lastSave = now;
          saveState();
        }
      }),
    );
    ref.onDispose(() {
      for (final s in _subs) {
        s.cancel();
      }
    });

    // Библиотека готова — восстанавливаем последний трек (один раз).
    void tryRestore(LibraryState lib) {
      if (_restoreDone || lib.status != ScanStatus.ready) return;
      _restoreDone = true;
      final data = store.load();
      if (data == null) return;
      final wanted = data.index >= 0 && data.index < data.queueIds.length ? data.queueIds[data.index] : null;
      _restoredId = wanted;
      restoreSession(handler, lib.repository, data).then((ok) {
        if (!ok) _restoredId = null;
      });
    }

    // Плейлисты, избранное и недавнее не чистим: пропавшие треки просто не показываются (byIds).
    ref.listen(libraryProvider, (_, next) => tryRestore(next));
    tryRestore(ref.read(libraryProvider));
  }

  final Ref ref;
  final _subs = <StreamSubscription<Object?>>[];
  bool _restoreDone = false;
  int? _restoredId;
  DateTime? _lastSave;
}

/// Читается один раз на главном экране, чтобы запустить слежение.
final sessionSyncProvider = Provider<SessionSync>((ref) => SessionSync(ref));
