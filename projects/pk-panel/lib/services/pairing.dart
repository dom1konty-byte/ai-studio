import 'dart:async';

import '../models/messages.dart';
import '../models/pc.dart';
import 'protocol.dart';
import 'transport.dart';

enum PairFailure {
  badPin,
  rejected,
  network,

  /// Канал закрыт без ответа агента.
  noReply,
}

class PairException implements Exception {
  const PairException(this.failure, [this.detail = '']);
  final PairFailure failure;
  final String detail;
  @override
  String toString() => 'PairException($failure, $detail)';
}

/// Сопряжение: подключаемся, запоминаем отпечаток сертификата, шлём PIN, получаем токен.
Future<PairedPc> pairWithPc({
  required String host,
  required int port,
  required String pin,
  required String deviceName,
  required TransportFactory factory,
  String? agentId,
  String? name,
  Duration timeout = const Duration(seconds: 10),
}) async {
  PanelTransport t;
  try {
    t = await factory(host, port);
  } catch (_) {
    throw const PairException(PairFailure.network);
  }
  final fp = t.certSha256;
  if (fp == null) {
    await t.close();
    throw const PairException(PairFailure.network, 'нет сертификата');
  }
  final done = Completer<PairedPc>();
  var hello = name;
  final sub = t.incoming.listen(
    (text) {
      final m = parseServerMessage(text);
      switch (m) {
        case HelloMsg():
          if (m.proto != supportedProto) {
            if (!done.isCompleted) {
              done.completeError(
                const PairException(PairFailure.rejected, 'proto'),
              );
            }
            return;
          }
          if (m.name.isNotEmpty) hello = m.name;
        case PairedMsg():
          if (!done.isCompleted) {
            done.complete(
              PairedPc(
                agentId: agentId ?? host,
                name: hello ?? host,
                ip: host,
                port: port,
                certSha256: fp,
                token: m.token,
              ),
            );
          }
        case ErrorMsg():
          if (!done.isCompleted) {
            done.completeError(
              PairException(
                m.code == 'bad_pin' ? PairFailure.badPin : PairFailure.rejected,
                m.code,
              ),
            );
          }
        default:
          break;
      }
    },
    onError: (Object _) {
      if (!done.isCompleted) {
        done.completeError(const PairException(PairFailure.network));
      }
    },
    onDone: () {
      if (!done.isCompleted) {
        done.completeError(const PairException(PairFailure.noReply, 'closed'));
      }
    },
  );
  try {
    t.send(pairMessage(pin: pin, device: deviceName, certSha256: fp));
    return await done.future.timeout(
      timeout,
      onTimeout: () =>
          throw const PairException(PairFailure.network, 'timeout'),
    );
  } finally {
    unawaited(sub.cancel());
    unawaited(t.close().catchError((Object _) {}));
  }
}
