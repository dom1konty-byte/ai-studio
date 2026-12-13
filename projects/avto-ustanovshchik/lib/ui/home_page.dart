import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../core/catalog.dart';
import '../core/installer.dart';
import '../core/models.dart';
import '../core/settings_backup.dart';
import '../core/storage.dart';
import '../core/update.dart';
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
    this.pickDir = getDirectoryPath,
    this.backup,
    this.flashDir,
    this.appDir,
    this.updater,
  });

  final Winget winget;
  final Storage storage;
  final InstallQueue queue;
  final Future<bool> Function() openLog;
  final Future<String?> Function() pickSave;
  final Future<String?> Function() pickOpen;
  final Future<String?> Function() pickDir;
  final SettingsBackup? backup;

  /// Папка с exe, если рядом лежит programs.json (режим флешки), иначе null.
  final String? flashDir;

  /// Папка программы (для «Сохранить всё на флешку»).
  final String? appDir;

  /// Автообновление; null — не проверять.
  final Updater? updater;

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
  String? _busy; // подпись длинной операции с настройками/флешкой
  int? _countdown; // секунд до автоустановки в режиме флешки
  Timer? _timer;
  UpdateInfo? _update; // найденная новая версия
  bool _updating = false;
  int? _got, _total; // прогресс загрузки
  String? _updateError;
  int? _restored; // сколько программ получили настройки обратно

  SettingsBackup get _backup => widget.backup ?? SettingsBackup();

  InstallQueue get _q => widget.queue;
  List<Program> get _all => [...catalog, ..._custom];
  bool get _locked => _checking || _q.running || _wingetBusy || _busy != null || _countdown != null || _updating;

  List<String> get _groups => {...catalogGroups, ..._custom.map((p) => p.group)}.toList();

  @override
  void initState() {
    super.initState();
    _q.addListener(_onQueue);
    _init();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _q.removeListener(_onQueue);
    super.dispose();
  }

  void _onQueue() {
    if (mounted) setState(() {});
  }

  Future<void> _init() async {
    final flash = widget.flashDir;
    final sep = Platform.pathSeparator;
    final st = flash == null ? widget.storage : Storage('$flash${sep}programs.json');
    final loaded = await st.load();
    if (!mounted) return;
    setState(() {
      _custom = flash == null ? loaded : _fresh(loaded);
      _selected
        ..clear()
        ..addAll(_all.map((p) => p.key));
    });
    final warn = st.loadWarning;
    if (warn != null) _snack(warn);
    await _check();
    if (flash == null && widget.updater != null) {
      Future.delayed(const Duration(seconds: 3), () => _checkUpdate(manual: false));
    }
    if (flash != null && mounted && !_wingetMissing) _startCountdown();
  }

  void _startCountdown() {
    setState(() => _countdown = 10);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      if (_countdown! > 1) return setState(() => _countdown = _countdown! - 1);
      t.cancel();
      setState(() => _countdown = null);
      _flashRun();
    });
  }

  void _cancelCountdown() {
    _timer?.cancel();
    setState(() => _countdown = null);
  }

  /// Режим флешки: установка отмеченного, затем возврат настроек из settings\ рядом с exe.
  Future<void> _flashRun() async {
    await _install();
    final dir = widget.flashDir!;
    if (!mounted || !Directory('$dir${Platform.pathSeparator}settings').existsSync()) return;
    final r = await _withBusy('Возвращаю настройки…', () => _backup.restore(Directory(dir)));
    if (r != null && mounted) {
      setState(() => _restored = r.ok);
      if (_q.summary == null) _snack('Настройки возвращены: ${r.ok} из ${r.total}');
    }
  }

  Future<void> _checkUpdate({bool manual = true}) async {
    if (!mounted || _updating || (!manual && _locked)) return;
    try {
      final info = await widget.updater!.check();
      if (!mounted) return;
      setState(() {
        _update = info;
        _updateError = null;
      });
      if (info == null && manual) _snack('У вас последняя версия');
    } catch (e) {
      widget.updater!.log?.call('Обновления: проверка не удалась: $e');
      if (manual && mounted) _snack('Не удалось проверить обновления');
    }
  }

  Future<void> _applyUpdate() async {
    final info = _update;
    if (info == null || _locked) return;
    setState(() {
      _updating = true;
      _updateError = null;
      _got = _total = null;
    });
    try {
      await widget.updater!.apply(info, onProgress: (g, t) {
        if (mounted) setState(() { _got = g; _total = t; });
      });
    } catch (e) {
      widget.updater!.log?.call('Обновление: ошибка: $e');
      if (mounted) setState(() => _updateError = e is InstallException ? e.message : '$e');
    }
    if (mounted) setState(() => _updating = false);
  }

  Future<T?> _withBusy<T>(String label, Future<T> Function() f) async {
    setState(() => _busy = label);
    try {
      return await f();
    } catch (_) {
      if (mounted) _snack('Не вышло: ${label.replaceAll('…', '')}');
      return null;
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  /// Программы из чужого списка без дублей по ключу и имени.
  List<Program> _fresh(List<Program> loaded) {
    final names = _all.map((p) => p.name.toLowerCase()).toSet();
    final keys = _all.map((p) => p.key).toSet();
    final fresh = <Program>[];
    for (final p in loaded) {
      if (keys.contains(p.key) || names.contains(p.name.toLowerCase())) continue;
      keys.add(p.key);
      names.add(p.name.toLowerCase());
      fresh.add(p);
    }
    return fresh;
  }

  Future<void> _saveSettings() async {
    final dir = await widget.pickDir();
    if (dir == null) return;
    final r = await _withBusy('Сохраняю настройки…', () => _backup.save(Directory(dir)));
    if (r != null && mounted) _snack(_report('Сохранено', r));
  }

  Future<void> _restoreSettings() async {
    final dir = await widget.pickDir();
    if (dir == null) return;
    if (!Directory('$dir${Platform.pathSeparator}settings').existsSync()) {
      return _snack('В этой папке нет папки settings');
    }
    final r = await _withBusy('Возвращаю настройки…', () => _backup.restore(Directory(dir)));
    if (r != null && mounted) _snack('Возвращено ${r.ok} из ${r.total}: ${r.names.join(', ')}');
  }

  String _report(String head, BackupResult r) => '$head: ${r.names.join(', ')} (${r.ok} из ${r.total})';

  Future<void> _saveToFlash() async {
    final app = widget.appDir;
    final pick = await widget.pickDir();
    if (pick == null || app == null) return;
    final sep = Platform.pathSeparator;
    final to = '$pick${sep}AvtoUstanovshchik';
    final win = p.Context(style: p.Style.windows);
    if (win.equals(to, app) || win.isWithin(app, to)) return _snack('Выберите папку вне папки программы');
    final r = await _withBusy('Копирую на флешку…', () async {
      await copyAppDir(Directory(app), Directory(to));
      await File('$to${sep}programs.json').writeAsString(encodePrograms(_custom));
      return _backup.save(Directory(to));
    });
    if (r != null && mounted) _snack('Сохранено на флешку. ${_report('Настройки', r)}');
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
    _restored = null;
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
      final fresh = _fresh(loaded);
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
              if (_busy != null) ...[
                const LinearProgressIndicator(),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(_busy!, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                  ),
                ),
              ],
              if (_countdown != null) _flashBanner(cs),
              if (_update != null) _updateBanner(cs),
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
              PopupMenuItem(enabled: !_locked, value: _saveToFlash, child: const Text('Сохранить всё на флешку')),
              PopupMenuItem(
                  enabled: !_locked, value: _saveSettings, child: const Text('Сохранить настройки программ')),
              PopupMenuItem(
                  enabled: !_locked, value: _restoreSettings, child: const Text('Вернуть настройки программ')),
              const PopupMenuDivider(),
              PopupMenuItem(
                  enabled: !_q.running, value: _export, child: const Text('Сохранить список в файл')),
              PopupMenuItem(
                  enabled: !_q.running, value: _import, child: const Text('Загрузить список из файла')),
              PopupMenuItem(
                  enabled: !_locked && widget.updater != null && widget.flashDir == null,
                  value: _checkUpdate,
                  child: const Text('Проверить обновления')),
              PopupMenuItem(value: _openLog, child: const Text('Открыть лог')),
            ],
          ),
        ]),
      );

  Widget _flashBanner(ColorScheme cs) => MaterialBanner(
        backgroundColor: cs.primaryContainer,
        leading: Icon(Icons.usb, color: cs.onPrimaryContainer),
        content: Text('Список с флешки. Через $_countdown с начну установку',
            style: TextStyle(color: cs.onPrimaryContainer)),
        actions: [OutlinedButton(onPressed: _cancelCountdown, child: const Text('Отмена'))],
      );

  Widget _updateBanner(ColorScheme cs) {
    final fg = cs.onPrimaryContainer;
    final failed = _updateError != null;
    final t = _total ?? -1;
    return MaterialBanner(
      backgroundColor: cs.primaryContainer,
      leading: Icon(Icons.system_update, color: fg),
      content: _updating
          ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Скачиваю обновление…', style: TextStyle(color: fg)),
              const SizedBox(height: 6),
              LinearProgressIndicator(value: t > 0 && _got != null ? _got! / t : null),
            ])
          : Text(failed ? 'Не удалось обновить: $_updateError' : 'Доступна версия ${_update!.version}',
              style: TextStyle(color: fg)),
      actions: [
        FilledButton(
            onPressed: _locked ? null : _applyUpdate, child: Text(failed ? 'Повторить' : 'Обновить')),
        TextButton(
            onPressed: _updating ? null : () => setState(() => _update = null), child: const Text('Позже')),
      ],
    );
  }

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
        '${s.skipped > 0 ? ' · Остановлено, не поставлено: ${s.skipped}' : ''}'
        '${_restored != null ? ' · Настройки возвращены: $_restored' : ''}',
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
