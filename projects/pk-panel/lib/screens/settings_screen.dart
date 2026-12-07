import 'package:material_ui/material_ui.dart';

import '../models/pc.dart';
import '../services/settings.dart';
import '../services/updater.dart';
import '../widgets/update_dialog.dart';
import '../theme.dart';

const appVersion = '1.0.0';

/// Настройки: компьютер, PIN, панель, выход.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.pc,
    required this.settings,
    this.updates,
    required this.onChangePc,
    required this.onLogout,
  });

  final PairedPc pc;
  final AppSettings settings;
  final UpdateController? updates;
  final VoidCallback onChangePc;
  final VoidCallback onLogout;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Future<void> _logout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: C.tile,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Выйти?',
                  style: TextStyle(fontSize: 20, color: C.text),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Телефон забудет этот ПК. Чтобы вернуться, понадобится новый PIN.',
                  style: TextStyle(fontSize: 13, color: C.muted),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 48,
                        child: FilledButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('Отмена'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SizedBox(
                        height: 48,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: C.error,
                            foregroundColor: Colors.black,
                          ),
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('Выйти'),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (ok == true) widget.onLogout();
  }

  bool _checking = false;

  Future<void> _checkUpdates() async {
    final u = widget.updates;
    if (u == null || _checking) return;
    setState(() => _checking = true);
    final found = await u.check();
    if (!mounted) return;
    setState(() => _checking = false);
    if (found) {
      u.promptedBuild = u.info?.build;
      await showDialog<void>(
        context: context,
        builder: (_) => UpdateDialog(controller: u),
      );
    } else {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              u.phase == UpdatePhase.error
                  ? (u.error ?? 'Не удалось проверить')
                  : 'Установлена последняя версия',
            ),
          ),
        );
    }
  }

  Future<void> _editCity() async {
    final city = await showDialog<String>(
      context: context,
      builder: (_) => _CityDialog(initial: widget.settings.city),
    );
    if (city != null) await widget.settings.setCity(city);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.settings;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            SizedBox(
              height: 56,
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Назад',
                    constraints: const BoxConstraints(
                      minWidth: 56,
                      minHeight: 56,
                    ),
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const Text(
                    'Настройки',
                    style: TextStyle(fontSize: 20, color: C.text),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: ListenableBuilder(
                    listenable: s,
                    builder: (context, _) => ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      children: [
                        const _Section('Компьютер'),
                        _Row(
                          title: widget.pc.name,
                          subtitle: '${widget.pc.ip}:${widget.pc.port}',
                          trailing: OutlinedButton(
                            onPressed: widget.onChangePc,
                            child: const Text('Сменить ПК'),
                          ),
                        ),
                        const _Section('Погода'),
                        _Row(
                          title: 'Город для погоды',
                          subtitle: 'Погода из интернета телефона',
                          trailing: OutlinedButton(
                            onPressed: _editCity,
                            child: Text(s.city),
                          ),
                        ),
                        const _Section('PIN'),
                        const _Row(
                          title: 'PIN показывает значок агента у часов на ПК',
                          subtitle: 'Он нужен только при подключении. Чтобы привязать телефон заново — «Сменить ПК».',
                        ),
                        const _Section('Панель'),
                        _Row(
                          title: 'Обновление показателей',
                          trailing: SegmentedButton<int>(
                            showSelectedIcon: false,
                            segments: const [
                              ButtonSegment(value: 1, label: Text('1 с')),
                              ButtonSegment(value: 2, label: Text('2 с')),
                            ],
                            selected: {s.refreshSeconds},
                            onSelectionChanged: (v) =>
                                s.setRefreshSeconds(v.first),
                          ),
                        ),
                        _Row(
                          title: 'Вместо сна экрана — часы',
                          subtitle: 'Пока панель открыта, экран не гаснет, а включаются часы',
                          trailing: Switch(
                            key: const Key('sw-clock-sleep'),
                            value: s.clockInsteadOfSleep,
                            onChanged: s.setClockInsteadOfSleep,
                          ),
                        ),
                        _Row(
                          title: 'Часы при бездействии',
                          subtitle:
                              'Чёрный экран с часами, если не трогать панель',
                          trailing: SegmentedButton<int>(
                            showSelectedIcon: false,
                            segments: [
                              if (!s.clockInsteadOfSleep)
                                const ButtonSegment(
                                  value: 0,
                                  label: Text('Выкл'),
                                ),
                              ButtonSegment(value: 1, label: Text('1')),
                              ButtonSegment(value: 2, label: Text('2')),
                              ButtonSegment(value: 5, label: Text('5')),
                              ButtonSegment(value: 10, label: Text('10 мин')),
                            ],
                            selected: {s.idleMinutes},
                            onSelectionChanged: (v) =>
                                s.setIdleMinutes(v.first),
                          ),
                        ),
                        _Row(
                          title: 'Кнопки −20 / +20',
                          subtitle: 'Перемотка в плеере на главной',
                          trailing: Switch(
                            key: const Key('sw-seek'),
                            value: s.showSeek,
                            onChanged: s.setShowSeek,
                          ),
                        ),
                        _Row(
                          title: 'Кнопки предыдущее / следующее',
                          subtitle: 'Переключение треков в плеере',
                          trailing: Switch(
                            key: const Key('sw-skip'),
                            value: s.showSkip,
                            onChanged: s.setShowSkip,
                          ),
                        ),
                        const _Row(
                          title: 'Температура',
                          trailing: Text(
                            '°C',
                            style: TextStyle(fontSize: 16, color: C.muted),
                          ),
                        ),
                        if (widget.updates != null) ...[
                          const _Section('Приложение'),
                          _Row(
                            title: 'Обновления',
                            subtitle: 'Проверяются раз в 6 часов',
                            trailing: OutlinedButton(
                              key: const Key('check-updates'),
                              onPressed: _checking ? null : _checkUpdates,
                              child: Text(
                                _checking
                                    ? 'Проверяю…'
                                    : 'Проверить обновления',
                              ),
                            ),
                          ),
                        ],
                        const _Section('Аккаунт'),
                        _Row(
                          title: 'Выйти',
                          subtitle: 'Забыть ПК и PIN',
                          trailing: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: C.error,
                            ),
                            onPressed: _logout,
                            child: const Text('Выйти'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(
              height: 28,
              child: Center(
                child: Text(
                  'ПК-панель, версия $appVersion',
                  style: TextStyle(fontSize: 12, color: C.muted),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 14, 4, 4),
    child: Text(
      text.toUpperCase(),
      style: const TextStyle(fontSize: 11, color: C.muted, letterSpacing: 1),
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row({required this.title, this.subtitle, this.trailing});

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: C.tile,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontSize: 15, color: C.text),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: const TextStyle(fontSize: 12, color: C.muted),
                  ),
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ],
      ),
    );
  }
}

/// Диалог города: сам владеет полем ввода и освобождает его при закрытии.
class _CityDialog extends StatefulWidget {
  const _CityDialog({required this.initial});

  final String initial;

  @override
  State<_CityDialog> createState() => _CityDialogState();
}

class _CityDialogState extends State<_CityDialog> {
  late final TextEditingController _ctl = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: C.tile,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Город для погоды',
                style: TextStyle(fontSize: 20, color: C.text),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _ctl,
                autofocus: true,
                textInputAction: TextInputAction.done,
                onSubmitted: (v) => Navigator.pop(context, v),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Отмена'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: FilledButton(
                        onPressed: () => Navigator.pop(context, _ctl.text),
                        child: const Text('Сохранить'),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
