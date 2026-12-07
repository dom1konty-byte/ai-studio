import 'package:material_ui/material_ui.dart';

import '../models/catalog.dart';
import '../theme.dart';

/// Ряд управления: громкость, устройство звука, блокировка, сон, выключение.
class ControlRow extends StatefulWidget {
  const ControlRow({
    super.key,
    required this.audio,
    required this.enabled,
    required this.onVolume,
    required this.onMute,
    required this.onNextDevice,
    required this.onLock,
    required this.onSleep,
    required this.onShutdown,
  });

  final AudioState audio;
  final bool enabled;
  final ValueChanged<int> onVolume;
  final VoidCallback onMute;
  final VoidCallback onNextDevice;
  final VoidCallback onLock;
  final VoidCallback onSleep;
  final VoidCallback onShutdown;

  @override
  State<ControlRow> createState() => _ControlRowState();
}

class _ControlRowState extends State<ControlRow> {
  double? _drag;
  DateTime _lastSent = DateTime.fromMillisecondsSinceEpoch(0);

  void _changed(double v) {
    setState(() => _drag = v);
    final now = DateTime.now();
    if (now.difference(_lastSent) > const Duration(milliseconds: 120)) {
      _lastSent = now;
      widget.onVolume(v.round());
    }
  }

  void _end(double v) {
    widget.onVolume(v.round());
    setState(() => _drag = null);
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.audio;
    final vol = _drag ?? a.volume.toDouble();
    final en = widget.enabled;
    return SizedBox(
      height: 56,
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Звук',
                    iconSize: 24,
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    onPressed: en ? widget.onMute : null,
                    icon: Icon(
                      a.muted
                          ? Icons.volume_off_outlined
                          : Icons.volume_up_outlined,
                      color: a.muted ? C.error : C.text,
                    ),
                  ),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        activeTrackColor: C.text,
                        inactiveTrackColor: C.track,
                        thumbColor: C.text,
                        trackHeight: 6,
                        overlayShape: SliderComponentShape.noOverlay,
                      ),
                      child: Slider(
                        value: vol.clamp(0, 100),
                        min: 0,
                        max: 100,
                        onChanged: en ? _changed : null,
                        onChangeEnd: en ? _end : null,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 36,
                    child: a.muted
                        ? const Icon(
                            Icons.volume_off_outlined,
                            size: 18,
                            color: C.error,
                          )
                        : Text(
                            '${vol.round()}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w300,
                              color: C.text,
                            ),
                          ),
                  ),
                  const SizedBox(width: 8),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: _Btn(
              onTap: en && a.devices.length > 1 ? widget.onNextDevice : null,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Звук идёт на',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10, color: C.muted),
                  ),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          a.currentName ?? '—',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14, color: C.text),
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(Icons.swap_horiz, size: 16, color: C.muted),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          _Small(
            icon: Icons.lock_outline,
            label: 'Блок',
            onTap: en ? widget.onLock : null,
          ),
          const SizedBox(width: 6),
          _Small(
            icon: Icons.nightlight_outlined,
            label: 'Сон',
            onTap: en ? widget.onSleep : null,
          ),
          const SizedBox(width: 6),
          _Small(
            icon: Icons.power_settings_new,
            label: 'Выкл',
            onTap: en ? widget.onShutdown : null,
            danger: true,
          ),
        ],
      ),
    );
  }
}

class _Btn extends StatelessWidget {
  const _Btn({required this.child, required this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: child,
        ),
      ),
    );
  }
}

class _Small extends StatelessWidget {
  const _Small({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final base = danger ? C.error : C.text;
    final color = onTap == null ? base.withValues(alpha: 0.4) : base;
    return SizedBox(
      width: 64,
      child: _Btn(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 24, color: color),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: color),
            ),
          ],
        ),
      ),
    );
  }
}
