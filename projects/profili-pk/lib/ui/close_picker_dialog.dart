import 'package:material_ui/material_ui.dart';

import '../platform/apis.dart';
import '../platform/installed_apps.dart';
import '../platform/proc_match.dart';
import '../state/app_controller.dart';

/// Окно «Выбери, что закрывать»: все установленные программы, запущенные сверху.
Future<List<ProcInfo>?> showClosePicker(BuildContext context, AppController c) =>
    showDialog<List<ProcInfo>>(context: context, builder: (_) => ClosePickerDialog(controller: c));

class ClosePickerDialog extends StatefulWidget {
  const ClosePickerDialog({super.key, required this.controller});
  final AppController controller;

  @override
  State<ClosePickerDialog> createState() => _ClosePickerDialogState();
}

class _ClosePickerDialogState extends State<ClosePickerDialog> {
  List<PickApp> _all = const [];
  List<PickApp> _shown = const [];
  final _chosen = <String, PickApp>{};
  final _search = TextEditingController();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load(false);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load(bool refresh) async {
    setState(() => _loading = true);
    final list = await widget.controller.closePickList(refresh: refresh);
    if (!mounted) return;
    setState(() {
      _all = list;
      _shown = searchPick(_all, _search.text);
      _loading = false;
    });
  }

  void _onSearch(String q) => setState(() => _shown = searchPick(_all, q));

  void _toggle(PickApp a, bool on) {
    final k = normPath(a.path);
    setState(() => on ? _chosen[k] = a : _chosen.remove(k));
  }

  Widget _row(PickApp a) {
    final launcher = isLauncherPath(a.path);
    final on = !launcher && _chosen.containsKey(normPath(a.path));
    const small = TextStyle(fontSize: 12, color: Colors.white54);
    return CheckboxListTile(
      key: ValueKey('pick-${normPath(a.path)}'),
      dense: true,
      controlAffinity: ListTileControlAffinity.leading,
      value: on,
      onChanged: launcher ? null : (v) => _toggle(a, v ?? false),
      title: Row(children: [
        Expanded(
            child: Text(a.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: launcher ? const TextStyle(color: Colors.white38) : null)),
        if (a.running) const Text('запущена', style: TextStyle(fontSize: 12, color: Colors.lightGreenAccent)),
        if (a.running && launcher) const SizedBox(width: 8),
        if (launcher) const Text('нужен для игр', style: small),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final h = (MediaQuery.sizeOf(context).height - 96).clamp(300.0, 600.0);
    return Dialog(
      child: SizedBox(
        width: 520,
        height: h,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Выбери, что закрывать', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: TextField(
                  key: const Key('pick-search'),
                  controller: _search,
                  onChanged: _onSearch,
                  decoration: const InputDecoration(
                    isDense: true,
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Поиск по программам…',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              IconButton(
                key: const Key('pick-refresh'),
                tooltip: 'Обновить список',
                icon: const Icon(Icons.refresh),
                onPressed: _loading ? null : () => _load(true),
              ),
            ]),
            const SizedBox(height: 8),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _shown.isEmpty
                      ? const Center(child: Text('Ничего не найдено'))
                      : ListView.builder(
                          key: const Key('pick-list'),
                          itemCount: _shown.length,
                          itemBuilder: (_, i) => _row(_shown[i]),
                        ),
            ),
            const SizedBox(height: 8),
            const Text('Системные программы не показываются', style: TextStyle(fontSize: 12, color: Colors.white54)),
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
              const SizedBox(width: 8),
              FilledButton(
                key: const Key('pick-done'),
                onPressed: _chosen.isEmpty
                    ? null
                    : () => Navigator.pop(context, [
                          for (final a in _chosen.values)
                            ProcInfo(pid: 0, name: baseName(a.path), path: a.path),
                        ]),
                child: Text('Готово (${_chosen.length})'),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
