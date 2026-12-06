import 'package:material_ui/material_ui.dart';

import '../models/stats.dart';
import '../theme.dart';

String _dec(double v, [int digits = 1]) => v.toStringAsFixed(digits).replaceAll('.', ',');

/// Колонка показателей слева: CPU, GPU, ОЗУ, диск, сеть. Нет значения — «—».
class MetricsColumn extends StatelessWidget {
  const MetricsColumn({super.key, required this.stats});

  /// null — данных ещё нет (загрузка): везде «—».
  final Stats? stats;

  @override
  Widget build(BuildContext context) {
    final s = stats;
    final disk = (s?.disks.isNotEmpty ?? false) ? s!.disks.first : null;
    final diskSub = disk?.free != null ? 'своб. ${_dec(disk!.free! / 1073741824, 0)} ГБ' : null;
    final gpuTemp = s?.gpuTemp;
    return Container(
      width: 136,
      color: C.bar,
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Metric(label: 'CPU', percent: s?.cpuLoad, sub: _temp(s?.cpuTemp), hot: (s?.cpuTemp ?? 0) >= 85),
          Metric(label: 'GPU', percent: s?.gpuLoad, sub: _temp(gpuTemp), hot: (gpuTemp ?? 0) >= 80, hotBar: (s?.gpuLoad ?? 0) >= 85),
          Metric(
            label: 'ОЗУ',
            percent: s?.ramPercent,
            sub: s?.ramUsed != null && s?.ramTotal != null ? '${_dec(s!.ramUsed! / 1073741824)} из ${_dec(s.ramTotal! / 1073741824, 0)} ГБ' : null,
          ),
          Metric(label: 'ДИСК', percent: disk?.active, sub: diskSub),
          const Divider(height: 1, color: C.track),
          NetRow(label: 'СЕТЬ ↓', bytesPerSec: s?.netDown),
          NetRow(label: 'СЕТЬ ↑', bytesPerSec: s?.netUp),
        ],
      ),
    );
  }

  static String? _temp(double? t) => t == null ? null : '${t.round()}°C';
}

class Metric extends StatelessWidget {
  const Metric({super.key, required this.label, required this.percent, this.sub, this.hot = false, this.hotBar = false});

  final String label;
  final double? percent;
  final String? sub;
  final bool hot;
  final bool hotBar;

  @override
  Widget build(BuildContext context) {
    final p = percent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.clip, style: const TextStyle(fontSize: 11, color: C.muted, letterSpacing: 0.8))),
            Text(p == null ? '—' : '${p.round()}%', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w300, color: p == null ? C.muted : C.text)),
          ],
        ),
        const SizedBox(height: 2),
        ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: LinearProgressIndicator(
            value: p == null ? 0 : (p / 100).clamp(0, 1),
            minHeight: 4,
            backgroundColor: C.track,
            color: hotBar ? C.error : C.text,
          ),
        ),
        const SizedBox(height: 2),
        Text(sub ?? '—', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: hot ? C.error : C.muted)),
      ],
    );
  }
}

class NetRow extends StatelessWidget {
  const NetRow({super.key, required this.label, required this.bytesPerSec});

  final String label;
  final double? bytesPerSec;

  @override
  Widget build(BuildContext context) {
    final v = bytesPerSec;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: C.muted, letterSpacing: 0.6)),
              const Text('Мбит/с', style: TextStyle(fontSize: 10, color: C.muted)),
            ],
          ),
        ),
        Text(v == null ? '—' : _dec(v * 8 / 1000000), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w300, color: v == null ? C.muted : C.text)),
      ],
    );
  }
}
