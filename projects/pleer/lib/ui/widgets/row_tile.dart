import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';

/// Строка списка 64dp: значок или обложка слева, название и подпись, разделитель 1px.
class RowTile extends StatelessWidget {
  const RowTile({super.key, required this.leading, required this.title, required this.subtitle, required this.onTap, this.trailing});

  final Widget leading;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        splashFactory: NoSplash.splashFactory,
        highlightColor: WolnaColors.surface,
        child: SizedBox(
          height: 64,
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 16, right: 4),
                child: Row(
                  children: [
                    leading,
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: mono(size: 15, weight: 500)),
                          const SizedBox(height: 2),
                          Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: captionStyle),
                        ],
                      ),
                    ),
                    ?trailing,
                  ],
                ),
              ),
              const Positioned(left: 76, right: 0, bottom: 0, child: SizedBox(height: 1, child: ColoredBox(color: WolnaColors.line))),
            ],
          ),
        ),
      ),
    );
  }
}
