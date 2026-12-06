import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';

/// Шапка альбома, артиста, папки и плейлиста: обложка слева, название и подписи справа.
/// Высота не зафиксирована: растёт вместе с текстом.
class CollectionHeader extends StatelessWidget {
  const CollectionHeader({super.key, required this.cover, required this.title, required this.lines});

  final Widget Function(double size) cover;
  final String title;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final size = ((c.maxWidth - 48) * 0.4).clamp(80.0, 140.0);
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              cover(size),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, maxLines: 3, overflow: TextOverflow.ellipsis, style: titleStyle),
                    const SizedBox(height: 8),
                    for (final l in lines) Text(l, maxLines: 2, overflow: TextOverflow.ellipsis, style: dimStyle),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Строка с кнопкой «назад» и значками справа.
class BackBar extends StatelessWidget {
  const BackBar({super.key, this.actions = const []});

  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 4),
    child: Row(
      children: [
        IconButton(
          tooltip: 'Назад',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Symbols.arrow_back_sharp, weight: 200, size: 22),
        ),
        const Spacer(),
        ...actions,
      ],
    ),
  );
}
