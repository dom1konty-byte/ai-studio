import 'package:material_ui/material_ui.dart';

import '../../state/app_deps.dart';
import '../theme.dart';
import '../widgets/common.dart';

class ExportScreen extends StatefulWidget {
  const ExportScreen({super.key, required this.deps});
  final AppDeps deps;

  @override
  State<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends State<ExportScreen> {
  bool _busy = false;
  bool _failed = false;

  Future<void> _export() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final trades = widget.deps.journal.trades;
      final f = await widget.deps.export.writeCsv(trades);
      await widget.deps.export.share(f);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return Scaffold(
      appBar: AppBar(title: const Text('Экспорт CSV')),
      body: Narrow(
        child: ListenableBuilder(
          listenable: widget.deps.journal,
          builder: (context, _) {
            final n = widget.deps.journal.trades.length;
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Сделок: $n', style: DisciploText.number(size: 18)),
                  const SizedBox(height: 4),
                  const Caption('Это ваша копия данных: облака нет'),
                  const SizedBox(height: 16),
                  if (_failed) ...[
                    StripeBlock(
                      color: c.forbidden,
                      child: const Text('Файл не создан. Повторите попытку'),
                    ),
                    const SizedBox(height: 16),
                  ],
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: n == 0 || _busy ? null : _export,
                      child: _busy
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(_failed ? 'Повторить' : 'Экспортировать'),
                    ),
                  ),
                  if (n == 0)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Caption('Нечего экспортировать'),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
