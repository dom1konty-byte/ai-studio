import 'package:material_ui/material_ui.dart';

import '../platform/heavy_apps.dart';
import '../state/app_controller.dart';

/// Окно «Что съедает компьютер». Возвращает отмеченные программы («да») или null («нет»/отмена).
/// [closeWhen] — когда это будущее завершилось (тайм-аут), окно закрывается само.
Future<List<HeavyApp>?> showHeavyDialog(
  BuildContext context, {
  required Future<List<HeavyApp>> load,
  required String yes,
  required String no,
  String note = '',
  Future<void>? closeWhen,
  bool needSelection = false,
}) =>
    showDialog<List<HeavyApp>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => HeavyAppsDialog(load: load, yes: yes, no: no, note: note, closeWhen: closeWhen, needSelection: needSelection),
    );

/// Вручную из Настроек и с главной: замер, список, «Закрыть выбранные».
Future<void> showHeavyManual(BuildContext context, AppController c) async {
  final res = await showHeavyDialog(context,
      load: c.measureHeavy(excludeGame: null),
      yes: 'Закрыть выбранные',
      no: 'Отмена',
      note: 'Закрываются мягко, как кнопкой «×» (несохранённое может потеряться). Заново они не запускаются.',
      needSelection: true);
  if (res != null && res.isNotEmpty) await c.closeHeavyNow(res);
}

class HeavyAppsDialog extends StatefulWidget {
  const HeavyAppsDialog({
    super.key,
    required this.load,
    required this.yes,
    required this.no,
    this.note = '',
    this.closeWhen,
    this.needSelection = false,
  });
  final Future<List<HeavyApp>> load;
  final String yes;
  final String no;
  final String note;
  final Future<void>? closeWhen;

  /// «Да» доступно, только когда что-то отмечено.
  final bool needSelection;

  @override
  State<HeavyAppsDialog> createState() => _HeavyAppsDialogState();
}

class _HeavyAppsDialogState extends State<HeavyAppsDialog> {
  List<HeavyApp>? _apps;
  final _checked = <String>{};
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    widget.load.then((v) {
      if (!mounted) return;
      setState(() {
        _apps = v;
        _checked
          ..clear()
          ..addAll([for (final a in v) if (a.heavy) a.path]);
      });
    }, onError: (Object _) {
      if (mounted) setState(() => _apps = const []);
    });
    widget.closeWhen?.then((_) {
      if (!mounted || _closed) return;
      _closed = true;
      if (ModalRoute.of(context)?.isCurrent == true) Navigator.of(context).pop();
    });
  }

  @override
  Widget build(BuildContext context) {
    final apps = _apps;
    final picked = [if (apps != null) for (final a in apps) if (_checked.contains(a.path)) a];
    return AlertDialog(
      title: const Text('Что съедает компьютер'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SizedBox(
          width: 480,
          child: apps == null
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                    SizedBox(width: 12),
                    Text('Замеряю память и процессор…'),
                  ]),
                )
              : apps.isEmpty
                  ? const Text('Тяжёлых программ с окнами не найдено.')
                  : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('Память · процессор', style: TextStyle(fontSize: 12, color: Colors.white54)),
                      Flexible(
                        child: ListView.builder(
                          shrinkWrap: true,
                          itemCount: apps.length,
                          itemBuilder: (_, i) {
                            final a = apps[i];
                            return CheckboxListTile(
                              key: ValueKey('heavy-${a.path}'),
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              controlAffinity: ListTileControlAffinity.leading,
                              value: _checked.contains(a.path),
                              onChanged: (v) =>
                                  setState(() => v == true ? _checked.add(a.path) : _checked.remove(a.path)),
                              title: Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: Text(a.usageText),
                            );
                          },
                        ),
                      ),
                      if (widget.note.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(widget.note, style: const TextStyle(fontSize: 12, color: Colors.white70)),
                      ],
                    ]),
        ),
      ),
      actions: [
        TextButton(
            key: const Key('heavy-no'), onPressed: () {
              _closed = true;
              Navigator.pop(context);
            },
            child: Text(widget.no)),
        FilledButton(
          key: const Key('heavy-yes'),
          onPressed: apps == null || (widget.needSelection && picked.isEmpty)
              ? null
              : () {
                  _closed = true;
                  Navigator.pop(context, picked);
                },
          child: Text(widget.yes),
        ),
      ],
    );
  }
}
