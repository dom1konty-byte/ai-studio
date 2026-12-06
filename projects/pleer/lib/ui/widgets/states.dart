import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../state/player.dart';
import 'blink.dart';
import 'dot_grid.dart';
import 'dot_text.dart';

/// Заголовок экрана: точечный текст 32, при желании кнопка «назад» и действия справа.
class ScreenHeader extends StatelessWidget {
  const ScreenHeader({super.key, required this.title, this.back = false, this.actions = const [], this.pitch = 32 / 7, this.maxLines = 1});

  final String title;
  final bool back;
  final List<Widget> actions;
  final double pitch;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          if (back)
            IconButton(
              tooltip: 'Назад',
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Symbols.arrow_back_sharp, weight: 300),
            ),
          Expanded(child: DotMatrixText(title, pitch: pitch, typewriter: true, maxLines: maxLines)),
          ...actions,
        ],
      ),
    );
  }
}

/// Сканирование: ряд из 12 точек, по нему бежит белая, подпись снизу.
class ScanSkeleton extends ConsumerStatefulWidget {
  const ScanSkeleton({super.key});

  @override
  ConsumerState<ScanSkeleton> createState() => _ScanSkeletonState();
}

class _ScanSkeletonState extends ConsumerState<ScanSkeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 960));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final on = ref.watch(animationsEnabledProvider);
    if (on && !_c.isAnimating) _c.repeat();
    if (!on && _c.isAnimating) _c.stop();
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedBuilder(
            animation: _c,
            builder: (context, _) {
              final idx = (_c.value * 12).floor().clamp(0, 11);
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < 12; i++)
                    Container(
                      width: 6,
                      height: 6,
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: BoxDecoration(shape: BoxShape.circle, color: i == idx ? WolnaColors.text : WolnaColors.dotOff),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          Text('СКАНИРУЮ…', style: mono(size: 13, letterSpacing: 13 * 0.08)),
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.message, this.actionLabel, this.onAction, this.error = false, this.lit = const {}});

  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Ошибка: красная точка и текст рядом.
  final bool error;
  final Set<int> lit;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DotFrame(lit: lit),
            const SizedBox(height: 24),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (error) ...[const BlinkDot(), const SizedBox(width: 8)],
                Flexible(
                  child: Text(
                    message,
                    textAlign: TextAlign.center,
                    style: mono(size: 13, weight: 500, letterSpacing: 13 * 0.08),
                  ),
                ),
              ],
            ),
            if (actionLabel != null) ...[
              const SizedBox(height: 24),
              FilledButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}
