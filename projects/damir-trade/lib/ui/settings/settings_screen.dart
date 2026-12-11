import 'package:material_ui/material_ui.dart';

import '../../services/updater.dart';
import '../../state/app_deps.dart';
import '../theme.dart';
import '../widgets/update_sheet.dart';
import '../widgets/v3.dart';
import 'checklist_editor_screen.dart';
import 'export_screen.dart';
import 'instruments_screen.dart';
import 'sessions_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.deps});
  final AppDeps deps;

  Future<void> _check(BuildContext context, UpdateController u) async {
    final messenger = ScaffoldMessenger.of(context);
    final found = await u.check();
    if (!context.mounted) return;
    if (found) {
      await showUpdateSheet(context, u);
    } else {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            u.phase == UpdatePhase.error
                ? (u.error ?? 'Не удалось проверить обновления')
                : 'У вас последняя версия',
          ),
        ),
      );
    }
  }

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
          if (deps.updates case final u?) ...[
            WhiteBlock(
              child: Row(
                children: [
                  const Expanded(
                    child: Text('Версия', style: TextStyle(fontSize: 16)),
                  ),
                  Text(
                    u.currentVersion ?? '—',
                    key: const Key('app-version'),
                    style: TextStyle(
                      fontSize: 15,
                      color: context.dc.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            ListenableBuilder(
              listenable: u,
              builder: (context, _) => WhiteBlock(
                onTap: u.phase == UpdatePhase.checking
                    ? null
                    : () => _check(context, u),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Проверить обновления',
                        style: TextStyle(fontSize: 16),
                      ),
                    ),
                    if (u.phase == UpdatePhase.checking)
                      const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else
                      Icon(
                        Icons.refresh,
                        size: 22,
                        color: context.dc.textSecondary,
                      ),
                  ],
                ),
              ),
            ),
            if (u.isIos)
              WhiteBlock(
                onTap: () => u.addAltStoreSource(),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Добавить источник в AltStore',
                        style: TextStyle(fontSize: 16),
                      ),
                    ),
                    Icon(
                      Icons.open_in_new,
                      size: 22,
                      color: context.dc.textSecondary,
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
