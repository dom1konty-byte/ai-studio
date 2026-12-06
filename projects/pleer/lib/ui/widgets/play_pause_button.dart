import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import 'press_scale.dart';

/// Значок play/pause, который перетекает из одного в другой (150 мс; с выключенными анимациями — сразу).
class PlayPauseIcon extends StatefulWidget {
  const PlayPauseIcon({super.key, required this.playing, this.size = 32, this.color = Colors.white});

  final bool playing;
  final double size;
  final Color color;

  @override
  State<PlayPauseIcon> createState() => _PlayPauseIconState();
}

class _PlayPauseIconState extends State<PlayPauseIcon> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 150),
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
        color: widget.color,
        semanticLabel: widget.playing ? 'Пауза' : 'Играть',
      );
}

/// Основная кнопка play/pause: белый круг, чёрный значок.
class PlayCircleButton extends StatelessWidget {
  const PlayCircleButton({super.key, required this.playing, required this.onTap, this.size = 56});

  final bool playing;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) => PressScale(
    heavy: true,
    onTap: onTap,
    child: Semantics(
      button: true,
      label: playing ? 'Пауза' : 'Играть',
      excludeSemantics: true,
      child: Container(
        width: size,
        height: size,
        decoration: const BoxDecoration(shape: BoxShape.circle, color: WolnaColors.text),
        child: Center(child: PlayPauseIcon(playing: playing, size: size / 2, color: WolnaColors.onLight)),
      ),
    ),
  );
}

/// Кнопка-значок 48x48 без фона.
class IconTapButton extends StatelessWidget {
  const IconTapButton({super.key, required this.icon, required this.onTap, this.tooltip, this.active = false, this.bright = false, this.size = 22});

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  /// Включено (перемешать, повтор, ♡): белый.
  final bool active;

  /// Главный значок (⏮ ⏭): белый всегда.
  final bool bright;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = active || bright ? WolnaColors.text : WolnaColors.textDim;
    return Semantics(
      button: true,
      label: tooltip,
      excludeSemantics: true,
      child: PressScale(
        onTap: onTap,
        child: SizedBox(width: 48, height: 48, child: Center(child: Icon(icon, size: size, color: color, weight: 200, fill: active ? 1 : 0))),
      ),
    );
  }
}
