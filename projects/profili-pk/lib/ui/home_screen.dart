import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/profile.dart';
import '../models/group.dart';
import '../state/app_controller.dart';
import 'backgrounds.dart';
import 'found_games_dialog.dart';
import 'heavy_dialog.dart';
import 'profile_editor.dart';
import 'hero_panel.dart';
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
  final _hover = ValueNotifier<String?>(null);
  final _insert = ValueNotifier<int?>(null);
  final _carouselKey = GlobalKey();
  String? _selectedId;
  Timer? _hintTimer;
  bool _hintOn = false;
  bool _hintSession = false;

  AppController get c => widget.controller;

  bool get _smooth => c.settings.smoothTransitions;

  @override
  void dispose() {
    _hintTimer?.cancel();
    _scroll.dispose();
    _hover.dispose();
    _insert.dispose();
    super.dispose();
  }

  /// Подсказка при первом наведении на карточку: всего 3 раза за всё время.
  void _maybeHint() {
    if (_hintSession || !c.hintDue) return;
    _hintSession = true;
    c.markHintShown();
    setState(() => _hintOn = true);
    _hintTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _hintOn = false);
    });
  }

  Future<void> _cardMenu(Profile p, Offset pos) async {
    final r = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(pos.dx, pos.dy, pos.dx, pos.dy),
      items: [
        PopupMenuItem(value: 'pin', child: Text(p.pinned ? '📌 Открепить' : '📌 Закрепить первой')),
        const PopupMenuItem(value: 'bg', child: Text('🖼 Сменить фон')),
        const PopupMenuItem(value: 'edit', child: Text('Изменить')),
      ],
    );
    if (!mounted) return;
    switch (r) {
      case 'pin':
        await c.togglePin(p.id);
      case 'bg':
        await showBackgroundDialog(context, c, p);
      case 'edit':
        _edit(p);
    }
  }

  /// Перетаскивание у края карусели прокручивает её.
  void _autoScroll(Offset global) {
    final box = _carouselKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !_scroll.hasClients) return;
    final x = box.globalToLocal(global).dx;
    final pos = _scroll.position;
    if (x < 56) {
      _scroll.jumpTo((pos.pixels - 16).clamp(0, pos.maxScrollExtent));
    } else if (x > box.size.width - 56) {
      _scroll.jumpTo((pos.pixels + 16).clamp(0, pos.maxScrollExtent));
    }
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

  /// Профиль в герое: под курсором, иначе выбранный, иначе активный (если он в этой вкладке), иначе первый.
  Profile? _shown(List<Profile> list) {
    Profile? find(String? id) => id == null ? null : list.where((p) => p.id == id).firstOrNull;
    return find(_hover.value) ?? find(_selectedId) ?? find(c.activeId) ?? list.firstOrNull;
  }

  // Уже включённый профиль: activate() сам поднимет окно сайтов.
  void _play(Profile p) => c.activate(p);

  String? _lastActive;

  @override
  Widget build(BuildContext context) {
    final ids = {for (final p in c.profiles) p.id};
    _slotKeys.removeWhere((id, _) => !ids.contains(id));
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
              // Включился (в т.ч. сам) другой профиль — показываем его.
              if (c.activeId != _lastActive) {
                _lastActive = c.activeId;
                if (_lastActive != null) _selectedId = _lastActive;
              }
              return Column(children: [
                UpdateBanner(controller: c),
                Expanded(
                  child: Row(children: [
                    ValueListenableBuilder<String?>(
                      valueListenable: _hover,
                      builder: (_, __, ___) => _sidebar(),
                    ),
                    Expanded(
                      child: Column(children: [
                        Expanded(child: _main()),
                        _statusBar(),
                      ]),
                    ),
                  ]),
                ),
              ]);
            },
          ),
        ),
      ),
    );
  }

  Widget _sidebar() {
    final cur = c.currentGroup;
    final activeGroup = c.activeId == null ? null : c.byId(c.activeId!);
    final activeGroupId = activeGroup == null ? null : c.groupOf(activeGroup).id;
    final shown = _shown(c.profilesIn(cur.id));
    final accent = shown == null ? null : c.accentOf(shown);
    return Container(
      width: 184,
      color: const Color(0xFF0B0B0F),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 12, 12),
          child: Text('Профили ПК',
              key: Key('app-title'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white60)),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.symmetric(horizontal: 8), children: [
            for (final g in c.groups)
              _TabChip(
                key: ValueKey('tab-${g.id}'),
                group: g,
                selected: g.id == cur.id,
                accent: g.id == cur.id ? accent : null,
                smooth: _smooth,
                dot: activeGroupId == g.id && g.id != cur.id,
                onTap: () => c.selectGroup(g.id),
                onMenu: (pos) => _tabMenu(g, pos),
              ),
            _TabChip(key: const Key('tab-add'), label: '+ Группа', onTap: _newGroup),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
          child: InkWell(
            key: const Key('open-settings'),
            borderRadius: BorderRadius.circular(8),
            onTap: _settings,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: const Row(children: [
                Icon(Icons.settings, size: 20, color: Colors.white70),
                SizedBox(width: 10),
                Expanded(
                  child: Text('Настройки',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: Colors.white70)),
                ),
              ]),
            ),
          ),
        ),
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

  Widget _main() {
    final g = c.currentGroup;
    final list = c.profilesIn(g.id);
    final games = isGamesGroup(g);
    final n = list.length;
    final count = games ? '$n ${plural(n, 'игра', 'игры', 'игр')}' : '$n ${plural(n, 'профиль', 'профиля', 'профилей')}';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: ValueListenableBuilder<String?>(
          valueListenable: _hover,
          builder: (context, _, __) {
            final p = _shown(list);
            return HeroPanel(
              key: const Key('hero'),
              profile: p,
              emptyText: games ? 'Здесь пока пусто. Добавь первую игру ниже.' : 'Здесь пока пусто. Добавь первый профиль ниже.',
              summary: p == null ? '' : profileSummary(p, c.platforms),
              active: p != null && c.activeId == p.id,
              busy: p != null && c.busyId == p.id,
              disabled: c.busy,
              problem: p == null ? null : c.problems[p.id],
              heroFile: p == null ? null : c.heroFile(p),
              logoFile: p == null ? null : c.logoFile(p),
              coverFile: p == null ? null : c.coverFile(p),
              rev: c.coverRev,
              background: p == null ? null : profileBackground(c, p),
              backgroundKey: p?.background ?? '',
              accent: p == null ? const Color(0xFF6EA8FF) : c.accentOf(p),
              fade: _smooth ? const Duration(milliseconds: 140) : Duration.zero,
              onBackground: p == null ? null : () => showBackgroundDialog(context, c, p),
              onPlay: () => p == null ? null : c.activate(p),
              onRevert: c.revert,
              onEdit: () => _edit(p),
              onHeavy: c.busy ? null : () => showHeavyManual(context, c),
            );
          },
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(32, 0, 24, 4),
        child: Row(children: [
          Expanded(
            child: Text('Вкладка «${g.name}»: $count',
                key: const Key('group-count'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 14, color: Colors.white60)),
          ),
          const SizedBox(width: 12),
          TextButton.icon(
            key: const Key('group-defaults'),
            onPressed: () => _groupDefaults(g),
            icon: const Icon(Icons.settings, size: 16),
            label: Text('Общие для «${g.name}»', maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ]),
      ),
      SizedBox(
        height: LibraryCard.height + 28,
        child: MouseRegion(
          key: const Key('carousel-region'),
          onExit: (_) => _hover.value = null,
          child: Stack(clipBehavior: Clip.none, children: [
            Scrollbar(
              controller: _scroll,
              thumbVisibility: true,
              child: ListView(
                key: _carouselKey,
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                padding: const EdgeInsets.fromLTRB(32, 0, 16, 16),
                children: [
                  for (final (i, p) in list.indexed) _slot(i, p, list),
                  AddCard(
                    key: const Key('add-tile'),
                    label: games ? 'Добавить игру' : 'Добавить',
                    onTap: games ? _addGame : () => _edit(null),
                  ),
                ],
              ),
            ),
            Positioned(
              right: 16,
              top: -30,
              child: IgnorePointer(
                child: AnimatedOpacity(
                  duration: _smooth ? const Duration(milliseconds: 150) : Duration.zero,
                  opacity: _hintOn ? 1 : 0,
                  child: Container(
                    key: const Key('drag-hint'),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(color: const Color(0xE61A1D26), borderRadius: BorderRadius.circular(16)),
                    child: const Text('Двойной клик — играть · перетащи, чтобы поменять место',
                        style: TextStyle(fontSize: 12, color: Colors.white70)),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ),
    ]);
  }

  Widget _card(Profile p, List<Profile> list, {bool lifted = false}) => LibraryCard(
        key: lifted ? null : ValueKey('card-${p.id}'),
        profile: p,
        summary: profileSummary(p, c.platforms),
        selected: _shown(list)?.id == p.id,
        active: c.activeId == p.id,
        hasProblem: c.problems[p.id] != null,
        coverFile: c.coverFile(p),
        rev: c.coverRev,
        accent: c.accentOf(p),
        background: profileBackground(c, p, cacheWidth: 400),
        smooth: _smooth,
        lifted: lifted,
        onHover: (inside) {
          // Выход с карточки не сбрасываем: в зазорах фон не мерцает.
          if (inside && !lifted) {
            _hover.value = p.id;
            _maybeHint();
          }
        },
        onSelect: () {
          if (_selectedId != p.id) setState(() => _selectedId = p.id);
        },
        onActivate: () {
          if (_selectedId != p.id) setState(() => _selectedId = p.id);
          if (c.problems[p.id] != null) {
            _edit(p);
          } else {
            _play(p);
          }
        },
        onEdit: () => _edit(p),
        onMenu: (pos) => _cardMenu(p, pos),
      );

  /// Карточка в карусели: перетаскивается, а на месте вставки светится полоса.
  Widget _slot(int i, Profile p, List<Profile> list) {
    final accent = c.accentOf(p);
    Widget bar() => Container(
          key: const Key('insert-bar'),
          width: 4,
          height: LibraryCard.height,
          decoration: BoxDecoration(
            color: accent,
            borderRadius: BorderRadius.circular(2),
            boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.8), blurRadius: 10, spreadRadius: 1)],
          ),
        );
    return Padding(
      key: _slotKeys.putIfAbsent(p.id, GlobalKey.new),
      padding: const EdgeInsets.only(right: 14),
      child: DragTarget<String>(
        onWillAcceptWithDetails: (d) => true,
        onMove: (d) {
          _autoScroll(d.offset);
          // Поверх карточки: левая половина — вставка перед ней, правая — после.
          final slotBox = _slotBox(p.id);
          if (slotBox == null) return;
          final local = slotBox.globalToLocal(d.offset);
          _insert.value = local.dx < LibraryCard.width / 2 ? i : i + 1;
        },
        onAcceptWithDetails: (d) {
          final at = _insert.value ?? i;
          _insert.value = null;
          c.moveProfile(d.data, at);
        },
        builder: (context, _, __) => Stack(clipBehavior: Clip.none, children: [
          Draggable<String>(
            data: p.id,
            dragAnchorStrategy: pointerDragAnchorStrategy,
            maxSimultaneousDrags: 1,
            onDragStarted: () => _insert.value = null,
            onDragEnd: (_) => _insert.value = null,
            feedback: Transform.translate(
              offset: const Offset(-LibraryCard.width / 2, -LibraryCard.height / 2),
              child: Material(
                color: Colors.transparent,
                child: Opacity(opacity: 0.95, child: _card(p, list, lifted: true)),
              ),
            ),
            childWhenDragging: Opacity(opacity: 0.3, child: _card(p, list)),
            child: _card(p, list),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: ValueListenableBuilder<int?>(
                valueListenable: _insert,
                builder: (_, at, __) => Stack(clipBehavior: Clip.none, children: [
                  if (at == i) Positioned(left: -9, top: 0, child: bar()),
                  if (at == i + 1 && i == list.length - 1) Positioned(right: -9, top: 0, child: bar()),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  RenderBox? _slotBox(String id) {
    final ctx = _slotKeys[id]?.currentContext;
    return ctx?.findRenderObject() as RenderBox?;
  }

  final _slotKeys = <String, GlobalKey>{};

  Color _statusAccent() {
    final sh = _shown(c.profilesIn(c.currentGroup.id));
    return sh == null ? const Color(0xFF6EA8FF) : c.accentOf(sh);
  }

  Widget _statusBar() {
    final auto = c.activeAutoRevert;
    return Container(
      height: 72,
      color: barColor,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Row(children: [
        if (c.isActive) ...[
          Container(
            width: 10,
            height: 10,
            decoration: const BoxDecoration(color: okColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                const TextSpan(text: 'Активен: '),
                TextSpan(text: c.activeName ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
                TextSpan(text: auto ? ' — вернётся после выхода из игры' : ' — действует, пока не нажмёшь «Вернуть»'),
              ]),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14),
            ),
          ),
        ] else if (c.scanning)
          const Expanded(
            child: Row(children: [
              SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
              SizedBox(width: 12),
              Text('Ищу программы…', style: TextStyle(fontSize: 14)),
            ]),
          )
        else
          const Expanded(child: Text('Профиль не включён', style: TextStyle(fontSize: 14, color: Colors.white54))),
        const SizedBox(width: 8),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: QuickSound(controller: c, accent: _statusAccent()),
          ),
        ),
        if (c.isActive) ...[
          const SizedBox(width: 12),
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

/// Вкладка слева: эмодзи + имя; правый клик или долгое нажатие открывает меню.
class _TabChip extends StatelessWidget {
  const _TabChip(
      {super.key, this.group, this.label, this.selected = false, this.dot = false, this.accent, this.smooth = true, required this.onTap, this.onMenu});
  final Group? group;
  final String? label;
  final bool selected;

  /// Акцент выбранного профиля (полоса слева у активной вкладки).
  final Color? accent;
  final bool smooth;

  /// Точка: активный профиль лежит в этой вкладке.
  final bool dot;
  final VoidCallback onTap;
  final void Function(Offset)? onMenu;

  @override
  Widget build(BuildContext context) {
    final col = accent ?? (group == null ? Colors.white54 : Color(group!.color));
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapUp: onMenu == null ? null : (d) => onMenu!(d.globalPosition),
      onLongPressStart: onMenu == null ? null : (d) => onMenu!(d.globalPosition),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: AnimatedContainer(
          duration: smooth ? const Duration(milliseconds: 140) : Duration.zero,
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFF1B2233) : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: Border(left: BorderSide(color: selected ? col : Colors.transparent, width: 4)),
          ),
          child: Row(children: [
            if (group != null) ...[Text(group!.icon, style: const TextStyle(fontSize: 18)), const SizedBox(width: 8)],
            Expanded(
              child: Text(group?.name ?? label ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? Colors.white : Colors.white70,
                  )),
            ),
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
