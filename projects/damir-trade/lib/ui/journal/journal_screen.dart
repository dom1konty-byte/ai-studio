import 'package:material_ui/material_ui.dart';

import '../../logic/sessions.dart';
import '../../logic/trade.dart';
import '../../state/app_deps.dart';
import '../../state/journal_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/v3.dart';
import 'trade_form_screen.dart';

class JournalScreen extends StatelessWidget {
  const JournalScreen({super.key, required this.deps});
  final AppDeps deps;

  JournalController get ctl => deps.journal;

  void _openForm(BuildContext context, {Trade? trade}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TradeFormScreen(deps: deps, trade: trade),
      ),
    );
  }

  Future<void> _pickPeriod(BuildContext context) async {
    final p = await pickOption<Period>(
      context,
      title: 'Период',
      selected: ctl.period,
      options: [for (final v in Period.values) (v, v.label)],
    );
    if (p != null) ctl.setPeriod(p);
  }

  static const _periodTitle = {
    Period.week: 'Итог за неделю',
    Period.month: 'Итог за месяц',
    Period.all: 'Итог за всё время',
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ListenableBuilder(
        listenable: ctl,
        builder: (context, _) {
          final list = ctl.filtered;
          final sum = list.fold<double>(0, (a, t) => a + t.rr);
          final plan = list.where((t) => t.planFollowed).length;
          final pct = list.isEmpty ? 0.0 : plan / list.length;
          return V3Screen(
            title: 'Дневник',
            subtitle: _periodTitle[ctl.period],
            big: AnimatedNumber(
              key: const Key('big_rr'),
              value: sum,
              format: (v) => fmtRr(v),
              style: bigStyle(),
              suffix: ' RR',
              suffixStyle: bigUnitStyle(),
            ),
            pill: PillButton(
              label: '${ctl.period.label} ›',
              onTap: () => _pickPeriod(context),
            ),
            card: MetalCard(
              metal: Metal.silver,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const MetalLabel('Строго по плану'),
                  const SizedBox(height: 12),
                  list.isEmpty
                      ? Text(
                          '—',
                          style: DisciploText.number(
                            size: 44,
                            weight: FontWeight.w600,
                            color: DisciploColors.metalText,
                          ),
                        )
                      : AnimatedNumber(
                          value: pct * 100,
                          format: (v) => '${v.round()}%',
                          style: DisciploText.number(
                            size: 44,
                            weight: FontWeight.w600,
                            color: DisciploColors.metalText,
                            letterSpacing: -1,
                          ),
                        ),
                  const SizedBox(height: 8),
                  AnimBar(value: pct),
                  const SizedBox(height: 10),
                  Text(
                    list.isEmpty
                        ? 'Нет сделок за период'
                        : '$plan из ${list.length} сделок без нарушений',
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF3A3A3E),
                    ),
                  ),
                ],
              ),
            ),
            slivers: _slivers(context, list),
          );
        },
      ),
    );
  }

  List<Widget> _slivers(BuildContext context, List<Trade> list) {
    if (ctl.loading && ctl.trades.isEmpty) {
      return [
        sheetList(const [_Skeleton()]),
      ];
    }
    if (ctl.failed) {
      return [
        sheetList([
          _Message(
            title: 'Не удалось открыть дневник',
            action: 'Повторить',
            onAction: ctl.load,
          ),
        ]),
      ];
    }
    if (ctl.trades.isEmpty) {
      return [
        sheetList([
          _Message(
            title: 'Сделок пока нет',
            body: 'Закрыли сделку — запишите её и оцените исполнение',
            action: 'Добавить сделку',
            onAction: () => _openForm(context),
          ),
        ]),
      ];
    }
    return [
      sheetList([_Filters(ctl: ctl)]),
      if (list.isEmpty)
        sheetList([
          _Message(
            title: 'Ничего не найдено',
            action: 'Сбросить фильтры',
            onAction: ctl.resetFilters,
          ),
        ])
      else
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          sliver: SliverList.builder(
            itemCount: list.length,
            itemBuilder: (context, k) {
              final t = list[k];
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Dismissible(
                  key: ValueKey('trade_${t.id}'),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    decoration: BoxDecoration(
                      color: context.dc.forbidden,
                      borderRadius: BorderRadius.circular(
                        DisciploColors.radius,
                      ),
                    ),
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 24),
                    child: const Icon(
                      Icons.delete_outline,
                      color: Colors.white,
                    ),
                  ),
                  onDismissed: (_) => _onDelete(context, t),
                  child: _TradeRow(
                    trade: t,
                    onTap: () => _openForm(context, trade: t),
                  ),
                ),
              );
            },
          ),
        ),
    ];
  }

  Future<void> _onDelete(BuildContext context, Trade t) async {
    final messenger = ScaffoldMessenger.of(context);
    await ctl.delete(t);
    messenger.clearSnackBars();
    final closed = messenger
        .showSnackBar(
          SnackBar(
            content: Text('Сделка ${t.symbol} удалена'),
            action: SnackBarAction(
              label: 'Отменить',
              onPressed: () => ctl.restore(t),
            ),
          ),
        )
        .closed;
    final reason = await closed;
    if (reason != SnackBarClosedReason.action) await ctl.purge(t);
  }
}

class _Filters extends StatelessWidget {
  const _Filters({required this.ctl});
  final JournalController ctl;

  static const _all = '';

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          FilterPill(
            label: 'Нарушения',
            on: ctl.onlyViolations,
            onTap: () => ctl.setOnlyViolations(!ctl.onlyViolations),
          ),
          FilterPill(
            label: ctl.symbol ?? 'Инструмент',
            on: ctl.symbol != null,
            onTap: () async {
              final v = await pickOption<String>(
                context,
                title: 'Инструмент',
                selected: ctl.symbol ?? _all,
                options: [(_all, 'Все'), for (final s in ctl.symbols) (s, s)],
              );
              if (v != null) ctl.setSymbol(v == _all ? null : v);
            },
          ),
          FilterPill(
            label: ctl.result?.label ?? 'Результат',
            on: ctl.result != null,
            onTap: () async {
              final v = await pickOption<String>(
                context,
                title: 'Результат',
                selected: ctl.result?.name ?? _all,
                options: [
                  (_all, 'Все'),
                  for (final r in TradeResult.values) (r.name, r.label),
                ],
              );
              if (v != null) {
                ctl.setResult(v == _all ? null : TradeResult.parse(v));
              }
            },
          ),
          if (ctl.hasFilters)
            IconButton(
              tooltip: 'Сбросить фильтры',
              iconSize: 18,
              color: c.textSecondary,
              icon: const Icon(Icons.close),
              onPressed: ctl.resetFilters,
            ),
        ],
      ),
    );
  }
}

class _TradeRow extends StatelessWidget {
  const _TradeRow({required this.trade, required this.onTap});
  final Trade trade;
  final VoidCallback onTap;

  String _two(int v) => v.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final t = trade;
    final l = toLocalUtc5(t.openedAt);
    final secondary = TextStyle(
      fontSize: 12.5,
      height: 16 / 12.5,
      color: c.textSecondary,
    );
    final rrColor = t.rr > 0
        ? c.allowed
        : (t.rr < 0 ? c.forbidden : DisciploColors.text);
    return WhiteBlock(
      onTap: onTap,
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: t.symbol,
                        style: DisciploText.number(
                          size: 16,
                          weight: FontWeight.w600,
                        ),
                      ),
                      TextSpan(text: ' ${t.direction.label}'),
                      TextSpan(text: ' · ${t.zone.label}'),
                    ],
                  ),
                ),
                const SizedBox(height: 3),
                Text.rich(
                  TextSpan(
                    style: secondary,
                    children: [
                      TextSpan(
                        text:
                            '${_two(l.day)}.${_two(l.month)} '
                            '${_two(l.hour)}:${_two(l.minute)} · '
                            '${t.session.label} · ${t.result.label}',
                      ),
                      if (!t.planFollowed)
                        TextSpan(
                          text: ' · нарушено: ${t.violations.length}',
                          style: TextStyle(color: c.forbidden),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            fmtRr(t.rr),
            style: DisciploText.number(
              size: 16,
              weight: FontWeight.w600,
              color: rrColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.title,
    this.body,
    required this.action,
    required this.onAction,
  });
  final String title;
  final String? body;
  final String action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          if (body != null) ...[
            const SizedBox(height: 8),
            Text(
              body!,
              textAlign: TextAlign.center,
              style: TextStyle(color: context.dc.textSecondary),
            ),
          ],
          const SizedBox(height: 16),
          OutlinedButton(onPressed: onAction, child: Text(action)),
        ],
      ),
    );
  }
}

class _Skeleton extends StatelessWidget {
  const _Skeleton();

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    Widget bar(double w) => Container(
      width: w,
      height: 12,
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: BorderRadius.circular(4),
      ),
    );
    return Column(
      children: [
        for (var k = 0; k < 4; k++)
          WhiteBlock(
            child: Row(
              children: [
                bar(40),
                const SizedBox(width: 16),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: bar(140),
                  ),
                ),
                bar(40),
              ],
            ),
          ),
      ],
    );
  }
}
