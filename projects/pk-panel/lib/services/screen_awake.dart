import 'package:screen_brightness/screen_brightness.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Не даёт экрану гаснуть (на время режима часов). В тестах подменяется.
abstract class ScreenAwake {
  Future<void> enable();
  Future<void> disable();

  /// Приглушить яркость окна приложения (системную не трогает).
  Future<void> dim();

  /// Вернуть яркость, как в системе.
  Future<void> undim();
}

/// Яркость окна в режиме часов.
const clockBrightness = 0.15;

class RealScreenAwake implements ScreenAwake {
  const RealScreenAwake();

  @override
  Future<void> enable() async {
    try {
      await WakelockPlus.enable();
    } on Object {
      // Нет плагина/платформы — экран просто гаснет как обычно.
    }
  }

  @override
  Future<void> disable() async {
    try {
      await WakelockPlus.disable();
    } on Object {
      // см. выше
    }
  }

  @override
  Future<void> dim() async {
    try {
      await ScreenBrightness.instance.setApplicationScreenBrightness(
        clockBrightness,
      );
    } on Object {
      // Нет плагина — яркость не меняем.
    }
  }

  @override
  Future<void> undim() async {
    try {
      await ScreenBrightness.instance.resetApplicationScreenBrightness();
    } on Object {
      // см. выше
    }
  }
}
