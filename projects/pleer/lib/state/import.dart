import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/music_importer.dart';
import '../ui/routes.dart';
import 'library.dart';

final musicImporterProvider = Provider<MusicImporter>(
  (ref) => FilePickerMusicImporter(),
);

/// «Добавить музыку» (iPhone): выбрать файлы, скопировать, пересканировать.
Future<void> addMusic(BuildContext context, WidgetRef ref) async {
  try {
    final n = await ref.read(musicImporterProvider).pickAndImport();
    if (n > 0) await ref.read(libraryProvider.notifier).scan();
    if (!context.mounted) return;
    if (n > 0) {
      showInfo(context, n == 1 ? 'Добавлен 1 файл' : 'Добавлено файлов: $n');
    }
  } catch (_) {
    if (context.mounted) showInfo(context, 'Не удалось добавить музыку');
  }
}
