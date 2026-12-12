import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/app_deps.dart';
import '../widgets/common.dart';

/// «Сбросить»: с подтверждением, если отмечено 3 пункта и больше.
Future<void> resetChecklist(BuildContext context, AppDeps deps) async {
  final ctl = deps.checklist;
  if (ctl.checkedCount >= 3) {
    final ok = await confirm(
      context,
      title: 'Сбросить отметки?',
      body: 'Начать новую сделку: все галочки будут сняты.',
      ok: 'Сбросить',
    );
    if (!ok) return;
  }
  ctl.resetChecks();
}

/// «Вход разрешён»: копирует ордер, сбрасывает галочки, ведёт на «Лот».
Future<void> enterAllowed(
  BuildContext context,
  AppDeps deps,
  VoidCallback onGoCalculator,
) async {
  HapticFeedback.mediumImpact();
  final order = deps.calculator.orderCopy;
  final messenger = ScaffoldMessenger.of(context);
  if (order != null) {
    await Clipboard.setData(ClipboardData(text: order.text));
    HapticFeedback.selectionClick();
  }
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(order?.summary ?? 'Заполни вход и стоп — затем копируй'),
      ),
    );
  deps.checklist.resetChecks();
  onGoCalculator();
}

/// Вход заперт: SnackBar с недостающими пунктами.
void showMissing(BuildContext context, AppDeps deps) {
  final st = deps.checklist.state;
  final text = st.isEmpty
      ? 'Чек-лист пуст. Добавьте пункты в Настройках'
      : 'Вход запрещён. Не хватает: '
            '${st.missing.map((e) => e.text).join(' · ')}';
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// Нажатие фиолетовой кнопки на вкладке «Чек-лист».
Future<void> gateAction(
  BuildContext context,
  AppDeps deps,
  VoidCallback onGoCalculator,
) async {
  if (deps.checklist.state.canEnter) {
    await enterAllowed(context, deps, onGoCalculator);
  } else {
    showMissing(context, deps);
  }
}
