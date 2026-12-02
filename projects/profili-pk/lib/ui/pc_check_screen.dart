import 'package:material_ui/material_ui.dart';

import '../core/pc_checks.dart';
import '../state/app_controller.dart';

/// «Проверка ПК для игр»: только чтение, кнопки открывают страницы настроек Windows или сайт производителя.
class PcCheckScreen extends StatefulWidget {
  const PcCheckScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<PcCheckScreen> createState() => _PcCheckScreenState();
}

class _PcCheckScreenState extends State<PcCheckScreen> {
  late List<CheckResult> _results = widget.controller.runPcCheck();

  void _again() => setState(() => _results = widget.controller.runPcCheck());

  void _open(CheckAction a) {
    final c = widget.controller;
    if (a.web) {
      c.openWebPage(a.target);
    } else {
      c.openSettingsPage(a.target);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Проверка ПК для игр'), actions: [
        IconButton(key: const Key('pc-check-again'), tooltip: 'Проверить ещё раз', icon: const Icon(Icons.refresh), onPressed: _again),
      ]),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(padding: const EdgeInsets.all(24), children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text('Программа ничего не меняет: только показывает, что настроено, и открывает нужную страницу Windows.',
                  style: TextStyle(color: Colors.white70)),
            ),
            for (final r in _results)
              Card(
                key: ValueKey('check-${r.id}'),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(children: [
                    Text(r.status.icon, style: const TextStyle(fontSize: 22)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(r.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                        Text(r.text, style: const TextStyle(fontSize: 13, color: Colors.white70)),
                      ]),
                    ),
                    if (r.action != null) ...[
                      const SizedBox(width: 12),
                      Flexible(
                        child: OutlinedButton(
                          key: ValueKey('check-open-${r.id}'),
                          onPressed: () => _open(r.action!),
                          child: Text(r.action!.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                      ),
                    ],
                  ]),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}
