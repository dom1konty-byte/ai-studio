import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../models/weather.dart';
import '../services/battery.dart';
import '../services/screen_awake.dart';
import '../state/panel_controller.dart';
import '../state/weather_controller.dart';
import '../theme.dart';

const _time = Color(0xFFD8D6D0);
const _dim = Color(0xFF6A6760);
const _date = Color(0xFF8E8A82);
const _value = Color(0xFFA8A49C);
const _playing = Color(0xFF55534E);

/// Режим «AMOLED-часы»: чёрный экран, крупные часы, одна строка показателей. Любое касание — выход.
/// Пока открыт — экран не гаснет; раз в минуту весь блок сдвигается на ±12 px (защита от выгорания).
class ClockOverlay extends StatefulWidget {
  const ClockOverlay({
    super.key,
    required this.panel,
    required this.weather,
    required this.city,
    required this.battery,
    required this.awake,
    required this.now,
    required this.onExit,
    this.keepAwake = false,
    this.random,
  });

  final PanelController panel;
  final WeatherController weather;
  final String Function() city;
  final BatterySource battery;
  final ScreenAwake awake;
  final DateTime Function() now;
  final VoidCallback onExit;

  /// Wakelock держит оболочка всё время (настройка «вместо сна — часы»): при выходе не снимать.
  final bool keepAwake;
  final Random? random;

  @override
  State<ClockOverlay> createState() => _ClockOverlayState();
}

class _ClockOverlayState extends State<ClockOverlay> {
  late DateTime _t = widget.now();
  late final Random _rnd = widget.random ?? Random();
  Timer? _timer;
  StreamSubscription<PhoneBattery>? _sub;
  int? _level;
  Offset _shift = Offset.zero;

  @override
  void initState() {
    super.initState();
    widget.awake.enable();
    widget.awake.dim();
    _sub = widget.battery.watch().listen((b) {
      if (mounted) setState(() => _level = b.level);
    });
    _schedule();
  }

  /// Таймер до начала следующей минуты.
  void _schedule() {
    final n = widget.now();
    final past = Duration(
      seconds: n.second,
      milliseconds: n.millisecond,
      microseconds: n.microsecond,
    );
    _timer = Timer(const Duration(minutes: 1) - past, _tick);
  }

  void _tick() {
    if (!mounted) return;
    setState(() {
      _t = widget.now();
      _shift = Offset(_rnd.nextInt(25) - 12.0, _rnd.nextInt(25) - 12.0);
    });
    _schedule();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _sub?.cancel();
    if (!widget.keepAwake) widget.awake.disable();
    widget.awake.undim();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => widget.onExit(),
      child: Semantics(
        label: 'Часы. Коснитесь, чтобы выйти',
        child: Material(
          // Material даёт нормальный стиль текста (без жёлтого подчёркивания «нет Material»).
          color: const Color(0xFF000000),
          child: ListenableBuilder(
            listenable: Listenable.merge([widget.panel, widget.weather]),
            builder: (context, _) => AnimatedContainer(
              duration: const Duration(seconds: 1),
              curve: Curves.easeInOut,
              transform: Matrix4.translationValues(_shift.dx, _shift.dy, 0),
              child: _content(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content() {
    final p = widget.panel;
    final w = widget.weather.weather;
    final stats = p.online ? p.stats : null;
    final m = p.media;
    final track =
        m != null && m.playing && (m.title.isNotEmpty || m.artist.isNotEmpty)
        ? [m.artist, m.title].where((e) => e.isNotEmpty).join(' — ')
        : null;
    const label = TextStyle(fontSize: 14, color: _dim);
    const val = TextStyle(fontSize: 14, color: _value);
    String pct(double v) => '${v.round()}%';
    final items = <Widget>[
      if (w != null)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(wmoIcon(w.code), size: 16, color: _dim),
            const SizedBox(width: 6),
            Text(formatTemp(w.temp), style: val),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                widget.city(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: label,
              ),
            ),
          ],
        ),
      if (stats?.cpuLoad != null)
        Text.rich(
          TextSpan(
            children: [
              const TextSpan(text: 'CPU ', style: label),
              TextSpan(text: pct(stats!.cpuLoad!), style: val),
            ],
          ),
        ),
      if (stats?.gpuLoad != null)
        Text.rich(
          TextSpan(
            children: [
              const TextSpan(text: 'GPU ', style: label),
              TextSpan(text: pct(stats!.gpuLoad!), style: val),
            ],
          ),
        ),
      if (_level != null)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.smartphone, size: 16, color: _dim),
            const SizedBox(width: 4),
            Text('$_level%', style: val),
          ],
        ),
    ];
    return Stack(
      children: [
        Positioned(
          left: 75,
          top: 35,
          right: 24,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: two(_t.hour)),
                    const TextSpan(
                      text: ':',
                      style: TextStyle(color: _dim),
                    ),
                    TextSpan(text: two(_t.minute)),
                  ],
                ),
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 132,
                  fontWeight: FontWeight.w200,
                  height: 1,
                  letterSpacing: -4,
                  color: _time,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                formatDate(_t),
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 16,
                  color: _date,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 22),
              Wrap(spacing: 22, runSpacing: 4, children: items),
            ],
          ),
        ),
        if (track != null)
          Positioned(
            right: 28,
            bottom: 22,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Text(
                '♪ $track',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: const TextStyle(fontSize: 12, color: _playing),
              ),
            ),
          ),
      ],
    );
  }
}
