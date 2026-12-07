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
              child: _sessions(s, now),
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

  Widget _sessions(StudioState? s, DateTime now) {
    if (s == null) return const _Hint('Данных пока нет');
    final accounts = s.accounts;
    final showLimits = accounts != null && accounts.isNotEmpty;
    final multi = (accounts?.length ?? 0) > 1;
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
            if (multi && x.account.isNotEmpty) x.account,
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
    if (rows.isEmpty && !showLimits) return const _Hint('Проектов нет');
    // Лимиты и сессии прокручиваются вместе: на 740×360 всё не помещается.
    return ListView(
      children: [
        if (showLimits) LimitsBlock(accounts: accounts, now: now),
        if (rows.isEmpty)
          const SizedBox(height: 40, child: _Hint('Проектов нет')),
        ...rows,
      ],
    );
  }
}

/// «Лимиты Claude»: по строке на аккаунт, полоски «5 ч» и «неделя».
class LimitsBlock extends StatelessWidget {
  const LimitsBlock({super.key, required this.accounts, required this.now});

  final List<ClaudeAccount> accounts;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('limits'),
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.only(bottom: 6),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: C.track)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Лимиты Claude',
            style: TextStyle(fontSize: 11, color: C.muted, letterSpacing: 0.4),
          ),
          for (final a in accounts) _AccountRow(account: a),
        ],
      ),
    );
  }
}

class _AccountRow extends StatelessWidget {
  const _AccountRow({required this.account});
  final ClaudeAccount account;

  @override
  Widget build(BuildContext context) {
    final a = account;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            a.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, color: C.text),
          ),
          if (!a.ok)
            Text(
              a.problemText,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: C.muted),
            )
          else ...[
            if (a.fiveHour != null)
              LimitBar(
                label: '5 ч',
                window: a.fiveHour!,
                reset: resetLabel(a.fiveHour!.resetsAt, week: false),
              ),
            if (a.week != null)
              LimitBar(
                label: 'неделя',
                window: a.week!,
                reset: resetLabel(a.week!.resetsAt, week: true),
              ),
            if (a.weekModel != null)
              LimitBar(
                label: a.weekModel!.name.isEmpty ? 'модель' : a.weekModel!.name,
                window: a.weekModel!,
                reset: resetLabel(a.weekModel!.resetsAt, week: true),
              ),
            if (a.fiveHour == null && a.week == null && a.weekModel == null)
              const Text(
                'Лимиты недоступны',
                style: TextStyle(fontSize: 11, color: C.muted),
              ),
          ],
        ],
      ),
    );
  }
}

/// Цвет полоски: от 80% — красный.
Color limitColor(double used) => used >= 80 ? C.error : C.ok;

const _weekdays = ['пн', 'вт', 'ср', 'чт', 'пт', 'сб', 'вс'];

/// «сброс в 18:40» / «сброс пн 09:00» по местному времени; пусто, если времени нет.
String resetLabel(DateTime? t, {required bool week}) {
  if (t == null) return '';
  final l = t.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  final hm = '${two(l.hour)}:${two(l.minute)}';
  return week ? 'сброс ${_weekdays[l.weekday - 1]} $hm' : 'сброс в $hm';
}

class LimitBar extends StatelessWidget {
  const LimitBar({
    super.key,
    required this.label,
    required this.window,
    required this.reset,
  });

  final String label;
  final LimitWindow window;
  final String reset;

  @override
  Widget build(BuildContext context) {
    final u = window.used;
    final color = limitColor(u);
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(
        children: [
          SizedBox(
            width: 44,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 10, color: C.muted),
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: u / 100,
                minHeight: 6,
                color: color,
                backgroundColor: C.track,
              ),
            ),
          ),
          SizedBox(
            width: 34,
            child: Text(
              '${u.round()}%',
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 11, color: u >= 80 ? C.error : C.text),
            ),
          ),
          if (reset.isNotEmpty)
            SizedBox(
              width: 76,
              child: Text(
                reset,
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10, color: C.muted),
              ),
            ),
        ],
      ),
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
