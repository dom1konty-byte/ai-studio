import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../logic/checklist.dart';
import '../../state/app_deps.dart';
import '../settings/checklist_editor_screen.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/settings_action.dart';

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
      appBar: AppBar(
        title: const Text('Чек-лист'),
        actions: [SettingsAction(deps: deps)],
      ),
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
                _Progress(done: ctl.checkedCount, total: ctl.activeCount),
                Expanded(
                  child: ListView(
                    children: [
                      for (final e in groups.entries) ...[
                        GroupHeader(
                          e.key.isEmpty ? 'Без группы' : e.key,
                          trailing:
                              '${ctl.checkedIn(e.value)} / ${e.value.length}',
                        ),
                        for (final it in e.value)
                          ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 56),
                            child: CheckboxListTile(
                              value: ctl.isChecked(it),
                              onChanged: (v) => ctl.toggle(it, v ?? false),
                              controlAffinity: ListTileControlAffinity.leading,
                              title: Text(it.text),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Text(
            '$done / $total',
            style: DisciploText.number(size: 18, weight: FontWeight.w500),
          ),
        ),
        LinearProgressIndicator(
          minHeight: 4,
          value: total == 0 ? 0 : done / total,
        ),
      ],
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
            FilledButton(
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
    return Container(
      decoration: BoxDecoration(
        color: c.surface1,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (state.missing.isNotEmpty) ...[
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 112),
                  child: SingleChildScrollView(
                    child: StripeBlock(
                      color: c.forbidden,
                      child: Text(
                        'Не входить. Нарушены пункты: '
                        '${state.missing.map((e) => e.text).join(' • ')}',
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Semantics(
                button: true,
                label: can
                    ? 'Вход разрешён. Нажмите, чтобы открыть калькулятор'
                    : 'Вход запрещён. Отметьте все пункты',
                excludeSemantics: true,
                child: SizedBox(
                  width: double.infinity,
                  height: 64,
                  child: FilledButton.icon(
                    onPressed: can ? onEnter : null,
                    style: FilledButton.styleFrom(
                      backgroundColor: c.allowed,
                      foregroundColor: DisciploColors.background,
                      disabledBackgroundColor: c.surface2,
                      disabledForegroundColor: c.textSecondary,
                      textStyle: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    icon: Icon(can ? Icons.lock_open : Icons.lock),
                    label: Text(can ? 'Вход разрешён' : 'Вход запрещён'),
                  ),
                ),
              ),
              if (!can)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Caption('Отметьте все пункты'),
                ),
              const SizedBox(height: 4),
              Row(
                children: [
                  TextButton(onPressed: onReset, child: const Text('Сбросить')),
                  const Spacer(),
                  Flexible(
                    child: TextButton(
                      onPressed: onCalc,
                      child: const Text('Рассчитать лот →'),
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
