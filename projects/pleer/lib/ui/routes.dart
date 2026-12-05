import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import '../state/player.dart';

/// Переход между экранами: сдвиг справа на 24dp + проявление, 300 мс, easeOutCubic.
/// Выключатель «Анимации» делает переход мгновенным.
Future<T?> pushScreen<T>(BuildContext context, Widget screen) {
  final on = ProviderScope.containerOf(context).read(animationsEnabledProvider);
  final d = scaled(Motion.screen, on);
  return Navigator.of(context).push(
    PageRouteBuilder<T>(
      transitionDuration: d,
      reverseTransitionDuration: d,
      pageBuilder: (_, _, _) => screen,
      transitionsBuilder: (context, animation, _, child) {
        final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: AnimatedBuilder(
            animation: curved,
            builder: (context, child) => Transform.translate(offset: Offset((1 - curved.value) * 24, 0), child: child),
            child: child,
          ),
        );
      },
    ),
  );
}

/// Короткое сообщение внизу (не ошибка).
void showInfo(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text, style: const TextStyle(color: WolnaColors.text)), duration: const Duration(seconds: 2)));
}

/// Диалог с полем имени (создание и переименование плейлиста). Отмена возвращает null.
Future<String?> promptName(BuildContext context, {required String title, String initial = '', required String action}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(hintText: 'Название'),
        onSubmitted: (v) => Navigator.of(context).pop(v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Отмена')),
        TextButton(onPressed: () => Navigator.of(context).pop(controller.text), child: Text(action)),
      ],
    ),
  );
}

/// Стеклянная шторка снизу.
Future<T?> showGlassSheet<T>(BuildContext context, WidgetBuilder builder) {
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    useSafeArea: true,
    builder: builder,
  );
}
