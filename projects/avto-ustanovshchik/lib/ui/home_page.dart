import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../core/catalog.dart';
import '../core/installer.dart';
import '../core/models.dart';
import '../core/storage.dart';
import '../core/winget.dart';
import 'add_dialog.dart';
import 'status_chip.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.winget,
    required this.storage,
    required this.queue,
    required this.openLog,
    this.pickSave = pickSavePath,
    this.pickOpen = pickOpenPath,
  });

  final Winget winget;
  final Storage storage;
  final InstallQueue queue;
  final Future<bool> Function() openLog;
  final Future<String?> Function() pickSave;
  final Future<String?> Function() pickOpen;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<Program> _custom = [];
  final Set<String> _selected = {};
  final Map<String, bool> _installed = {};
  bool _checking = true;
  bool _wingetMissing = false;
  bool _wingetBusy = false;
  bool _wingetFailed = false;

  InstallQueue get _q => widget.queue;
  List<Program> get _all => [...catalog, ..._custom];
  bool get _locked => _checking || _q.running || _wingetBusy;

  List<String> get _groups => {...catalogGroups, ..._custom.map((p) => p.group)}.toList();

  @override
  void initState() {
    super.initState();
    _q.addListener(_onQueue);
    _init();
  }

  @override
  void dispose() {
    _q.removeListener(_onQueue);
    super.dispose();
  }

  void _onQueue() {
    if (mounted) setState(() {});
  }

  Future<void> _init() async {
    final custom = await widget.storage.load();
    if (!mounted) return;
    setState(() {
      _custom = custom;
      _selected
        ..clear()
        ..addAll(_all.map((p) => p.key));
    });
    final warn = widget.storage.loadWarning;
    if (warn != null) _snack(warn);
    await _check();
  }

  /// Проверяет, какие winget-программы уже стоят, и снимает с них галочку.
  Future<void> _probe(List<Program> list) async {
    for (var i = 0; i < list.length; i += 4) {
      await Future.wait(list.skip(i).take(4).map((p) async {
        try {
          _installed[p.key] = await widget.winget.isInstalled(p.wingetId!);
        } catch (_) {
          _installed[p.key] = false;
        }
      }));
      if (!mounted) return;
    }
    _selected.removeWhere((k) => _installed[k] == true);
  }

  Future<void> _checkNew(List<Program> added) async {
    final list = added.where((p) => p.source == Source.winget).toList();
    if (list.isEmpty || _wingetMissing || !mounted) return;
    setState(() => _checking = true);
    await _probe(list);
    if (mounted) setState(() => _checking = false);
  }

  Future<void> _save() async {
    try {
      await widget.storage.save(_custom);
    } catch (_) {
      if (mounted) _snack('Не удалось сохранить список');
    }
  }

  Future<void> _check() async {
    setState(() => _checking = true);
    var missing = false;
    try {
      missing = !await widget.winget.available();
    } catch (_) {
      missing = true;
    }
    if (!missing) {
      await _probe(_all.where((p) => p.source == Source.winget).toList());
      if (!mounted) return;
    }
    if (!mounted) return;
    setState(() {
      _wingetMissing = missing;
      _checking = false;
    });
  }

  Future<void> _installWinget() async {
    setState(() {
      _wingetBusy = true;
      _wingetFailed = false;
    });
    try {
      await widget.winget.installWinget();
      if (!mounted) return;
      setState(() => _wingetBusy = false);
      await _check();
    } catch (_) {
      if (mounted) {
        setState(() {
          _wingetBusy = false;
          _wingetFailed = true;
        });
      }
    }
  }

  Future<void> _install() async {
    final items = _all.where((p) => _selected.contains(p.key)).toList();
    if (items.isEmpty || _locked) return;
    await _q.run(items);
    if (!mounted) return;
    setState(() {
      for (final p in items) {
        final ph = _q.status[p.key]?.phase;
        if (ph == Phase.done || ph == Phase.already) {
          _installed[p.key] = true;
          _selected.remove(p.key);
        }
      }
    });
  }

  Future<void> _retry(Program p) async {
    await _q.run([p]);
    if (mounted && _q.status[p.key]?.phase != Phase.failed) {
      setState(() {
        _installed[p.key] = true;
        _selected.remove(p.key);
      });
    }
  }

  void _toggleAll() {
    if (_locked) return;
    setState(() {
      if (_selected.length == _all.length) {
        _selected.clear();
      } else {
        _selected.addAll(_all.map((p) => p.key));
      }
    });
  }

  void _snack(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _add() async {
    if (_locked) return;
    final p = await showDialog<Program>(
      context: context,
      builder: (_) => AddDialog(winget: widget.winget, existing: _all, groups: _groups),
    );
    if (p == null || !mounted) return;
    setState(() {
      _custom = [..._custom, p];
      _selected.add(p.key);
    });
    await _save();
    if (mounted) _snack('Добавлено: ${p.name}');
    await _checkNew([p]);
  }

  Future<void> _remove(Program p) async {
    _q.forget(p.key);
    setState(() {
      _custom = _custom.where((c) => c.key != p.key).toList();
      _selected.remove(p.key);
    });
    await _save();
  }

  Future<void> _export() async {
    final path = await widget.pickSave();
    if (path == null) return;
    try {
      await File(path).writeAsString(encodePrograms(_custom));
      if (mounted) _snack('Список сохранён');
    } catch (_) {
      if (mounted) _snack('Не удалось сохранить файл');
    }
  }

  Future<void> _import() async {
    final path = await widget.pickOpen();
    if (path == null) return;
    try {
      final loaded = decodePrograms(await File(path).readAsString());
      if (!mounted) return;
      final names = _all.map((p) => p.name.toLowerCase()).toSet();
      final keys = _all.map((p) => p.key).toSet();
      final fresh = <Program>[];
      for (final p in loaded) {
        if (keys.contains(p.key) || names.contains(p.name.toLowerCase())) continue;
        keys.add(p.key);
        names.add(p.name.toLowerCase());
        fresh.add(p);
      }
      setState(() => _custom = [..._custom, ...fresh]);
      await _save();
      if (mounted) _snack('Загружено ${fresh.length}, проверьте ссылки перед установкой');
      await _checkNew(fresh);
    } catch (_) {
      if (mounted) _snack('Не удалось прочитать файл списка');
    }
  }

  Future<void> _openLog() async {
    if (!await widget.openLog() && mounted) _snack('Лог не найден');
  }

  ChipKind? _chipFor(Program p) {
    final st = _q.status[p.key];
    if (st != null) return StatusChip.fromPhase(st.phase);
    if (_checking && p.source == Source.winget) return ChipKind.checking;
    if (_installed[p.key] == true) return ChipKind.already;
    return _selected.contains(p.key) ? ChipKind.waiting : null;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final n = _selected.length;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, control: true): _install,
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): _add,
        const SingleActivator(LogicalKeyboardKey.keyA, control: true): _toggleAll,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(children: [
              _header(),
              if (_checking) ...[
                const LinearProgressIndicator(),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text('Проверяю, что уже стоит…',
                        style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                  ),
                ),
              ],
              if (_wingetMissing) _wingetBanner(cs),
              if (_q.summary != null && !_q.running) _summaryBanner(cs),
              if (_q.running || _q.summary != null) _progress(),
              const SizedBox(height: 8),
              Expanded(
                child: ListView(children: [for (final g in _groups) _group(g)]),
              ),
              const SizedBox(height: 8),
              Row(children: [
                TextButton(
                  onPressed: _locked ? null : _toggleAll,
                  child: Text(_selected.length == _all.length ? 'Снять всё' : 'Выбрать всё'),
                ),
                const Spacer(),
                OutlinedButton(
                  onPressed: _q.running && !_q.cancelling ? _q.cancel : null,
                  child: Text(_q.cancelling ? 'Отмена: дожидаюсь текущую…' : 'Отмена'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _locked || n == 0 ? null : _install,
                  child: Text('Установить ($n)'),
                ),
              ]),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _header() => SizedBox(
        height: 56,
        child: Row(children: [
          const Expanded(
            child: Text('Авто-установщик',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
          ),
          FilledButton.tonalIcon(
            onPressed: _locked ? null : _add,
            icon: const Icon(Icons.add),
            label: const Text('Добавить программу'),
          ),
          PopupMenuButton<VoidCallback>(
            tooltip: 'Меню',
            icon: const Icon(Icons.more_vert),
            onSelected: (f) => f(),
            itemBuilder: (_) => [
              PopupMenuItem(
                  enabled: !_q.running, value: _export, child: const Text('Сохранить список в файл')),
              PopupMenuItem(
                  enabled: !_q.running, value: _import, child: const Text('Загрузить список из файла')),
              PopupMenuItem(value: _openLog, child: const Text('Открыть лог')),
            ],
          ),
        ]),
      );

  Widget _wingetBanner(ColorScheme cs) => MaterialBanner(
        backgroundColor: cs.errorContainer,
        leading: Icon(Icons.warning_amber, color: cs.onErrorContainer),
        content: Text(
          _wingetBusy
              ? 'Скачиваю App Installer…'
              : _wingetFailed
                  ? 'Не удалось установить winget'
                  : 'winget не найден. Без него установка не работает.',
          style: TextStyle(color: cs.onErrorContainer),
        ),
        actions: [
          FilledButton(
            onPressed: _wingetBusy ? null : _installWinget,
            child: Text(_wingetFailed ? 'Повторить' : 'Установить winget'),
          ),
        ],
      );

  Widget _summaryBanner(ColorScheme cs) {
    final s = _q.summary!;
    final ok = s.failed == 0;
    final bg = ok ? const Color(0xFFE3F4E6) : cs.errorContainer;
    final fg = ok ? const Color(0xFF1B6E2E) : cs.onErrorContainer;
    return MaterialBanner(
      backgroundColor: bg,
      leading: Icon(ok ? Icons.check_circle : Icons.error_outline, color: fg),
      content: Text(
        'Поставлено: ${s.installed} · Ошибок: ${s.failed} · Уже стояло: ${s.already}'
        '${s.skipped > 0 ? ' · Остановлено, не поставлено: ${s.skipped}' : ''}',
        style: TextStyle(color: fg),
      ),
      actions: [TextButton(onPressed: _q.dismissSummary, child: const Text('Закрыть'))],
    );
  }

  Widget _progress() => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                minHeight: 8,
                value: _q.total == 0 ? 0 : _q.finished / _q.total,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Text('${_q.finished} из ${_q.total}'),
        ]),
      );

  Widget _group(String g) {
    final items = _all.where((p) => p.group == g).toList();
    if (items.isEmpty) return const SizedBox.shrink();
    final sel = items.where((p) => _selected.contains(p.key)).length;
    final space = g.indexOf(' ');
    final emoji = space > 0 ? g.substring(0, space) : '';
    final title = space > 0 ? g.substring(space + 1) : g;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        key: PageStorageKey(g),
        initiallyExpanded: true,
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        title: Row(children: [
          Checkbox(
            tristate: true,
            value: sel == items.length ? true : (sel == 0 ? false : null),
            onChanged: _locked
                ? null
                : (_) => setState(() {
                      final keys = items.map((p) => p.key);
                      sel == items.length ? _selected.removeAll(keys) : _selected.addAll(keys);
                    }),
          ),
          Text(emoji, style: const TextStyle(fontSize: 24)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          ),
          Text('$sel из ${items.length}',
              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ]),
        children: [for (final p in items) _row(p)],
      ),
    );
  }

  Widget _row(Program p) {
    final cs = Theme.of(context).colorScheme;
    final chip = _chipFor(p);
    final st = _q.status[p.key];
    return InkWell(
      onTap: _locked
          ? null
          : () => setState(() => _selected.contains(p.key) ? _selected.remove(p.key) : _selected.add(p.key)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(children: [
            Checkbox(
              value: _selected.contains(p.key),
              onChanged: _locked
                  ? null
                  : (v) => setState(() => v == true ? _selected.add(p.key) : _selected.remove(p.key)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.name, style: const TextStyle(fontSize: 14)),
                Text(p.subtitle, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              ]),
            ),
            if (chip != null) StatusChip(chip, tooltip: st?.error),
            if (st?.phase == Phase.failed && !_locked)
              TextButton(onPressed: () => _retry(p), child: const Text('Повторить')),
            if (p.custom)
              IconButton(
                tooltip: 'Убрать из списка',
                icon: const Icon(Icons.delete_outline),
                onPressed: _locked ? null : () => _remove(p),
              ),
          ]),
        ),
      ),
    );
  }
}
