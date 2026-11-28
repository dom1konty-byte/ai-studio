// Плитка «Директор хочет: …» для уровня «Всё с моим разрешением».
import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import '../models/models.dart';
import '../models/safety.dart';
import '../state/chat_controller.dart';

class AskTile extends StatefulWidget {
  const AskTile({super.key, required this.message, required this.chat});

  final ChatMessage message;
  final ChatController chat;

  @override
  State<AskTile> createState() => _AskTileState();
}

class _AskTileState extends State<AskTile> {
  bool _ack = false;
  final _yes = TextEditingController();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _yes.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool get _typedYes => _yes.text.trim().toUpperCase() == 'ДА';

  @override
  Widget build(BuildContext context) {
    final m = widget.message;
    final chat = widget.chat;
    final risk = m.risk!;
    final level = risk.level;
    final red = level != RiskLevel.normal;
    final disabled = m.resolved || !chat.canSend;
    final confirmed = level == RiskLevel.normal ||
        (level == RiskLevel.dangerous && _ack) ||
        (level == RiskLevel.catastrophic && _typedYes);
    final canOnce = !disabled && confirmed && risk.refusal == null;
    final title = level == RiskLevel.catastrophic
        ? 'Директор хочет (очень опасно): ${risk.what}'
        : level == RiskLevel.dangerous
            ? 'Директор хочет (опасно): ${risk.what}'
            : 'Директор хочет: ${risk.what}';
    return Container(
      key: const Key('ask-tile'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: red ? Rubka.errorBg : Rubka.summaryBg,
          border: Border.all(color: red ? Rubka.error : Rubka.amber),
          borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              key: Key('ask-title-${level.name}'),
              style: Rubka.head(15, color: red ? Rubka.error : Rubka.onAmber)),
          const SizedBox(height: 4),
          _shown(risk.shown),
          if (risk.direct) ...[
            const SizedBox(height: 6),
            Text(
                'Эту команду выполнит сама AI Studio, один раз, в папке '
                'проекта. Директор получит её вывод.',
                style: Rubka.body(size: 13, color: Rubka.text2)),
          ],
          if (risk.refusal != null) ...[
            const SizedBox(height: 6),
            Text(risk.refusal!,
                key: const Key('ask-refusal'),
                style: Rubka.body(size: 13, color: Rubka.error)),
          ],
          if (red && risk.why.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('Что может случиться: ${risk.why}',
                style: Rubka.body(size: 13, color: Rubka.error)),
          ],
          if (m.text.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(m.text, style: Rubka.body(size: 13, color: Rubka.error)),
          ],
          if (!m.resolved) ..._controls(m, chat, risk, canOnce, disabled),
          if (m.resolved) ...[
            const SizedBox(height: 8),
            Text(m.outcome ?? 'Готово',
                style: Rubka.body(size: 14, color: Rubka.success)),
          ],
        ],
      ),
    );
  }

  /// Команда или ввод целиком: длинное прокручивается, число символов видно.
  Widget _shown(String text) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 140),
          child: SingleChildScrollView(
            controller: _scroll,
            child: SelectableText(text, style: Rubka.mono()),
          ),
        ),
        if (text.length > 120)
          Text('${text.length} симв. — прокрути, чтобы увидеть всё',
              style: Rubka.body(size: 12, color: Rubka.text2)),
      ],
    );
  }

  List<Widget> _controls(ChatMessage m, ChatController chat, RiskInfo risk,
      bool canOnce, bool disabled) {
    final level = risk.level;
    return [
      if (level == RiskLevel.dangerous) ...[
        const SizedBox(height: 8),
        InkWell(
          key: const Key('ask-ack-row'),
          onTap: disabled ? null : () => setState(() => _ack = !_ack),
          child: Row(
            children: [
              Checkbox(
                key: const Key('ask-ack'),
                value: _ack,
                onChanged:
                    disabled ? null : (v) => setState(() => _ack = v ?? false),
              ),
              Flexible(
                child: Text('Понимаю риск',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Rubka.body(size: 14)),
              ),
            ],
          ),
        ),
      ],
      if (level == RiskLevel.catastrophic) ...[
        const SizedBox(height: 8),
        Text('Чтобы разрешить один раз, введи слово ДА:',
            style: Rubka.body(size: 13)),
        const SizedBox(height: 4),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 200),
          child: TextField(
            key: const Key('ask-yes-field'),
            controller: _yes,
            enabled: !disabled,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
                isDense: true, border: OutlineInputBorder(), hintText: 'ДА'),
          ),
        ),
      ],
      if (level == RiskLevel.normal && risk.alwaysRule == null) ...[
        const SizedBox(height: 4),
        Text('Сохранить «Всегда» нельзя — только один раз.',
            style: Rubka.body(size: 12, color: Rubka.text2)),
      ],
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton(
            key: const Key('ask-once'),
            onPressed: canOnce
                ? () => chat.allowAskOnce(m, ack: _ack, typed: _yes.text)
                : null,
            child: Text(level == RiskLevel.normal
                ? 'Разрешить (один раз)'
                : 'Разрешить один раз'),
          ),
          if (level == RiskLevel.normal && risk.alwaysRule != null)
            OutlinedButton(
              key: const Key('ask-always'),
              onPressed: disabled ? null : () => chat.allowAskAlways(m),
              child: const Text('Всегда'),
            ),
          TextButton(
            key: const Key('ask-deny'),
            onPressed: disabled ? null : () => chat.denyAsk(m),
            child: const Text('Отказать'),
          ),
        ],
      ),
    ];
  }
}
