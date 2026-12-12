import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Контент не шире 560dp по центру (планшет).
class Narrow extends StatelessWidget {
  const Narrow({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: child,
    ),
  );
}

/// Заголовок группы: маленький серый текст, справа счётчик моно.
class GroupHeader extends StatelessWidget {
  const GroupHeader(this.title, {super.key, this.trailing});
  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 16, 0, 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(fontSize: 12, color: c.textSecondary),
            ),
          ),
          if (trailing != null)
            Text(
              trailing!,
              style: DisciploText.number(size: 12, color: c.textSecondary),
            ),
        ],
      ),
    );
  }
}

/// Сообщение без рамки: значок и текст цветом (ошибка / предупреждение).
class StripeBlock extends StatelessWidget {
  const StripeBlock({
    super.key,
    required this.color,
    required this.child,
    this.icon,
  });
  final Color color;
  final Widget child;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (icon != null) ...[
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, color: color, size: 18),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: DefaultTextStyle.merge(
            style: TextStyle(color: color, fontSize: 13, height: 1.4),
            child: child,
          ),
        ),
      ],
    );
  }
}

/// Переключатель текстом: выбранный подчёркнут (% / $, Buy / Sell, цена / пункты).
class TextToggle<T> extends StatelessWidget {
  const TextToggle({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.fontSize = 13,
    this.selectedColor,
    this.minHeight = 44,
  });
  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onChanged;
  final double fontSize;
  final Color? selectedColor;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final o in options)
          Semantics(
            button: true,
            selected: o.$1 == selected,
            child: InkWell(
              borderRadius: BorderRadius.circular(DisciploColors.radius),
              onTap: () => onChanged(o.$1),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: minHeight, minWidth: 32),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Center(
                    widthFactor: 1,
                    child: Container(
                      padding: const EdgeInsets.only(bottom: 1),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            width: 2,
                            color: o.$1 == selected
                                ? c.accent
                                : Colors.transparent,
                          ),
                        ),
                      ),
                      child: Text(
                        o.$2,
                        style: TextStyle(
                          fontSize: fontSize,
                          color: o.$1 == selected
                              ? (selectedColor ?? DisciploColors.text)
                              : c.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Строка на тонкой линии: подпись слева, значение справа.
class LineRow extends StatelessWidget {
  const LineRow({
    super.key,
    required this.child,
    this.onTap,
    this.minHeight = 48,
    this.line = true,
    this.padding = EdgeInsets.zero,
  });
  final Widget child;
  final VoidCallback? onTap;
  final double minHeight;
  final bool line;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final body = Container(
      constraints: BoxConstraints(minHeight: minHeight),
      padding: padding,
      decoration: BoxDecoration(
        border: line ? Border(bottom: BorderSide(color: c.line)) : null,
      ),
      child: child,
    );
    if (onTap == null) return body;
    return InkWell(onTap: onTap, child: body);
  }
}

/// Подпись поля 12/16 вторичным цветом.
class Caption extends StatelessWidget {
  const Caption(this.text, {super.key, this.color});
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(context).textTheme.bodySmall?.copyWith(
      fontSize: 12,
      height: 16 / 12,
      color: color ?? context.dc.textSecondary,
    ),
  );
}

/// Выбор из списка в нижнем листе. Возвращает выбранное значение (обёрнутое, чтобы
/// отличать «ничего» от null-варианта).
Future<T?> pickOption<T>(
  BuildContext context, {
  required String title,
  required List<(T, String)> options,
  T? selected,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(ctx).size.height * 0.7,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  title,
                  style: Theme.of(ctx).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final o in options)
                    ListTile(
                      minTileHeight: 48,
                      title: Text(o.$2),
                      trailing: o.$1 == selected
                          ? Icon(Icons.check, color: ctx.dc.accent)
                          : null,
                      onTap: () => Navigator.pop(ctx, o.$1),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  String? body,
  String ok = 'Да',
  String cancel = 'Отмена',
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: body == null ? null : Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(cancel),
        ),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ok)),
      ],
    ),
  );
  return r ?? false;
}
