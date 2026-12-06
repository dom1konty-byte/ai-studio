import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import 'blink.dart';

/// Заголовок экрана: 22 жирный, при желании кнопка «назад», красная точка и действия справа.
class ScreenHeader extends StatelessWidget {
  const ScreenHeader({super.key, required this.title, this.back = false, this.dot = false, this.size = 22, this.actions = const []});

  final String title;
  final bool back;

  /// Красная точка после заголовка (только на главном: «Волна ●»).
  final bool dot;
  final double size;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          if (back)
            IconButton(
              tooltip: 'Назад',
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Symbols.arrow_back_sharp, weight: 200, size: 22),
            ),
          Expanded(
            child: Row(
              children: [
                Flexible(child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: txt(size: size, weight: 700))),
                if (dot) ...[
                  const SizedBox(width: 10),
                  const Padding(padding: EdgeInsets.only(top: 4), child: BlinkDot()),
                ],
              ],
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

/// Сканирование: одна тихая надпись.
class ScanSkeleton extends StatelessWidget {
  const ScanSkeleton({super.key});

  @override
  Widget build(BuildContext context) => Center(child: Text('Сканирую…', style: txt(size: 14, color: WolnaColors.textDim)));
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.message, this.actionLabel, this.onAction});

  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center, style: txt(size: 14, color: WolnaColors.textDim)),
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
