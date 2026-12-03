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

/// Режим окна: обычное или компактное (мини-панель). Одно и то же окно Flutter.
class WindowMode extends ChangeNotifier {
  WindowMode(this.api, {DateTime Function()? clock, this.blurGrace = const Duration(milliseconds: 300)})
      : _clock = clock ?? DateTime.now;

  final CompactWindowApi api;
  final DateTime Function() _clock;

  /// Сразу после показа потеря фокуса не закрывает панель (клик по трею сам отнимает фокус).
  final Duration blurGrace;

  bool compact = false;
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

  Future<void> openCompact() async {
    _openedAt = _clock();
    if (!compact) {
      compact = true;
      notifyListeners();
    }
    await api.enterCompact();
  }

  /// Esc или выбор профиля с уходом в трей: спрятать панель и вернуть окну обычный вид.
  Future<void> closeCompact() async {
    if (!compact) return;
    await api.hide();
    await api.leaveCompact();
    compact = false;
    notifyListeners();
  }

  /// «Открыть» и двойной клик: обычное окно, прежний размер и место.
  Future<void> openFull() async {
    if (compact) {
      await api.leaveCompact();
      compact = false;
      notifyListeners();
    }
    await api.showFull();
  }

  /// Окну нужен обычный вид (диалог): если открыта мини-панель — развернуть.
  Future<void> ensureFull() async {
    if (compact) await openFull();
  }

  /// Спрятать окно (в трей), в любом режиме.
  Future<void> hide() => compact ? closeCompact() : api.hide();

  /// Окно потеряло фокус.
  Future<void> onBlur() async {
    if (!compact) return;
    if (_clock().difference(_openedAt) < blurGrace) return;
    _blurClosedAt = _clock();
    await closeCompact();
  }
}
