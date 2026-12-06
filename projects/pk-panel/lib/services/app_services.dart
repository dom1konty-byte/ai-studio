import 'discovery.dart';
import 'battery.dart';
import 'pc_store.dart';
import 'settings.dart';
import 'transport.dart';

/// Всё внешнее (сеть, хранилище, батарея, время) в одном месте — в тестах подменяется.
class AppServices {
  const AppServices({
    required this.store,
    required this.discovery,
    required this.transport,
    required this.battery,
    required this.settings,
    this.now = DateTime.now,
    this.deviceName = 'Телефон',
  });

  final PcStore store;
  final Discovery discovery;
  final TransportFactory transport;
  final BatterySource battery;
  final AppSettings settings;
  final DateTime Function() now;
  final String deviceName;
}
