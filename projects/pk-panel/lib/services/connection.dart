import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/messages.dart';
import '../models/pc.dart';
import 'protocol.dart';
import 'transport.dart';

enum LinkStatus {
  /// Подключаемся (первый раз или после обрыва, показатели ещё не пришли).
  connecting,

  /// Вошли, данные идут.
  online,

  /// Связи нет, ждём паузу до следующей попытки.
  offline,

  /// Агент не узнал токен — нужно сопряжение заново.
  unauthorized,
}

class RequestFailed implements Exception {
  const RequestFailed(this.reason);
  final String reason;
  @override
  String toString() => 'RequestFailed($reason)';
}

/// Соединение с одним ПК: wss с проверкой отпечатка, вход по HMAC, переподключение 1→2→5→10 с.
class PcConnection extends ChangeNotifier {
  PcConnection({
    required this.pc,
    required this.factory,
    required this.deviceName,
    this.delays = reconnectDelays,
    this.requestTimeout = const Duration(seconds: 8),
  });

  final PairedPc pc;
  final TransportFactory factory;
  final String deviceName;
  final List<Duration> delays;
  final Duration requestTimeout;

  final _messages = StreamController<ServerMessage>.broadcast();
  final _pending = <int, Completer<ServerMessage>>{};

  LinkStatus _status = LinkStatus.connecting;
  PanelTransport? _transport;
  StreamSubscription<String>? _sub;
  Timer? _retryTimer;
  int _attempt = 0;
  int _nextN = 1;
  bool _stopped = true;
  int _generation = 0;

  LinkStatus get status => _status;

  /// Сообщения агента (кроме hello — он обрабатывается внутри).
  Stream<ServerMessage> get messages => _messages.stream;

  void start() {
    if (!_stopped) return;
    _stopped = false;
    _connect();
  }

  /// «Повторить» — не ждать паузу.
  void retryNow() {
    if (_stopped || _status == LinkStatus.unauthorized) return;
    _retryTimer?.cancel();
    _attempt = 0;
    _teardown();
    _connect();
  }

  Future<void> _connect() async {
    _setStatus(LinkStatus.connecting);
    final gen = ++_generation;
    PanelTransport t;
    try {
      t = await factory(pc.ip, pc.port, pinnedSha256: pc.certSha256);
    } catch (_) {
      if (gen == _generation) _dropped();
      return;
    }
    if (_stopped || gen != _generation) {
      await t.close();
      return;
    }
    _transport = t;
    _sub = t.incoming.listen(
      (text) => _onText(gen, t, text),
      onError: (_) {
        if (gen == _generation) _dropped();
      },
      onDone: () {
        if (gen == _generation) _dropped();
      },
    );
  }

  void _onText(int gen, PanelTransport t, String text) {
    if (gen != _generation) return;
    final msg = parseServerMessage(text);
    switch (msg) {
      case HelloMsg():
        t.send(authMessage(device: deviceName, token: pc.token, nonce: msg.nonce));
      case AuthedMsg() || StatsMsg() || CatalogMsg():
        if (_status != LinkStatus.online) {
          _attempt = 0;
          _setStatus(LinkStatus.online);
        }
        if (msg is! AuthedMsg) _messages.add(msg);
      case MediaMsg() || StudioMsg():
        _messages.add(msg);
      case ResultMsg():
        _pending.remove(msg.n)?.complete(msg);
        _messages.add(msg);
      case ConfirmMsg():
        _pending.remove(msg.n)?.complete(msg);
        _messages.add(msg);
      case ErrorMsg():
        if (_status != LinkStatus.online) {
          // Ошибка до входа: агент не принял наш токен.
          _stopped = true;
          _teardown();
          _setStatus(LinkStatus.unauthorized);
        } else {
          _messages.add(msg);
        }
      case PairedMsg() || UnknownMsg():
        break;
    }
  }

  void _dropped() {
    _teardown();
    if (_stopped) return;
    _setStatus(LinkStatus.offline);
    final delay = delays[_attempt.clamp(0, delays.length - 1)];
    _attempt++;
    _retryTimer?.cancel();
    _retryTimer = Timer(delay, () {
      if (!_stopped) _connect();
    });
  }

  void _teardown() {
    _generation++;
    _sub?.cancel();
    _sub = null;
    final t = _transport;
    _transport = null;
    if (t != null) {
      unawaited(t.close().catchError((Object _) {}));
    }
    for (final c in _pending.values) {
      c.completeError(const RequestFailed('нет связи'));
    }
    _pending.clear();
  }

  void _setStatus(LinkStatus s) {
    if (_status == s) return;
    _status = s;
    notifyListeners();
  }

  /// Отправляет команду и ждёт `result` или `confirm` с тем же номером.
  Future<ServerMessage> request(String action, [Map<String, Object?>? args]) {
    final t = _transport;
    if (t == null || _status != LinkStatus.online) {
      return Future.error(const RequestFailed('нет связи'));
    }
    final n = _nextN++;
    return _send(n, cmdMessage(n, action, args), t);
  }

  /// Второй шаг выключения/сна.
  Future<ServerMessage> confirm({required String action, required String nonce}) {
    final t = _transport;
    if (t == null || _status != LinkStatus.online) {
      return Future.error(const RequestFailed('нет связи'));
    }
    final n = _nextN++;
    return _send(n, confirmCmdMessage(n: n, action: action, nonce: nonce, token: pc.token), t);
  }

  Future<ServerMessage> _send(int n, String text, PanelTransport t) {
    final c = Completer<ServerMessage>();
    _pending[n] = c;
    try {
      t.send(text);
    } catch (_) {
      _pending.remove(n);
      return Future.error(const RequestFailed('нет связи'));
    }
    return c.future.timeout(requestTimeout, onTimeout: () {
      _pending.remove(n);
      throw const RequestFailed('нет ответа');
    });
  }

  void stop() {
    _stopped = true;
    _retryTimer?.cancel();
    _teardown();
  }

  @override
  void dispose() {
    stop();
    _messages.close();
    super.dispose();
  }
}
