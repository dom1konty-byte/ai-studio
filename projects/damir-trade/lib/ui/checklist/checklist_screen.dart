import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import '../../logic/checklist.dart';
import '../../state/app_deps.dart';
import '../settings/checklist_editor_screen.dart';
import '../theme.dart';
import '../widgets/v3.dart';
import 'checklist_actions.dart';

const _noOnMetal = Color(0xFFC62F27);
const _okOnMetal = Color(0xFF137A40);

class ChecklistScreen extends StatelessWidget {
  const ChecklistScreen({
    super.key,
    required this.deps,
    required this.onGoCalculator,
  });
  final AppDeps deps;
  final VoidCallback onGoCalculator;

  @override
  Widget build(BuildContext context) {
    final ctl = deps.checklist;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ListenableBuilder(
        listenable: ctl,
        builder: (context, _) {
          final st = ctl.state;
          final total = ctl.activeCount;
          final done = ctl.checkedCount;
          final groups = groupChecklist(ctl.items);
          final can = st.canEnter;
          final missing = st.missing.map((e) => e.text).join(' · ');
          return V3Screen(
            title: 'Чек-лист',
            subtitle: 'Готовность к входу',
            big: AnimatedNumber(
              key: const Key('big_progress'),
              value: done.toDouble(),
              format: (v) => v.round().toString(),
              style: bigStyle(),
              suffix: ' / $total',
              suffixStyle: bigUnitStyle(),
            ),
            pill: PillButton(
              label: 'Сбросить',
              onTap: () => resetChecklist(context, deps),
            ),
            card: MetalCard(
              metal: Metal.silver,
              padding: const EdgeInsets.fromLTRB(22, 16, 22, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MetalLabel(
                    'План TRADE_SHARK · ',
                    children: [
                      TextSpan(
                        text: can ? 'вход разрешён' : 'вход запрещён',
                        style: TextStyle(color: can ? _okOnMetal : _noOnMetal),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  AnimBar(value: total == 0 ? 0 : done / total),
                  const SizedBox(height: 10),
                  Text(
                    st.isEmpty
                        ? 'Чек-лист пуст'
                        : can
                        ? 'Все пункты отмечены'
                        : 'Не хватает: $missing',
                    key: const Key('missing_text'),
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      height: 1.35,
                      color: const Color(0xFF3A3A3E),
                    ),
                  ),
                ],
              ),
            ),
            slivers: [
              if (st.isEmpty)
                sheetList([_Empty(deps: deps)])
              else
                sheetList([
                  for (final e in groups.entries)
                    SheetGroup(
                      title: e.key.isEmpty ? 'Без группы' : e.key,
                      trailing: '${ctl.checkedIn(e.value)}/${e.value.length}',
                      children: [
                        for (var k = 0; k < e.value.length; k++)
                          _Item(
                            item: e.value[k],
                            last: k == e.value.length - 1,
                            checked: ctl.isChecked(e.value[k]),
                            onChanged: (v) => ctl.toggle(e.value[k], v),
                          ),
                      ],
                    ),
                  TextButton(
                    onPressed: onGoCalculator,
                    style: TextButton.styleFrom(
                      foregroundColor: context.dc.textSecondary,
                    ),
                    child: const Text('Рассчитать лот →'),
                  ),
                ]),
            ],
          );
        },
      ),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item({
    required this.item,
    required this.last,
    required this.checked,
    required this.onChanged,
  });
  final ChecklistItem item;
  final bool last;
  final bool checked;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: last
            ? null
            : const Border(bottom: BorderSide(color: Color(0xFFF0F0EE))),
      ),
      child: ListTileTheme.merge(
        minLeadingWidth: 0,
        horizontalTitleGap: 10,
        child: CheckboxListTile(
          value: checked,
          onChanged: (v) => onChanged(v ?? false),
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(item.text, style: const TextStyle(fontSize: 15)),
          dense: true,
          minVerticalPadding: 0,
          contentPadding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.deps});
  final AppDeps deps;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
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
        ],
      ),
    );
  }
}
