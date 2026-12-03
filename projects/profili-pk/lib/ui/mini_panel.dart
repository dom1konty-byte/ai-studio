import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/profile.dart';
import '../platform/window_mode.dart';
import '../state/app_controller.dart';
import 'quick_sound.dart';
import 'theme.dart';

/// Мини-панель у часов (360×460): профили плитками, быстрый звук, «Вернуть как было».
class MiniPanel extends StatelessWidget {
  const MiniPanel({super.key, required this.controller, required this.mode});
  final AppController controller;
  final WindowMode mode;

  AppController get c => controller;


  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): mode.closeCompact},
      child: Focus(
        autofocus: true,
        child: Material(
          type: MaterialType.transparency,
          child: ListenableBuilder(
            listenable: c,
            builder: (context, _) => Container(
              key: const Key('mini-panel'),
              decoration: BoxDecoration(
                color: const Color(0xF2141420),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white12),
              ),
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  const Expanded(
                    child: Text('🖥 Профили ПК',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  ),
                  FilledButton.tonal(
                    key: const Key('mini-open'),
                    style: FilledButton.styleFrom(minimumSize: const Size(64, 40)),
                    onPressed: mode.openFull,
                    child: const Text('Открыть ↗'),
                  ),
                ]),
                const SizedBox(height: 12),
                Expanded(child: _grid()),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(fit: BoxFit.scaleDown, child: QuickSound(controller: c, accent: _accent())),
                ),
                const SizedBox(height: 10),
                FilledButton(
                  key: const Key('mini-revert'),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    minimumSize: const Size(64, 46),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: c.isActive && !c.busy ? c.revert : null,
                  child: const Text('Вернуть как было', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
                const SizedBox(height: 10),
                _status(),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Color _accent() {
    final id = c.activeId;
    final p = id == null ? null : c.byId(id);
    return p == null ? const Color(0xFF6EA8FF) : c.accentOf(p);
  }

  Widget _grid() {
    final list = [...c.profiles.where((p) => p.pinned), ...c.profiles.where((p) => !p.pinned)];
    if (list.isEmpty) {
      return const Center(child: Text('Профилей пока нет', style: TextStyle(color: Colors.white54)));
    }
    return GridView.count(
      key: const Key('mini-grid'),
      crossAxisCount: 3,
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: 104 / 92,
      padding: EdgeInsets.zero,
      children: [for (final p in list) _tile(p)],
    );
  }

  Widget _tile(Profile p) {
    final active = c.activeId == p.id;
    final accent = c.accentOf(p);
    final problem = c.problems[p.id];
    return InkWell(
      key: ValueKey('mini-tile-${p.id}'),
      borderRadius: BorderRadius.circular(12),
      onTap: c.busy
          ? null
          : () {
              if (problem != null) {
                c.showInfo('${p.name}: $problem');
                mode.openFull();
              } else if (!active) {
                c.activate(p);
              }
            },
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: const Color(0xFF22252F),
          gradient: active
              ? LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [const Color(0xFF22252F), accent.withValues(alpha: 0.35)])
              : null,
          border: Border.all(color: active ? accent : Colors.transparent, width: 2),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text(p.pinned ? '${p.icon}📌' : p.icon, style: const TextStyle(fontSize: 26)),
          const SizedBox(height: 4),
          Text(p.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, fontWeight: active ? FontWeight.w700 : FontWeight.w500)),
        ]),
      ),
    );
  }

  Widget _status() {
    return Row(children: [
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: c.isActive ? okColor : Colors.white30, shape: BoxShape.circle),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          c.isActive ? 'Активен: ${c.activeName ?? ''}' : 'Профиль не включён',
          key: const Key('mini-status'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13, color: c.isActive ? Colors.white : Colors.white54),
        ),
      ),
    ]);
  }
}
