import 'package:material_ui/material_ui.dart';

import '../../state/app_deps.dart';
import '../theme.dart';
import '../widgets/v3.dart';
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
    Widget row(String title, String sub, Widget page) => WhiteBlock(
      onTap: () => _push(context, page),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 16)),
                const SizedBox(height: 2),
                Text(
                  sub,
                  style: TextStyle(
                    fontSize: 13,
                    color: context.dc.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right, size: 22, color: context.dc.textSecondary),
        ],
      ),
    );
    return V3Page(
      title: 'Настройки',
      leading: const BackButton(
        color: Color(0xFFDDDDDD),
        style: ButtonStyle(
          backgroundColor: WidgetStatePropertyAll(Color(0xFF1A1A1C)),
          fixedSize: WidgetStatePropertyAll(Size(46, 46)),
          side: WidgetStatePropertyAll(BorderSide(color: Color(0xFF2A2A2C))),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 22, 18, 32),
        children: [
          row(
            'Инструменты',
            'Размер контракта, пункта, лота',
            InstrumentsScreen(deps: deps),
          ),
          row(
            'Редактор чек-листа',
            'Пункты, порядок, группы',
            ChecklistEditorScreen(deps: deps),
          ),
          row(
            'Границы сессий',
            'Азия, Лондон, Нью-Йорк',
            SessionsScreen(deps: deps),
          ),
          row('Экспорт CSV', 'Копия данных дневника', ExportScreen(deps: deps)),
        ],
      ),
    );
  }
}
