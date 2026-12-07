import 'dart:io';

import 'package:flutter/services.dart';

/// Настоящие Roboto и значки Material из кеша Flutter: в тестах по умолчанию шрифт Ahem
/// (каждая буква — квадрат), он шире настоящего и даёт ложные overflow.
Future<void> loadFonts() async {
  final dir = Directory(
    '${Platform.environment['FLUTTER_ROOT'] ?? ''}/bin/cache/artifacts/material_fonts',
  );
  if (!dir.existsSync()) return;
  Future<void> load(String family, Iterable<File> files) async {
    final loader = FontLoader(family);
    for (final f in files) {
      loader.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
    }
    await loader.load();
  }

  final files = dir.listSync().whereType<File>();
  await load('Roboto', files.where((f) => f.path.contains('Roboto-')));
  await load(
    'MaterialIcons',
    files.where((f) => f.path.endsWith('MaterialIcons-Regular.otf')),
  );
}
