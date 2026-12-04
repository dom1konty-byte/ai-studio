import 'package:material_ui/material_ui.dart';

import '../models/action_config.dart';
import '../platform/installed_apps.dart';
import '../platform/safe_paths.dart';
import '../state/app_controller.dart';

/// Что выбирает окно: «закрывать» (только exe, запущенные сверху) или «открывать» (ещё Store и сайты).
enum PickMode { close, open }

class PickResult {
  const PickResult(this.apps, this.sites);
  final List<PickApp> apps;
  final List<OpenEntry> sites;
}

Future<PickResult?> showAppPicker(BuildContext context, AppController c,
        {required PickMode mode, Set<String> taken = const {}}) =>
    showDialog<PickResult>(
        context: context, builder: (_) => AppPickerDialog(controller: c, mode: mode, taken: taken));

/// Адрес из поля ввода: без схемы добавляем https://. Ошибка -> null и текст ошибки.
({String? url, String? error}) normalizeSiteUrl(String raw) {
  var t = raw.trim();
  if (t.isEmpty) return (url: null, error: 'Введи адрес сайта');
  if (!t.contains('://')) t = 'https://$t';
  final bad = openUrlError(t);
  return bad == null ? (url: t, error: null) : (url: null, error: 'Адрес не подходит: $bad');
}

class AppPickerDialog extends StatefulWidget {
  const AppPickerDialog({super.key, required this.controller, required this.mode, this.taken = const {}});
  final AppController controller;
  final PickMode mode;

  /// Ключи [PickApp.key] уже выбранных программ — в списке их нет.
  final Set<String> taken;

  @override
  State<AppPickerDialog> createState() => _AppPickerDialogState();
}

class _AppPickerDialogState extends State<AppPickerDialog> {
  List<PickApp> _all = const [];
  List<PickApp> _shown = const [];
  final _chosen = <String, PickApp>{};
  final _sites = <OpenEntry>[];
  final _search = TextEditingController();
  bool _loading = true;

  bool get _open => widget.mode == PickMode.open;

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
    final c = widget.controller;
    final list = _open ? await c.openPickList(refresh: refresh) : await c.closePickList(refresh: refresh);
    if (!mounted) return;
    setState(() {
      _all = [for (final a in list) if (!widget.taken.contains(a.key)) a];
      _shown = searchPick(_all, _search.text);
      _loading = false;
    });
  }

  void _onSearch(String q) => setState(() => _shown = searchPick(_all, q));

  void _toggle(PickApp a, bool on) => setState(() => on ? _chosen[a.key] = a : _chosen.remove(a.key));

  Future<void> _addSite() async {
    final res = await showDialog<OpenEntry>(context: context, builder: (_) => const _SiteDialog());
    if (res != null && mounted && !_sites.any((s) => s.target == res.target)) setState(() => _sites.add(res));
  }

  Widget _letter(String name, {bool dim = false}) {
    final ch = name.trim().isEmpty ? '?' : name.trim().substring(0, 1).toUpperCase();
    return CircleAvatar(
      radius: 14,
      backgroundColor: dim ? Colors.white12 : Colors.white24,
      child: Text(ch, style: TextStyle(fontSize: 14, color: dim ? Colors.white38 : Colors.white)),
    );
  }

  Widget _row(PickApp a) {
    final launcher = !_open && isLauncherPath(a.path);
    final on = !launcher && _chosen.containsKey(a.key);
    const small = TextStyle(fontSize: 12, color: Colors.white54);
    return CheckboxListTile(
      key: ValueKey('pick-${a.key}'),
      dense: true,
      controlAffinity: ListTileControlAffinity.leading,
      value: on,
      onChanged: launcher ? null : (v) => _toggle(a, v ?? false),
      title: Row(children: [
        _letter(a.name, dim: launcher),
        const SizedBox(width: 10),
        Expanded(
            child: Text(a.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: launcher ? const TextStyle(color: Colors.white38) : null)),
        if (a.isStore) const Text('Store', style: small),
        if (a.running) const Text('запущена', style: TextStyle(fontSize: 12, color: Colors.lightGreenAccent)),
        if (a.running && launcher) const SizedBox(width: 8),
        if (launcher) const Text('нужен для игр', style: small),
      ]),
    );
  }

  Widget _siteRow(OpenEntry s) => ListTile(
        key: ValueKey('site-${s.target}'),
        dense: true,
        leading: const Icon(Icons.language, size: 28),
        title: Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(s.target, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: IconButton(
          tooltip: 'Убрать сайт',
          icon: const Icon(Icons.close),
          onPressed: () => setState(() => _sites.remove(s)),
        ),
      );

  int get _count => _chosen.length + _sites.length;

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
            Text(_open ? 'Выбери, что открывать' : 'Выбери, что закрывать',
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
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
                  : (_shown.isEmpty && _sites.isEmpty)
                      ? const Center(child: Text('Ничего не найдено'))
                      : ListView.builder(
                          key: const Key('pick-list'),
                          itemCount: _sites.length + _shown.length,
                          itemBuilder: (_, i) =>
                              i < _sites.length ? _siteRow(_sites[i]) : _row(_shown[i - _sites.length]),
                        ),
            ),
            const SizedBox(height: 8),
            Text(_open ? 'Приложения из Microsoft Store помечены «Store»' : 'Системные программы не показываются',
                style: const TextStyle(fontSize: 12, color: Colors.white54)),
            const SizedBox(height: 8),
            Row(children: [
              if (_open)
                TextButton.icon(
                  key: const Key('pick-site'),
                  onPressed: _addSite,
                  icon: const Icon(Icons.add),
                  label: const Text('Сайт'),
                ),
              const Spacer(),
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
              const SizedBox(width: 8),
              FilledButton(
                key: const Key('pick-done'),
                onPressed: _count == 0
                    ? null
                    : () => Navigator.pop(context, PickResult(_chosen.values.toList(), List.of(_sites))),
                child: Text('Готово ($_count)'),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// «Добавить сайт»: название и https-адрес.
class _SiteDialog extends StatefulWidget {
  const _SiteDialog();

  @override
  State<_SiteDialog> createState() => _SiteDialogState();
}

class _SiteDialogState extends State<_SiteDialog> {
  final _name = TextEditingController();
  final _url = TextEditingController();
  String? _err;

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    super.dispose();
  }

  void _ok() {
    final r = normalizeSiteUrl(_url.text);
    if (r.url == null) {
      setState(() => _err = r.error);
      return;
    }
    final host = Uri.parse(r.url!).host;
    Navigator.pop(
        context,
        OpenEntry(name: _name.text.trim().isEmpty ? host : _name.text.trim(), kind: OpenKind.url, target: r.url!));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Добавить сайт'),
        content: SizedBox(
          width: 380,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              key: const Key('site-name'),
              controller: _name,
              decoration: const InputDecoration(labelText: 'Название (например, TradingView)'),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('site-url'),
              controller: _url,
              keyboardType: TextInputType.url,
              onSubmitted: (_) => _ok(),
              decoration: InputDecoration(labelText: 'Адрес (https://…)', errorText: _err),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
          FilledButton(key: const Key('site-ok'), onPressed: _ok, child: const Text('Добавить')),
        ],
      );
}
