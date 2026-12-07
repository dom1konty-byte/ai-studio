import 'package:material_ui/material_ui.dart';

import '../models/stats.dart';
import '../theme.dart';

String _dec(double v, [int digits = 1]) =>
    v.toStringAsFixed(digits).replaceAll('.', ',');

const _hot = 80;

/// Пять колонок CPU / GPU / ОЗУ / ДИСК / СЕТЬ через вертикальные линии. Нет значения — «—».
class MetricsRow extends StatelessWidget {
  const MetricsRow({super.key, required this.stats});

  /// null — данных ещё нет (загрузка): везде «—».
  final Stats? stats;

  @override
  Widget build(BuildContext context) {
    final s = stats;
    final disk = (s?.disks.isNotEmpty ?? false) ? s!.disks.first : null;
    final diskName = (disk?.name.isNotEmpty ?? false)
        ? 'ДИСК ${disk!.name}'
        : 'ДИСК';
    final diskSub = disk?.free != null
        ? 'своб. ${_dec(disk!.free! / 1073741824, 0)} ГБ'
        : null;
    final cols = <Widget>[
      Metric(
        label: 'CPU',
        percent: s?.cpuLoad,
        sub: _temp(s?.cpuTemp),
        subHot: (s?.cpuTemp ?? 0) >= _hot,
      ),
      Metric(
        label: 'GPU',
        percent: s?.gpuLoad,
        sub: _temp(s?.gpuTemp),
        subHot: (s?.gpuTemp ?? 0) >= _hot,
      ),
      Metric(
        label: 'ОЗУ',
        percent: s?.ramPercent,
        sub: s?.ramUsed != null && s?.ramTotal != null
            ? '${_dec(s!.ramUsed! / 1073741824)} из ${_dec(s.ramTotal! / 1073741824, 0)} ГБ'
            : null,
      ),
      Metric(label: diskName, percent: disk?.active, sub: diskSub),
      NetMetric(down: s?.netDown, up: s?.netUp),
    ];
    return Row(
      children: [
        for (var i = 0; i < cols.length; i++) ...[
          if (i > 0)
            const VerticalDivider(width: 1, thickness: 1, color: C.line),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: cols[i],
            ),
          ),
        ],
      ],
    );
  }

  static String? _temp(double? t) => t == null ? null : '${t.round()}°C';
}

class Metric extends StatelessWidget {
  const Metric({
    super.key,
    required this.label,
    required this.percent,
    this.sub,
    this.subHot = false,
  });

  final String label;
  final double? percent;
  final String? sub;

  /// Температура ≥ 80 °C — красным.
  final bool subHot;

  @override
  Widget build(BuildContext context) {
    final p = percent;
    final hot = (p ?? 0) >= _hot;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 11,
            color: C.muted,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: p == null ? '—' : '${p.round()}',
                  style: TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w300,
                    color: p == null ? C.muted : C.text,
                  ),
                ),
                if (p != null)
                  const TextSpan(
                    text: '%',
                    style: TextStyle(fontSize: 12, color: C.muted),
                  ),
              ],
            ),
            maxLines: 1,
          ),
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: p == null ? 0 : (p / 100).clamp(0, 1),
            minHeight: 5,
            backgroundColor: C.track,
            color: hot ? C.error : C.text,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          sub ?? '—',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12, color: subHot ? C.error : C.muted),
        ),
      ],
    );
  }
}

class NetMetric extends StatelessWidget {
  const NetMetric({super.key, required this.down, required this.up});

  final double? down;
  final double? up;

  static String _mbit(double? bytesPerSec) =>
      bytesPerSec == null ? '—' : _dec(bytesPerSec * 8 / 1000000);

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'СЕТЬ',
          maxLines: 1,
          style: TextStyle(fontSize: 11, color: C.muted, letterSpacing: 0.8),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                _mbit(down),
                maxLines: 1,
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w300,
                  color: down == null ? C.muted : C.text,
                ),
              ),
              const Text(
                ' Мбит/с ',
                maxLines: 1,
                style: TextStyle(fontSize: 10, color: C.muted),
              ),
              const Icon(Icons.arrow_downward, size: 12, color: C.muted),
            ],
          ),
        ),
        const SizedBox(height: 15),
        Row(
          children: [
            Flexible(
              child: Text(
                '${_mbit(up)} Мбит/с ',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: C.muted),
              ),
            ),
            const Icon(Icons.arrow_upward, size: 13, color: C.muted),
          ],
        ),
      ],
    );
  }
}
