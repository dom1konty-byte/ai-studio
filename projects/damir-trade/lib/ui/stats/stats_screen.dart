import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../../logic/stats.dart';
import '../../logic/trade.dart';
import '../../state/app_deps.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/v3.dart';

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

class _StatsScreenState extends State<StatsScreen> {
  int _slice = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ListenableBuilder(
        listenable: widget.deps.journal,
        builder: (context, _) {
          final trades = widget.deps.journal.trades;
          final s = computeStats(trades);
          return V3Screen(
            title: 'Статистика',
            slivers: [
              sheetList([
                _Numbers(s: s),
                const SizedBox(height: 4),
                _Charts(trades: trades),
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var k = 0; k < _slices.length; k++)
                        FilterPill(
                          label: _slices[k],
                          on: k == _slice,
                          onTap: () => setState(() => _slice = k),
                        ),
                    ],
                  ),
                ),
                _Groups(slice: _slice, trades: trades),
              ]),
            ],
          );
        },
      ),
    );
  }
}

/// Стопка металлических карточек: золото «Винрейт» выглядывает из-под серебра.
class _Numbers extends StatelessWidget {
  const _Numbers({required this.s});
  final StatsSummary s;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    TextStyle num(double size) => DisciploText.number(
      size: size,
      weight: FontWeight.w600,
      color: DisciploColors.metalText,
      letterSpacing: -0.5,
    );
    String pct(double v) => '${v.round()}%';
    final plan = s.planPct;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Stack(
          children: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 130,
              child: MetalCard(
                metal: Metal.gold,
                padding: const EdgeInsets.fromLTRB(22, 18, 22, 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Expanded(child: MetalLabel('Винрейт')),
                    s.winrate == null
                        ? Text('—', style: num(18))
                        : AnimatedNumber(
                            key: const Key('winrate'),
                            value: s.winrate! * 100,
                            format: pct,
                            style: num(18),
                          ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 56),
              child: SizedBox(
                width: double.infinity,
                child: MetalCard(
                  metal: Metal.silver,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const MetalLabel('По плану'),
                      const SizedBox(height: 12),
                      plan == null
                          ? Text('—', style: num(44))
                          : AnimatedNumber(
                              key: const Key('plan_pct'),
                              value: plan * 100,
                              format: pct,
                              style: num(44),
                            ),
                      const SizedBox(height: 8),
                      AnimBar(value: plan ?? 0),
                      const SizedBox(height: 10),
                      Text(
                        s.total == 0
                            ? 'Сделок пока нет'
                            : '${s.total} ${_deals(s.total)} · средний RR '
                                  '${s.avgRr == null ? '—' : fmtRr(s.avgRr!)}',
                        style: const TextStyle(
                          fontSize: 13,
                          color: Color(0xFF3A3A3E),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 16),
          child: Text(
            'Винрейт: BE не считается',
            style: TextStyle(fontSize: 12, color: c.textSecondary),
          ),
        ),
      ],
    );
  }
}

String _deals(int n) {
  final m = n % 100;
  if (m >= 11 && m <= 14) return 'сделок';
  switch (n % 10) {
    case 1:
      return 'сделка';
    case 2:
    case 3:
    case 4:
      return 'сделки';
    default:
      return 'сделок';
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
      return const WhiteBlock(child: Text('—'));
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
    return WhiteBlock(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 8, 0, 4),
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
              padding: const EdgeInsets.symmetric(vertical: 8),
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
      ),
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
    final title = TextStyle(fontSize: 12, color: c.textSecondary);
    if (ts.length < 2) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WhiteBlock(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Накопленный RR по сделкам', style: title),
                const SizedBox(height: 8),
                const Caption('Нужно минимум 2 сделки'),
              ],
            ),
          ),
          WhiteBlock(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('% по плану по неделям', style: title),
                const SizedBox(height: 8),
                const Caption('Нужно минимум 2 сделки'),
              ],
            ),
          ),
        ],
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
      child: Text(text, style: axisStyle, maxLines: 1, softWrap: false),
    );

    const noTitles = AxisTitles(sideTitles: SideTitles(showTitles: false));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WhiteBlock(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Накопленный RR по сделкам', style: title),
              const SizedBox(height: 12),
              SizedBox(
                height: 130,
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
                          color: const Color(0xFFC8C8CC),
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
            ],
          ),
        ),
        WhiteBlock(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('% по плану по неделям', style: title),
              const SizedBox(height: 12),
              SizedBox(
                height: 120,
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
                              borderRadius: BorderRadius.circular(3),
                              color: shown[k] == currentWeek
                                  ? c.accent
                                  : const Color(0xFFC8C8CC),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
