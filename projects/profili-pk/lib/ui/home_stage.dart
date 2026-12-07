import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/profile.dart';
import 'theme.dart';

/// Фон выбранного профиля на весь экран: свой/встроенный → Steam hero → обложка → градиент.
/// Поверх — затемнение слева и снизу (читаемость текста), сверху чуть-чуть (читаемость групп).
class HeroBackdrop extends StatelessWidget {
  const HeroBackdrop({
    super.key,
    required this.profile,
    this.heroFile,
    this.coverFile,
    this.rev = 0,
    this.background,
    this.backgroundKey = '',
    this.fade = const Duration(milliseconds: 140),
  });

  /// null = во вкладке нет профилей.
  final Profile? profile;
  final File? heroFile;
  final File? coverFile;
  final int rev;

  /// Свой или встроенный фон (главнее фона Steam и обложки); null = нет.
  final Widget? background;

  /// Меняется вместе с фоном: нужен для кросс-фейда.
  final String backgroundKey;

  /// Длительность кросс-фейда; Duration.zero = без анимации.
  final Duration fade;

  @override
  Widget build(BuildContext context) {
    final p = profile;
    return ClipRect(
      child: Stack(fit: StackFit.expand, children: [
        const ColoredBox(color: bgColor),
        AnimatedSwitcher(
          duration: fade,
          layoutBuilder: (cur, prev) => Stack(fit: StackFit.expand, children: [...prev, ?cur]),
          child: KeyedSubtree(
            key: ValueKey('hero-bg-${p?.id}-$rev-${heroFile != null}-${coverFile != null}-$backgroundKey'),
            child: _background(p),
          ),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [Color(0xE60A0A0E), Color(0x660A0A0E), Color(0x000A0A0E)],
              stops: [0.0, 0.5, 0.9],
            ),
          ),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x66000000), Color(0x00000000), Color(0x00000000), Color(0xD9000000)],
              stops: [0.0, 0.2, 0.5, 1.0],
            ),
          ),
        ),
      ]),
    );
  }

  Widget _background(Profile? p) {
    final color = Color(p?.color ?? 0xFF3D7BFF);
    if (background != null) return background!;
    Widget gradient() => Stack(fit: StackFit.expand, children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: [color, Color.lerp(color, Colors.black, 0.75)!],
              ),
            ),
          ),
          if (p != null)
            Align(
              alignment: const Alignment(0.6, -0.1),
              child: Text(p.icon, style: TextStyle(fontSize: 220, color: Colors.white.withValues(alpha: 0.35))),
            ),
        ]);
    if (heroFile != null) {
      return RepaintBoundary(
        child: Image.file(
          heroFile!,
          key: ValueKey('hero-img-$rev'),
          cacheWidth: 1920,
          fit: BoxFit.cover,
          alignment: Alignment.centerRight,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => gradient(),
        ),
      );
    }
    if (coverFile != null) {
      // Заглушка: крошечная копия обложки, растянутая на всё поле (без размытия на лету).
      return RepaintBoundary(
        child: Stack(fit: StackFit.expand, children: [
          Image.file(
            coverFile!,
            key: ValueKey('hero-cover-$rev'),
            cacheWidth: 64,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => gradient(),
          ),
          const ColoredBox(color: Color(0x73000000)),
        ]),
      );
    }
    return gradient();
  }
}

/// Квадратная иконка профиля в ряду. Наведение выбирает, клик выбирает,
/// двойной клик или Enter включает. Выбранная — крупнее, с белой рамкой.
class ProfileSquare extends StatefulWidget {
  const ProfileSquare({
    super.key,
    required this.profile,
    required this.selected,
    required this.active,
    required this.hasProblem,
    this.coverFile,
    this.rev = 0,
    required this.onHover,
    required this.onSelect,
    required this.onActivate,
    this.onMenu,
    this.focusNode,
    this.background,
    this.smooth = true,
    this.lifted = false,
  });

  final Profile profile;
  final bool selected;
  final bool active;
  final bool hasProblem;
  final File? coverFile;
  final int rev;
  final ValueChanged<bool> onHover;
  final VoidCallback onSelect;
  final VoidCallback onActivate;

  /// Правый клик или долгое нажатие: меню профиля (позиция на экране).
  final void Function(Offset)? onMenu;
  final FocusNode? focusNode;

  /// Свой или встроенный фон (главнее обложки).
  final Widget? background;

  /// false = без анимаций.
  final bool smooth;

  /// Плитку «подняли» (перетаскивание).
  final bool lifted;

  static const size = 72.0;
  static const bigScale = 1.4;

  @override
  State<ProfileSquare> createState() => _ProfileSquareState();
}

class _ProfileSquareState extends State<ProfileSquare> {
  FocusNode? _own;
  DateTime _lastTap = DateTime.fromMillisecondsSinceEpoch(0);

  FocusNode get _focus => widget.focusNode ?? (_own ??= FocusNode());

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  void _tap() {
    _focus.requestFocus();
    final now = DateTime.now();
    final dbl = now.difference(_lastTap) < const Duration(milliseconds: 400);
    _lastTap = dbl ? DateTime.fromMillisecondsSinceEpoch(0) : now;
    widget.onSelect();
    if (dbl) widget.onActivate();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.profile;
    final color = Color(p.color);
    final big = widget.selected || widget.lifted;
    final dur = widget.smooth ? const Duration(milliseconds: 110) : Duration.zero;
    final border = widget.hasProblem ? errorColor : (widget.selected ? Colors.white : Colors.transparent);
    return Focus(
      focusNode: _focus,
      onFocusChange: (f) {
        if (f) widget.onSelect();
      },
      onKeyEvent: (_, e) {
        if (e is KeyDownEvent &&
            (e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter)) {
          widget.onActivate();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Semantics(
        button: true,
        label: p.name,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => widget.onHover(true),
          child: GestureDetector(
            onTap: _tap,
            onSecondaryTapUp: widget.onMenu == null ? null : (d) => widget.onMenu!(d.globalPosition),
            onLongPressStart: widget.onMenu == null ? null : (d) => widget.onMenu!(d.globalPosition),
            child: AnimatedScale(
              key: const Key('card-scale'),
              scale: big ? ProfileSquare.bigScale : 1.0,
              duration: dur,
              child: AnimatedContainer(
                duration: dur,
                width: ProfileSquare.size,
                height: ProfileSquare.size,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: border, width: 2.5),
                  boxShadow: big ? const [BoxShadow(color: Color(0x99000000), blurRadius: 18, offset: Offset(0, 8))] : const [],
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [color, Color.lerp(color, Colors.black, 0.7)!],
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(11),
                  child: Stack(fit: StackFit.expand, children: [
                    if (widget.background != null)
                      widget.background!
                    else if (widget.coverFile != null)
                      Image.file(
                        widget.coverFile!,
                        key: ValueKey('card-cover-${widget.rev}'),
                        cacheWidth: 200,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      ),
                    if (widget.coverFile == null || widget.background != null)
                      Center(child: Text(p.icon, style: const TextStyle(fontSize: 32, color: Colors.white))),
                    if (widget.active)
                      Positioned(
                        left: 5,
                        top: 5,
                        child: Container(
                          key: const Key('card-active'),
                          width: 10,
                          height: 10,
                          decoration: const BoxDecoration(color: okColor, shape: BoxShape.circle),
                        ),
                      ),
                    if (widget.hasProblem)
                      const Positioned(right: 3, bottom: 3, child: Icon(Icons.warning_amber, size: 16, color: errorColor)),
                    if (p.pinned)
                      const Positioned(key: Key('card-pin'), right: 3, top: 2, child: Text('📌', style: TextStyle(fontSize: 11))),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Последняя в ряду плитка «+» (пунктирная рамка).
class AddSquare extends StatelessWidget {
  const AddSquare({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Tooltip(
        message: label,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: onTap,
            child: CustomPaint(
              painter: _DashPainter(),
              child: const SizedBox(
                width: ProfileSquare.size,
                height: ProfileSquare.size,
                child: Icon(Icons.add, size: 30, color: Colors.white70),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DashPainter extends CustomPainter {
  @override
  bool shouldRepaint(_DashPainter old) => false;

  @override
  void paint(Canvas canvas, Size size) {
    final rr = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(14));
    canvas.drawRRect(rr, Paint()..color = const Color(0x66141A2B));
    final path = Path()..addRRect(rr.deflate(1));
    final paint = Paint()
      ..color = Colors.white38
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 10) {
        canvas.drawPath(m.extractPath(d, d + 5), paint);
      }
    }
  }
}
