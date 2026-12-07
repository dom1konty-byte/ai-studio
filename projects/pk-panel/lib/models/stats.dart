double? _num(Object? v) => v is num ? v.toDouble() : null;

Map<String, Object?> _map(Object? v) =>
    v is Map ? v.cast<String, Object?>() : const {};

class Stats {
  const Stats({
    this.cpuLoad,
    this.cpuTemp,
    this.gpuLoad,
    this.gpuTemp,
    this.gpuMemUsed,
    this.gpuMemTotal,
    this.ramUsed,
    this.ramTotal,
    this.disks = const [],
    this.netDown,
    this.netUp,
  });

  final double? cpuLoad;
  final double? cpuTemp;
  final double? gpuLoad;
  final double? gpuTemp;
  final double? gpuMemUsed;
  final double? gpuMemTotal;

  /// Байты.
  final double? ramUsed;
  final double? ramTotal;
  final List<DiskStat> disks;

  /// Байты в секунду.
  final double? netDown;
  final double? netUp;

  double? get ramPercent {
    final u = ramUsed;
    final t = ramTotal;
    if (u == null || t == null || t <= 0) return null;
    return (u / t * 100).clamp(0, 100).toDouble();
  }

  factory Stats.fromJson(Map<String, Object?> j) {
    final cpu = _map(j['cpu']);
    final gpu = _map(j['gpu']);
    final ram = _map(j['ram']);
    final net = _map(j['net']);
    final disks = j['disks'];
    return Stats(
      cpuLoad: _num(cpu['load']),
      cpuTemp: _num(cpu['temp']),
      gpuLoad: _num(gpu['load']),
      gpuTemp: _num(gpu['temp']),
      gpuMemUsed: _num(gpu['memUsed']),
      gpuMemTotal: _num(gpu['memTotal']),
      ramUsed: _num(ram['used']),
      ramTotal: _num(ram['total']),
      disks: disks is List
          ? [
              for (final d in disks)
                if (d is Map) DiskStat.fromJson(d.cast<String, Object?>()),
            ]
          : const [],
      netDown: _num(net['down']),
      netUp: _num(net['up']),
    );
  }
}

class DiskStat {
  const DiskStat({required this.name, this.active, this.free, this.total});

  final String name;

  /// Занятость диска, %.
  final double? active;
  final double? free;
  final double? total;

  factory DiskStat.fromJson(Map<String, Object?> j) => DiskStat(
    name: j['name'] is String ? j['name']! as String : '',
    active: _num(j['active']),
    free: _num(j['free']),
    total: _num(j['total']),
  );
}
