import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../../logic/stats.dart';
import '../../logic/trade.dart';
import '../../state/app_deps.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/settings_action.dart';

const _slices = ['Неделя', 'Месяц', 'Инструмент', 'Зона', 'Сессия'];
const _months = [
  'янв',
  'фев',
  'мар',
  'апр',
  'май',
  'июн',
  'июл',
  'авг',
  'сен',
  'окт',
  'ноя',
  'дек',
];

String _weekLabel(String key) {
  final p = key.split('-');
  return '${p[2]}.${p[1]}';
}

String _monthLabel(String key) {
  final p = key.split('-');
  return '${_months[int.parse(p[1]) - 1]} ${p[0]}';
}

class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key, required this.deps});
  final AppDeps deps;

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: _slices.length,
    vsync: this,
  )..addListener(() => setState(() {}));

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Статистика'),
        actions: [SettingsAction(deps: widget.deps)],
      ),
      body: Narrow(
        child: ListenableBuilder(
          listenable: widget.deps.journal,
          builder: (context, _) {
            final trades = widget.deps.journal.trades;
            final s = computeStats(trades);
            return ListView(
              children: [
                _Numbers(s: s),
                TabBar(
                  controller: _tabs,
                  isScrollable: true,
                  tabs: [for (final t in _slices) Tab(text: t)],
                ),
                _Groups(slice: _tabs.index, trades: trades),
                const SizedBox(height: 24),
                _Charts(trades: trades),
                const SizedBox(height: 24),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Numbers extends StatelessWidget {
  const _Numbers({required this.s});
  final StatsSummary s;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    Widget cell(
      String label,
      String value, {
      String? note,
      bool right = false,
    }) => Expanded(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: c.line),
            left: right ? BorderSide(color: c.line) : BorderSide.none,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: DisciploText.number(size: 32, weight: FontWeight.w500),
              ),
            ),
            Caption(label),
            if (note != null) Caption(note),
          ],
        ),
      ),
    );
    String pct(double? v) =>
        v == null ? '—' : '${(v * 100).toStringAsFixed(0)}%';
    return Column(
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              cell('Сделок', s.total == 0 ? '—' : '${s.total}'),
              cell(
                'Винрейт',
                pct(s.winrate),
                note: 'BE не считается',
                right: true,
              ),
            ],
          ),
        ),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              cell('Средний RR', s.avgRr == null ? '—' : fmtRr(s.avgRr!, 2)),
              cell('По плану', pct(s.planPct), right: true),
            ],
          ),
        ),
      ],
    );
  }
}

class _Groups extends StatelessWidget {
  const _Groups({required this.slice, required this.trades});
  final int slice;
  final List<Trade> trades;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final ts = trades;
    Map<String, StatsSummary> data;
    String Function(String) label = (k) => k;
    var byKeyDesc = false;
    switch (slice) {
      case 0:
        data = statsByWeek(ts);
        label = (k) => 'нед. ${_weekLabel(k)}';
        byKeyDesc = true;
      case 1:
        data = statsByMonth(ts);
        label = _monthLabel;
        byKeyDesc = true;
      case 2:
        data = statsBySymbol(ts);
      case 3:
        data = statsByZone(ts);
      default:
        data = statsBySession(ts);
    }
    final keys = data.keys.toList();
    if (byKeyDesc) {
      keys.sort((a, b) => b.compareTo(a));
    } else {
      keys.sort((a, b) => data[b]!.total.compareTo(data[a]!.total));
    }
    if (keys.isEmpty) {
      return const Padding(padding: EdgeInsets.all(16), child: Text('—'));
    }
    final head = TextStyle(fontSize: 12, color: c.textSecondary);
    Widget cellText(
      String t,
      double w,
      TextStyle st, {
      TextAlign a = TextAlign.end,
    }) => SizedBox(
      width: w,
      child: Text(t, textAlign: a, style: st),
    );
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              Expanded(child: Text('Группа', style: head)),
              cellText('Сделок', 52, head),
              cellText('Винрейт', 60, head),
              cellText('Ср. RR', 56, head),
            ],
          ),
        ),
        for (final k in keys)
          Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.line)),
            ),
            child: Row(
              children: [
                Expanded(child: Text(label(k))),
                cellText(
                  '${data[k]!.total}',
                  52,
                  DisciploText.number(size: 14),
                ),
                cellText(
                  data[k]!.winrate == null
                      ? '—'
                      : '${(data[k]!.winrate! * 100).toStringAsFixed(0)}%',
                  60,
                  DisciploText.number(size: 14),
                ),
                cellText(
                  data[k]!.avgRr == null ? '—' : fmtRr(data[k]!.avgRr!, 2),
                  56,
                  DisciploText.number(size: 14),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Charts extends StatelessWidget {
  const _Charts({required this.trades});
  final List<Trade> trades;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final ts = trades;
    final title = Theme.of(context).textTheme.titleSmall
        ?.copyWith(fontSize: 14, fontWeight: FontWeight.w600);
    if (ts.length < 2) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Накопленный RR по сделкам', style: title),
            const SizedBox(height: 8),
            const Caption('Нужно минимум 2 сделки'),
            const SizedBox(height: 24),
            Text('% по плану по неделям', style: title),
            const SizedBox(height: 8),
            const Caption('Нужно минимум 2 сделки'),
          ],
        ),
      );
    }
    final cum = cumulativeRr(ts);
    final spots = [
      for (var k = 0; k < cum.length; k++) FlSpot(k + 1.0, cum[k]),
    ];
    final axisStyle = DisciploText.number(size: 12, color: c.textSecondary);
    final minY = math.min(0.0, cum.reduce(math.min));
    final maxY = math.max(0.0, cum.reduce(math.max));
    final pad = math.max(1.0, (maxY - minY) * 0.1);

    final weeks = statsByWeek(ts);
    final wkKeys = weeks.keys.toList()..sort();
    final shown = wkKeys.length > 8
        ? wkKeys.sublist(wkKeys.length - 8)
        : wkKeys;
    final currentWeek = wkKeys.isEmpty ? '' : wkKeys.last;

    Widget side(double v, TitleMeta meta, String text) => SideTitleWidget(
      meta: meta,
      child: Text(text, style: axisStyle),
    );

    const noTitles = AxisTitles(sideTitles: SideTitles(showTitles: false));

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Накопленный RR по сделкам', style: title),
          const SizedBox(height: 12),
          SizedBox(
            height: 180,
            child: LineChart(
              LineChartData(
                minY: minY - pad,
                maxY: maxY + pad,
                gridData: const FlGridData(show: false),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: noTitles,
                  rightTitles: noTitles,
                  bottomTitles: noTitles,
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 40,
                      getTitlesWidget: (v, meta) =>
                          side(v, meta, v.toStringAsFixed(0)),
                    ),
                  ),
                ),
                extraLinesData: ExtraLinesData(
                  horizontalLines: [
                    HorizontalLine(
                      y: 0,
                      color: c.textSecondary,
                      strokeWidth: 1,
                      dashArray: [4, 4],
                    ),
                  ],
                ),
                lineTouchData: const LineTouchData(enabled: false),
                lineBarsData: [
                  LineChartBarData(
                    spots: spots,
                    isCurved: false,
                    color: c.accent,
                    barWidth: 2,
                    belowBarData: BarAreaData(show: false),
                    dotData: FlDotData(
                      show: true,
                      checkToShowDot: (spot, bar) => spot == bar.spots.last,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          Text('% по плану по неделям', style: title),
          const SizedBox(height: 12),
          SizedBox(
            height: 160,
            child: BarChart(
              BarChartData(
                minY: 0,
                maxY: 100,
                gridData: const FlGridData(show: false),
                borderData: FlBorderData(show: false),
                barTouchData: BarTouchData(enabled: false),
                titlesData: FlTitlesData(
                  topTitles: noTitles,
                  rightTitles: noTitles,
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 40,
                      interval: 50,
                      getTitlesWidget: (v, meta) =>
                          side(v, meta, '${v.toStringAsFixed(0)}%'),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 24,
                      getTitlesWidget: (v, meta) {
                        final k = v.toInt();
                        if (k < 0 || k >= shown.length) {
                          return const SizedBox.shrink();
                        }
                        return side(v, meta, _weekLabel(shown[k]));
                      },
                    ),
                  ),
                ),
                barGroups: [
                  for (var k = 0; k < shown.length; k++)
                    BarChartGroupData(
                      x: k,
                      barRods: [
                        BarChartRodData(
                          toY: (weeks[shown[k]]!.planPct ?? 0) * 100,
                          width: 16,
                          borderRadius: BorderRadius.zero,
                          color: shown[k] == currentWeek
                              ? c.accent
                              : c.textSecondary,
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
