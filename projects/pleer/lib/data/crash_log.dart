import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'media_store_scanner.dart';

/// Лог сбоев (файл filesDir/crash.log на стороне Android). Любая ошибка здесь глотается.
class CrashLog {
  const CrashLog([MethodChannel? channel]) : _channel = channel ?? mediaChannel;

  final MethodChannel _channel;

  Future<String> read() async {
    try {
      return await _channel.invokeMethod<String>('crashLog') ?? '';
    } catch (_) {
      return '';
    }
  }

  Future<void> clear() async {
    try {
      await _channel.invokeMethod<void>('clearCrashLog');
    } catch (_) {}
  }

  Future<void> record(String source, Object error, StackTrace? stack) async {
    try {
      await _channel.invokeMethod<void>('appendCrashLog', {'source': source, 'text': '$error\n${stack ?? ''}'});
    } catch (_) {}
  }

  /// Подключает перехват ошибок Flutter и платформы.
  void install() {
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      unawaited(record('FLUTTER', details.exception, details.stack));
      if (previous != null) {
        previous(details);
      } else {
        FlutterError.presentError(details);
      }
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      unawaited(record('PLATFORM', error, stack));
      return true;
    };
  }
}

const crashLog = CrashLog();

/// Текст лога сбоев; пустая строка, если сбоев не было.
final crashLogTextProvider = FutureProvider.autoDispose<String>((ref) => crashLog.read());
