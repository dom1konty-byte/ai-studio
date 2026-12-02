import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/profile.dart';
import '../models/templates.dart';
import '../state/app_controller.dart';
import 'profile_editor.dart';
import 'profile_tile.dart';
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
        builder: (_) => ProfileEditor(controller: c, profile: p),
      ));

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
            builder: (context, _) => Column(children: [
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
                  child: c.profiles.isEmpty ? _empty() : _library(),
                ),
              ),
              const SizedBox(height: 16),
              if (c.isActive) _statusBar(),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _library() {
    final tiles = <Widget>[
      for (final p in c.profiles)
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
            onTap: () => c.activate(p),
            onEdit: () => _edit(p),
          ),
        ),
      NewProfileTile(onTap: () => _edit(null)),
    ];
    return Scrollbar(
      controller: _scroll,
      thumbVisibility: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: ListView(controller: _scroll, scrollDirection: Axis.horizontal, children: tiles),
      ),
    );
  }

  // Пусто: три шаблона и «Новый профиль».
  Widget _empty() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Профилей нет. Начни с шаблона:', style: TextStyle(fontSize: 16, color: Colors.white70)),
      const SizedBox(height: 16),
      Expanded(
        child: ListView(scrollDirection: Axis.horizontal, children: [
          for (final t in profileTemplates())
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: ProfileTile(
                key: ValueKey(t.id),
                profile: t,
                summary: profileSummary(t, c.platforms),
                active: false,
                busy: false,
                disabled: false,
                onTap: () => c.addFromTemplate(t),
                onEdit: () => c.addFromTemplate(t),
              ),
            ),
          NewProfileTile(onTap: () => _edit(null)),
        ]),
      ),
      const SizedBox(height: 12),
    ]);
  }

  Widget _statusBar() {
    final auto = c.activeAutoRevert;
    return Container(
      height: 72,
      color: barColor,
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Row(children: [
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
        const SizedBox(width: 16),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black),
          onPressed: c.busy ? null : c.revert,
          child: const Text('Вернуть как было', style: TextStyle(fontWeight: FontWeight.w700)),
        ),
      ]),
    );
  }
}
