import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/pc.dart';
import '../models/qr_pairing.dart';
import '../services/discovery.dart';
import '../services/pairing.dart';
import '../services/transport.dart';

/// Состояние экрана «Подключение / PIN».
class ConnectController extends ChangeNotifier {
  ConnectController({
    required this.discovery,
    required this.factory,
    required this.deviceName,
    required this.onPaired,
    this.manualAfter = const Duration(seconds: 10),
    this.lockDuration = const Duration(seconds: 30),
    this.maxAttempts = 5,
  });

  final Discovery discovery;
  final TransportFactory factory;
  final String deviceName;
  final Future<void> Function(PairedPc pc) onPaired;
  final Duration manualAfter;
  final Duration lockDuration;
  final int maxAttempts;

  final found = <DiscoveredPc>[];
  DiscoveredPc? selected;
  String pin = '';
  bool searching = false;
  bool showManual = false;
  bool busy = false;
  String? error;
  int shakes = 0;
  int attempts = 0;
  int lockLeft = 0;

  StreamSubscription<DiscoveredPc>? _sub;
  Timer? _manualTimer;
  Timer? _lockTimer;
  bool _disposed = false;

  bool get locked => lockLeft > 0;
  bool get canSubmit => pin.length == 6 && selected != null && !busy && !locked;

  void startSearch() {
    _sub?.cancel();
    _manualTimer?.cancel();
    found.clear();
    selected = null;
    searching = true;
    showManual = false;
    _manualTimer = Timer(manualAfter, () {
      if (found.isEmpty) {
        searching = false;
        showManual = true;
        _notify();
      }
    });
    _sub = discovery.discover().listen(
      (pc) {
        found.add(pc);
        selected ??= pc;
        _notify();
      },
      onError: (Object _) {
        searching = false;
        showManual = true;
        _notify();
      },
    );
    _notify();
  }

  void select(DiscoveredPc pc) {
    selected = pc;
    error = null;
    _notify();
  }

  /// Ручной ввод IP (порт по умолчанию 47800).
  bool useManual(String text) {
    final ip = text.trim();
    final parts = ip.split('.');
    final ok =
        parts.length == 4 &&
        parts.every(
          (p) =>
              int.tryParse(p) != null &&
              int.parse(p) >= 0 &&
              int.parse(p) <= 255,
        );
    if (!ok) {
      error = 'Неверный адрес';
      _notify();
      return false;
    }
    final pc = DiscoveredPc(agentId: ip, name: ip, ip: ip, port: 47800);
    found.removeWhere((e) => e.ip == ip);
    found.add(pc);
    selected = pc;
    error = null;
    _notify();
    return true;
  }

  void addDigit(String d) {
    if (busy || locked || pin.length >= 6) return;
    pin += d;
    error = null;
    _notify();
  }

  void backspace() {
    if (busy || locked || pin.isEmpty) return;
    pin = pin.substring(0, pin.length - 1);
    _notify();
  }

  Future<void> submit() async {
    final pc = selected;
    if (!canSubmit || pc == null) return;
    busy = true;
    error = null;
    _notify();
    try {
      final paired = await pairWithPc(
        host: pc.ip,
        port: pc.port,
        pin: pin,
        deviceName: deviceName,
        factory: factory,
        agentId: pc.agentId,
        name: pc.name,
      );
      await onPaired(paired);
    } on PairException catch (e) {
      busy = false;
      pin = '';
      if (e.failure == PairFailure.network) {
        error = 'Нет связи с ${pc.name}';
      } else if (e.failure == PairFailure.noReply) {
        error =
            'ПК не ответил. Проверьте, что в трее открыто «Подключить телефон»';
      } else {
        attempts++;
        shakes++;
        error = e.failure == PairFailure.badPin
            ? 'Неверный PIN'
            : pairErrorText(e.detail);
        if (attempts >= maxAttempts) _lock();
      }
      _notify();
    } catch (_) {
      // onPaired (запись в хранилище) не удалась.
      busy = false;
      error = 'Не удалось сохранить ПК. Попробуйте ещё раз';
      _notify();
    }
  }

  /// Сопряжение по QR: адреса по очереди, сертификат обязан совпасть с отпечатком из кода.
  Future<void> pairFromQr(QrPairing q) async {
    if (busy || locked) return;
    busy = true;
    error = null;
    pin = '';
    _notify();
    PairException? last;
    try {
      for (final host in q.hosts) {
        try {
          final paired = await pairWithPc(
            host: host,
            port: q.port,
            pin: q.pin,
            deviceName: deviceName,
            factory: factory,
            agentId: q.agentId,
            name: q.name,
            expectedSha256: q.certSha256,
          );
          await onPaired(paired);
          return;
        } on PairException catch (e) {
          if (e.failure != PairFailure.network &&
              e.failure != PairFailure.certMismatch) {
            last = e;
            break;
          }
          // Сеть недоступна или по этому адресу чужой сертификат — пробуем следующий.
          if (last == null || last.failure == PairFailure.network) last = e;
        }
      }
      busy = false;
      error = switch (last?.failure) {
        PairFailure.certMismatch => 'Сертификат ПК не совпал с QR. Это может быть другой ПК — сопряжение отменено',
        PairFailure.noReply =>
          'ПК не ответил. Проверьте, что в трее открыто «Подключить телефон»',
        PairFailure.badPin || PairFailure.rejected => pairErrorText(
          last!.detail == 'bad_pin' ? 'pin_expired' : last.detail,
        ),
        _ => 'Нет связи с ${q.name}. Телефон и ПК должны быть в одной сети',
      };
      _notify();
    } catch (_) {
      busy = false;
      error = 'Не удалось сохранить ПК. Попробуйте ещё раз';
      _notify();
    }
  }

  /// Сообщение пользователю об ошибке сканирования.
  void setError(String text) {
    error = text;
    _notify();
  }

  void _lock() {
    attempts = 0;
    lockLeft = lockDuration.inSeconds;
    _lockTimer?.cancel();
    _lockTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      lockLeft--;
      if (lockLeft <= 0) {
        lockLeft = 0;
        t.cancel();
        error = null;
      }
      _notify();
    });
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _sub?.cancel();
    _manualTimer?.cancel();
    _lockTimer?.cancel();
    super.dispose();
  }
}

/// Текст для кода ошибки сопряжения от агента.
String pairErrorText(String code) => switch (code) {
  'pin_burned' =>
    'PIN сгорел после 5 ошибок. Откройте «Подключить телефон» в трее заново',
  'pin_expired' => 'PIN устарел (2 минуты). Покажите новый в трее',
  'pairing_closed' => 'Окно PIN закрыто. Откройте «Подключить телефон» в трее',
  'too_many_devices' => 'Слишком много телефонов. Отключите старые в трее',
  'proto' => 'Обновите приложение или агент на ПК: версии не совпадают',
  _ => 'ПК отклонил сопряжение',
};
