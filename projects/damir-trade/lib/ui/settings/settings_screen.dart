import 'package:material_ui/material_ui.dart';

import '../../state/app_deps.dart';
import '../widgets/common.dart';
import 'checklist_editor_screen.dart';
import 'export_screen.dart';
import 'instruments_screen.dart';
import 'sessions_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.deps});
  final AppDeps deps;

  void _push(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Настройки')),
      body: Narrow(
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          children: ListTile.divideTiles(
            context: context,
            tiles: [
              ListTile(
                minTileHeight: 56,
                title: const Text('Инструменты'),
                subtitle: const Text('Размер контракта, пункта, лота'),
                trailing: const Icon(Icons.chevron_right, size: 20),
                onTap: () => _push(context, InstrumentsScreen(deps: deps)),
              ),
              ListTile(
                minTileHeight: 56,
                title: const Text('Редактор чек-листа'),
                subtitle: const Text('Пункты, порядок, группы'),
                trailing: const Icon(Icons.chevron_right, size: 20),
                onTap: () => _push(context, ChecklistEditorScreen(deps: deps)),
              ),
              ListTile(
                minTileHeight: 56,
                title: const Text('Границы сессий'),
                subtitle: const Text('Азия, Лондон, Нью-Йорк'),
                trailing: const Icon(Icons.chevron_right, size: 20),
                onTap: () => _push(context, SessionsScreen(deps: deps)),
              ),
              ListTile(
                minTileHeight: 56,
                title: const Text('Экспорт CSV'),
                subtitle: const Text('Копия данных дневника'),
                trailing: const Icon(Icons.chevron_right, size: 20),
                onTap: () => _push(context, ExportScreen(deps: deps)),
              ),
            ],
          ).toList(),
        ),
      ),
    );
  }
}
