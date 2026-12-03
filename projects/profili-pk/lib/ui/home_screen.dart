import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/accent.dart';
import '../models/group.dart';
import '../models/profile.dart';
import '../state/app_controller.dart';
import 'backgrounds.dart';
import 'found_games_dialog.dart';
import 'heavy_dialog.dart';
import 'home_stage.dart';
import 'keycap.dart';
import 'profile_editor.dart';
import 'quick_sound.dart';
import 'settings_screen.dart';
import 'summary.dart';
import 'theme.dart';
import 'update_ui.dart';

/// Главная в стиле «как PlayStation 5»: фон выбранного профиля на весь экран,
/// сверху группы и ряд квадратных иконок, слева снизу — крупное название и «Играть».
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
  final _moreKey = GlobalKey();
  final _screenFocus = FocusNode();
  final _slotKeys = <String, GlobalKey>{};
  final _nodes = <String, FocusNode>{};
  String? _selectedId;
  String? _lastActive;
  bool _offerChecked = false;

  AppController get c => widget.controller;

  bool get _smooth => c.settings.smoothTransitions;

  @override
  void dispose() {
    _scroll.dispose();
    _hover.dispose();
    _insert.dispose();
    _screenFocus.dispose();
    for (final n in _nodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  FocusNode _node(String id) => _nodes.putIfAbsent(id, FocusNode.new);

  /// Убрать узлы фокуса удалённых профилей (после кадра: старые плитки уже сняты).
  void _pruneNodes() {
    final ids = {for (final p in c.profiles) p.id};
    _slotKeys.removeWhere((id, _) => !ids.contains(id));
    final gone = [for (final id in _nodes.keys) if (!ids.contains(id)) id];
    if (gone.isEmpty) return;
    final dead = [for (final id in gone) _nodes.remove(id)!];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final n in dead) {
        n.dispose();
      }
    });
  }

  /// Профиль на сцене: под курсором, иначе выбранный, иначе активный (если он в этой группе), иначе первый.
  Profile? _shown(List<Profile> list) {
    Profile? find(String? id) => id == null ? null : list.where((p) => p.id == id).firstOrNull;
    return find(_hover.value) ?? find(_selectedId) ?? find(c.activeId) ?? list.firstOrNull;
  }

  void _select(String id) {
    if (_selectedId != id) setState(() => _selectedId = id);
  }

  /// Стрелки ←/→: выбрать соседний профиль группы.
  void _step(int d) {
    final list = c.profilesIn(c.currentGroup.id);
    final cur = _shown(list);
    if (cur == null) return;
    final i = list.indexWhere((p) => p.id == cur.id);
    final next = list[(i + d).clamp(0, list.length - 1)];
    _hover.value = null;
    setState(() => _selectedId = next.id);
    _node(next.id).requestFocus();
    final ctx = _slotKeys[next.id]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(ctx, alignment: 0.5, duration: _smooth ? const Duration(milliseconds: 120) : Duration.zero);
    }
  }

  void _activate(Profile p) {
    _select(p.id);
    if (c.problems[p.id] != null) {
      _edit(p);
    } else {
      c.activate(p);
    }
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight) {
      _step(k == LogicalKeyboardKey.arrowLeft ? -1 : 1);
      return KeyEventResult.handled;
    }
    if ((k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) && _screenFocus.hasPrimaryFocus) {
      final p = _shown(c.profilesIn(c.currentGroup.id));
      if (p != null && !c.busy) {
        _activate(p);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  Future<void> _profileMenu(Profile p, Offset pos) async {
    final r = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(pos.dx, pos.dy, pos.dx, pos.dy),
      items: [
        const PopupMenuItem(value: 'edit', child: Text('Изменить')),
        const PopupMenuItem(value: 'bg', child: Text('🖼 Сменить фон')),
        PopupMenuItem(value: 'pin', child: Text(p.pinned ? '📌 Открепить' : '📌 Закрепить первой')),
        const PopupMenuItem(value: 'delete', child: Text('Удалить')),
      ],
    );
    if (!mounted) return;
    switch (r) {
      case 'edit':
        _edit(p);
      case 'bg':
        await showBackgroundDialog(context, c, p);
      case 'pin':
        await c.togglePin(p.id);
      case 'delete':
        await _deleteProfile(p);
    }
  }

  Future<void> _deleteProfile(Profile p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) => AlertDialog(
        title: const Text('Удалить профиль?'),
        content: Text('Профиль «${p.name}» будет удалён.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(dc, true), child: const Text('Удалить')),
        ],
      ),
    );
    if (ok == true) await c.deleteProfile(p.id);
  }

  void _moreMenu(Profile p) {
    final box = _moreKey.currentContext?.findRenderObject() as RenderBox?;
    final pos = box == null ? const Offset(100, 300) : box.localToGlobal(Offset(0, box.size.height));
    _profileMenu(p, pos);
  }

  /// Перетаскивание у края ряда прокручивает его.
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

  /// «Добавить игру»: окно найденных игр; «Указать вручную» открывает редактор.
  Future<void> _addGame() async {
    final r = await showFoundGames(context, c);
    if (r == FoundGamesResult.manual && mounted) {
      _edit(null);
    }
  }

  /// Первое открытие пустой группы «Игры»: сразу предлагаем найденные игры.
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
    _pruneNodes();
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () => _edit(null),
        const SingleActivator(LogicalKeyboardKey.comma, control: true): _settings,
      },
      child: Focus(
        autofocus: true,
        focusNode: _screenFocus,
        onKeyEvent: _onKey,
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
                  child: ValueListenableBuilder<String?>(
                    valueListenable: _hover,
                    builder: (_, __, ___) => _stage(),
                  ),
                ),
              ]);
            },
          ),
        ),
      ),
    );
  }

  Widget _stage() {
    final g = c.currentGroup;
    final list = c.profilesIn(g.id);
    final p = _shown(list);
    final accent = p == null ? const Color(0xFF6EA8FF) : c.accentOf(p);
    final fade = _smooth ? const Duration(milliseconds: 140) : Duration.zero;
    return LayoutBuilder(builder: (context, box) {
      final pad = box.maxWidth < 1100 ? 32.0 : 56.0;
      final compact = box.maxWidth < 1100;
      return Stack(fit: StackFit.expand, children: [
        HeroBackdrop(
          key: const Key('hero'),
          profile: p,
          heroFile: p == null ? null : c.heroFile(p),
          coverFile: p == null ? null : c.coverFile(p),
          rev: c.coverRev,
          background: p == null ? null : profileBackground(c, p, cacheWidth: 1920),
          backgroundKey: p?.background ?? '',
          fade: fade,
        ),
        Padding(
          padding: const EdgeInsets.only(top: 24, bottom: 32),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: pad),
              child: Row(children: [
                Expanded(child: _groups(accent)),
                const SizedBox(width: 16),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.maxWidth * 0.62),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: _cluster(compact, accent),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: pad - 16),
              child: _tiles(g, list, p),
            ),
            Expanded(
              child: Padding(
                padding: EdgeInsets.fromLTRB(pad, 0, pad, 0),
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.bottomLeft,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: compact ? box.maxWidth - 2 * pad - 270 : 640),
                      child: p == null ? _empty(isGamesGroup(g)) : _info(p, accent),
                    ),
                  ),
                ),
              ),
            ),
          ]),
        ),
        Positioned(
          right: pad,
          bottom: 32,
          child: _bottomRight(compact),
        ),
      ]);
    });
  }

  /// Справа снизу: «Что съедает компьютер» и «Настройки»; в узком окне друг над другом.
  Widget _bottomRight(bool compact) {
    final heavy = _pill(const Key('home-heavy'), '📊 Что съедает компьютер', c.busy ? null : () => showHeavyManual(context, c));
    final settings = _pill(const Key('open-settings'), '⚙ Настройки', _settings);
    final scan = c.scanning
        ? const Row(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            SizedBox(width: 8),
            Text('Ищу программы…', style: TextStyle(fontSize: 13, color: Colors.white70)),
          ])
        : null;
    if (compact) {
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
        ?scan,
        if (scan != null) const SizedBox(height: 8),
        heavy,
        const SizedBox(height: 8),
        settings,
      ]);
    }
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (scan != null) ...[scan, const SizedBox(width: 16)],
      heavy,
      const SizedBox(width: 12),
      settings,
    ]);
  }

  Widget _pill(Key key, String label, VoidCallback? onTap) => FilledButton(
        key: key,
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xB3000000),
          foregroundColor: Colors.white,
          minimumSize: const Size(64, 44),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          shape: const StadiumBorder(side: BorderSide(color: Colors.white24)),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        ),
        onPressed: onTap,
        child: Text(label, maxLines: 1),
      );

  Widget _cluster(bool compact, Color accent) {
    final can = c.isActive && !c.busy;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      QuickSound(controller: c, accent: accent, compact: compact),
      SizedBox(width: compact ? 4 : 16),
      if (compact)
        IconButton.outlined(
          key: const Key('home-revert'),
          tooltip: 'Вернуть как было',
          style: IconButton.styleFrom(
            backgroundColor: const Color(0x66000000),
            side: BorderSide(color: can ? Colors.white54 : Colors.white12),
          ),
          onPressed: can ? c.revert : null,
          icon: const Text('↩', style: TextStyle(fontSize: 18, color: Colors.white)),
        )
      else
        OutlinedButton(
          key: const Key('home-revert'),
          style: OutlinedButton.styleFrom(
            backgroundColor: const Color(0x66000000),
            foregroundColor: Colors.white,
            minimumSize: const Size(64, 44),
            padding: const EdgeInsets.symmetric(horizontal: 18),
            shape: StadiumBorder(side: BorderSide(color: can ? Colors.white54 : Colors.white12)),
          ),
          onPressed: can ? c.revert : null,
          child: const Text('↩ Вернуть как было', maxLines: 1),
        ),
    ]);
  }

  // ---------- группы ----------

  Widget _groups(Color accent) {
    final cur = c.currentGroup;
    final activeP = c.activeId == null ? null : c.byId(c.activeId!);
    final activeGroupId = activeP == null ? null : c.groupOf(activeP).id;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        for (final g in c.groups)
          _GroupTab(
            key: ValueKey('tab-${g.id}'),
            label: g.name,
            selected: g.id == cur.id,
            accent: accent,
            smooth: _smooth,
            dot: activeGroupId == g.id && g.id != cur.id,
            onTap: () => c.selectGroup(g.id),
            onMenu: (pos) => _tabMenu(g, pos),
          ),
        _GroupTab(key: const Key('tab-add'), label: '+', tooltip: '+ Группа', accent: accent, smooth: _smooth, onTap: _newGroup),
      ]),
    );
  }

  Future<void> _tabMenu(Group g, Offset pos) async {
    final r = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(pos.dx, pos.dy, pos.dx, pos.dy),
      items: [
        const PopupMenuItem(value: 'rename', child: Text('Переименовать')),
        PopupMenuItem(value: 'defaults', child: Text('Общие для «${g.name}»')),
        const PopupMenuItem(value: 'delete', child: Text('Удалить')),
      ],
    );
    if (r == 'rename') await _renameGroup(g);
    if (r == 'defaults') _groupDefaults(g);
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

  // ---------- ряд иконок ----------

  Widget _tiles(Group g, List<Profile> list, Profile? shown) {
    final games = isGamesGroup(g);
    return SizedBox(
      height: 140,
      child: MouseRegion(
        key: const Key('carousel-region'),
        onExit: (_) => _hover.value = null,
        child: Scrollbar(
          controller: _scroll,
          child: ListView(
            key: _carouselKey,
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              for (final (i, p) in list.indexed) _slot(i, p, list, shown?.id == p.id),
              Padding(
                padding: const EdgeInsets.only(top: 15),
                child: Align(
                  alignment: Alignment.topLeft,
                  widthFactor: 1,
                  heightFactor: 1,
                  child: AddSquare(
                    key: const Key('add-tile'),
                    label: games ? 'Добавить игру' : 'Добавить',
                    onTap: games ? _addGame : () => _edit(null),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _square(Profile p, bool selected, {bool lifted = false}) => ProfileSquare(
        key: lifted ? null : ValueKey('card-${p.id}'),
        profile: p,
        selected: selected,
        active: c.activeId == p.id,
        hasProblem: c.problems[p.id] != null,
        coverFile: c.coverFile(p),
        rev: c.coverRev,
        background: profileBackground(c, p, cacheWidth: 200),
        smooth: _smooth,
        lifted: lifted,
        focusNode: lifted ? null : _node(p.id),
        onHover: (inside) {
          // Выход с плитки не сбрасываем: в зазорах фон не мерцает.
          if (inside && !lifted) _hover.value = p.id;
        },
        onSelect: () => _select(p.id),
        onActivate: () => _activate(p),
        onMenu: lifted ? null : (pos) => _profileMenu(p, pos),
      );

  /// Плитка в ряду: перетаскивается, на месте вставки светится полоса.
  Widget _slot(int i, Profile p, List<Profile> list, bool selected) {
    final accent = c.accentOf(p);
    const sz = ProfileSquare.size;
    Widget bar() => Container(
          key: const Key('insert-bar'),
          width: 4,
          height: sz,
          decoration: BoxDecoration(
            color: accent,
            borderRadius: BorderRadius.circular(2),
            boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.8), blurRadius: 10, spreadRadius: 1)],
          ),
        );
    return Padding(
      key: _slotKeys.putIfAbsent(p.id, GlobalKey.new),
      padding: const EdgeInsets.only(right: 20),
      child: SizedBox(
        width: sz,
        height: 140,
        child: DragTarget<String>(
          onWillAcceptWithDetails: (d) => true,
          onMove: (d) {
            _autoScroll(d.offset);
            // Поверх плитки: левая половина — вставка перед ней, правая — после.
            final box = _slotKeys[p.id]?.currentContext?.findRenderObject() as RenderBox?;
            if (box == null) return;
            _insert.value = box.globalToLocal(d.offset).dx < sz / 2 ? i : i + 1;
          },
          onAcceptWithDetails: (d) {
            final at = _insert.value ?? i;
            _insert.value = null;
            c.moveProfile(d.data, at);
          },
          builder: (context, _, __) => Stack(clipBehavior: Clip.none, children: [
            Positioned(
              left: 0,
              top: 15,
              width: sz,
              height: sz,
              child: Draggable<String>(
                data: p.id,
                dragAnchorStrategy: pointerDragAnchorStrategy,
                maxSimultaneousDrags: 1,
                onDragStarted: () => _insert.value = null,
                onDragEnd: (_) => _insert.value = null,
                feedback: Transform.translate(
                  offset: const Offset(-sz / 2, -sz / 2),
                  child: Material(
                    color: Colors.transparent,
                    child: Opacity(opacity: 0.95, child: _square(p, true, lifted: true)),
                  ),
                ),
                childWhenDragging: Opacity(opacity: 0.3, child: _square(p, selected)),
                child: _square(p, selected),
              ),
            ),
            if (selected)
              Positioned(
                left: -26,
                right: -26,
                top: 108,
                child: IgnorePointer(
                  child: Text(p.name,
                      key: const Key('tile-name'),
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white)),
                ),
              ),
            Positioned.fill(
              child: IgnorePointer(
                child: ValueListenableBuilder<int?>(
                  valueListenable: _insert,
                  builder: (_, at, __) => Stack(clipBehavior: Clip.none, children: [
                    if (at == i) Positioned(left: -12, top: 15, child: bar()),
                    if (at == i + 1 && i == list.length - 1) Positioned(right: -12, top: 15, child: bar()),
                  ]),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  // ---------- слева снизу ----------

  Widget _empty(bool games) => Text(
        games ? 'Здесь пока пусто. Добавь первую игру плиткой «+».' : 'Здесь пока пусто. Добавь первый профиль плиткой «+».',
        key: const Key('hero-empty'),
        style: const TextStyle(fontSize: 22, color: Colors.white70),
      );

  Widget _title(Profile p) {
    final title = Text(p.name,
        key: const Key('hero-title'),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 80, fontWeight: FontWeight.w800, color: Colors.white, height: 1.05));
    final logo = c.logoFile(p);
    if (logo == null) return title;
    return Semantics(
      label: p.name,
      child: Image.file(
        logo,
        key: ValueKey('hero-logo-${c.coverRev}'),
        height: 96,
        cacheHeight: 288,
        fit: BoxFit.contain,
        alignment: Alignment.centerLeft,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => title,
      ),
    );
  }

  Widget _info(Profile p, Color accent) {
    final active = c.activeId == p.id;
    final problem = c.problems[p.id];
    final hasProblem = problem != null;
    final busy = c.busyId == p.id;
    final String label;
    final VoidCallback? action;
    if (hasProblem) {
      label = 'Исправить';
      action = () => _edit(p);
    } else if (active) {
      label = '■ Вернуть как было';
      action = c.busy ? null : c.revert;
    } else {
      label = p.launch != null ? '▶ Играть' : '▶ Включить';
      action = c.busy ? null : () => c.activate(p);
    }
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (active)
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(color: okColor, borderRadius: BorderRadius.circular(12)),
          child: const Text('АКТИВЕН', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.black)),
        ),
      _title(p),
      const SizedBox(height: 8),
      Text(
        hasProblem ? problem : profileSummary(p, c.platforms),
        key: const Key('hero-summary'),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 18, color: hasProblem ? errorColor : Colors.white70),
      ),
      if (active && c.activeAutoRevert)
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text('Вернётся после выхода из игры', style: TextStyle(fontSize: 13, color: Colors.white54)),
        ),
      const SizedBox(height: 18),
      Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 12, runSpacing: 8, children: [
        DecoratedBox(
          key: const Key('hero-glow'),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(32),
            boxShadow: active || action == null
                ? null
                : [BoxShadow(color: accent.withValues(alpha: 0.55), blurRadius: 22, spreadRadius: 1)],
          ),
          child: FilledButton(
            key: Key(active ? 'hero-revert' : 'hero-play'),
            style: FilledButton.styleFrom(
              backgroundColor: active ? const Color(0xFF2A2A33) : accent,
              foregroundColor: active ? Colors.white : Color(onAccent(accent.toARGB32())),
              minimumSize: const Size(160, 56),
              padding: const EdgeInsets.symmetric(horizontal: 28),
              shape: StadiumBorder(side: BorderSide(color: active ? Colors.white24 : Colors.white.withValues(alpha: 0.85), width: 2)),
              textStyle: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            onPressed: action,
            child: busy
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 3))
                : Text(label),
          ),
        ),
        IconButton.outlined(
          key: _moreKey,
          tooltip: 'Ещё',
          style: IconButton.styleFrom(
            backgroundColor: const Color(0x80000000),
            side: const BorderSide(color: Colors.white38),
            fixedSize: const Size(56, 56),
          ),
          onPressed: () => _moreMenu(p),
          icon: const Text('…', key: Key('hero-more'), style: TextStyle(fontSize: 22, color: Colors.white, fontWeight: FontWeight.w800)),
        ),
        if (p.hotkey.isNotEmpty) Keycap(p.hotkey),
      ]),
    ]);
  }
}

/// Группа текстом: активная подчёркнута акцентом; правый клик или долгое нажатие открывает меню.
class _GroupTab extends StatefulWidget {
  const _GroupTab({
    super.key,
    required this.label,
    this.tooltip,
    this.selected = false,
    this.dot = false,
    required this.accent,
    this.smooth = true,
    required this.onTap,
    this.onMenu,
  });
  final String label;
  final String? tooltip;
  final bool selected;
  final Color accent;
  final bool smooth;

  /// Точка: активный профиль лежит в этой группе.
  final bool dot;
  final VoidCallback onTap;
  final void Function(Offset)? onMenu;

  @override
  State<_GroupTab> createState() => _GroupTabState();
}

class _GroupTabState extends State<_GroupTab> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final sel = widget.selected;
    final child = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onSecondaryTapUp: widget.onMenu == null ? null : (d) => widget.onMenu!(d.globalPosition),
        onLongPressStart: widget.onMenu == null ? null : (d) => widget.onMenu!(d.globalPosition),
        child: Padding(
          padding: const EdgeInsets.only(right: 28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const SizedBox(height: 8),
              Row(mainAxisSize: MainAxisSize.min, children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 200),
                  child: Text(widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                        color: sel ? Colors.white : (_hover ? Colors.white : Colors.white60),
                      )),
                ),
                if (widget.dot) ...[
                  const SizedBox(width: 6),
                  Container(
                    key: const Key('tab-dot'),
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(color: okColor, shape: BoxShape.circle),
                  ),
                ],
              ]),
              const SizedBox(height: 4),
              AnimatedContainer(
                duration: widget.smooth ? const Duration(milliseconds: 140) : Duration.zero,
                height: 3,
                width: sel ? 36 : 0,
                decoration: BoxDecoration(color: widget.accent, borderRadius: BorderRadius.circular(2)),
              ),
            ]),
          ),
        ),
      ),
    );
    return widget.tooltip == null ? child : Tooltip(message: widget.tooltip!, child: child);
  }
}
