import 'package:material_ui/material_ui.dart';

import '../models/studio.dart';
import '../state/panel_controller.dart';
import '../theme.dart';

/// «Студия»: сборки GitHub и ИИ-сессии с проектами. Только просмотр.
class StudioPage extends StatelessWidget {
  const StudioPage({super.key, required this.controller});

  final PanelController controller;

  @override
  Widget build(BuildContext context) {
    final s = controller.studio;
    final now = controller.now;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      child: Row(
        children: [
          Expanded(
            child: _Column(
              icon: Icons.merge_type,
              iconColor: C.game,
              title: 'GITHUB · СБОРКИ',
              child: _runs(s, now),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _Column(
              icon: Icons.auto_awesome,
              iconColor: C.program,
              title: 'ИИ-СЕССИИ И ПРОЕКТЫ',
              child: _sessions(s),
            ),
          ),
        ],
      ),
    );
  }

  Widget _runs(StudioState? s, DateTime now) {
    if (s == null) return const _Hint('Данных пока нет');
    if (!s.ghOk) {
      return Container(
        key: const Key('gh-error'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: C.dangerBg,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          'GitHub недоступен: ${s.ghError == null || s.ghError!.isEmpty ? 'причина неизвестна' : s.ghError}',
          maxLines: 6,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13, color: C.error),
        ),
      );
    }
    if (s.runs.isEmpty) return const _Hint('Сборок нет');
    return ListView.builder(
      itemCount: s.runs.length,
      itemBuilder: (context, i) {
        final r = s.runs[i];
        final (mark, color) = r.running
            ? (Icons.hourglass_top, C.program)
            : (r.success
                  ? (Icons.check, C.site)
                  : (r.failed
                        ? (Icons.close, C.error)
                        : (Icons.remove, C.muted)));
        final time = r.running
            ? ago(r.startedAt, now, suffix: false)
            : ago(r.updatedAt, now);
        return _Row(
          lead: Icon(mark, size: 18, color: color),
          title: r.project,
          subtitle: [
            r.name,
            if (r.branch.isNotEmpty) 'ветка ${r.branch}',
          ].where((e) => e.isNotEmpty).join(' · '),
          trailing: Text(
            time,
            style: const TextStyle(fontSize: 11, color: C.muted),
          ),
          last: i == s.runs.length - 1,
        );
      },
    );
  }

  Widget _sessions(StudioState? s) {
    if (s == null) return const _Hint('Данных пока нет');
    final names = {for (final p in s.projects) p.slug: p};
    final rows = <Widget>[];
    final withSession = <String>{};
    for (final x in s.sessions) {
      withSession.add(x.project);
      final p = names[x.project];
      final active = x.idleMinutes <= 1;
      rows.add(
        _Row(
          lead: Container(
            width: 8,
            height: 8,
            decoration: const BoxDecoration(
              color: C.ok,
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: C.ok, blurRadius: 6)],
            ),
          ),
          title: p?.name ?? x.project,
          subtitle: [
            x.whereLabel,
            x.title,
          ].where((e) => e.isNotEmpty).join(' · '),
          trailing: p?.waitingYes ?? false
              ? const _Tag('ждёт «да»')
              : (active
                    ? const _Tag('идёт')
                    : Text(
                        '${x.idleMinutes} мин назад',
                        style: const TextStyle(fontSize: 11, color: C.muted),
                      )),
        ),
      );
    }
    for (final p in s.projects) {
      if (withSession.contains(p.slug)) continue;
      rows.add(
        _Row(
          lead: const Icon(Icons.circle, size: 4, color: C.muted),
          title: p.name,
          subtitle: p.stage,
          trailing: p.waitingYes ? const _Tag('ждёт «да»') : null,
        ),
      );
    }
    if (rows.isEmpty) return const _Hint('Проектов нет');
    return ListView.builder(
      itemCount: rows.length,
      itemBuilder: (context, i) => rows[i],
    );
  }
}

class _Column extends StatelessWidget {
  const _Column({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.child,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
      decoration: BoxDecoration(
        color: C.tile,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: iconColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    letterSpacing: 0.8,
                    color: C.muted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.lead,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.last = false,
  });

  final Widget lead;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final bool last;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: BoxDecoration(
        border: last ? null : const Border(bottom: BorderSide(color: C.track)),
      ),
      child: Row(
        children: [
          SizedBox(width: 22, child: Center(child: lead)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, color: C.text),
                ),
                if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 10, color: C.muted),
                  ),
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: const Color(0xFF3A3118),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(text, style: const TextStyle(fontSize: 10, color: C.program)),
  );
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Text(text, style: const TextStyle(fontSize: 13, color: C.muted)),
  );
}
