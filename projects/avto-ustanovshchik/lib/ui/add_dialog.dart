
import 'package:material_ui/material_ui.dart';

import '../core/direct.dart';
import '../core/models.dart';
import '../core/winget.dart';
import 'status_chip.dart';

enum _Search { idle, loading, done, missing, error }

class AddDialog extends StatefulWidget {
  const AddDialog({super.key, required this.winget, required this.existing, required this.groups});
  final Winget winget;
  final List<Program> existing;
  final List<String> groups;

  @override
  State<AddDialog> createState() => _AddDialogState();
}

class _AddDialogState extends State<AddDialog> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this)..addListener(_rebuild);
  final _query = TextEditingController();
  final _url = TextEditingController();
  final _name = TextEditingController();
  final _mask = TextEditingController();
  final _args = TextEditingController(text: '/S');
  final _urlFocus = FocusNode();
  final _nameFocus = FocusNode();

  _Search _state = _Search.idle;
  List<SearchResult> _results = [];
  SearchResult? _picked;
  late String _group = widget.groups.first;
  bool _submitted = false;
  bool _urlTouched = false;
  bool _nameTouched = false;

  void _rebuild() => setState(() {});

  @override
  void initState() {
    super.initState();
    _urlFocus.addListener(() {
      if (!_urlFocus.hasFocus) setState(() => _urlTouched = true);
    });
    _nameFocus.addListener(() {
      if (!_nameFocus.hasFocus) setState(() => _nameTouched = true);
    });
  }

  @override
  void dispose() {
    _tabs.dispose();
    for (final c in [_query, _url, _name, _mask, _args]) {
      c.dispose();
    }
    _urlFocus.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  bool _inList(SearchResult r) => widget.existing.any((p) => p.key == 'w:${r.id}');

  Future<void> _find() async {
    final q = _query.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _state = _Search.loading;
      _picked = null;
    });
    try {
      if (!await widget.winget.available()) {
        if (mounted) setState(() => _state = _Search.missing);
        return;
      }
      final r = await widget.winget.search(q);
      if (mounted) {
        setState(() {
          _results = r;
          _state = _Search.done;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _state = _Search.error);
    }
  }

  String get _urlText => _url.text.trim();
  bool get _isGithub => githubRepo(_urlText) != null;
  bool get _isMsi => !_isGithub && Uri.tryParse(_urlText)?.path.toLowerCase().endsWith('.msi') == true;

  String? get _urlError {
    if (_urlText.isEmpty) return 'Введите ссылку';
    if (!validUrl(_urlText)) return 'Нужна ссылка https:// без логина и пароля';
    final path = Uri.tryParse(_urlText)?.path.toLowerCase() ?? '';
    if (_isGithub || path.endsWith('.exe') || path.endsWith('.msi')) return null;
    return 'Нужна ссылка на .exe, .msi или репозиторий GitHub';
  }

  String? get _argsError {
    if (_isMsi || validSilentArgs(_args.text)) return null;
    return 'Только ключи вида /S, -q или --quiet, без кавычек и & | ; < >';
  }

  String? get _nameError {
    final n = _name.text.trim();
    if (n.isEmpty) return 'Введите название';
    if (widget.existing.any((p) => p.name.toLowerCase() == n.toLowerCase())) {
      return 'Такое название уже есть в списке';
    }
    return null;
  }

  bool get _canAdd => _tabs.index == 0
      ? _picked != null
      : _urlText.isNotEmpty && _name.text.trim().isNotEmpty;

  void _add() {
    if (_tabs.index == 0) {
      final r = _picked;
      if (r == null) return;
      Navigator.pop(
        context,
        Program(name: r.name, group: _group, source: Source.winget, wingetId: r.id, custom: true),
      );
      return;
    }
    setState(() => _submitted = true);
    if (_urlError != null || _nameError != null || _argsError != null) return;
    Navigator.pop(
      context,
      Program(
        name: _name.text.trim(),
        group: _group,
        source: _isGithub ? Source.github : Source.url,
        url: _urlText,
        assetMask: _isGithub && _mask.text.trim().isNotEmpty ? _mask.text.trim() : null,
        silentArgs: _args.text.trim().isEmpty ? '/S' : _args.text.trim(),
        custom: true,
      ),
    );
  }

  Widget _groupMenu() => DropdownMenu<String>(
        label: const Text('Группа'),
        initialSelection: _group,
        expandedInsets: EdgeInsets.zero,
        dropdownMenuEntries: [for (final g in widget.groups) DropdownMenuEntry(value: g, label: g)],
        onSelected: (g) => setState(() => _group = g ?? _group),
      );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 520),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(children: [
            const Align(
              alignment: Alignment.centerLeft,
              child: Text('Добавить программу',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
            ),
            TabBar(
              controller: _tabs,
              tabs: const [Tab(text: 'Поиск в winget'), Tab(text: 'По ссылке')],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: TabBarView(
                controller: _tabs,
                children: [_searchTab(cs), _urlTab(cs)],
              ),
            ),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
              const SizedBox(width: 8),
              FilledButton(onPressed: _canAdd ? _add : null, child: const Text('Добавить')),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _hint(String text, ColorScheme cs) => Padding(
        padding: const EdgeInsets.all(16),
        child: Center(child: Text(text, style: TextStyle(color: cs.onSurfaceVariant))),
      );

  Widget _searchTab(ColorScheme cs) {
    Widget body;
    switch (_state) {
      case _Search.idle:
        body = _hint('Введите название и нажмите «Найти»', cs);
      case _Search.loading:
        body = Column(children: [
          const LinearProgressIndicator(),
          _hint('Ищу в winget…', cs),
        ]);
      case _Search.missing:
        body = _hint('winget не найден, поиск недоступен', cs);
      case _Search.error:
        body = Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Text('Поиск не удался'),
          TextButton(onPressed: _find, child: const Text('Повторить')),
        ]);
      case _Search.done:
        body = _results.isEmpty
            ? _hint('Ничего не найдено', cs)
            : ListView(children: [
                for (final r in _results)
                  ListTile(
                    enabled: !_inList(r) && validWingetId(r.id),
                    selected: _picked == r,
                    leading: Icon(_picked == r ? Icons.radio_button_checked : Icons.radio_button_unchecked),
                    title: Text(r.name, style: const TextStyle(fontSize: 14)),
                    subtitle: Text('${r.id} · ${r.version}', style: const TextStyle(fontSize: 12)),
                    trailing: _inList(r) ? const StatusChip(ChipKind.inList) : null,
                    onTap: () => setState(() => _picked = r),
                  ),
              ]);
    }
    return Column(children: [
      Row(children: [
        Expanded(
          child: TextField(
            controller: _query,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Название программы'),
            onSubmitted: (_) => _find(),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton(onPressed: _find, child: const Text('Найти')),
      ]),
      Expanded(child: body),
      const SizedBox(height: 8),
      _groupMenu(),
    ]);
  }

  Widget _urlTab(ColorScheme cs) => ListView(children: [
        const SizedBox(height: 4),
        TextField(
          controller: _url,
          focusNode: _urlFocus,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: 'Ссылка',
            hintText: 'https://…/setup.exe или https://github.com/владелец/репозиторий',
            helperText: 'Для GitHub берётся последний релиз',
            errorText: _submitted || _urlTouched ? _urlError : null,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _name,
          focusNode: _nameFocus,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: 'Название',
            errorText: _submitted || _nameTouched ? _nameError : null,
          ),
        ),
        const SizedBox(height: 8),
        _groupMenu(),
        if (_isGithub) ...[
          const SizedBox(height: 8),
          TextField(
            controller: _mask,
            decoration: const InputDecoration(labelText: 'Маска файла (необязательно)', hintText: '*x64*.exe'),
          ),
        ],
        const SizedBox(height: 8),
        TextField(
          controller: _args,
          enabled: !_isMsi,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: 'Ключи тишины',
            helperText: _isMsi ? 'Для .msi ставится /qn /norestart' : null,
            errorText: _argsError,
          ),
        ),
      ]);
}
