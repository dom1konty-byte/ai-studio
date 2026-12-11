import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import 'state/app_deps.dart';
import 'ui/calculator/calculator_screen.dart';
import 'ui/checklist/checklist_actions.dart';
import 'ui/checklist/checklist_screen.dart';
import 'ui/journal/journal_screen.dart';
import 'ui/journal/trade_form_screen.dart';
import 'ui/stats/stats_screen.dart';
import 'ui/theme.dart';
import 'ui/widgets/settings_action.dart';
import 'ui/widgets/update_sheet.dart';
import 'ui/widgets/v3.dart';

class DisciploApp extends StatelessWidget {
  const DisciploApp({super.key, required this.deps});
  final AppDeps deps;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Disciplo',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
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

class _HomeShellState extends State<HomeShell>
    with SingleTickerProviderStateMixin {
  int _index = 0;
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: 1,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkUpdates());
  }

  /// Тихая проверка при запуске: ошибок сети на экране нет.
  Future<void> _checkUpdates() async {
    final u = widget.deps.updates;
    if (u == null) return;
    final found = await u.check(silent: true);
    if (!found || !mounted) return;
    if (u.promptedBuild == u.info!.build) return;
    u.promptedBuild = u.info!.build;
    await showUpdateSheet(context, u);
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  void _go(int i) {
    if (i == _index) return;
    setState(() => _index = i);
    if (MediaQuery.disableAnimationsOf(context)) {
      _fade.value = 1;
    } else {
      _fade.forward(from: 0);
    }
  }

  void _fabPressed() {
    if (_index == 0) {
      gateAction(context, widget.deps, () => _go(1));
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => TradeFormScreen(deps: widget.deps),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.deps;
    final mq = MediaQuery.of(context);
    final top = (mq.padding.top < 12 ? 12.0 : mq.padding.top) + 18;
    final keyboard = mq.viewInsets.bottom > 0;
    return Scaffold(
      backgroundColor: DisciploColors.header,
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          Positioned.fill(
            child: FadeTransition(
              opacity: _fade,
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
          ),
          // шестерёнка поверх правого верхнего угла шапки
          Positioned(
            top: top,
            left: 0,
            right: 0,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 22),
                    child: SettingsAction(deps: d),
                  ),
                ),
              ),
            ),
          ),
          if (!keyboard)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: SafeArea(
                top: false,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 22),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Padding(
                              padding: const EdgeInsets.only(right: 10),
                              child: NavPill(selected: _index, onSelected: _go),
                            ),
                          ),
                          MainFab(deps: d, tab: _index, onPressed: _fabPressed),
                        ],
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

const tabLabels = ['План', 'Лот', 'Дневник', 'Стат.'];
const tabNames = ['Чек-лист', 'Лот', 'Дневник', 'Статистика'];
const _tabIcons = [
  Icons.task_alt,
  Icons.calculate_outlined,
  Icons.menu_book_outlined,
  Icons.bar_chart,
];

/// Плавающая белая «таблетка» навигации; активная вкладка — с подписью.
class NavPill extends StatelessWidget {
  const NavPill({super.key, required this.selected, required this.onSelected});
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1,
      child: Container(
        height: 62,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(31),
          boxShadow: const [
            BoxShadow(
              color: Color(0x2E000000),
              blurRadius: 24,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var k = 0; k < tabLabels.length; k++)
                Semantics(
                  button: true,
                  selected: k == selected,
                  label: tabNames[k],
                  excludeSemantics: true,
                  child: InkWell(
                    key: Key('tab_$k'),
                    borderRadius: BorderRadius.circular(24),
                    onTap: () => onSelected(k),
                    child: AnimatedContainer(
                      duration: motion(context),
                      curve: Curves.easeOutCubic,
                      height: 46,
                      padding: EdgeInsets.symmetric(
                        horizontal: k == selected ? 14 : 10,
                      ),
                      decoration: BoxDecoration(
                        color: k == selected ? c.segment : Colors.transparent,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _tabIcons[k],
                            size: 24,
                            color: DisciploColors.text,
                          ),
                          _Reveal(
                            show: k == selected,
                            duration: motion(context),
                            child: Padding(
                              padding: const EdgeInsets.only(left: 6),
                              child: Text(
                                tabLabels[k],
                                maxLines: 1,
                                softWrap: false,
                                style: GoogleFonts.inter(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: DisciploColors.text,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Фиолетовая круглая кнопка: замок / открытый замок на «Чек-листе»
/// («Вход разрешён»), «+» (новая сделка) на остальных вкладках.
class MainFab extends StatelessWidget {
  const MainFab({
    super.key,
    required this.deps,
    required this.tab,
    required this.onPressed,
  });
  final AppDeps deps;
  final int tab;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: deps.checklist,
      builder: (context, _) {
        final gate = tab == 0;
        final can = gate && deps.checklist.state.canEnter;
        final icon = !gate
            ? Icons.add
            : (can ? Icons.lock_open : Icons.lock_outline);
        final label = !gate
            ? 'Новая сделка'
            : (can
                  ? 'Вход разрешён. Нажмите, чтобы открыть калькулятор'
                  : 'Вход запрещён. Отметьте все пункты');
        return Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          child: GestureDetector(
            key: const Key('main_fab'),
            onTap: onPressed,
            child: AnimatedContainer(
              duration: motion(context, 300),
              curve: Curves.easeOutCubic,
              width: 62,
              height: 62,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: can
                    ? DisciploColors.openGradient
                    : DisciploColors.violetGradient,
                boxShadow: [
                  BoxShadow(
                    color: (can
                        ? const Color(0x8C1F9D55)
                        : const Color(0x8C5A3CE6)),
                    blurRadius: 26,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: AnimatedSwitcher(
                duration: motion(context, 300),
                switchInCurve: Curves.easeOutBack,
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: ScaleTransition(scale: anim, child: child),
                ),
                child: Icon(
                  icon,
                  key: ValueKey(icon),
                  color: Colors.white,
                  size: 30,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Плавно раскрывает подпись активной вкладки; без анимации — сразу.
class _Reveal extends StatelessWidget {
  const _Reveal({
    required this.show,
    required this.duration,
    required this.child,
  });
  final bool show;
  final Duration duration;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (duration == Duration.zero) {
      return show ? child : const SizedBox.shrink();
    }
    return AnimatedSize(
      duration: duration,
      curve: Curves.easeOutCubic,
      alignment: Alignment.centerLeft,
      child: show ? child : const SizedBox.shrink(),
    );
  }
}
