import 'dart:async';
import 'dart:io';

/// Параметр командной строки: попросить уже запущенную программу выйти (деинсталлятор, установка поверх).
const quitFlag = '--quit';

bool isQuitCommand(List<String> args) => args.contains(quitFlag);

File quitRequestFile(Directory dataDir) => File('${dataDir.path}${Platform.pathSeparator}quit.request');

File lastErrorsFile(Directory dataDir) => File('${dataDir.path}${Platform.pathSeparator}last_errors.txt');

/// Записать текст в last_errors.txt (тихий выход: диалогов нет). Сбой записи игнорируем.
void logLastErrors(Directory dataDir, String text) {
  try {
    dataDir.createSync(recursive: true);
    lastErrorsFile(dataDir).writeAsStringSync('${DateTime.now().toIso8601String()} $text\n', mode: FileMode.append);
  } catch (_) {}
}

/// Режим `--quit`: если первый экземпляр запущен (мьютекс есть) — пишем quit.request и ждём,
/// пока он выйдет (мьютекс освободится), до [timeout]. Первого экземпляра нет — сразу выходим.
/// Возвращает true, если экземпляр завершился (или его не было).
Future<bool> runQuitCommand({
  required Directory dataDir,
  required bool Function() mutexExists,
  Duration timeout = const Duration(seconds: 60),
  Duration poll = const Duration(milliseconds: 500),
}) async {
  if (!mutexExists()) return true;
  try {
    dataDir.createSync(recursive: true);
    quitRequestFile(dataDir).writeAsStringSync('quit');
  } catch (_) {
    return false;
  }
  final sw = Stopwatch()..start();
  while (mutexExists()) {
    if (sw.elapsed >= timeout) return false;
    await Future<void>.delayed(poll);
  }
  return true;
}
