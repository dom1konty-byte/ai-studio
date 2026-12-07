import 'dart:async';

import 'package:battery_plus/battery_plus.dart';

class PhoneBattery {
  const PhoneBattery({this.level, this.charging = false});
  final int? level;
  final bool charging;
}

abstract class BatterySource {
  Stream<PhoneBattery> watch();
}

class RealBatterySource implements BatterySource {
  @override
  Stream<PhoneBattery> watch() {
    final battery = Battery();
    late StreamController<PhoneBattery> c;
    StreamSubscription<BatteryState>? sub;
    Timer? timer;
    Future<void> read([BatteryState? state]) async {
      try {
        final level = await battery.batteryLevel;
        final st = state ?? await battery.batteryState;
        if (!c.isClosed) {
          c.add(
            PhoneBattery(
              level: level,
              charging: st == BatteryState.charging || st == BatteryState.full,
            ),
          );
        }
      } catch (_) {
        if (!c.isClosed) c.add(const PhoneBattery());
      }
    }

    c = StreamController<PhoneBattery>(
      onListen: () {
        read();
        sub = battery.onBatteryStateChanged.listen(read);
        timer = Timer.periodic(const Duration(minutes: 1), (_) => read());
      },
      onCancel: () {
        timer?.cancel();
        sub?.cancel();
      },
    );
    return c.stream;
  }
}

class FakeBatterySource implements BatterySource {
  const FakeBatterySource([
    this.value = const PhoneBattery(level: 87, charging: true),
  ]);
  final PhoneBattery value;

  @override
  Stream<PhoneBattery> watch() => Stream.value(value);
}
