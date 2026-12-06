import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/library_repository.dart';
import '../data/media_store_scanner.dart';
import '../data/scanner.dart';
import 'permission.dart';

final scannerProvider = Provider<TrackScanner>((ref) => MediaStoreScanner());

enum ScanStatus { scanning, ready, failed }

class LibraryState {
  const LibraryState({required this.status, required this.repository});

  final ScanStatus status;
  final LibraryRepository repository;

  bool get isScanning => status == ScanStatus.scanning;
}

class LibraryController extends Notifier<LibraryState> {
  int _generation = 0;

  @override
  LibraryState build() {
    // Сканируем, как только доступ выдан.
    ref.listen(accessProvider, (_, next) {
      if (next == AccessStatus.granted) scan();
    });
    if (ref.read(accessProvider) == AccessStatus.granted) Future.microtask(scan);
    return LibraryState(status: ScanStatus.scanning, repository: LibraryRepository(const []));
  }

  Future<void> scan() async {
    final gen = ++_generation;
    state = LibraryState(status: ScanStatus.scanning, repository: state.repository);
    try {
      final tracks = await ref.read(scannerProvider).scan();
      if (gen != _generation) return;
      state = LibraryState(status: ScanStatus.ready, repository: LibraryRepository(tracks));
    } catch (_) {
      if (gen != _generation) return;
      state = LibraryState(status: ScanStatus.failed, repository: state.repository);
    }
  }
}

final libraryProvider = NotifierProvider<LibraryController, LibraryState>(LibraryController.new);

/// Обложка альбома; Riverpod кеширует по albumId, пока на неё кто-то смотрит.
final artworkProvider = FutureProvider.family<Uint8List?, int>((ref, albumId) {
  ref.keepAlive();
  return ref.read(scannerProvider).artwork(albumId);
});
