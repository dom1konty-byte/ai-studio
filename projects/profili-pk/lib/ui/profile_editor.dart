import 'package:flutter/services.dart';
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../models/action_config.dart';
import '../models/group.dart';
import '../models/profile.dart';
import '../models/templates.dart';
import '../platform/apis.dart';
import '../platform/proc_match.dart' show normPath;
import '../platform/safe_paths.dart';
import '../state/app_controller.dart';
import '../state/cover_service.dart';
import '../platform/installed_apps.dart';
import 'app_picker_dialog.dart';
import 'cover_picker.dart';
import 'hotkey_field.dart';
import 'theme.dart';

/// Редактор профиля: название, значок, цвет, горячая клавиша, список действий.
class ProfileEditor extends StatefulWidget {
  const ProfileEditor({super.key, required this.controller, this.profile, this.groupId, this.defaultsOf});
  final AppController controller;

  /// Вкладка для нового профиля (его действия начинаются с общих настроек вкладки).
  final String? groupId;

  /// Не null = редактор «Общие для вкладки»: только список действий, без запуска.
  final Group? defaultsOf;

  /// null = новый профиль.
  final Profile? profile;

  @override
  State<ProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends State<ProfileEditor> {
  late final TextEditingController _name;
  late final TextEditingController _target;
  late final TextEditingController _gameExe;
  late String _icon;
  late int _color;
  late String _hotkey;
  late String _groupId;
  late final String _id;
  late final String _origCover;
  late String _cover;
  bool _coverBusy = false;
  String? _coverErr;
  bool _saved = false;

  bool _launchOn = false;
  bool _waitExit = true;
  bool _closeLauncher = true;
  bool _closeShared = true;
  String _gameFolder = '';
  LaunchKind? _origKind;
  String _origTarget = '';
  LaunchKind _kind = LaunchKind.exe;
  DisplayConfig? _display;
  PowerConfig? _power;
  List<AppEntry>? _close;
  bool _priority = false;
  AudioConfig? _audio;
  OpenAppsConfig? _openApps;
  bool _dnd = true;
  bool _heavy = false;

  String? _nameErr;
  String? _hotkeyErr;
  String? _launchErr;
  final _open = <String>{};

  AppController get c => widget.controller;
  Platforms get pl => c.platforms;
  bool get _isNew => widget.profile == null;
  bool get _defaultsMode => widget.defaultsOf != null;

  @override
  void initState() {
    super.initState();
    final pr = widget.profile;
    _id = pr?.id ?? c.newId();
    _origCover = pr?.cover ?? '';
    _cover = _origCover;
    _name = TextEditingController(text: pr?.name ?? '');
    _icon = pr?.icon ?? profileIcons.first;
    _color = pr?.color ?? profileColors.first;
    _hotkey = pr?.hotkey ?? '';
    _closeShared = pr?.closeShared ?? true;
    _groupId = pr != null
        ? c.groupOf(pr).id
        : (c.groupById(widget.groupId ?? '') ?? c.currentGroup).id;
    var tg = '';
    var ge = '';
    final List<ActionConfig>? src = pr?.actions ??
        (_defaultsMode
            ? widget.defaultsOf!.defaults
            : (c.groupById(_groupId)!.defaults.isEmpty ? null : c.groupById(_groupId)!.defaults));
    if (src != null) {
      _dnd = false;
      for (final a in src) {
        switch (a) {
          case LaunchConfig():
            _launchOn = true;
            _kind = a.kind;
            tg = a.target;
            ge = a.gameExe;
            _waitExit = a.waitExit;
            _closeLauncher = a.closeLauncher;
            _gameFolder = a.gameFolder;
            _origKind = a.kind;
            _origTarget = a.target;
          case DisplayConfig():
            _display = a;
          case PowerConfig():
            _power = a;
          case CloseAppsConfig():
            _close = [...a.apps];
          case PriorityConfig():
            _priority = a.high;
          case AudioConfig():
            _audio = a;
          case OpenAppsConfig():
            _openApps = OpenAppsConfig(apps: [...a.apps], closeAfter: a.closeAfter);
          case DndHintConfig():
            _dnd = true;
          case HeavyCloseConfig():
            _heavy = true;
        }
      }
    }
    _target = TextEditingController(text: tg);
    _gameExe = TextEditingController(text: ge);
    // Новая игра (вкладка «Игры»): Discord сразу в «Открыть вместе с игрой», его можно убрать.
    final g = c.groupById(_groupId);
    if (_isNew && !_defaultsMode && g != null && isGamesGroup(g)) unawaited(_prefillDiscord());
  }

  Future<void> _prefillDiscord() async {
    final d = await c.discordEntry();
    if (d == null || !mounted) return;
    setState(() {
      _openApps = openAppsWithDiscord(_openApps, d);
      _open.add('openApps');
    });
  }

  @override
  void dispose() {
    // Вышли без сохранения: новую картинку убираем (старая остаётся).
    if (!_saved && _cover.isNotEmpty && isTempCoverName(_cover)) {
      unawaited(c.removeCoverFile(_id, _cover));
    }
    _name.dispose();
    _target.dispose();
    _gameExe.dispose();
    super.dispose();
  }

  // ---------- сохранить ----------

  Future<void> _save() async {
    final name = _name.text.trim();
    String? launchErr;
    LaunchConfig? launch;
    if (_launchOn && !_defaultsMode) {
      final t = _target.text.trim();
      if (t.isEmpty) {
        launchErr = _kind == LaunchKind.steam
            ? 'Введи номер игры Steam'
            : _kind == LaunchKind.epic
                ? 'Введи id игры Epic'
                : 'Выбери файл для запуска';
      } else if ((_kind == LaunchKind.exe || _kind == LaunchKind.shortcut) && launchPathError(t) != null) {
        launchErr = launchPathError(t);
      } else {
        launch = LaunchConfig(
            kind: _kind, target: t, gameExe: _gameExe.text.trim(), gameFolder: _kind == _origKind && t == _origTarget ? _gameFolder : '', waitExit: _waitExit, closeLauncher: _closeLauncher);
      }
    }
    final hkErr = _defaultsMode ? null : c.hotkeyConflict(_hotkey, exceptProfileId: widget.profile?.id);
    final noName = name.isEmpty && !_defaultsMode;
    setState(() {
      _nameErr = noName ? 'Введи название' : null;
      _launchErr = launchErr;
      _hotkeyErr = hkErr;
      if (launchErr != null) _open.add('launch');
    });
    if (noName || launchErr != null || hkErr != null) return;
    final actions = <ActionConfig>[
      ?launch,
      ?_display,
      ?_power,
      if (_close != null) CloseAppsConfig(apps: _close!),
      if (_priority) const PriorityConfig(high: true),
      ?_audio,
      ?_openApps,
      if (_heavy) const HeavyCloseConfig(),
      if (_dnd) const DndHintConfig(),
    ];
    if (_defaultsMode) {
      await _saveDefaults(actions);
      return;
    }
    final base = Profile(
      groupId: _groupId,
      id: _id,
      cover: _cover,
      name: name,
      icon: _icon,
      color: _color,
      hotkey: _hotkey,
      actions: actions,
      closeShared: _closeShared,
      background: widget.profile?.background ?? '',
      accent: widget.profile?.accent ?? 0,
      pinned: widget.profile?.pinned ?? false,
    );
    _saved = true;
    var cover = _cover;
    if (isTempCoverName(cover)) {
      try {
        cover = await c.commitCover(_id, cover);
      } catch (_) {
        cover = _origCover;
      }
    }
    final prof = base.copyWith(cover: cover);
    if (_origCover.isNotEmpty && _origCover != cover) await c.removeCoverFile(_id, _origCover);
    await c.saveProfile(prof);
    if (cover.isEmpty) {
      unawaited(c.ensureCover(prof));
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _saveDefaults(List<ActionConfig> actions) async {
    final g = widget.defaultsOf!;
    final n = c.profilesIn(g.id).length;
    var apply = false;
    if (n > 0) {
      final r = await showDialog<bool>(
        context: context,
        builder: (dc) => AlertDialog(
          title: Text('Применить к $n ${plural(n, 'профилю', 'профилям', 'профилям')} вкладки?'),
          content: const Text('Да: у каждого профиля вкладки заменятся действия тех же типов (запуск не трогаем). '
              'Нет: общие настройки получат только новые профили.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dc), child: const Text('Отмена')),
            OutlinedButton(onPressed: () => Navigator.pop(dc, false), child: const Text('Нет')),
            FilledButton(onPressed: () => Navigator.pop(dc, true), child: const Text('Да')),
          ],
        ),
      );
      if (r == null) return;
      apply = r;
    }
    await c.saveGroupDefaults(g.id, actions, applyToProfiles: apply);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) => AlertDialog(
        title: const Text('Удалить профиль?'),
        content: Text('Профиль «${widget.profile!.name}» будет удалён.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(dc, true), child: const Text('Удалить')),
        ],
      ),
    );
    if (ok != true) return;
    await c.deleteProfile(widget.profile!.id);
    if (mounted) Navigator.of(context).pop();
  }

  // ---------- вёрстка ----------

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).pop(),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
              title: Text(_defaultsMode
                  ? 'Общие для «${widget.defaultsOf!.name}»'
                  : _isNew
                      ? 'Новый профиль'
                      : 'Изменить профиль')),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(padding: const EdgeInsets.fromLTRB(32, 8, 32, 24), children: [
                if (!_defaultsMode) ...[
                TextField(
                  controller: _name,
                  decoration: InputDecoration(labelText: 'Название', errorText: _nameErr),
                  maxLength: 40,
                ),
                const SizedBox(height: 8),
                const Text('Значок', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final e in profileIcons)
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => setState(() => _icon = e),
                      child: Container(
                        width: 44,
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: _icon == e ? Colors.white : Colors.white24, width: 2),
                        ),
                        child: Text(e, style: const TextStyle(fontSize: 22)),
                      ),
                    ),
                ]),
                const SizedBox(height: 16),
                const Text('Цвет', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Wrap(spacing: 12, runSpacing: 8, children: [
                  for (final col in profileColors)
                    Semantics(
                      button: true,
                      label: 'Цвет',
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => setState(() => _color = col),
                        child: Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Color(col),
                            border: Border.all(color: _color == col ? Colors.white : Colors.transparent, width: 3),
                          ),
                        ),
                      ),
                    ),
                ]),
                const SizedBox(height: 24),
                _coverBlock(),
                const SizedBox(height: 24),
                HotkeyField(
                  value: _hotkey,
                  error: _hotkeyErr ?? (widget.profile == null ? null : c.hotkeyErrors[widget.profile!.id]),
                  onChanged: (v) => setState(() {
                    _hotkey = v;
                    _hotkeyErr = null;
                  }),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  key: const Key('group-select'),
                  initialValue: _groupId,
                  decoration: const InputDecoration(labelText: 'Вкладка'),
                  items: [
                    for (final g in c.groups) DropdownMenuItem(value: g.id, child: Text('${g.icon} ${g.name}')),
                  ],
                  onChanged: (v) => setState(() => _groupId = v ?? _groupId),
                ),
                const SizedBox(height: 24),
                ] else
                  const Padding(
                    padding: EdgeInsets.only(bottom: 16),
                    child: Text(
                        'Эти действия копируются в каждый новый профиль вкладки. Запуск игры у каждого профиля свой.',
                        style: TextStyle(color: Colors.white70)),
                  ),
                const Text('Действия', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                if (!_defaultsMode) _launchCard(),
                _displayCard(),
                _powerCard(),
                _closeCard(),
                if (!_defaultsMode) _heavyCard(),
                _priorityCard(),
                _audioCard(),
                _openAppsCard(),
                _dndCard(),
                if (!_defaultsMode) _closeSharedSwitch(),
                const SizedBox(height: 24),
                Row(children: [
                  if (!_isNew && !_defaultsMode)
                    TextButton.icon(
                      onPressed: _delete,
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Удалить'),
                      style: TextButton.styleFrom(foregroundColor: errorColor, minimumSize: const Size(64, 48)),
                    ),
                  const Spacer(),
                  OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Отмена')),
                  const SizedBox(width: 12),
                  FilledButton(onPressed: _save, child: const Text('Сохранить')),
                ]),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  /// Строка действия: значок, название, значение, Switch; нажатие раскрывает настройки.
  Widget _card({
    required String id,
    required String icon,
    required String title,
    required String value,
    required bool on,
    required ValueChanged<bool> onToggle,
    required Widget body,
    String? error,
  }) {
    final open = _open.contains(id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: error != null ? const BorderSide(color: errorColor) : BorderSide.none,
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          InkWell(
            onTap: () => setState(() => open ? _open.remove(id) : _open.add(id)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(children: [
                Text(icon, style: const TextStyle(fontSize: 24)),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    Text(error ?? value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: error != null ? errorColor : Colors.white70)),
                  ]),
                ),
                Switch(value: on, onChanged: (v) {
                  onToggle(v);
                  setState(() {
                    if (v) _open.add(id);
                  });
                }),
                Icon(open ? Icons.expand_less : Icons.expand_more, color: Colors.white54),
              ]),
            ),
          ),
          if (open)
            Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), child: body),
        ]),
      ),
    );
  }

  // ---------- обложка ----------

  Future<void> _coverTask(Future<String?> Function() job) async {
    setState(() {
      _coverBusy = true;
      _coverErr = null;
    });
    try {
      final name = await job();
      if (name != null) {
        if (!mounted) {
          unawaited(c.removeCoverFile(_id, name));
        } else {
          final old = _cover;
          setState(() => _cover = name);
          if (isTempCoverName(old) && old != name) unawaited(c.removeCoverFile(_id, old));
        }
      }
    } on CoverException catch (e) {
      if (mounted) setState(() => _coverErr = e.message);
    } catch (_) {
      if (mounted) setState(() => _coverErr = 'Нет связи со Steam');
    } finally {
      if (mounted) setState(() => _coverBusy = false);
    }
  }

  Future<void> _coverFind() async {
    final q = _name.text.trim();
    if (q.isEmpty) {
      setState(() => _coverErr = 'Сначала введи название');
      return;
    }
    final hit = await showDialog<SteamHit>(
      context: context,
      builder: (_) => SteamPickDialog(controller: c, query: q),
    );
    if (hit == null) return;
    await _coverTask(() => c.setCoverFromSteam(_id, hit.id, temp: true));
  }

  Future<void> _coverFile() async {
    final path = await c.files?.pickFile(label: 'Картинка', extensions: const ['jpg', 'jpeg', 'png', 'webp']);
    if (path == null) return;
    await _coverTask(() => c.setCoverFromFile(_id, path, temp: true));
  }

  Widget _coverBlock() {
    final f = _cover.isEmpty ? null : c.covers.fileOf(_cover);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Обложка', style: TextStyle(fontWeight: FontWeight.w600)),
      const SizedBox(height: 8),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          key: const Key('cover-preview'),
          width: 80,
          height: 120,
          decoration: BoxDecoration(
            color: Colors.white10,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.white24),
          ),
          clipBehavior: Clip.antiAlias,
          child: f == null
              ? const Icon(Icons.image_outlined, color: Colors.white38)
              : Image.file(f,
                  cacheWidth: 160,
                  key: ValueKey('cp-${c.coverRev}'),
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined, color: Colors.white38)),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            OutlinedButton.icon(
              onPressed: _coverBusy ? null : _coverFind,
              icon: const Icon(Icons.search),
              label: const Text('Найти по названию'),
            ),
            OutlinedButton.icon(
              onPressed: _coverBusy ? null : _coverFile,
              icon: const Icon(Icons.folder_open),
              label: const Text('Выбрать файл…'),
            ),
            TextButton(
              onPressed: _coverBusy || _cover.isEmpty
                  ? null
                  : () {
                      if (isTempCoverName(_cover)) unawaited(c.removeCoverFile(_id, _cover));
                      setState(() => _cover = '');
                    },
              child: const Text('Убрать'),
            ),
            if (_coverBusy) const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
            if (_coverErr != null) Text(_coverErr!, style: const TextStyle(color: errorColor)),
          ]),
        ),
      ]),
    ]);
  }

  // ---------- запуск ----------

  Future<void> _pickTarget() async {
    final path = await c.files?.pickFile(
        label: 'Программа или ярлык', extensions: const ['exe', 'lnk', 'url']);
    if (path == null) return;
    setState(() {
      _target.text = path;
      _launchErr = null;
      _kind = path.toLowerCase().endsWith('.exe') ? LaunchKind.exe : LaunchKind.shortcut;
    });
  }

  Future<void> _pickGameExe() async {
    final path = await c.files?.pickFile(label: 'Программа', extensions: const ['exe']);
    if (path != null) setState(() => _gameExe.text = path);
  }

  Widget _launchCard() {
    final isFile = _kind == LaunchKind.exe || _kind == LaunchKind.shortcut;
    final t = _target.text.trim();
    return _card(
      id: 'launch',
      icon: '▶️',
      title: 'Запуск игры или программы',
      value: !_launchOn || t.isEmpty
          ? 'Выключено'
          : switch (_kind) {
              LaunchKind.steam => 'Steam, игра $t',
              LaunchKind.epic => 'Epic, $t',
              _ => p.windows.basename(t),
            },
      on: _launchOn,
      onToggle: (v) => setState(() {
        _launchOn = v;
        _launchErr = null;
      }),
      error: _launchErr,
      body: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SegmentedButton<LaunchKind>(
          segments: const [
            ButtonSegment(value: LaunchKind.exe, label: Text('Программа')),
            ButtonSegment(value: LaunchKind.shortcut, label: Text('Ярлык')),
            ButtonSegment(value: LaunchKind.steam, label: Text('Steam')),
            ButtonSegment(value: LaunchKind.epic, label: Text('Epic')),
          ],
          selected: {_kind},
          onSelectionChanged: (s) => setState(() => _kind = s.first),
        ),
        const SizedBox(height: 12),
        if (isFile)
          Row(children: [
            Expanded(
              child: TextField(
                controller: _target,
                onChanged: (_) => setState(() => _launchErr = null),
                decoration: const InputDecoration(labelText: 'Путь к exe или ярлыку'),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(onPressed: _pickTarget, child: const Text('Выбрать…')),
          ])
        else
          TextField(
            controller: _target,
            onChanged: (_) => setState(() => _launchErr = null),
            decoration: InputDecoration(
              labelText: _kind == LaunchKind.steam ? 'Номер игры Steam (appid)' : 'Id игры Epic',
              helperText: _kind == LaunchKind.steam
                  ? 'Число из адреса магазина: store.steampowered.com/app/НОМЕР'
                  : null,
            ),
          ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _gameExe,
              decoration: InputDecoration(
                labelText: 'Процесс игры (exe)',
                helperText: _kind == LaunchKind.exe
                    ? 'Не обязательно: программа следит за запущенным exe'
                    : _kind == LaunchKind.steam
                        ? 'Не обязательно: папку Steam найдёт сама'
                        : 'Нужен, чтобы вернуть настройки после выхода из игры',
                helperMaxLines: 2,
              ),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(onPressed: _pickGameExe, child: const Text('Выбрать…')),
        ]),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _waitExit,
          onChanged: (v) => setState(() => _waitExit = v ?? true),
          title: const Text('Вернуть всё после выхода из этой программы/игры'),
          subtitle: const Text('Выключи для Excel, браузера и т.п.: профиль останется до «Вернуть как было»'),
        ),
        if (_waitExit && (_kind == LaunchKind.steam || _kind == LaunchKind.epic))
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _closeLauncher,
            onChanged: (v) => setState(() => _closeLauncher = v ?? true),
            title: const Text('Закрыть Steam/Epic после игры, если он открылся ради неё'),
            subtitle: const Text('Если Steam/Epic уже был открыт до игры, он останется открытым'),
          ),
      ]),
    );
  }

  // ---------- экран ----------

  List<DisplayMode> _modes() {
    try {
      final dev = _display?.device.isNotEmpty == true ? _display!.device : pl.display.primaryDevice();
      if (dev == null) return const [];
      final m = [...pl.display.supported(dev)];
      m.sort((a, b) => b.width != a.width
          ? b.width.compareTo(a.width)
          : b.height != a.height
              ? b.height.compareTo(a.height)
              : b.hz.compareTo(a.hz));
      return m;
    } catch (_) {
      return const [];
    }
  }

  DisplayMode? _currentMode() {
    try {
      final dev = pl.display.primaryDevice();
      return dev == null ? null : pl.display.current(dev);
    } catch (_) {
      return null;
    }
  }

  Widget _displayCard() {
    final modes = _modes();
    final d = _display;
    return _card(
      id: 'display',
      icon: '🖥️',
      title: 'Разрешение и частота экрана',
      value: d == null ? 'Выключено' : '${d.mode}',
      on: d != null,
      onToggle: (v) => setState(() {
        if (!v) {
          _display = null;
        } else {
          final m = _currentMode() ?? (modes.isEmpty ? const DisplayMode(1920, 1080, 60) : modes.first);
          _display = DisplayConfig(width: m.width, height: m.height, hz: m.hz);
        }
      }),
      body: modes.isEmpty && d == null
          ? const Text('Список режимов монитора недоступен.')
          : DropdownButtonFormField<DisplayMode>(
              key: ValueKey('mode-${d?.mode}'),
              isExpanded: true,
              initialValue: d?.mode,
              decoration: const InputDecoration(labelText: 'Режим (только поддерживаемые монитором)'),
              items: [
                for (final m in {...modes, ?d?.mode}) DropdownMenuItem(value: m, child: Text('$m')),
              ],
              onChanged: d == null
                  ? null
                  : (m) {
                      if (m != null) {
                        setState(() => _display =
                            DisplayConfig(device: d.device, width: m.width, height: m.height, hz: m.hz));
                      }
                    },
            ),
    );
  }

  // ---------- питание ----------

  Widget _powerCard() {
    List<PowerScheme> schemes;
    String? active;
    try {
      schemes = pl.power.schemes();
      active = pl.power.activeScheme();
    } catch (_) {
      schemes = const [];
    }
    final g = _power?.guid;
    String name(String guid) => schemes.where((s) => s.guid == guid).firstOrNull?.name ?? guid;
    return _card(
      id: 'power',
      icon: '⚡',
      title: 'Схема питания',
      value: g == null ? 'Выключено' : name(g),
      on: g != null,
      onToggle: (v) => setState(() {
        if (!v) {
          _power = null;
        } else {
          final pick = schemes.where((s) => s.guid == highPerformanceGuid).firstOrNull?.guid ??
              active ??
              schemes.firstOrNull?.guid ??
              highPerformanceGuid;
          _power = PowerConfig(guid: pick);
        }
      }),
      body: schemes.isEmpty
          ? const Text('Схемы питания не найдены.')
          : DropdownButtonFormField<String>(
              key: ValueKey('power-$g'),
              isExpanded: true,
              initialValue: schemes.any((s) => s.guid == g) ? g : null,
              decoration: const InputDecoration(labelText: 'Схема'),
              items: [for (final s in schemes) DropdownMenuItem(value: s.guid, child: Text(s.name))],
              onChanged: g == null ? null : (v) => setState(() => _power = PowerConfig(guid: v!)),
            ),
    );
  }

  // ---------- закрыть программы ----------

  Future<void> _pickRunning() async {
    List<ProcInfo> procs;
    try {
      procs = await pl.process.list();
    } catch (_) {
      procs = const [];
    }
    final seen = <String>{};
    final list = <ProcInfo>[];
    for (final pr in procs) {
      final path = pr.path;
      if (path.isEmpty || path.toLowerCase().contains(r'\windows\')) continue;
      if (seen.add(path.toLowerCase())) list.add(pr);
    }
    list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (!mounted) return;
    final chosen = await showDialog<ProcInfo>(
      context: context,
      builder: (dc) => AlertDialog(
        title: const Text('Запущенные программы'),
        content: SizedBox(
          width: 480,
          height: 400,
          child: list.isEmpty
              ? const Text('Ничего не найдено. Выбери файл вручную.')
              : ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final pr = list[i];
                    return ListTile(
                      dense: true,
                      title: Text(pr.name),
                      subtitle: Text(pr.path, maxLines: 1, overflow: TextOverflow.ellipsis),
                      onTap: () => Navigator.pop(dc, pr),
                    );
                  },
                ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(dc), child: const Text('Отмена'))],
      ),
    );
    if (chosen != null) _addApp(chosen.path);
  }

  Future<void> _pickAppFile() async {
    final path = await c.files?.pickFile(label: 'Программа', extensions: const ['exe']);
    if (path != null) _addApp(path);
  }

  void _addApp(String path) {
    final cur = _close ?? [];
    if (cur.any((a) => a.exe.toLowerCase() == path.toLowerCase())) return;
    setState(() => _close = [...cur, AppEntry(exe: path)]);
  }

  Widget _closeSharedSwitch() {
    final n = c.settings.closeAll.length;
    return SwitchListTile(
      key: const Key('close-shared'),
      contentPadding: EdgeInsets.zero,
      title: const Text('Закрывать общий список'),
      subtitle: Text(n == 0
          ? 'Общий список программ задаётся в Настройках (сейчас пуст)'
          : 'Ещё $n ${plural(n, 'программа', 'программы', 'программ')} из Настроек'),
      value: _closeShared,
      onChanged: (v) => setState(() => _closeShared = v),
    );
  }

  Widget _closeCard() {
    final apps = _close;
    return _card(
      id: 'close',
      icon: '🧹',
      title: 'Закрыть программы',
      value: apps == null ? 'Выключено' : (apps.isEmpty ? 'Список пуст' : '${apps.length} шт.'),
      on: apps != null,
      onToggle: (v) => setState(() => _close = v ? [] : null),
      body: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Программы закрываются мягко, как кнопкой ✕. Несохранённое может потеряться. '
            'После возврата профиля они запустятся снова.',
            style: TextStyle(fontSize: 12, color: Colors.white70)),
        const SizedBox(height: 8),
        for (var i = 0; i < (apps?.length ?? 0); i++) _appRow(i, apps![i]),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton(onPressed: _pickRunning, child: const Text('Выбрать из запущенных')),
          OutlinedButton(onPressed: _pickAppFile, child: const Text('Выбрать файл…')),
        ]),
      ]),
    );
  }

  Widget _appRow(int i, AppEntry a) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
          child: Tooltip(
            message: a.exe,
            child: Text(p.windows.basename(a.exe), maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ),
        IconButton(
          tooltip: 'Убрать из списка',
          icon: const Icon(Icons.close),
          onPressed: () => setState(() => _close = [..._close!]..removeAt(i)),
        ),
      ]),
      CheckboxListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: const Text('Принудительно, если не закроется'),
        subtitle: a.force
            ? const Text('Внимание: всё несохранённое в этой программе пропадёт.',
                style: TextStyle(color: errorColor))
            : null,
        value: a.force,
        onChanged: (v) => setState(
            () => _close = [..._close!]..[i] = AppEntry(exe: a.exe, args: a.args, force: v ?? false)),
      ),
    ]);
  }

  // ---------- тяжёлые программы ----------

  Widget _heavyCard() => _card(
        id: 'heavy',
        icon: '📊',
        title: 'Закрыть тяжёлые программы перед игрой',
        value: _heavy ? 'Спрашивать перед игрой' : 'Выключено',
        on: _heavy,
        onToggle: (v) => setState(() => _heavy = v),
        body: const Text(
            'Перед запуском игры программа покажет, какие программы больше всего грузят память и процессор. '
            'Ты отмечаешь, что закрыть: они закрываются мягко, как кнопкой «×» (несохранённое может потеряться), '
            'и запускаются снова после «Вернуть как было». Ничего не закроется без твоего выбора. '
            'Работает только для профиля с игрой.',
            style: TextStyle(fontSize: 12, color: Colors.white70)),
      );

  // ---------- приоритет ----------

  Widget _priorityCard() => _card(
        id: 'priority',
        icon: '🚀',
        title: 'Приоритет игры «Высокий»',
        value: _priority ? 'Включено' : 'Выключено',
        on: _priority,
        onToggle: (v) => setState(() => _priority = v),
        body: const Text(
            'Игра получает больше процессорного времени. Выключено по умолчанию: '
            'некоторые античиты не любят чужие изменения процесса. Если доступ закрыт, '
            'программа просто пропустит этот шаг. Нужен процесс игры (exe или Steam).',
            style: TextStyle(fontSize: 12, color: Colors.white70)),
      );

  // ---------- звук ----------

  Widget _audioCard() {
    List<AudioDevice> devs;
    try {
      devs = pl.audio.devices();
    } catch (_) {
      devs = const [];
    }
    final a = _audio;
    return _card(
      id: 'audio',
      icon: '🔊',
      title: 'Звук',
      value: a == null
          ? 'Выключено'
          : [
              if (a.deviceId.isNotEmpty) devs.where((d) => d.id == a.deviceId).firstOrNull?.name ?? 'устройство',
              if (a.volume != null) 'громкость ${a.volume}%',
            ].join(' · ').ifEmpty('Ничего не меняется'),
      on: a != null,
      onToggle: (v) => setState(() => _audio = v ? const AudioConfig(volume: 50) : null),
      body: a == null
          ? const SizedBox.shrink()
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Устройство вывода', style: TextStyle(fontSize: 12, color: Colors.white70)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                _deviceButton('', 'Не менять', a),
                for (final d in devs) _deviceButton(d.id, d.name, a),
              ]),
              const SizedBox(height: 8),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Менять громкость'),
                value: a.volume != null,
                onChanged: (v) => setState(
                    () => _audio = AudioConfig(deviceId: a.deviceId, volume: v == true ? 50 : null, mute: a.mute)),
              ),
              if (a.volume != null)
                Row(children: [
                  Expanded(
                    child: Slider(
                      value: a.volume!.toDouble(),
                      min: 0,
                      max: 100,
                      divisions: 100,
                      label: '${a.volume}%',
                      onChanged: (v) => setState(
                          () => _audio = AudioConfig(deviceId: a.deviceId, volume: v.round(), mute: a.mute)),
                    ),
                  ),
                  SizedBox(width: 48, child: Text('${a.volume}%')),
                ]),
            ]),
    );
  }

  Widget _deviceButton(String id, String label, AudioConfig a) {
    final sel = a.deviceId == id;
    void pick() => setState(() => _audio = AudioConfig(deviceId: id, volume: a.volume, mute: a.mute));
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(120, 48)),
      textStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 15)),
    );
    final child = Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(id.isEmpty ? Icons.block : Icons.volume_up, size: 20),
      const SizedBox(width: 8),
      Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
    ]);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: sel
          ? FilledButton(key: ValueKey('dev-btn-$id'), style: style, onPressed: pick, child: child)
          : OutlinedButton(key: ValueKey('dev-btn-$id'), style: style, onPressed: pick, child: child),
    );
  }

  // ---------- открыть программы ----------

  Future<void> _addOpenApps() async {
    final cur = _openApps ?? const OpenAppsConfig();
    final taken = <String>{
      for (final e in cur.apps)
        if (e.kind == OpenKind.store) 'store:${e.target.toLowerCase()}' else if (e.kind == OpenKind.exe) normPath(e.target),
    };
    final r = await showAppPicker(context, c, mode: PickMode.open, taken: taken);
    if (r == null || !mounted) return;
    final add = [
      for (final a in r.apps) openEntryOf(InstalledApp(name: a.name, path: a.path, aumid: a.aumid)),
      ...r.sites,
    ];
    final list = [...cur.apps];
    for (final e in add) {
      if (!list.any((x) => x.kind == e.kind && x.target.toLowerCase() == e.target.toLowerCase())) list.add(e);
    }
    setState(() => _openApps = OpenAppsConfig(apps: list, closeAfter: cur.closeAfter));
  }

  Widget _openAppsCard() {
    final o = _openApps;
    return _card(
      id: 'openApps',
      icon: '🚀',
      title: 'Открыть программы',
      value: o == null ? 'Выключено' : (o.apps.isEmpty ? 'Список пуст' : '${o.apps.length} шт.'),
      on: o != null,
      onToggle: (v) => setState(() => _openApps = v ? const OpenAppsConfig() : null),
      body: o == null
          ? const SizedBox.shrink()
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Уже запущенные программы второй раз не открываются. Сайты откроются отдельным окном браузера и закроются по «Вернуть как было».',
                  style: TextStyle(fontSize: 12, color: Colors.white70)),
              if (o.apps.any((e) => e.kind == OpenKind.url))
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                      'Если сайты дублируются — в Chrome выключи «Продолжить с того же места» (Настройки → При запуске).',
                      key: Key('open-dup-hint'),
                      style: TextStyle(fontSize: 12, color: Colors.white70)),
                ),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (var i = 0; i < o.apps.length; i++)
                  InputChip(
                    key: ValueKey('open-chip-$i'),
                    avatar: Icon(o.apps[i].kind == OpenKind.url ? Icons.language : Icons.apps, size: 18),
                    label: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 260),
                      child: Text(o.apps[i].name.isEmpty ? o.apps[i].target : o.apps[i].name,
                          overflow: TextOverflow.ellipsis),
                    ),
                    onDeleted: () => setState(() => _openApps =
                        OpenAppsConfig(apps: [...o.apps]..removeAt(i), closeAfter: o.closeAfter)),
                  ),
                OutlinedButton.icon(
                  key: const Key('open-add'),
                  onPressed: _addOpenApps,
                  icon: const Icon(Icons.add),
                  label: const Text('Добавить программы'),
                ),
              ]),
              CheckboxListTile(
                key: const Key('open-close-after'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Закрыть их после «Вернуть как было»'),
                subtitle: const Text('Закрываются мягко все программы из списка, которые открыты в этот момент'),
                value: o.closeAfter,
                onChanged: (v) => setState(() => _openApps = OpenAppsConfig(apps: o.apps, closeAfter: v ?? false)),
              ),
            ]),
    );
  }

  // ---------- «Не беспокоить» ----------

  Widget _dndCard() => _card(
        id: 'dnd',
        icon: '🔕',
        title: 'Не беспокоить',
        value: _dnd ? 'Подсказка включена' : 'Выключено',
        on: _dnd,
        onToggle: (v) => setState(() => _dnd = v),
        body: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text(
              'Windows не даёт программам включать «Не беспокоить» и «Режим игры». '
              'Настрой правило «Во время игры» один раз в настройках Windows, дальше она сама.',
              style: TextStyle(fontSize: 12, color: Colors.white70)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton(
                onPressed: () => c.openSettingsPage('ms-settings:notifications'),
                child: const Text('Уведомления (Windows 11)')),
            OutlinedButton(
                onPressed: () => c.openSettingsPage('ms-settings:quiethours'),
                child: const Text('Фокусировка (Windows 10)')),
            OutlinedButton(
                onPressed: () => c.openSettingsPage('ms-settings:gaming-gamemode'),
                child: const Text('Режим игры')),
          ]),
        ]),
      );
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// Склонение: 1 игра, 2 игры, 5 игр.
String plural(int n, String one, String few, String many) {
  final m100 = n % 100;
  final m10 = n % 10;
  if (m100 >= 11 && m100 <= 14) return many;
  if (m10 == 1) return one;
  if (m10 >= 2 && m10 <= 4) return few;
  return many;
}
