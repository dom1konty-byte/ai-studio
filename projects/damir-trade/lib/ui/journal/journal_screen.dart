import 'package:material_ui/material_ui.dart';

import '../../logic/sessions.dart';
import '../../logic/trade.dart';
import '../../state/app_deps.dart';
import '../../state/journal_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/settings_action.dart';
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Дневник'),
        actions: [SettingsAction(deps: deps)],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(context),
        icon: const Icon(Icons.add),
        label: const Text('Сделка'),
      ),
      body: Narrow(
        child: ListenableBuilder(
          listenable: ctl,
          builder: (context, _) {
            if (ctl.loading && ctl.trades.isEmpty) return const _Skeleton();
            if (ctl.failed) {
              return _Message(
                title: 'Не удалось открыть дневник',
                action: 'Повторить',
                onAction: ctl.load,
              );
            }
            if (ctl.trades.isEmpty) {
              return _Message(
                title: 'Сделок пока нет',
                body: 'Закрыли сделку — запишите её и оцените исполнение',
                action: 'Добавить сделку',
                onAction: () => _openForm(context),
              );
            }
            final list = ctl.filtered;
            return Column(
              children: [
                _Filters(ctl: ctl),
                Expanded(
                  child: list.isEmpty
                      ? _Message(
                          title: 'Ничего не найдено',
                          action: 'Сбросить фильтры',
                          onAction: ctl.resetFilters,
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.only(bottom: 88),
                          itemCount: list.length,
                          itemBuilder: (context, k) {
                            final t = list[k];
                            return Dismissible(
                              key: ValueKey('trade_${t.id}'),
                              direction: DismissDirection.endToStart,
                              background: Container(
                                color: context.dc.forbidden,
                                alignment: Alignment.centerRight,
                                padding: const EdgeInsets.only(right: 24),
                                child: const Icon(
                                  Icons.delete_outline,
                                  color: DisciploColors.background,
                                ),
                              ),
                              onDismissed: (_) => _onDelete(context, t),
                              child: _TradeRow(
                                trade: t,
                                onTap: () => _openForm(context, trade: t),
                              ),
                            );
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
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
    return SizedBox(
      height: 56,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        children: [
          FilterChip(
            label: Text(ctl.period == Period.all ? 'Период' : ctl.period.label),
            selected: ctl.period != Period.all,
            onSelected: (_) async {
              final v = await pickOption<Period>(
                context,
                title: 'Период',
                selected: ctl.period,
                options: [for (final p in Period.values) (p, p.label)],
              );
              if (v != null) ctl.setPeriod(v);
            },
          ),
          const SizedBox(width: 8),
          FilterChip(
            label: Text(ctl.symbol ?? 'Инструмент'),
            selected: ctl.symbol != null,
            onSelected: (_) async {
              final v = await pickOption<String>(
                context,
                title: 'Инструмент',
                selected: ctl.symbol ?? _all,
                options: [(_all, 'Все'), for (final s in ctl.symbols) (s, s)],
              );
              if (v != null) ctl.setSymbol(v == _all ? null : v);
            },
          ),
          const SizedBox(width: 8),
          FilterChip(
            label: Text(ctl.result?.label ?? 'Результат'),
            selected: ctl.result != null,
            onSelected: (_) async {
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
          const SizedBox(width: 8),
          FilterChip(
            label: const Text('Нарушения'),
            selected: ctl.onlyViolations,
            onSelected: ctl.setOnlyViolations,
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
    final sideColor = t.direction == Direction.buy ? c.buy : c.sell;
    final secondary = TextStyle(
      fontSize: 12,
      height: 16 / 12,
      color: c.textSecondary,
    );
    final rrColor = t.rr > 0
        ? c.allowed
        : (t.rr < 0 ? c.forbidden : c.textSecondary);
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 64),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.line)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 52,
              child: Text(
                '${_two(l.day)}.${_two(l.month)}\n${_two(l.hour)}:${_two(l.minute)}',
                style: DisciploText.number(size: 12, color: c.textSecondary),
              ),
            ),
            const SizedBox(width: 8),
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
                            weight: FontWeight.w500,
                          ),
                        ),
                        TextSpan(
                          text: '  ${t.direction.label}',
                          style: TextStyle(
                            color: sideColor,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        TextSpan(text: '  ${t.zone.label}', style: secondary),
                      ],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text.rich(
                    TextSpan(
                      style: secondary,
                      children: [
                        TextSpan(text: t.session.label),
                        const TextSpan(text: '  ·  '),
                        t.planFollowed
                            ? const TextSpan(text: 'по плану')
                            : TextSpan(
                                text: 'нарушено: ${t.violations.length}',
                                style: TextStyle(color: c.forbidden),
                              ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  t.result.label,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                Text(
                  fmtRr(t.rr),
                  style: DisciploText.number(size: 14, color: rrColor),
                ),
              ],
            ),
          ],
        ),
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
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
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
            FilledButton(onPressed: onAction, child: Text(action)),
          ],
        ),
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
        for (var k = 0; k < 6; k++)
          Container(
            height: 64,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c.line)),
            ),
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
