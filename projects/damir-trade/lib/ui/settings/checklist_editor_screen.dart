import 'package:damir_trade/ui/keyboard.dart';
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
    final res = await showDialog<(String, String)>(
      context: context,
      builder: (ctx) => _ItemDialog(item: item, groups: ctl.groups),
    );
    if (res == null) return;
    if (item == null) {
      await ctl.add(res.$1, res.$2);
    } else {
      await ctl.edit(item, text: res.$1, group: res.$2);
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

/// Диалог правки пункта: контроллеры живут и умирают вместе с диалогом.
class _ItemDialog extends StatefulWidget {
  const _ItemDialog({required this.item, required this.groups});
  final ChecklistItem? item;
  final Iterable<String> groups;

  @override
  State<_ItemDialog> createState() => _ItemDialogState();
}

class _ItemDialogState extends State<_ItemDialog> {
  late final _text = TextEditingController(text: widget.item?.text ?? '');
  late final _group = TextEditingController(text: widget.item?.group ?? '');

  @override
  void dispose() {
    _text.dispose();
    _group.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.item == null ? 'Новый пункт' : 'Правка пункта'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              onTapOutside: hideKeyboard,
              controller: _text,
              autofocus: true,
              maxLines: null,
              decoration: const InputDecoration(labelText: 'Текст пункта'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            TextField(
              onTapOutside: hideKeyboard,
              controller: _group,
              decoration: const InputDecoration(labelText: 'Группа'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final g in widget.groups)
                  ChoiceChip(
                    label: Text(g),
                    selected: _group.text == g,
                    onSelected: (_) => setState(() => _group.text = g),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
        TextButton(
          onPressed: _text.text.trim().isEmpty
              ? null
              : () => Navigator.pop(context, (
                  _text.text.trim(),
                  _group.text.trim(),
                )),
          child: const Text('Сохранить'),
        ),
      ],
    );
  }
}
