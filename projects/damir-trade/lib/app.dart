import 'package:material_ui/material_ui.dart';

import 'state/app_deps.dart';
import 'ui/calculator/calculator_screen.dart';
import 'ui/checklist/checklist_screen.dart';
import 'ui/journal/journal_screen.dart';
import 'ui/stats/stats_screen.dart';
import 'ui/theme.dart';
import 'ui/widgets/common.dart';
import 'ui/widgets/settings_action.dart';

class DisciploApp extends StatelessWidget {
  const DisciploApp({super.key, required this.deps});
  final AppDeps deps;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Disciplo',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      themeMode: ThemeMode.dark,
      darkTheme: buildTheme(),
      builder: (context, child) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        child: child,
      ),
      home: HomeShell(deps: deps),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.deps});
  final AppDeps deps;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  void _go(int i) => setState(() => _index = i);

  @override
  Widget build(BuildContext context) {
    final d = widget.deps;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Disciplo'),
        actions: [SettingsAction(deps: d)],
      ),
      body: Narrow(
        child: Column(
          children: [
            TopTabs(labels: tabLabels, selected: _index, onSelected: _go),
            Expanded(
              child: IndexedStack(
                index: _index,
                children: [
                  ChecklistScreen(deps: d, onGoCalculator: () => _go(1)),
                  CalculatorScreen(deps: d),
                  JournalScreen(deps: d),
                  StatsScreen(deps: d),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

const tabLabels = ['Чек-лист', 'Лот', 'Дневник', 'Стат.'];

/// Сегмент-переключатель вкладок на всю ширину (вариант B).
class TopTabs extends StatelessWidget {
  const TopTabs({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
  });
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.segment,
        borderRadius: BorderRadius.circular(DisciploColors.radius),
      ),
      child: Row(
        children: [
          for (var k = 0; k < labels.length; k++)
            Expanded(
              child: Semantics(
                button: true,
                selected: k == selected,
                label: labels[k],
                excludeSemantics: true,
                child: InkWell(
                  key: Key('tab_$k'),
                  borderRadius: BorderRadius.circular(9),
                  onTap: () => onSelected(k),
                  child: Container(
                    height: 40,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(
                      color: k == selected ? c.surface2 : Colors.transparent,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        labels[k],
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 13,
                          color: k == selected
                              ? DisciploColors.text
                              : c.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
