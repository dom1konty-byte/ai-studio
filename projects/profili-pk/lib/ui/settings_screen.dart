import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../core/update.dart';
import '../state/app_controller.dart';
import 'close_picker_dialog.dart';
import 'heavy_dialog.dart';
import 'hotkey_field.dart';
import 'pc_check_screen.dart';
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

  Future<void> _addApps() async {
    final res = await showClosePicker(context, c);
    if (res != null) await c.addCloseAll(res);
  }

  Widget _closeAll() {
    final apps = c.settings.closeAll;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Закрывать при запуске любого профиля',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
      const SizedBox(height: 4),
      const Text(
          'Эти программы закрываются мягко при запуске любого профиля (в профиле это можно отключить) '
          'и запускаются снова после «Вернуть как было». Несохранённое может потеряться.',
          style: TextStyle(color: Colors.white70)),
      const SizedBox(height: 8),
      if (apps.isEmpty) const Text('Список пуст', style: TextStyle(color: Colors.white54)),
      for (final a in apps)
        Row(key: ValueKey('close-all-${a.exe}'), children: [
          Expanded(
            child: Tooltip(
              message: a.exe,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.windows.basename(a.exe), maxLines: 1, overflow: TextOverflow.ellipsis),
                Text(a.exe,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: Colors.white54)),
              ]),
            ),
          ),
          Checkbox(value: a.force, onChanged: (v) => c.setCloseAllForce(a.exe, v ?? false)),
          const Text('Принудительно', style: TextStyle(fontSize: 12)),
          IconButton(
            tooltip: 'Убрать из списка',
            icon: const Icon(Icons.close),
            onPressed: () => c.removeCloseAll(a.exe),
          ),
        ]),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        key: const Key('close-all-add'),
        onPressed: _addApps,
        icon: const Icon(Icons.add),
        label: const Text('Добавить программы'),
      ),
    ]);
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
              SwitchListTile(
                key: const Key('minimize-tray'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Сворачивать окно в трей при запуске профиля'),
                value: c.settings.minimizeToTray,
                onChanged: c.setMinimizeToTray,
              ),
              SwitchListTile(
                key: const Key('smooth-transitions'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Плавные переходы'),
                subtitle: const Text('Смена фона и наведение на карточку без рывков. Выключи, если хочется без анимаций.'),
                value: c.settings.smoothTransitions,
                onChanged: c.setSmoothTransitions,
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
              _closeAll(),
              const SizedBox(height: 24),
              const Text('Для игр', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Wrap(spacing: 12, runSpacing: 8, children: [
                OutlinedButton.icon(
                  key: const Key('open-heavy'),
                  onPressed: c.busy ? null : () => showHeavyManual(context, c),
                  icon: const Text('📊'),
                  label: const Text('Что съедает компьютер'),
                ),
                OutlinedButton.icon(
                  key: const Key('open-pc-check'),
                  onPressed: () => Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: (_) => PcCheckScreen(controller: c))),
                  icon: const Icon(Icons.fact_check_outlined),
                  label: const Text('Проверить ПК для игр'),
                ),
              ]),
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
