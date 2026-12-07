import 'package:wakelock_plus/wakelock_plus.dart';

/// Не даёт экрану гаснуть (на время режима часов). В тестах подменяется.
abstract class ScreenAwake {
  Future<void> enable();
  Future<void> disable();
}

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
}
