import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/profile.dart';
import '../models/group.dart';
import '../state/app_controller.dart';
import 'found_games_dialog.dart';
import 'heavy_dialog.dart';
import 'profile_editor.dart';
import 'profile_tile.dart';
import 'quick_sound.dart';
import 'settings_screen.dart';
import 'update_ui.dart';
import 'summary.dart';
import 'theme.dart';

/// Главная: «Библиотека профилей».
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _scroll = ScrollController();

  AppController get c => widget.controller;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _edit(Profile? p) => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ProfileEditor(controller: c, profile: p, groupId: c.currentGroup.id),
      ));

  bool _offerChecked = false;

  /// «Добавить игру»: окно найденных игр; «Указать вручную» открывает старый редактор.
  Future<void> _addGame() async {
    final r = await showFoundGames(context, c);
    if (r == FoundGamesResult.manual && mounted) {
      _edit(null);
    }
  }

  /// Первое открытие пустой вкладки «Игры»: сразу предлагаем найденные игры.
  void _maybeOffer() {
    if (_offerChecked || !c.loaded || c.settings.gamesOffered) return;
    if (!isGamesGroup(c.currentGroup) || c.profilesIn(c.currentGroup.id).isNotEmpty) return;
    _offerChecked = true;
    c.markGamesOffered();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _addGame();
    });
  }

  void _settings() => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => SettingsScreen(controller: c)));

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () => _edit(null),
        const SingleActivator(LogicalKeyboardKey.comma, control: true): _settings,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: ListenableBuilder(
            listenable: c,
            builder: (context, _) {
              _maybeOffer();
              return Column(children: [
              UpdateBanner(controller: c),
              Padding(
                padding: const EdgeInsets.fromLTRB(32, 24, 32, 16),
                child: Row(children: [
                  const Expanded(
                    child: Text('Библиотека профилей',
                        style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: _settings,
                    icon: const Icon(Icons.settings, size: 20),
                    label: const Text('Настройки'),
                  ),
                ]),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: _library(),
                ),
              ),
              const SizedBox(height: 16),
              _statusBar(),
            ]);
            },
          ),
        ),
      ),
    );
  }

  Widget _tabs() {
    final cur = c.currentGroup;
    final activeGroup = c.activeId == null ? null : c.byId(c.activeId!);
    final activeGroupId = activeGroup == null ? null : c.groupOf(activeGroup).id;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        for (final g in c.groups)
          _TabChip(
            key: ValueKey('tab-${g.id}'),
            group: g,
            selected: g.id == cur.id,
            dot: activeGroupId == g.id && g.id != cur.id,
            onTap: () => c.selectGroup(g.id),
            onMenu: (pos) => _tabMenu(g, pos),
          ),
        _TabChip(key: const Key('tab-add'), label: '+', onTap: _newGroup),
      ]),
    );
  }

  Future<void> _tabMenu(Group g, Offset pos) async {
    final r = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(pos.dx, pos.dy, pos.dx, pos.dy),
      items: const [
        PopupMenuItem(value: 'rename', child: Text('Переименовать')),
        PopupMenuItem(value: 'delete', child: Text('Удалить')),
      ],
    );
    if (r == 'rename') await _renameGroup(g);
    if (r == 'delete') await _deleteGroup(g);
  }

  Future<void> _newGroup() async {
    final res = await _groupDialog(null);
    if (res == null) return;
    final g = await c.addGroup(res.name, res.icon, res.color);
    await c.selectGroup(g.id);
  }

  Future<void> _renameGroup(Group g) async {
    final res = await _groupDialog(g);
    if (res == null) return;
    await c.updateGroup(g.id, name: res.name, icon: res.icon, color: res.color);
  }

  Future<({String name, String icon, int color})?> _groupDialog(Group? g) {
    final name = TextEditingController(text: g?.name ?? '');
    var icon = g?.icon ?? profileIcons.first;
    var color = g?.color ?? profileColors.first;
    return showDialog<({String name, String icon, int color})>(
      context: context,
      builder: (dc) => StatefulBuilder(
        builder: (dc, setS) => AlertDialog(
          title: Text(g == null ? 'Новая вкладка' : 'Переименовать вкладку'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                TextField(
                  key: const Key('group-name'),
                  controller: name,
                  autofocus: true,
                  maxLength: 20,
                  decoration: const InputDecoration(labelText: 'Название'),
                  onChanged: (_) => setS(() {}),
                ),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final e in profileIcons)
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => setS(() => icon = e),
                      child: Container(
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: icon == e ? Colors.white : Colors.white24, width: 2),
                        ),
                        child: Text(e, style: const TextStyle(fontSize: 20)),
                      ),
                    ),
                ]),
                const SizedBox(height: 12),
                Wrap(spacing: 10, runSpacing: 8, children: [
                  for (final col in profileColors)
                    InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => setS(() => color = col),
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(col),
                          border: Border.all(color: color == col ? Colors.white : Colors.transparent, width: 3),
                        ),
                      ),
                    ),
                ]),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dc), child: const Text('Отмена')),
            FilledButton(
              onPressed: name.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(dc, (name: name.text.trim(), icon: icon, color: color)),
              child: const Text('Сохранить'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteGroup(Group g) async {
    if (c.groups.length < 2) {
      c.showInfo('Последнюю вкладку удалить нельзя');
      return;
    }
    final inside = c.profilesIn(g.id);
    if (inside.isEmpty) {
      await c.deleteGroup(g.id);
      return;
    }
    final others = c.groups.where((e) => e.id != g.id).toList();
    var target = others.first.id;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) => StatefulBuilder(
        builder: (dc, setS) => AlertDialog(
          title: Text('Вкладка «${g.name}» не пустая'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Профилей: ${inside.length}. Перенести их в другую вкладку и удалить эту?'),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: const Key('move-target'),
              initialValue: target,
              decoration: const InputDecoration(labelText: 'Перенести в'),
              items: [for (final o in others) DropdownMenuItem(value: o.id, child: Text('${o.icon} ${o.name}'))],
              onChanged: (v) => setS(() => target = v ?? target),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('Отмена')),
            FilledButton(onPressed: () => Navigator.pop(dc, true), child: const Text('Перенести и удалить')),
          ],
        ),
      ),
    );
    if (ok == true) {
      await c.deleteGroup(g.id, moveTo: target);
      await c.selectGroup(target);
    }
  }

  void _groupDefaults(Group g) => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ProfileEditor(controller: c, defaultsOf: g),
      ));

  Widget _library() {
    final g = c.currentGroup;
    final list = c.profilesIn(g.id);
    final games = isGamesGroup(g);
    final n = list.length;
    final count = games ? '$n ${plural(n, 'игра', 'игры', 'игр')}' : '$n ${plural(n, 'профиль', 'профиля', 'профилей')}';
    final tiles = <Widget>[
      for (final p in list)
        Padding(
          padding: const EdgeInsets.only(right: 16),
          child: ProfileTile(
            key: ValueKey(p.id),
            profile: p,
            summary: profileSummary(p, c.platforms),
            active: c.activeId == p.id,
            busy: c.busyId == p.id,
            disabled: c.busy,
            problem: c.problems[p.id],
            coverFile: c.coverFile(p),
            coverRev: c.coverRev,
            onTap: () => c.activate(p),
            onEdit: () => _edit(p),
          ),
        ),
      NewProfileTile(
        key: const Key('add-tile'),
        label: games ? 'Добавить игру' : 'Добавить',
        onTap: games ? _addGame : () => _edit(null),
      ),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _tabs(),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(children: [
          Expanded(
            child: Text('Вкладка «${g.name}»: $count',
                key: const Key('group-count'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16, color: Colors.white70)),
          ),
          const SizedBox(width: 12),
          OutlinedButton.icon(
            key: const Key('group-defaults'),
            onPressed: () => _groupDefaults(g),
            icon: const Icon(Icons.settings, size: 18),
            label: Text('Общие для «${g.name}»', maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ]),
      ),
      Expanded(
        child: Scrollbar(
          controller: _scroll,
          thumbVisibility: true,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: ListView(controller: _scroll, scrollDirection: Axis.horizontal, children: tiles),
          ),
        ),
      ),
    ]);
  }

  Widget _statusBar() {
    final auto = c.activeAutoRevert;
    return Container(
      height: 72,
      color: barColor,
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Row(children: [
        if (c.isActive) ...[
          Container(
            width: 10,
            height: 10,
            decoration: const BoxDecoration(color: okColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                const TextSpan(text: 'Активен: '),
                TextSpan(text: c.activeName ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
                TextSpan(text: auto ? ' — вернётся после выхода из игры' : ' — действует, пока не нажмёшь «Вернуть»'),
              ]),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16),
            ),
          ),
        ] else if (c.scanning)
          const Expanded(
            child: Row(children: [
              SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
              SizedBox(width: 12),
              Text('Ищу программы…', style: TextStyle(fontSize: 16)),
            ]),
          )
        else
          const Spacer(),
        QuickSound(controller: c),
        IconButton(
          key: const Key('home-heavy'),
          tooltip: 'Что съедает компьютер',
          onPressed: c.busy ? null : () => showHeavyManual(context, c),
          icon: const Text('📊', style: TextStyle(fontSize: 20)),
        ),
        if (c.isActive) ...[
          const SizedBox(width: 16),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black),
          onPressed: c.busy ? null : c.revert,
          child: const Text('Вернуть как было', style: TextStyle(fontWeight: FontWeight.w700)),
        ),
        ],
      ]),
    );
  }
}

/// Вкладка: эмодзи + имя; правый клик или долгое нажатие открывает меню.
class _TabChip extends StatelessWidget {
  const _TabChip({super.key, this.group, this.label, this.selected = false, this.dot = false, required this.onTap, this.onMenu});
  final Group? group;
  final String? label;
  final bool selected;

  /// Точка: активный профиль лежит в этой вкладке.
  final bool dot;
  final VoidCallback onTap;
  final void Function(Offset)? onMenu;

  @override
  Widget build(BuildContext context) {
    final col = group == null ? Colors.white54 : Color(group!.color);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapUp: onMenu == null ? null : (d) => onMenu!(d.globalPosition),
      onLongPressStart: onMenu == null ? null : (d) => onMenu!(d.globalPosition),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: selected ? col : Colors.transparent, width: 3)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (group != null) ...[Text(group!.icon, style: const TextStyle(fontSize: 18)), const SizedBox(width: 8)],
            Text(group?.name ?? label ?? '',
                style: TextStyle(
                  fontSize: label != null ? 22 : 16,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? Colors.white : Colors.white70,
                )),
            if (dot) ...[
              const SizedBox(width: 8),
              Container(
                key: const Key('tab-dot'),
                width: 8,
                height: 8,
                decoration: const BoxDecoration(color: okColor, shape: BoxShape.circle),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}
