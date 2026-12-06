import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import 'dot_text.dart';

/// Шапка альбома, артиста, папки и плейлиста: обложка слева, название точками справа.
class CollectionHeader extends StatelessWidget {
  const CollectionHeader({super.key, required this.cover, required this.title, required this.lines, this.actions = const []});

  final Widget Function(double size) cover;
  final String title;
  final List<String> lines;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final size = (c.maxWidth - 32) * 0.45 < 160 ? (c.maxWidth - 32) * 0.45 : 160.0;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              cover(size),
              const SizedBox(width: 16),
              Expanded(
                child: SizedBox(
                  height: size,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      DotMatrixText(title, pitch: 24 / 7, maxLines: 3, typewriter: true),
                      const Spacer(),
                      for (final l in lines)
                        Text(l.toUpperCase(), maxLines: 2, overflow: TextOverflow.ellipsis, style: captionStyle),
                    ],
                  ),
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
          icon: const Icon(Symbols.arrow_back_sharp, weight: 300),
        ),
        const Spacer(),
        ...actions,
      ],
    ),
  );
}
