import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/accent.dart';
import '../models/profile.dart';
import '../state/app_controller.dart';
import '../state/cover_service.dart';
import 'theme.dart';

/// Встроенный фон, нарисованный кодом (без файлов и интернета).
class BuiltinBackground extends StatelessWidget {
  const BuiltinBackground(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context) =>
      RepaintBoundary(child: CustomPaint(painter: _BgPainter(id), size: Size.infinite, isComplex: true));
}

class _BgPainter extends CustomPainter {
  _BgPainter(this.id);
  final String id;

  @override
  bool shouldRepaint(_BgPainter old) => old.id != id;

  LinearGradient _v(List<Color> c, [List<double>? stops]) =>
      LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: c, stops: stops);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    if (w < 2 || h < 2 || !w.isFinite || !h.isFinite) return;
    final r = Offset.zero & size;
    final p = Paint();
    switch (id) {
      case 'desk-night':
        canvas.drawRect(r, p..shader = _v(const [Color(0xFF0B1033), Color(0xFF2A1F5E)]).createShader(r));
        p.shader = null;
        canvas.drawCircle(Offset(w * 0.82, h * 0.2), h * 0.1, p..color = const Color(0xFFD9DCF2));
        final mon = RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.58, h * 0.42, w * 0.34, h * 0.36), Radius.circular(h * 0.02));
        canvas.drawRRect(mon, p..color = const Color(0xFF0A0C1E));
        canvas.drawRRect(mon.deflate(h * 0.015), p..color = const Color(0xFF1F43B5));
        canvas.drawRect(Rect.fromLTWH(w * 0.72, h * 0.78, w * 0.06, h * 0.08), p..color = const Color(0xFF0A0C1E));
        canvas.drawRect(Rect.fromLTWH(0, h * 0.86, w, h * 0.14), p..color = const Color(0xFF0A0A1A));
      case 'cinema':
        canvas.drawRect(r, p..shader = _v(const [Color(0xFF1A0608), Color(0xFF3A0B10)]).createShader(r));
        p.shader = RadialGradient(colors: const [Color(0x88FFE2D0), Color(0x00FFE2D0)])
            .createShader(Rect.fromCircle(center: Offset(w * 0.5, 0), radius: h * 0.8));
        canvas.drawRect(r, p);
        p.shader = null;
        final seat = math.max(4.0, h * 0.12);
        for (var row = 0; row < 2; row++) {
          for (var x = -seat; x < w + seat; x += seat * 1.25) {
            canvas.drawRRect(
                RRect.fromRectAndRadius(
                    Rect.fromLTWH(x + (row * seat * 0.6), h * (0.72 + row * 0.14), seat, seat * 1.1), Radius.circular(seat * 0.25)),
                p..color = row == 0 ? const Color(0xFF7A1620) : const Color(0xFF4A0D14));
          }
        }
      case 'city-neon':
        canvas.drawRect(r, p..shader = _v(const [Color(0xFF14002E), Color(0xFF6A1B9A), Color(0xFFFF3DCB)], const [0, 0.6, 1]).createShader(r));
        p.shader = null;
        final rnd = math.Random(7);
        var x = 0.0;
        while (x < w) {
          final bw = w * (0.04 + rnd.nextDouble() * 0.05);
          final bh = h * (0.22 + rnd.nextDouble() * 0.3);
          canvas.drawRect(Rect.fromLTWH(x, h - bh, bw, bh), p..color = const Color(0xFF0A0516));
          for (var wy = h - bh + 8; wy < h - 6; wy += 14) {
            if (rnd.nextBool()) {
              canvas.drawRect(Rect.fromLTWH(x + 4, wy, math.max(2, bw - 8), 3),
                  p..color = rnd.nextBool() ? const Color(0xFF00E5FF) : const Color(0xFFFF3DCB));
            }
          }
          x += bw + 2;
        }
      case 'mountains':
        canvas.drawRect(r, p..shader = _v(const [Color(0xFF2B2A6B), Color(0xFFD9667A), Color(0xFFFF9A4D)], const [0, 0.6, 1]).createShader(r));
        p.shader = null;
        canvas.drawCircle(Offset(w * 0.7, h * 0.62), h * 0.12, p..color = const Color(0xFFFFD8A0));
        Path peak(double x0, double x1, double top, double base) =>
            Path()..moveTo(x0, base)..lineTo((x0 + x1) / 2, top)..lineTo(x1, base)..close();
        canvas.drawPath(peak(-w * 0.1, w * 0.5, h * 0.5, h), p..color = const Color(0xFF241A3A));
        canvas.drawPath(peak(w * 0.3, w * 1.1, h * 0.4, h), p..color = const Color(0xFF1A1230));
        canvas.drawRect(Rect.fromLTWH(0, h * 0.9, w, h * 0.1), p..color = const Color(0xFF120C24));
      case 'space':
        canvas.drawRect(r, p..color = const Color(0xFF04040C));
        for (final (cx, cy, rad, col) in [
          (0.25, 0.4, 0.7, const Color(0xFF7B2CBF)),
          (0.75, 0.6, 0.6, const Color(0xFF00A8B5)),
        ]) {
          p.shader = RadialGradient(colors: [col.withValues(alpha: 0.55), col.withValues(alpha: 0)])
              .createShader(Rect.fromCircle(center: Offset(w * cx, h * cy), radius: h * rad));
          canvas.drawRect(r, p);
        }
        p.shader = null;
        final rnd = math.Random(3);
        for (var i = 0; i < 60; i++) {
          canvas.drawCircle(Offset(rnd.nextDouble() * w, rnd.nextDouble() * h), 0.6 + rnd.nextDouble() * 1.4,
              p..color = Colors.white.withValues(alpha: 0.4 + rnd.nextDouble() * 0.6));
        }
      default: // minimal
        p.shader = LinearGradient(
                begin: Alignment.topLeft, end: Alignment.bottomRight, colors: const [Color(0xFF3A4457), Color(0xFF14181F)])
            .createShader(r);
        canvas.drawRect(r, p);
        p.shader = LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: const [Color(0x00FFFFFF), Color(0x14FFFFFF), Color(0x00FFFFFF)],
                stops: const [0.3, 0.5, 0.7])
            .createShader(r);
        canvas.drawRect(r, p);
    }
  }
}

/// Фон профиля для карточки/героя: свой файл или встроенный; null — фона нет.
Widget? profileBackground(AppController c, Profile p, {int cacheWidth = 1280}) {
  final id = c.builtinBackgroundId(p);
  if (id != null) return BuiltinBackground(id);
  final f = c.backgroundFile(p);
  if (f == null) return null;
  return Image.file(
    f,
    key: ValueKey('bg-img-${c.coverRev}'),
    cacheWidth: cacheWidth,
    fit: BoxFit.cover,
    gaplessPlayback: true,
    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
  );
}

/// Окно «Фон профиля»: сетка встроенных фонов + «Своё фото…», «Готово» / «Отмена».
Future<void> showBackgroundDialog(BuildContext context, AppController c, Profile p) =>
    showDialog<void>(context: context, builder: (_) => _BackgroundDialog(controller: c, profile: p));

class _BackgroundDialog extends StatefulWidget {
  const _BackgroundDialog({required this.controller, required this.profile});
  final AppController controller;
  final Profile profile;

  @override
  State<_BackgroundDialog> createState() => _BackgroundDialogState();
}

class _BackgroundDialogState extends State<_BackgroundDialog> {
  // Выбор: 'builtin:<id>', 'file:<путь>' (ещё не сохранён) или текущий фон профиля.
  late String _sel = widget.profile.background;
  String? _picked;
  bool _busy = false;

  AppController get c => widget.controller;

  Future<void> _pick() async {
    final path = await c.files?.pickFile(label: 'Картинки', extensions: const ['jpg', 'jpeg', 'png', 'webp']);
    if (path == null || !mounted) return;
    setState(() {
      _picked = path;
      _sel = 'file:$path';
    });
  }

  Future<void> _done() async {
    setState(() => _busy = true);
    try {
      if (_sel.startsWith('file:')) {
        await c.setBackgroundFromFile(widget.profile.id, _sel.substring(5));
      } else if (_sel.startsWith('builtin:')) {
        if (_sel != widget.profile.background) await c.setBuiltinBackground(widget.profile.id, _sel.substring(8));
      }
    } on CoverException catch (e) {
      c.showInfo('Не удалось поставить фон: ${e.message}');
    } catch (e) {
      c.showInfo('Не удалось поставить фон: $e');
    }
    if (mounted) Navigator.of(context).pop();
  }

  Widget _tile({required Key key, required bool selected, required Widget child, required String label, required VoidCallback onTap}) {
    final accent = c.accentOf(widget.profile);
    return InkWell(
      key: key,
      borderRadius: BorderRadius.circular(12),
      onTap: _busy ? null : onTap,
      child: Container(
        width: 148,
        height: 88,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: selected ? accent : Colors.white12, width: selected ? 3 : 1),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: Stack(fit: StackFit.expand, children: [
            child,
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                color: const Color(0x99000000),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
              ),
            ),
            if (selected)
              Positioned(
                right: 8,
                top: 8,
                child: CircleAvatar(radius: 11, backgroundColor: accent, child: Icon(Icons.check, size: 15, color: Color(onAccent(accent.toARGB32())))),
              ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final own = _picked != null
        ? File(_picked!)
        : (c.backgroundFile(widget.profile) != null && !_sel.startsWith('builtin:') ? c.backgroundFile(widget.profile) : null);
    return AlertDialog(
      backgroundColor: const Color(0xFF1A1D26),
      title: const Text('Фон профиля'),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Выбери встроенный фон или свою картинку', style: TextStyle(color: Colors.white60)),
            const SizedBox(height: 12),
            Wrap(spacing: 12, runSpacing: 12, children: [
              for (final e in builtinBackgrounds.entries)
                _tile(
                  key: ValueKey('bg-${e.key}'),
                  selected: _sel == 'builtin:${e.key}',
                  label: e.value,
                  onTap: () => setState(() => _sel = 'builtin:${e.key}'),
                  child: BuiltinBackground(e.key),
                ),
              _tile(
                key: const Key('bg-own'),
                selected: _sel.startsWith('file:') || (own != null && !_sel.startsWith('builtin:')),
                label: own == null ? '📁 Своё фото…' : '📁 Своё фото (сменить)',
                onTap: _pick,
                child: own == null
                    ? const ColoredBox(color: panelColor)
                    : Image.file(own, cacheWidth: 300, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const ColoredBox(color: panelColor)),
              ),
            ]),
          ]),
        ),
      ),
      actions: [
        if (widget.profile.background.isNotEmpty)
          TextButton(
            key: const Key('bg-clear'),
            onPressed: _busy
                ? null
                : () async {
                    final nav = Navigator.of(context);
                    await c.clearBackground(widget.profile.id);
                    nav.pop();
                  },
            child: const Text('Убрать фон'),
          ),
        TextButton(key: const Key('bg-cancel'), onPressed: _busy ? null : () => Navigator.of(context).pop(), child: const Text('Отмена')),
        FilledButton(key: const Key('bg-done'), onPressed: _busy ? null : _done, child: const Text('Готово')),
      ],
    );
  }
}
