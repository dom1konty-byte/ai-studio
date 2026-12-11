import 'package:material_ui/material_ui.dart';

import 'state/app_deps.dart';
import 'ui/calculator/calculator_screen.dart';
import 'ui/checklist/checklist_screen.dart';
import 'ui/journal/journal_screen.dart';
import 'ui/stats/stats_screen.dart';
import 'ui/theme.dart';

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
      body: IndexedStack(
        index: _index,
        children: [
          ChecklistScreen(deps: d, onGoCalculator: () => _go(1)),
          CalculatorScreen(deps: d),
          JournalScreen(deps: d),
          StatsScreen(deps: d),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: _go,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.task_alt), label: 'Чек-лист'),
          NavigationDestination(
            icon: Icon(Icons.calculate_outlined),
            label: 'Калькулятор',
          ),
          NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            label: 'Дневник',
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart),
            label: 'Статистика',
          ),
        ],
      ),
    );
  }
}
