import 'discovery.dart';
import 'battery.dart';
import 'pc_store.dart';
import 'qr_scanner.dart';
import 'screen_awake.dart';
import 'settings.dart';
import 'transport.dart';
import 'updater.dart';
import 'weather.dart';

/// Всё внешнее (сеть, хранилище, батарея, время) в одном месте — в тестах подменяется.
class AppServices {
  const AppServices({
    required this.store,
    required this.discovery,
    required this.transport,
    required this.battery,
    required this.settings,
    required this.weather,
    required this.scanner,
    this.awake = const RealScreenAwake(),
    this.now = DateTime.now,
    this.deviceName = 'Телефон',
    this.updates,
  });

  final PcStore store;
  final Discovery discovery;
  final TransportFactory transport;
  final BatterySource battery;
  final AppSettings settings;
  final WeatherService weather;
  final QrScanner scanner;
  final ScreenAwake awake;
  final DateTime Function() now;
  final String deviceName;

  /// Обновление приложения; null — отключено (тесты).
  final UpdateController? updates;
}
