import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Сочетание клавиш «кейкапом»: рамка и моноширинный шрифт.
class Keycap extends StatelessWidget {
  const Keycap(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        border: Border.all(color: Colors.white54),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(text, style: const TextStyle(fontFamily: monoFont, fontSize: 12, color: Colors.white)),
    );
  }
}
