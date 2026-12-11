import 'package:material_ui/material_ui.dart';

import '../../logic/sessions.dart';
import '../../logic/trade.dart';
import '../../state/app_deps.dart';
import '../../state/journal_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';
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
      backgroundColor: Colors.transparent,
      body: Narrow(
        child: Column(
          children: [
            Expanded(
              child: ListenableBuilder(
                listenable: ctl,
                builder: (context, _) {
                  if (ctl.loading && ctl.trades.isEmpty) {
                    return const _Skeleton();
                  }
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
                                padding: const EdgeInsets.fromLTRB(
                                  20,
                                  0,
                                  20,
                                  8,
                                ),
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
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => _openForm(context),
                  icon: const Icon(Icons.add, size: 20),
                  label: const Text('Сделка'),
                ),
              ),
            ),
          ],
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

  Widget _flag(String label, bool on, VoidCallback onTap) => TextToggle<bool>(
    options: [(true, label)],
    selected: on,
    minHeight: 38,
    onChanged: (_) => onTap(),
  );

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(15, 0, 15, 4),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextToggle<Period>(
              options: const [
                (Period.week, 'Неделя'),
                (Period.month, 'Месяц'),
                (Period.all, 'Всё'),
              ],
              selected: ctl.period,
              minHeight: 38,
              onChanged: ctl.setPeriod,
            ),
            _flag('Нарушения', ctl.onlyViolations, () {
              ctl.setOnlyViolations(!ctl.onlyViolations);
            }),
            _flag(ctl.symbol ?? 'Инструмент', ctl.symbol != null, () async {
              final v = await pickOption<String>(
                context,
                title: 'Инструмент',
                selected: ctl.symbol ?? _all,
                options: [(_all, 'Все'), for (final s in ctl.symbols) (s, s)],
              );
              if (v != null) ctl.setSymbol(v == _all ? null : v);
            }),
            _flag(
              ctl.result?.label ?? 'Результат',
              ctl.result != null,
              () async {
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
            if (ctl.period != Period.all ||
                ctl.symbol != null ||
                ctl.result != null ||
                ctl.onlyViolations)
              IconButton(
                tooltip: 'Сбросить фильтры',
                iconSize: 18,
                color: c.textSecondary,
                icon: const Icon(Icons.close),
                onPressed: ctl.resetFilters,
              ),
          ],
        ),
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
      fontSize: 12,
      height: 16 / 12,
      color: c.textSecondary,
    );
    final rrColor = t.rr > 0
        ? c.allowed
        : (t.rr < 0 ? c.forbidden : c.textSecondary);
    return Material(
      color: DisciploColors.background,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.line)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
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
                              size: 15,
                              weight: FontWeight.w500,
                            ),
                          ),
                          TextSpan(text: ' ${t.direction.label}'),
                          TextSpan(
                            text: ' · ${t.zone.label}',
                            style: TextStyle(color: c.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${_two(l.day)}.${_two(l.month)} '
                      '${_two(l.hour)}:${_two(l.minute)} · ${t.session.label}',
                      style: secondary,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    fmtRr(t.rr),
                    style: DisciploText.number(size: 15, color: rrColor),
                  ),
                  Text.rich(
                    TextSpan(
                      style: secondary,
                      children: [
                        TextSpan(text: t.result.label),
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
            ],
          ),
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
            OutlinedButton(onPressed: onAction, child: Text(action)),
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
            padding: const EdgeInsets.symmetric(horizontal: 20),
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
