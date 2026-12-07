import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../models/profile.dart';
import 'keycap.dart';
import 'theme.dart';

/// Высокая плитка-обложка профиля.
class ProfileTile extends StatefulWidget {
  const ProfileTile({
    super.key,
    required this.profile,
    required this.summary,
    required this.active,
    required this.busy,
    required this.disabled,
    this.problem,
    this.coverFile,
    this.coverRev = 0,
    required this.onTap,
    required this.onEdit,
  });

  final Profile profile;
  final String summary;
  final bool active;

  /// Профиль применяется сейчас: на плитке индикатор.
  final bool busy;

  /// Идёт чужая операция: плитка серая.
  final bool disabled;
  final String? problem;

  /// Файл обложки (null = нет): картинка на всю плитку.
  final File? coverFile;
  final int coverRev;
  final VoidCallback onTap;
  final VoidCallback onEdit;

  static const width = 240.0;

  @override
  State<ProfileTile> createState() => _ProfileTileState();
}

class _ProfileTileState extends State<ProfileTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.profile;
    final color = Color(p.color);
    final hasProblem = widget.problem != null;
    Color border = Colors.transparent;
    var bw = 2.0;
    if (hasProblem) {
      border = errorColor;
    } else if (widget.active) {
      border = Colors.white;
      bw = 3;
    } else if (_hover && !widget.disabled) {
      border = color;
    }
    final top = Color.lerp(color, Colors.white, _hover && !widget.disabled ? 0.06 : 0)!;
    return Semantics(
      button: true,
      label: p.name,
      child: MouseRegion(
        cursor: widget.disabled ? SystemMouseCursors.basic : SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.disabled ? null : (hasProblem ? widget.onEdit : widget.onTap),
          onSecondaryTap: widget.onEdit,
          child: SizedBox(
            width: ProfileTile.width,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 100),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: border, width: bw),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: widget.disabled && !widget.busy
                      ? [const Color(0xFF55555C), Colors.black]
                      : [top, Colors.black],
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Stack(children: [
                  if (widget.coverFile == null) _decor(),
                  if (widget.coverFile != null) ...[
                    Positioned.fill(
                      child: Image.file(
                        widget.coverFile!,
                        cacheWidth: 400,
                        key: ValueKey('cover-${widget.coverRev}'),
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Stack(children: [
                          _decor(),
                          Center(child: Text(p.icon, style: const TextStyle(fontSize: 64, color: Colors.white))),
                        ]),
                      ),
                    ),
                    const Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: [0.0, 0.45, 1.0],
                            colors: [Color(0x00000000), Color(0x00000000), Color(0xE6000000)],
                          ),
                        ),
                      ),
                    ),
                  ],
                  Positioned.fill(
                    child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        child: widget.coverFile != null
                            ? const SizedBox.shrink()
                            : Center(child: Text(p.icon, style: const TextStyle(fontSize: 64, color: Colors.white))),
                      ),
                      Text(p.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: Colors.white)),
                      const SizedBox(height: 4),
                      Text(
                        hasProblem ? widget.problem! : widget.summary,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: hasProblem ? errorColor : Colors.white70),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(height: 24, child: p.hotkey.isEmpty ? null : Align(alignment: Alignment.centerLeft, child: Keycap(p.hotkey))),
                    ]),
                  )),
                  if (widget.active)
                    Positioned(
                      left: 12,
                      top: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
                        child: const Text('АКТИВЕН',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.black)),
                      ),
                    ),
                  Positioned(
                    right: 4,
                    top: 4,
                    child: IconButton(
                      tooltip: 'Изменить профиль',
                      icon: const Icon(Icons.edit_outlined, size: 20, color: Colors.white70),
                      onPressed: widget.onEdit,
                    ),
                  ),
                  if (widget.busy)
                    const Positioned.fill(
                      child: ColoredBox(color: Color(0x88000000), child: Center(child: CircularProgressIndicator())),
                    ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // Светлый круг-подложка под иконкой, как в макете.
  Widget _decor() => Positioned(
        left: -20,
        right: -20,
        top: 0,
        height: 240,
        child: DecoratedBox(
          decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.12)),
        ),
      );
}

/// Последняя плитка «+ Новый профиль».
class NewProfileTile extends StatefulWidget {
  const NewProfileTile({super.key, required this.onTap, this.label = 'Новый профиль'});
  final VoidCallback onTap;
  final String label;

  @override
  State<NewProfileTile> createState() => _NewProfileTileState();
}

class _NewProfileTileState extends State<NewProfileTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: SizedBox(
          width: 170,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 100),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _hover ? const Color(0xFF22222B) : panelColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _hover ? Colors.white54 : Colors.white24, width: 2),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.add, size: 40, color: Colors.white60),
                const SizedBox(height: 8),
                Text(widget.label,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: Colors.white)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
