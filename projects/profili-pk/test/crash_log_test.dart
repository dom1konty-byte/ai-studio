import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:profili_pk/engine/crash_log.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('profili_crash'));
  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } on FileSystemException {
      // папку уберёт система
    }
  });

  test('запись: время, ошибка, стек', () {
    appendCrashLog(dir, StateError('бум'), StackTrace.fromString('#0 main'), now: DateTime(2026, 1, 2, 3, 4, 5));
    final t = crashLogFile(dir).readAsStringSync();
    expect(t, contains('2026-01-02T03:04:05'));
    expect(t, contains('бум'));
    expect(t, contains('#0 main'));
  });

  test('обрезка: не больше предела, старое уходит, новое остаётся', () {
    for (var i = 0; i < 100; i++) {
      appendCrashLog(dir, 'ошибка номер $i', StackTrace.fromString('x' * 100), maxBytes: 2000);
    }
    final f = crashLogFile(dir);
    expect(f.lengthSync(), lessThanOrEqualTo(2000));
    final t = f.readAsStringSync();
    expect(t, contains('ошибка номер 99'));
    expect(t, isNot(contains('ошибка номер 0\n')));
    expect(maxCrashLogBytes, 200 * 1024);
  });
}
