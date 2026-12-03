import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter/foundation.dart';

/// Размер мини-панели у часов.
const compactSize = Size(360, 460);

/// Что умеет окно для мини-панели. Windows — через window_manager, в тестах — подделка.
abstract class CompactWindowApi {
  /// Рамки нет, размер [compactSize], поверх всех окон, над треем; показать и сфокусировать.
  Future<void> enterCompact();

  /// Вернуть обычные рамку, размер и положение (окно остаётся как есть: скрытым или видимым).
  Future<void> leaveCompact();

  /// Показать обычное окно (из трея или свёрнутого) и сфокусировать.
  Future<void> showFull();

  Future<void> hide();
}

/// Левый верхний угол мини-панели: у правого нижнего края рабочей области (над панелью задач).
/// Панель задач сверху — у верхнего края, слева — у левого. [screen] — весь экран, [work] — без панели задач.
Offset compactOrigin({required Rect screen, required Rect work, Size size = compactSize, double margin = 12}) {
  final x = work.left > screen.left + 0.5 ? work.left + margin : work.right - size.width - margin;
  final y = work.top > screen.top + 0.5 ? work.top + margin : work.bottom - size.height - margin;
  return Offset(x < work.left ? work.left : x, y < work.top ? work.top : y);
}

/// С какой стороны экрана панель задач (по разнице рамки монитора и рабочей области).
enum TaskbarSide { bottom, top, left, right, none }

TaskbarSide taskbarSide(Rect monitor, Rect work) {
  final l = work.left - monitor.left, t = work.top - monitor.top;
  final r = monitor.right - work.right, b = monitor.bottom - work.bottom;
  final m = [l, t, r, b].reduce((a, c) => a > c ? a : c);
  if (m < 0.5) return TaskbarSide.none;
  if (b == m) return TaskbarSide.bottom;
  if (t == m) return TaskbarSide.top;
  if (l == m) return TaskbarSide.left;
  return TaskbarSide.right;
}

/// Левый верхний угол мини-панели в логических пикселях по физическим [rcMonitor]/[rcWork] монитора
/// (как отдаёт GetMonitorInfoW) и его [dpi] (96 = 100%). Панель — у угла рядом с треем:
/// панель задач снизу или справа — правый нижний угол; сверху — правый верхний; слева — левый нижний.
Offset compactOriginForMonitor({
  required Rect rcMonitor,
  required Rect rcWork,
  required double dpi,
  Size size = compactSize,
  double margin = 12,
}) {
  final k = dpi <= 0 ? 1.0 : dpi / 96;
  Rect lg(Rect r) => Rect.fromLTRB(r.left / k, r.top / k, r.right / k, r.bottom / k);
  return compactOrigin(screen: lg(rcMonitor), work: lg(rcWork), size: size, margin: margin);
}

/// Обычное окно по умолчанию: 1100×720 по центру рабочей области (не больше неё).
const defaultNormalSize = Size(1100, 720);
Rect defaultNormalBounds(Rect work) {
  final w = defaultNormalSize.width > work.width ? work.width : defaultNormalSize.width;
  final h = defaultNormalSize.height > work.height ? work.height : defaultNormalSize.height;
  return Rect.fromLTWH(work.left + (work.width - w) / 2, work.top + (work.height - h) / 2, w, h);
}

/// Границы пригодны для восстановления: конечные, не меньше [min], верхняя полоса окна на видимом мониторе.
/// [onScreen] — точка (в тех же координатах, что и [b]) лежит на каком-то мониторе.
bool boundsSane(Rect? b, Size min, bool Function(Offset) onScreen) {
  if (b == null) return false;
  final v = [b.left, b.top, b.width, b.height];
  if (v.any((e) => e.isNaN || e.isInfinite)) return false;
  if (b.width < min.width || b.height < min.height) return false;
  return onScreen(Offset(b.left + 40, b.top + 12)) || onScreen(Offset(b.right - 40, b.top + 12));
}

/// Режим окна: обычное или компактное (мини-панель). Одно и то же окно Flutter.
class WindowMode extends ChangeNotifier {
  WindowMode(this.api, {DateTime Function()? clock, this.blurGrace = const Duration(milliseconds: 300)})
      : _clock = clock ?? DateTime.now;

  final CompactWindowApi api;
  final DateTime Function() _clock;

  /// Сразу после показа потеря фокуса не закрывает панель (клик по трею сам отнимает фокус).
  final Duration blurGrace;

  bool compact = false;
  int _busy = 0;

  /// Идёт переход между режимами: потеря фокуса в это время ничего не закрывает.
  bool get busy => _busy > 0;

  Future<void> _guard(Future<void> Function() body) async {
    _busy++;
    try {
      await body();
    } finally {
      _busy--;
    }
  }
  DateTime _openedAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _blurClosedAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastTrayDown = DateTime.fromMillisecondsSinceEpoch(0);

  /// Левый клик по значку: открыть мини-панель; второй клик подряд (двойной) — большое окно.
  Future<void> onTrayClick() async {
    final now = _clock();
    final dbl = now.difference(_lastTrayDown) < const Duration(milliseconds: 450);
    _lastTrayDown = dbl ? DateTime.fromMillisecondsSinceEpoch(0) : now;
    if (dbl) {
      await openFull();
      return;
    }
    // Панель только что закрылась от потери фокуса из-за этого же клика: это «закрыть», не «открыть заново».
    if (now.difference(_blurClosedAt) < const Duration(milliseconds: 250)) return;
    await openCompact();
  }

  Future<void> openCompact() => _guard(() async {
        _openedAt = _clock();
        if (!compact) {
          compact = true;
          notifyListeners();
        }
        await api.enterCompact();
        _openedAt = _clock();
      });

  /// Esc или выбор профиля с уходом в трей: спрятать панель и вернуть окну обычный вид.
  Future<void> closeCompact() async {
    if (!compact) return;
    compact = false;
    notifyListeners();
    await _guard(() async {
      await api.hide();
      await api.leaveCompact();
    });
  }

  /// «Открыть» и двойной клик: обычное окно, прежний размер и место.
  Future<void> openFull() => _guard(() async {
        if (compact) {
          compact = false;
          notifyListeners();
          await api.leaveCompact();
        }
        await api.showFull();
      });

  /// Окну нужен обычный вид (диалог): если открыта мини-панель — развернуть.
  Future<void> ensureFull() async {
    if (compact) await openFull();
  }

  /// Спрятать окно (в трей), в любом режиме.
  Future<void> hide() => compact ? closeCompact() : api.hide();

  /// Окно потеряло фокус.
  Future<void> onBlur() async {
    if (!compact || busy) return;
    if (_clock().difference(_openedAt) < blurGrace) return;
    _blurClosedAt = _clock();
    await closeCompact();
  }
}
