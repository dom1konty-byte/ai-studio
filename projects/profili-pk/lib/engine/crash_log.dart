import 'dart:convert';
import 'dart:io';

/// Предел размера crash.log: старое обрезается.
const maxCrashLogBytes = 200 * 1024;

File crashLogFile(Directory dataDir) =>
    File('${dataDir.path}${Platform.pathSeparator}crash.log');

/// Дописывает запись (время, ошибка, стек) в crash.log; файл не больше [maxBytes]. Сбой записи молча игнорируется.
void appendCrashLog(Directory dataDir, Object error, StackTrace? stack,
    {DateTime? now, int maxBytes = maxCrashLogBytes}) {
  try {
    dataDir.createSync(recursive: true);
    final f = crashLogFile(dataDir);
    final entry = '[${(now ?? DateTime.now()).toIso8601String()}] $error\n${stack ?? ''}\n\n';
    var bytes = <int>[
      if (f.existsSync()) ...f.readAsBytesSync(),
      ...utf8.encode(entry),
    ];
    if (bytes.length > maxBytes) {
      bytes = bytes.sublist(bytes.length - maxBytes);
      // Не оставляем половину строки / разрезанный символ: начинаем с первой целой строки.
      final nl = bytes.indexOf(0x0A);
      if (nl >= 0 && nl < bytes.length - 1) bytes = bytes.sublist(nl + 1);
    }
    f.writeAsBytesSync(bytes, flush: true);
  } catch (_) {}
}
