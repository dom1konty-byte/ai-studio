import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../logic/checklist.dart';
import '../../state/app_deps.dart';
import '../settings/checklist_editor_screen.dart';
import '../theme.dart';
import '../widgets/common.dart';

class ChecklistScreen extends StatelessWidget {
  const ChecklistScreen({
    super.key,
    required this.deps,
    required this.onGoCalculator,
  });
  final AppDeps deps;
  final VoidCallback onGoCalculator;

  Future<void> _reset(BuildContext context) async {
    final ctl = deps.checklist;
    if (ctl.checkedCount >= 3) {
      final ok = await confirm(
        context,
        title: 'Сбросить отметки?',
        body: 'Начать новую сделку: все галочки будут сняты.',
        ok: 'Сбросить',
      );
      if (!ok) return;
    }
    ctl.resetChecks();
  }

  Future<void> _enter(BuildContext context) async {
    HapticFeedback.mediumImpact();
    final order = deps.calculator.orderCopy;
    final messenger = ScaffoldMessenger.of(context);
    if (order != null) {
      await Clipboard.setData(ClipboardData(text: order.text));
      HapticFeedback.selectionClick();
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            order?.summary ?? 'Заполни вход и стоп — затем копируй',
          ),
        ),
      );
    deps.checklist.resetChecks();
    onGoCalculator();
  }

  @override
  Widget build(BuildContext context) {
    final ctl = deps.checklist;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Narrow(
        child: ListenableBuilder(
          listenable: ctl,
          builder: (context, _) {
            final st = ctl.state;
            if (st.isEmpty) {
              return _Empty(deps: deps);
            }
            final groups = groupChecklist(ctl.items);
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: _Progress(
                    done: ctl.checkedCount,
                    total: ctl.activeCount,
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    children: [
                      for (final e in groups.entries) ...[
                        GroupHeader(
                          e.key.isEmpty ? 'Без группы' : e.key,
                          trailing:
                              '${ctl.checkedIn(e.value)}/${e.value.length}',
                        ),
                        for (final it in e.value)
                          Container(
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(color: context.dc.line),
                              ),
                            ),
                            child: CheckboxListTile(
                              value: ctl.isChecked(it),
                              onChanged: (v) => ctl.toggle(it, v ?? false),
                              controlAffinity: ListTileControlAffinity.leading,
                              title: Text(it.text),
                              dense: true,
                              minVerticalPadding: 0,
                              contentPadding: EdgeInsets.zero,
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                      ],
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
                _BottomPanel(
                  state: st,
                  onEnter: () => _enter(context),
                  onReset: () => _reset(context),
                  onCalc: onGoCalculator,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.done, required this.total});
  final int done;
  final int total;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(1),
              child: LinearProgressIndicator(
                minHeight: 2,
                value: total == 0 ? 0 : done / total,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            '$done / $total',
            style: DisciploText.number(size: 12, color: c.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.deps});
  final AppDeps deps;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Чек-лист пуст. Добавьте пункты в Настройках',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ChecklistEditorScreen(deps: deps),
                ),
              ),
              child: const Text('Открыть чек-лист'),
            ),
            const SizedBox(height: 16),
            const FilledButton(onPressed: null, child: Text('Вход запрещён')),
          ],
        ),
      ),
    );
  }
}

class _BottomPanel extends StatelessWidget {
  const _BottomPanel({
    required this.state,
    required this.onEnter,
    required this.onReset,
    required this.onCalc,
  });
  final ChecklistState state;
  final VoidCallback onEnter;
  final VoidCallback onReset;
  final VoidCallback onCalc;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final can = state.canEnter;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (state.missing.isNotEmpty) ...[
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 96),
                child: SingleChildScrollView(
                  child: SizedBox(
                    width: double.infinity,
                    child: Text(
                      'Не входить. Нарушены пункты: '
                      '${state.missing.map((e) => e.text).join(' • ')}',
                      style: TextStyle(
                        color: c.forbidden,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
            Semantics(
              button: true,
              label: can
                  ? 'Вход разрешён. Нажмите, чтобы открыть калькулятор'
                  : 'Вход запрещён. Отметьте все пункты',
              excludeSemantics: true,
              child: SizedBox(
                width: double.infinity,
                height: 56,
                child: FilledButton.icon(
                  onPressed: can ? onEnter : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: c.accent,
                    foregroundColor: DisciploColors.background,
                    disabledBackgroundColor: Colors.transparent,
                    disabledForegroundColor: c.textSecondary,
                    side: can ? null : BorderSide(color: c.surface2),
                    textStyle: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600, fontSize: 16),
                  ),
                  icon: Icon(can ? Icons.lock_open : Icons.lock, size: 20),
                  label: Text(can ? 'Вход разрешён' : 'Вход запрещён'),
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton(
                  onPressed: onReset,
                  style: TextButton.styleFrom(foregroundColor: c.textSecondary),
                  child: const Text('Сбросить'),
                ),
                Flexible(
                  child: TextButton(
                    onPressed: onCalc,
                    style: TextButton.styleFrom(
                      foregroundColor: c.textSecondary,
                    ),
                    child: const Text('Рассчитать лот →'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
