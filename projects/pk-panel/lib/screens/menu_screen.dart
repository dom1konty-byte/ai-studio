import 'package:material_ui/material_ui.dart';

import '../services/battery.dart';
import '../services/connection.dart';
import '../theme.dart';
import '../widgets/status_bar.dart';

enum MenuChoice { panel, buttons, settings }

/// Главное меню: 3 карточки (Студия появится в v1.1).
class MenuScreen extends StatelessWidget {
  const MenuScreen({super.key, required this.battery, required this.now, required this.pcName, required this.link, required this.currentPage});

  final BatterySource battery;
  final DateTime Function() now;
  final String pcName;
  final LinkStatus link;
  final int currentPage;

  @override
  Widget build(BuildContext context) {
    void pick(MenuChoice c) => Navigator.of(context).pop(c);
    return Scaffold(
      body: Column(
        children: [
          PanelStatusBar(battery: battery, now: now, pcName: pcName, link: link),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: _MenuCard(
                      icon: Icons.bar_chart,
                      color: C.game,
                      title: 'Панель',
                      subtitle: 'Загрузка, температуры, плитки и звук',
                      selected: currentPage == 0,
                      onTap: () => pick(MenuChoice.panel),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _MenuCard(
                      icon: Icons.grid_view,
                      color: C.program,
                      title: 'Кнопки',
                      subtitle: 'Только плитки, на весь экран',
                      selected: currentPage == 1,
                      onTap: () => pick(MenuChoice.buttons),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _MenuCard(
                      icon: Icons.settings_outlined,
                      color: C.muted,
                      title: 'Настройки',
                      subtitle: 'ПК, связь, вид',
                      selected: false,
                      onTap: () => pick(MenuChoice.settings),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MenuCard extends StatelessWidget {
  const _MenuCard({required this.icon, required this.color, required this.title, required this.subtitle, required this.selected, required this.onTap});

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: title,
      child: Material(
        color: selected ? C.tilePressed : C.tile,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            children: [
              Container(height: 5, color: color),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(icon, size: 40, color: color),
                      const Spacer(),
                      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 22, color: C.text)),
                      const SizedBox(height: 4),
                      Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: C.muted)),
                    ],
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
