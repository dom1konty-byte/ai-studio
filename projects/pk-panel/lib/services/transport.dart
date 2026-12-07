import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';

/// Канал к агенту. Настоящий — wss, в тестах — фейк.
abstract class PanelTransport {
  /// Входящие текстовые сообщения. Поток закрывается при обрыве.
  Stream<String> get incoming;

  /// SHA-256 сертификата сервера (hex), который увидели при соединении.
  String? get certSha256;

  void send(String text);

  Future<void> close();
}

/// Открывает соединение. [pinnedSha256] == null — сопряжение: отпечаток только запоминается.
typedef TransportFactory = Future<PanelTransport> Function(
  String host,
  int port, {
  String? pinnedSha256,
});

String certFingerprint(List<int> der) => sha256.convert(der).toString();

/// Сертификат ПК не совпал с запомненным отпечатком (ПК переустановлен или это не он).
class CertMismatchException implements Exception {
  const CertMismatchException();
  @override
  String toString() => 'CertMismatchException';
}

class WsTransport implements PanelTransport {
  WsTransport._(this._ws, this.certSha256);

  final WebSocket _ws;

  @override
  final String? certSha256;

  static Future<PanelTransport> connect(
    String host,
    int port, {
    String? pinnedSha256,
  }) async {
    String? seen;
    var mismatch = false;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 5)
      // Сертификат самоподписанный: доверяем только совпавшему отпечатку (при сопряжении запоминаем его).
      ..badCertificateCallback = (cert, h, p) {
        final fp = certFingerprint(cert.der);
        seen = fp;
        final ok = pinnedSha256 == null || fp == pinnedSha256;
        if (!ok) mismatch = true;
        return ok;
      };
    try {
      final ws = await WebSocket.connect(
        'wss://$host:$port/ws',
        customClient: client,
      ).timeout(const Duration(seconds: 8));
      ws.pingInterval = const Duration(seconds: 5);
      client.close(); // клиент больше не нужен: открытое соединение живёт само
      return WsTransport._(ws, seen);
    } catch (_) {
      client.close(force: true);
      if (mismatch) throw const CertMismatchException();
      rethrow;
    }
  }

  @override
  Stream<String> get incoming => _ws.where((e) => e is String).cast<String>();

  @override
  void send(String text) => _ws.add(text);

  @override
  Future<void> close() => _ws.close();
}
