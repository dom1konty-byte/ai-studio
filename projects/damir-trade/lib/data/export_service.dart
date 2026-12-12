import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../logic/csv_export.dart';
import '../logic/sessions.dart';
import '../logic/trade.dart';

/// Делает CSV во временной папке и открывает «Поделиться».
class ExportService {
  Future<File> writeCsv(List<Trade> trades, {Directory? dir}) async {
    final d = dir ?? await getTemporaryDirectory();
    final l = toLocalUtc5(DateTime.now());
    String two(int v) => v.toString().padLeft(2, '0');
    final name = 'disciplo_${l.year}${two(l.month)}${two(l.day)}.csv';
    final f = File(p.join(d.path, name));
    await f.writeAsString(buildTradesCsv(trades));
    return f;
  }

  Future<void> share(File f) async {
    try {
      await Share.shareXFiles([
        XFile(f.path, mimeType: 'text/csv'),
      ], subject: 'Disciplo: сделки');
    } finally {
      try {
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }
}
