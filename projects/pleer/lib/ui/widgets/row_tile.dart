import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';

/// Строка списка: значок или обложка 40 слева, название и подпись. Без разделителей.
class RowTile extends StatelessWidget {
  const RowTile({super.key, required this.leading, required this.title, required this.subtitle, required this.onTap, this.onLongPress});

  final Widget leading;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      splashFactory: NoSplash.splashFactory,
      highlightColor: WolnaColors.surface,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              leading,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: rowTitleStyle),
                    const SizedBox(height: 2),
                    Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: dimStyle),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
