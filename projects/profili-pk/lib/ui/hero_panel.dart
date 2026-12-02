import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/profile.dart';
import 'keycap.dart';
import 'theme.dart';

/// Крупный «герой» главного экрана: фон выбранной игры/профиля, название или логотип,
/// сводка, кнопка «Играть»/«Включить»/«Вернуть как было».
class HeroPanel extends StatelessWidget {
  const HeroPanel({
    super.key,
    required this.profile,
    required this.emptyText,
    required this.summary,
    required this.active,
    required this.busy,
    required this.disabled,
    this.problem,
    this.heroFile,
    this.logoFile,
    this.coverFile,
    this.rev = 0,
    required this.onPlay,
    required this.onRevert,
    required this.onEdit,
    required this.onHeavy,
  });

  /// null = во вкладке нет профилей.
  final Profile? profile;
  final String emptyText;
  final String summary;
  final bool active;
  final bool busy;
  final bool disabled;
  final String? problem;
  final File? heroFile;
  final File? logoFile;
  final File? coverFile;
  final int rev;
  final VoidCallback onPlay;
  final VoidCallback onRevert;
  final VoidCallback onEdit;
  final VoidCallback? onHeavy;

  static const fade = Duration(milliseconds: 120);

  @override
  Widget build(BuildContext context) {
    final p = profile;
    return ClipRect(
      child: Stack(fit: StackFit.expand, children: [
        AnimatedSwitcher(
          duration: fade,
          layoutBuilder: (cur, prev) => Stack(fit: StackFit.expand, children: [...prev, ?cur]),
          child: KeyedSubtree(
            key: ValueKey('hero-bg-${p?.id}-$rev-${heroFile != null}-${coverFile != null}'),
            child: _background(p),
          ),
        ),
        // Затемнение слева (под текст) и снизу (плавный переход к карусели).
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [Color(0xCC0A0A0E), Color(0x330A0A0E), Color(0x000A0A0E)],
              stops: [0.0, 0.55, 1.0],
            ),
          ),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x00101014), Color(0x00101014), bgColor],
              stops: [0.0, 0.6, 1.0],
            ),
          ),
        ),
        Positioned(
          right: 16,
          top: 16,
          child: FilledButton.tonalIcon(
            key: const Key('home-heavy'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xAA16161C),
              foregroundColor: Colors.white,
              minimumSize: const Size(64, 40),
            ),
            onPressed: onHeavy,
            icon: const Text('📊', style: TextStyle(fontSize: 16)),
            label: const Text('Что съедает компьютер'),
          ),
        ),
        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(32, 56, 32, 8),
            child: Align(
              alignment: Alignment.bottomLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.bottomLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: p == null ? _empty() : _content(p),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _empty() => Text(emptyText,
      key: const Key('hero-empty'), style: const TextStyle(fontSize: 22, color: Colors.white70));

  Widget _background(Profile? p) {
    final color = Color(p?.color ?? 0xFF3D7BFF);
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
              alignment: const Alignment(0.75, -0.2),
              child: Text(p.icon, style: TextStyle(fontSize: 180, color: Colors.white.withValues(alpha: 0.35))),
            ),
        ]);
    if (heroFile != null) {
      return RepaintBoundary(
        child: Image.file(
          heroFile!,
          key: ValueKey('hero-img-$rev'),
          cacheWidth: 1280,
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

  Widget _title(Profile p) {
    final title = Text(p.name,
        key: const Key('hero-title'),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 52, fontWeight: FontWeight.w800, color: Colors.white, height: 1.05));
    if (logoFile == null) return title;
    return Semantics(
      label: p.name,
      child: Image.file(
        logoFile!,
        key: ValueKey('hero-logo-$rev'),
        height: 88,
        cacheHeight: 264,
        fit: BoxFit.contain,
        alignment: Alignment.centerLeft,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => title,
      ),
    );
  }

  Widget _content(Profile p) {
    final isGame = p.launch != null;
    final hasProblem = problem != null;
    final String label;
    final VoidCallback? action;
    if (hasProblem) {
      label = 'Исправить';
      action = onEdit;
    } else if (active) {
      label = '■ Вернуть как было';
      action = disabled ? null : onRevert;
    } else {
      label = isGame ? '▶ Играть' : '▶ Включить';
      action = disabled ? null : onPlay;
    }
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (active)
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(color: okColor, borderRadius: BorderRadius.circular(12)),
          child: const Text('АКТИВЕН',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.black)),
        ),
      _title(p),
      const SizedBox(height: 8),
      Text(
        hasProblem ? problem! : summary,
        key: const Key('hero-summary'),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 16, color: hasProblem ? errorColor : Colors.white70),
      ),
      const SizedBox(height: 16),
      Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 14, runSpacing: 8, children: [
        FilledButton(
          key: Key(active ? 'hero-revert' : 'hero-play'),
          style: FilledButton.styleFrom(
            backgroundColor: active ? const Color(0xFF2A2A33) : Colors.white,
            foregroundColor: active ? Colors.white : Colors.black,
            minimumSize: const Size(180, 56),
            padding: const EdgeInsets.symmetric(horizontal: 28),
            shape: const StadiumBorder(),
            textStyle: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          onPressed: action,
          child: busy
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 3))
              : Text(label),
        ),
        if (p.hotkey.isNotEmpty) Keycap(p.hotkey),
        IconButton(
          key: const Key('hero-edit'),
          tooltip: 'Изменить профиль',
          icon: const Icon(Icons.edit_outlined, color: Colors.white70),
          onPressed: onEdit,
        ),
      ]),
    ]);
  }
}

/// Карточка профиля в карусели. Наведение показывает профиль в герое, клик выбирает,
/// двойной клик или Enter включает.
class LibraryCard extends StatefulWidget {
  const LibraryCard({
    super.key,
    required this.profile,
    required this.summary,
    required this.selected,
    required this.active,
    required this.hasProblem,
    this.coverFile,
    this.rev = 0,
    required this.onHover,
    required this.onSelect,
    required this.onActivate,
    required this.onEdit,
  });

  final Profile profile;
  final String summary;
  final bool selected;
  final bool active;
  final bool hasProblem;
  final File? coverFile;
  final int rev;
  final ValueChanged<bool> onHover;
  final VoidCallback onSelect;
  final VoidCallback onActivate;
  final VoidCallback onEdit;

  static const width = 156.0;
  static const height = 136.0;

  @override
  State<LibraryCard> createState() => _LibraryCardState();
}

class _LibraryCardState extends State<LibraryCard> {
  final _focus = FocusNode();
  DateTime _lastTap = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void dispose() {
    _focus.dispose();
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
    final border = widget.hasProblem
        ? errorColor
        : widget.selected
            ? const Color(0xFF6EA8FF)
            : Colors.transparent;
    return Focus(
      focusNode: _focus,
      onFocusChange: (f) {
        if (f) {
          widget.onSelect();
          Scrollable.ensureVisible(context, alignment: 0.5, duration: const Duration(milliseconds: 100));
        }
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
          onExit: (_) => widget.onHover(false),
          child: GestureDetector(
            onTap: _tap,
            onSecondaryTap: widget.onEdit,
            child: Container(
              width: LibraryCard.width,
              height: LibraryCard.height,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: border, width: 3),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [color, Color.lerp(color, Colors.black, 0.7)!],
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: Stack(fit: StackFit.expand, children: [
                  if (widget.coverFile != null)
                    Image.file(
                      widget.coverFile!,
                      key: ValueKey('card-cover-${widget.rev}'),
                      cacheWidth: 400,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    ),
                  if (widget.coverFile == null)
                    Align(
                      alignment: const Alignment(0, -0.5),
                      child: Text(p.icon, style: const TextStyle(fontSize: 44, color: Colors.white)),
                    ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0.0, 0.4, 1.0],
                        colors: [Color(0x00000000), Color(0x00000000), Color(0xE6000000)],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 10,
                    right: 10,
                    bottom: 8,
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white)),
                      Text(widget.summary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11, color: Colors.white70)),
                    ]),
                  ),
                  if (widget.active)
                    Positioned(
                      left: 8,
                      top: 8,
                      child: Container(
                        key: const Key('card-active'),
                        width: 12,
                        height: 12,
                        decoration: const BoxDecoration(color: okColor, shape: BoxShape.circle),
                      ),
                    ),
                  if (widget.hasProblem)
                    const Positioned(right: 8, top: 8, child: Icon(Icons.warning_amber, size: 18, color: errorColor)),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Последняя карточка «+ Добавить игру».
class AddCard extends StatelessWidget {
  const AddCard({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: LibraryCard.width,
          height: LibraryCard.height,
          decoration: BoxDecoration(
            color: panelColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white24, width: 2),
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.add, size: 34, color: Colors.white60),
            const SizedBox(height: 6),
            Text(label, style: const TextStyle(fontSize: 14, color: Colors.white70)),
          ]),
        ),
      ),
    );
  }
}
