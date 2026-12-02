import 'package:material_ui/material_ui.dart';

import '../core/update.dart';
import '../state/app_controller.dart';
import 'hotkey_field.dart';
import 'update_ui.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String? _hkError;

  AppController get c => widget.controller;

  Future<void> _setHotkey(String v) async {
    final err = await c.setRevertHotkey(v);
    if (mounted) setState(() => _hkError = err);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Настройки')),
      body: ListenableBuilder(
        listenable: c,
        builder: (context, _) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(padding: const EdgeInsets.all(32), children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Запускать с Windows'),
                subtitle: const Text('Программа стартует свёрнутой в трей'),
                value: c.autostartEnabled,
                onChanged: c.setAutostart,
              ),
              const SizedBox(height: 24),
              HotkeyField(
                label: 'Горячая клавиша «Вернуть как было»',
                value: c.settings.revertHotkey,
                error: _hkError ?? c.hotkeyErrors['revert'],
                onChanged: _setHotkey,
              ),
              const SizedBox(height: 24),
              const Text('При выходе из игры', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Вернуть сразу')),
                  ButtonSegment(value: true, label: Text('Спросить')),
                ],
                selected: {c.settings.askOnGameExit},
                onSelectionChanged: (s) => c.setAskOnGameExit(s.first),
              ),
              const SizedBox(height: 24),
              const Text('Не беспокоить', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              const Text(
                  'Windows не даёт программам включать «Не беспокоить». Настрой правило один раз, дальше Windows сама.',
                  style: TextStyle(color: Colors.white70)),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => c.openSettingsPage('ms-settings:notifications'),
                child: const Text('Открыть настройки Windows: Не беспокоить'),
              ),
              const SizedBox(height: 24),
              const Text('О программе', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              const Text('Версия $appVersion', key: Key('app-version')),
              const SizedBox(height: 8),
              Wrap(spacing: 12, runSpacing: 8, children: [
                OutlinedButton.icon(
                  key: const Key('check-updates'),
                  onPressed: c.updateChecking ? null : () => checkUpdatesManually(context, c),
                  icon: const Icon(Icons.system_update_alt),
                  label: const Text('Проверить обновления'),
                ),
                OutlinedButton.icon(
                  key: const Key('open-logs'),
                  onPressed: c.openLogsFolder,
                  icon: const Icon(Icons.folder_open),
                  label: const Text('Открыть папку с логами'),
                ),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}
