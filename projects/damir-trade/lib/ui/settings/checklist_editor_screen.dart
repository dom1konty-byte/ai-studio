import 'package:material_ui/material_ui.dart';

import '../../logic/checklist.dart';
import '../../state/app_deps.dart';
import '../theme.dart';
import '../widgets/common.dart';

class ChecklistEditorScreen extends StatelessWidget {
  const ChecklistEditorScreen({super.key, required this.deps});
  final AppDeps deps;

  Future<void> _edit(BuildContext context, ChecklistItem? item) async {
    final ctl = deps.checklist;
    final text = TextEditingController(text: item?.text ?? '');
    final group = TextEditingController(text: item?.group ?? '');
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(item == null ? 'Новый пункт' : 'Правка пункта'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: text,
                  autofocus: true,
                  maxLines: null,
                  decoration: const InputDecoration(labelText: 'Текст пункта'),
                  onChanged: (_) => setS(() {}),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: group,
                  decoration: const InputDecoration(labelText: 'Группа'),
                  onChanged: (_) => setS(() {}),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final g in ctl.groups)
                      ChoiceChip(
                        label: Text(g),
                        selected: group.text == g,
                        onSelected: (_) => setS(() => group.text = g),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена'),
            ),
            TextButton(
              onPressed: text.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: const Text('Сохранить'),
            ),
          ],
        ),
      ),
    );
    final t = text.text.trim(), g = group.text.trim();
    text.dispose();
    group.dispose();
    if (res != true) return;
    if (item == null) {
      await ctl.add(t, g);
    } else {
      await ctl.edit(item, text: t, group: g);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctl = deps.checklist;
    final c = context.dc;
    return Scaffold(
      appBar: AppBar(title: const Text('Чек-лист')),
      body: Narrow(
        child: ListenableBuilder(
          listenable: ctl,
          builder: (context, _) => Column(
            children: [
              Expanded(
                child: ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  itemCount: ctl.items.length,
                  onReorderItem: ctl.reorder,
                  itemBuilder: (context, k) {
                    final it = ctl.items[k];
                    return Dismissible(
                      key: ValueKey('cl_${it.id}'),
                      direction: DismissDirection.endToStart,
                      background: Container(
                        color: c.forbidden,
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.only(right: 24),
                        child: const Icon(
                          Icons.delete_outline,
                          color: DisciploColors.background,
                        ),
                      ),
                      onDismissed: (_) => ctl.remove(it),
                      child: Material(
                        color: DisciploColors.background,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border(bottom: BorderSide(color: c.line)),
                          ),
                          child: ListTile(
                            minTileHeight: 56,
                            contentPadding: const EdgeInsets.only(
                              left: 4,
                              right: 8,
                            ),
                            leading: ReorderableDragStartListener(
                              index: k,
                              child: const SizedBox(
                                width: 48,
                                height: 48,
                                child: Icon(Icons.drag_handle),
                              ),
                            ),
                            title: Text(
                              it.text,
                              style: TextStyle(
                                color: it.enabled ? null : c.textSecondary,
                              ),
                            ),
                            subtitle: it.group.isEmpty ? null : Text(it.group),
                            onTap: () => _edit(context, it),
                            trailing: Switch(
                              value: it.enabled,
                              onChanged: (v) => ctl.setEnabled(it, v),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () async {
                            final ok = await confirm(
                              context,
                              title: 'Вернуть по умолчанию?',
                              body: 'Ваш список будет заменён стандартным.',
                              ok: 'Вернуть',
                            );
                            if (ok) await ctl.resetDefault();
                          },
                          child: const Text(
                            'По умолчанию',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => _edit(context, null),
                          icon: const Icon(Icons.add),
                          label: const Text('Пункт'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
