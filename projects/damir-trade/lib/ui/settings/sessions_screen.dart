import 'package:material_ui/material_ui.dart';

import '../../data/repos.dart';
import '../../logic/sessions.dart';
import '../../state/app_deps.dart';
import '../theme.dart';
import '../widgets/common.dart';

class SessionsScreen extends StatefulWidget {
  const SessionsScreen({super.key, required this.deps});
  final AppDeps deps;

  @override
  State<SessionsScreen> createState() => _SessionsScreenState();
}

class _SessionsScreenState extends State<SessionsScreen> {
  SessionBounds? _b;

  @override
  void initState() {
    super.initState();
    widget.deps.settings.loadBounds().then((b) {
      if (mounted) setState(() => _b = b);
    });
  }

  Future<int?> _pick(int current) async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    return t == null ? null : t.hour * 60 + t.minute;
  }

  Future<void> _change(
    SessionBounds Function(SessionBounds b, int v) apply,
    int current,
  ) async {
    final v = await _pick(current);
    final b = _b;
    if (v == null || b == null) return;
    final nb = apply(b, v);
    await widget.deps.settings.saveBounds(nb);
    if (mounted) setState(() => _b = nb);
  }

  Widget _row(
    String name,
    int start,
    int end,
    SessionBounds Function(SessionBounds, int) setStart,
    SessionBounds Function(SessionBounds, int) setEnd,
  ) {
    final c = context.dc;
    Widget time(int v, VoidCallback onTap) => OutlinedButton(
      onPressed: onTap,
      child: Text(formatHm(v), style: DisciploText.number(size: 18)),
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Row(
        children: [
          Expanded(child: Text(name)),
          time(start, () => _change(setStart, start)),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 6),
            child: Text('–'),
          ),
          time(end, () => _change(setEnd, end)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final b = _b;
    SessionBounds mk(
      SessionBounds o, {
      int? as,
      int? ae,
      int? ls,
      int? le,
      int? ns,
      int? ne,
    }) => SessionBounds(
      asiaStart: as ?? o.asiaStart,
      asiaEnd: ae ?? o.asiaEnd,
      londonStart: ls ?? o.londonStart,
      londonEnd: le ?? o.londonEnd,
      nyStart: ns ?? o.nyStart,
      nyEnd: ne ?? o.nyEnd,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Границы сессий')),
      body: Narrow(
        child: b == null
            ? const SizedBox.shrink()
            : ListView(
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Caption('Время UTC+5 (Алматы)'),
                  ),
                  _row(
                    'Азия',
                    b.asiaStart,
                    b.asiaEnd,
                    (o, v) => mk(o, as: v),
                    (o, v) => mk(o, ae: v),
                  ),
                  _row(
                    'Лондон',
                    b.londonStart,
                    b.londonEnd,
                    (o, v) => mk(o, ls: v),
                    (o, v) => mk(o, le: v),
                  ),
                  _row(
                    'Нью-Йорк',
                    b.nyStart,
                    b.nyEnd,
                    (o, v) => mk(o, ns: v),
                    (o, v) => mk(o, ne: v),
                  ),
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Caption(
                      'Если конец раньше начала, сессия идёт через полночь. Применяется к новым сделкам; у старых сессия не меняется.',
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
