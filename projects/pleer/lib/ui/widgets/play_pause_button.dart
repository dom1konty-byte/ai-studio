import 'package:material_ui/material_ui.dart';

import 'press_scale.dart';

/// Значок play/pause, который плавно перетекает из одного в другой (250 мс).
class PlayPauseIcon extends StatefulWidget {
  const PlayPauseIcon({super.key, required this.playing, this.size = 32});

  final bool playing;
  final double size;

  @override
  State<PlayPauseIcon> createState() => _PlayPauseIconState();
}

class _PlayPauseIconState extends State<PlayPauseIcon> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
    value: widget.playing ? 1 : 0,
  );

  @override
  void didUpdateWidget(PlayPauseIcon old) {
    super.didUpdateWidget(old);
    if (widget.playing != old.playing) {
      widget.playing ? _c.forward() : _c.reverse();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedIcon(
        icon: AnimatedIcons.play_pause,
        progress: CurvedAnimation(parent: _c, curve: Curves.easeInOut),
        size: widget.size,
        color: Colors.white,
        semanticLabel: widget.playing ? 'Пауза' : 'Играть',
      );
}

/// Кнопка-значок 48x48 без фона.
class IconTapButton extends StatelessWidget {
  const IconTapButton({super.key, required this.icon, required this.onTap, this.tooltip, this.active = false, this.size = 28});

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final bool active;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = active ? Theme.of(context).colorScheme.primary : const Color(0xFFA9A6B0);
    return Semantics(
      button: true,
      label: tooltip,
      child: PressScale(
        onTap: onTap,
        child: SizedBox(width: 48, height: 48, child: Center(child: Icon(icon, size: size, color: color, weight: 300, fill: active ? 1 : 0))),
      ),
    );
  }
}
