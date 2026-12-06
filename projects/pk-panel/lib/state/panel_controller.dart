import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/catalog.dart';
import '../models/messages.dart';
import '../models/stats.dart';
import '../services/connection.dart';

/// Запрос подтверждения выключения/сна от агента.
class PowerConfirm {
  const PowerConfirm({required this.action, required this.nonce, required this.ttl});
  final String action;
  final String nonce;
  final Duration ttl;
}

/// Состояние панели для экранов: показатели, плитки, звук, команды.
class PanelController extends ChangeNotifier {
  PanelController({
    required this.connection,
    required this.pcName,
    this.refresh = const Duration(seconds: 1),
    DateTime Function()? now,
    this.tilePressDuration = const Duration(seconds: 2),
  }) : _now = now ?? DateTime.now {
    connection.addListener(_onLink);
    _sub = connection.messages.listen(_onMessage);
  }

  final PcConnection connection;
  final String pcName;
  final DateTime Function() _now;
  final Duration tilePressDuration;

  /// Минимальный интервал между обновлениями цифр на экране.
  Duration refresh;

  late final StreamSubscription<ServerMessage> _sub;
  final _errors = StreamController<String>.broadcast();
  final _pressed = <String, Timer>{};

  Stats? stats;
  Catalog? catalog;
  DateTime? _lastStats;
  bool _disposed = false;

  /// Текст для снэкбара «Не удалось: …».
  Stream<String> get errors => _errors.stream;

  LinkStatus get link => connection.status;
  bool get online => link == LinkStatus.online;
  bool get loading => link == LinkStatus.connecting && stats == null;
  List<Tile> get tiles => catalog?.tiles ?? const [];
  AudioState get audio => catalog?.audio ?? const AudioState();
  bool isPressed(String id) => _pressed.containsKey(id);

  void _onLink() => _notify();

  void _onMessage(ServerMessage m) {
    switch (m) {
      case StatsMsg():
        final t = _now();
        final last = _lastStats;
        if (last == null || t.difference(last) >= refresh - const Duration(milliseconds: 150)) {
          _lastStats = t;
          stats = m.stats;
          _notify();
        }
      case CatalogMsg():
        catalog = m.catalog;
        _notify();
      default:
        break;
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _fail(String what) {
    if (!_errors.isClosed) _errors.add('Не удалось: $what');
  }

  Future<ServerMessage?> _request(String what, String action, [Map<String, Object?>? args]) async {
    try {
      final r = await connection.request(action, args);
      if (r is ResultMsg && !r.ok) {
        _fail(what);
        return null;
      }
      return r;
    } on RequestFailed {
      _fail(what);
      return null;
    }
  }

  Future<void> openTile(Tile tile) async {
    if (!online || !tile.available) return;
    _pressed[tile.id]?.cancel();
    _pressed[tile.id] = Timer(tilePressDuration, () {
      _pressed.remove(tile.id);
      _notify();
    });
    _notify();
    await _request('открыть «${tile.name}»', 'tile_open', {'id': tile.id});
  }

  Future<void> setVolume(int value) async {
    if (!online) return;
    await _request('изменить громкость', 'volume_set', {'value': value.clamp(0, 100)});
  }

  Future<void> toggleMute() async {
    if (!online) return;
    await _request('выключить звук', 'volume_mute', {'muted': !audio.muted});
  }

  Future<void> nextAudioDevice() async {
    if (!online) return;
    await _request('сменить устройство звука', 'audio_device_next');
  }

  Future<void> lock() async {
    if (!online) return;
    await _request('заблокировать ПК', 'lock');
  }

  /// Шаг 1 выключения/сна: ответ — запрос подтверждения или null (ошибка уже показана).
  Future<PowerConfirm?> requestPower(String action) async {
    if (!online || (action != 'shutdown' && action != 'sleep')) return null;
    final what = action == 'shutdown' ? 'выключить ПК' : 'отправить ПК в сон';
    final r = await _request(what, action);
    if (r is ConfirmMsg) {
      return PowerConfirm(action: action, nonce: r.nonce, ttl: Duration(seconds: r.ttl));
    }
    return null;
  }

  /// Шаг 2: пользователь нажал «Выключить»/«Сон».
  Future<void> confirmPower(PowerConfirm c) async {
    final what = c.action == 'shutdown' ? 'выключить ПК' : 'отправить ПК в сон';
    try {
      final r = await connection.confirm(action: c.action, nonce: c.nonce);
      if (r is ResultMsg && !r.ok) _fail(what);
    } on RequestFailed {
      _fail(what);
    }
  }

  void retry() => connection.retryNow();

  @override
  void dispose() {
    _disposed = true;
    connection.removeListener(_onLink);
    _sub.cancel();
    for (final t in _pressed.values) {
      t.cancel();
    }
    _pressed.clear();
    _errors.close();
    super.dispose();
  }
}
