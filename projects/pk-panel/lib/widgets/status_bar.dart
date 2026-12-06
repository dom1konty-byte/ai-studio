import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../services/battery.dart';
import '../services/connection.dart';
import '../theme.dart';

/// Строка состояния: часы и дата, заряд телефона, связь с ПК.
class PanelStatusBar extends StatefulWidget {
  const PanelStatusBar({
    super.key,
    required this.battery,
    required this.now,
    required this.pcName,
    required this.link,
    this.onMenu,
    this.loading = false,
  });

  final BatterySource battery;
  final DateTime Function() now;
  final String pcName;
  final LinkStatus link;
  final VoidCallback? onMenu;

  /// Тонкая линия прогресса под строкой (первое подключение).
  final bool loading;

  @override
  State<PanelStatusBar> createState() => _PanelStatusBarState();
}

class _PanelStatusBarState extends State<PanelStatusBar> {
  late DateTime _t = widget.now();
  Timer? _timer;
  StreamSubscription<PhoneBattery>? _sub;
  PhoneBattery _bat = const PhoneBattery();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final n = widget.now();
      if (n.minute != _t.minute || n.day != _t.day) setState(() => _t = n);
    });
    _sub = widget.battery.watch().listen((b) {
      if (mounted) setState(() => _bat = b);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final online = widget.link == LinkStatus.online;
    final connecting = widget.link == LinkStatus.connecting;
    final color = online ? C.ok : (connecting ? C.muted : C.error);
    final label = online ? '${widget.pcName} · на связи' : (connecting ? '${widget.pcName} · подключение…' : '${widget.pcName} · нет связи');
    return Material(
      color: C.bar,
      child: SizedBox(
        height: 30,
        child: Stack(
          children: [
            Row(
              children: [
                const SizedBox(width: 8),
                if (widget.onMenu != null)
                  Semantics(
                    button: true,
                    label: 'Меню',
                    child: InkWell(
                      onTap: widget.onMenu,
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        height: 26,
                        constraints: const BoxConstraints(minWidth: 72),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: C.tile, borderRadius: BorderRadius.circular(14)),
                        child: const Text('☰ Меню', style: TextStyle(fontSize: 12, color: C.text)),
                      ),
                    ),
                  ),
                const SizedBox(width: 8),
                Text(formatTime(_t), style: const TextStyle(fontSize: 18, color: C.text, fontWeight: FontWeight.w400)),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(formatDate(_t), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: C.muted)),
                ),
                const Spacer(),
                Text(
                  _bat.level == null ? 'Телефон —' : 'Телефон ${_bat.level}%',
                  style: const TextStyle(fontSize: 12, color: C.muted),
                ),
                if (_bat.charging) const Icon(Icons.bolt, size: 14, color: C.charging),
                const SizedBox(width: 10),
                Container(
                  height: 22,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(11)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!online)
                        Container(
                          width: 6,
                          height: 6,
                          margin: const EdgeInsets.only(right: 5),
                          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                        ),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 170),
                        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: color)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
              ],
            ),
            if (widget.loading)
              const Positioned(left: 0, right: 0, bottom: 0, child: LinearProgressIndicator(minHeight: 2, color: C.game, backgroundColor: C.track)),
          ],
        ),
      ),
    );
  }
}
