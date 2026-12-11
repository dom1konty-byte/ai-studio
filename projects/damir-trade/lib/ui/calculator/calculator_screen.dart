import 'package:damir_trade/ui/keyboard.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../logic/instrument.dart';
import '../../logic/lot_calculator.dart';
import '../../state/app_deps.dart';
import '../../state/calculator_controller.dart';
import '../journal/trade_form_screen.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/settings_action.dart';

final _numFormatter = FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\s]'));
const _numKeyboard = TextInputType.numberWithOptions(decimal: true);

class CalculatorScreen extends StatefulWidget {
  const CalculatorScreen({super.key, required this.deps});
  final AppDeps deps;

  @override
  State<CalculatorScreen> createState() => _CalculatorScreenState();
}

class _CalculatorScreenState extends State<CalculatorScreen> {
  late final CalculatorController ctl = widget.deps.calculator;
  late final _balance = TextEditingController(text: ctl.balance);
  late final _risk = TextEditingController(text: ctl.risk);
  final _entry = TextEditingController();
  final _sl = TextEditingController();
  final _points = TextEditingController();
  late final _rate = TextEditingController(text: ctl.rate);
  final _tp2 = TextEditingController();

  @override
  void initState() {
    super.initState();
    ctl.addListener(_sync);
  }

  void _sync() {
    if (_rate.text != ctl.rate) _rate.text = ctl.rate;
  }

  @override
  void dispose() {
    ctl.removeListener(_sync);
    for (final c in [_balance, _risk, _entry, _sl, _points, _rate, _tp2]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickInstrument() async {
    final list = widget.deps.instruments.visible;
    final cur = ctl.instrument;
    final s = await pickOption<String>(
      context,
      title: 'Инструмент',
      options: [for (final i in list) (i.symbol, i.symbol)],
      selected: cur?.symbol,
    );
    if (s == null) return;
    final i = list.firstWhere((e) => e.symbol == s);
    ctl.setInstrument(i);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Калькулятор'),
        actions: [SettingsAction(deps: widget.deps)],
      ),
      body: Narrow(
        child: ListenableBuilder(
          listenable: Listenable.merge([ctl, widget.deps.instruments]),
          builder: (context, _) => _body(context),
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final c = context.dc;
    final ins = ctl.instrument;
    if (ins == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Нет инструментов. Добавьте их в Настройках',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final res = ctl.result;
    final err = res?.error;
    final errField = err == null
        ? null
        : CalculatorController.fieldOfError(err);
    String? errFor(CalcField f) => errField == f ? err : null;
    final sideColor = ctl.isBuy ? c.buy : c.sell;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        _Label('Инструмент'),
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: _pickInstrument,
          child: Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: c.surface1,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: c.line),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    ins.symbol,
                    style: DisciploText.number(
                      size: 18,
                      weight: FontWeight.w500,
                    ),
                  ),
                ),
                Icon(Icons.expand_more, color: c.textSecondary),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _NumField(
                label: r'Баланс, $',
                controller: _balance,
                onChanged: ctl.setBalance,
                error: errFor(CalcField.balance),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _NumField(
                label: ctl.riskMode == RiskMode.percent
                    ? 'Риск, %'
                    : r'Риск, $',
                controller: _risk,
                onChanged: ctl.setRisk,
                error: errFor(CalcField.risk),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SegmentedButton<RiskMode>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: RiskMode.percent, label: Text('% от баланса')),
            ButtonSegment(value: RiskMode.amount, label: Text(r'$ сумма')),
          ],
          selected: {ctl.riskMode},
          onSelectionChanged: (s) => ctl.setRiskMode(s.first),
        ),
        const SizedBox(height: 16),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          style: ButtonStyle(
            foregroundColor: WidgetStateProperty.resolveWith(
              (s) => s.contains(WidgetState.selected)
                  ? sideColor
                  : c.textSecondary,
            ),
          ),
          segments: [
            ButtonSegment(
              value: true,
              label: Text('Buy', style: TextStyle(color: c.buy)),
            ),
            ButtonSegment(
              value: false,
              label: Text('Sell', style: TextStyle(color: c.sell)),
            ),
          ],
          selected: {ctl.isBuy},
          onSelectionChanged: (s) => ctl.setBuy(s.first),
        ),
        const SizedBox(height: 16),
        _NumField(
          label: 'Цена входа',
          controller: _entry,
          onChanged: ctl.setEntry,
          error: errFor(CalcField.entry),
        ),
        const SizedBox(height: 16),
        SegmentedButton<StopMode>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: StopMode.price, label: Text('Стоп: цена')),
            ButtonSegment(value: StopMode.points, label: Text('Стоп: пункты')),
          ],
          selected: {ctl.stopMode},
          onSelectionChanged: (s) => ctl.setStopMode(s.first),
        ),
        const SizedBox(height: 8),
        if (ctl.stopMode == StopMode.price)
          _NumField(
            label: 'Stop Loss',
            controller: _sl,
            onChanged: ctl.setSl,
            error: errFor(CalcField.stop),
            helper: pointLabel(ins),
          )
        else
          _NumField(
            label: 'Стоп, пунктов',
            controller: _points,
            onChanged: ctl.setPoints,
            error: errFor(CalcField.stop),
            helper: pointLabel(ins),
          ),
        if (ctl.needsRate) ...[
          const SizedBox(height: 16),
          _NumField(
            label: ins.rateMode == RateMode.multiply
                ? 'Курс ${ins.quoteCurrency}→USD'
                : 'Курс USD→${ins.quoteCurrency}',
            controller: _rate,
            onChanged: ctl.setRate,
            onBlur: ctl.commitRate,
            error:
                errFor(CalcField.rate) ??
                (res == null &&
                        ctl.rate.isNotEmpty &&
                        !(parseNum(ctl.rate) != null && parseNum(ctl.rate)! > 0)
                    ? 'Курс должен быть больше 0'
                    : null),
            helper: ctl.rateFromMemory
                ? 'Последний курс — проверь'
                : ctl.rateFromEntry
                ? 'Берётся из цены входа, можно править. Вручную, без интернета'
                : 'Вручную, без интернета',
          ),
        ],
        const SizedBox(height: 16),
        _NumField(
          label: 'TP2 по структуре (необязательно)',
          controller: _tp2,
          onChanged: ctl.setTp2,
        ),
        const SizedBox(height: 24),
        Divider(color: c.line),
        const SizedBox(height: 16),
        _Result(
          ins: ins,
          res: res,
          ctl: ctl,
          onJournal: res == null || res.hasError || res.lot <= 0
              ? null
              : () {
                  ctl.commitRate();
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => TradeFormScreen(
                        deps: widget.deps,
                        prefill: TradePrefill(
                          symbol: ins.symbol,
                          isBuy: ctl.isBuy,
                          lot: res.lot,
                          riskUsd: res.actualRiskUsd,
                          note: ctl.tp2Rr == null ? null : _tp2Text(ctl, ins),
                        ),
                      ),
                    ),
                  );
                },
        ),
      ],
    );
  }
}

String _tp2Text(CalculatorController ctl, Instrument ins) =>
    'TP2 ${ctl.tp2Value!.toStringAsFixed(ins.priceDigits)} '
    '(RR 1:${ctl.tp2Rr!.toStringAsFixed(1)})';

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;
  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.only(bottom: 4), child: Caption(text));
}

class _NumField extends StatelessWidget {
  const _NumField({
    required this.label,
    required this.controller,
    required this.onChanged,
    this.error,
    this.helper,
    this.onBlur,
  });
  final VoidCallback? onBlur;
  final String label;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final String? error;
  final String? helper;

  @override
  Widget build(BuildContext context) {
    final field = TextField(
      onTapOutside: hideKeyboard,
      controller: controller,
      onChanged: onChanged,
      keyboardType: _numKeyboard,
      inputFormatters: [_numFormatter],
      style: DisciploText.number(size: 18),
      cursorColor: context.dc.accent,
      decoration: InputDecoration(
        labelText: label,
        errorText: error,
        errorMaxLines: 3,
        helperText: helper,
        helperMaxLines: 3,
      ),
    );
    if (onBlur == null) return field;
    return Focus(
      onFocusChange: (f) {
        if (!f) onBlur!();
      },
      child: field,
    );
  }
}

Future<void> _copy(BuildContext context, String text, String message) async {
  await Clipboard.setData(ClipboardData(text: text));
  HapticFeedback.selectionClick();
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

class _CopyIcon extends StatelessWidget {
  const _CopyIcon();
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 48,
    height: 48,
    child: Icon(Icons.copy, size: 24, color: context.dc.textSecondary),
  );
}

class _Result extends StatelessWidget {
  const _Result({
    required this.ins,
    required this.res,
    required this.ctl,
    required this.onJournal,
  });
  final Instrument ins;
  final LotResult? res;
  final CalculatorController ctl;
  final VoidCallback? onJournal;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final r = res;
    final sideColor = ctl.isBuy ? c.buy : c.sell;
    final lotStyle = DisciploText.number(size: 48, weight: FontWeight.w500);

    if (r == null || r.hasError) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Caption('Лот'),
          Text('—', style: lotStyle.copyWith(color: c.textSecondary)),
          const SizedBox(height: 4),
          Caption(
            r == null ? 'Заполните вход и стоп' : 'Исправьте поле: ${r.error}',
            color: r == null ? null : c.forbidden,
          ),
        ],
      );
    }

    final lotText = r.lot.toStringAsFixed(decimalsOf(ins.lotStep));
    final pct = ctl.balance.isEmpty || (parseNum(ctl.balance) ?? 0) <= 0
        ? ''
        : ' (${(r.actualRiskUsd / parseNum(ctl.balance)! * 100).toStringAsFixed(3)}%)';
    final d = ins.priceDigits;

    Widget row(String k, String v, {Color? color, String? copy}) {
      final line = Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(k, style: TextStyle(color: c.textSecondary)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              v,
              textAlign: TextAlign.end,
              style: DisciploText.number(size: 16, color: color),
            ),
          ),
          if (copy != null) const _CopyIcon(),
        ],
      );
      if (copy == null) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: line,
        );
      }
      return InkWell(
        key: Key('copy_$k'),
        onTap: () => _copy(context, copy, '$k $copy скопирован'),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: line,
        ),
      );
    }

    final tp2 = ctl.tp2Rr == null ? null : ctl.tp2Value!.toStringAsFixed(d);
    final order = ctl.orderCopy;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Caption('Лот'),
        InkWell(
          key: const Key('copy_Лот'),
          onTap: r.lot <= 0
              ? null
              : () => _copy(context, lotText, 'Лот $lotText скопирован'),
          child: Row(
            children: [
              Text(lotText, key: const Key('lot_value'), style: lotStyle),
              if (r.lot > 0) ...[const SizedBox(width: 4), const _CopyIcon()],
            ],
          ),
        ),
        if (r.riskWarning != null) ...[
          const SizedBox(height: 8),
          StripeBlock(
            color: c.forbidden,
            icon: Icons.warning_amber,
            child: Text(r.riskWarning!),
          ),
        ],
        if (r.warning != null) ...[
          const SizedBox(height: 8),
          StripeBlock(
            color: c.accent,
            icon: Icons.warning_amber,
            child: Text(r.warning!),
          ),
        ],
        const SizedBox(height: 8),
        row('Факт. риск', '${r.actualRiskUsd.toStringAsFixed(2)} \$$pct'),
        row(
          'Стоп',
          '${r.stopPoints.toStringAsFixed(decimalsOf(ins.pointSize) > 0 ? 1 : 0)} п.',
        ),
        row(
          'SL',
          r.slPrice.toStringAsFixed(d),
          copy: r.slPrice.toStringAsFixed(d),
        ),
        row(
          '1 п. на 1 лот',
          '${r.pointValueUsd.toStringAsFixed(2)} \$ (сверь с MT5)',
        ),
        if (ctl.tp2Rr != null)
          row(
            'TP2',
            _tp2Text(ctl, ins).substring(4),
            color: sideColor,
            copy: tp2,
          ),
        if (r.warning == null) ...[
          row(
            'TP1',
            '${r.tp1.toStringAsFixed(d)} (RR 1:5)',
            color: sideColor,
            copy: r.tp1.toStringAsFixed(d),
          ),
          const SizedBox(height: 8),
          StripeBlock(
            color: c.accent,
            icon: Icons.info_outline,
            child: const Text('На TP1 закрыть 50% и стоп в БУ'),
          ),
        ],
        if (r.lot > 0) _MoneyBlock(res: r, lotStep: ins.lotStep),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: order == null
                    ? null
                    : () => _copy(context, order.text, order.summary),
                child: const Text('Копировать всё'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                onPressed: onJournal,
                child: const Text('В дневник'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

String _usd(double v, {bool sign = true}) {
  final t = v.abs().toStringAsFixed(2);
  if (!sign) return '$t \$';
  return '${v < 0 ? '\u2212' : '+'}$t \$';
}

/// Сколько $ получу и сколько потеряю.
class _MoneyBlock extends StatelessWidget {
  const _MoneyBlock({required this.res, required this.lotStep});
  final LotResult res;
  final double lotStep;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final r = res;
    final lotDec = decimalsOf(lotStep);

    Widget line(String k, String v, Color color, {Key? key}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(k, style: TextStyle(color: c.textSecondary)),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              v,
              key: key,
              textAlign: TextAlign.end,
              style: DisciploText.number(size: 16, color: color),
            ),
          ),
        ],
      ),
    );

    final loss = r.lossAtSl;
    final tp1 = r.profitAtTp1Full;
    final tp2 = r.profitAtTp2Full;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        Divider(color: c.line),
        const SizedBox(height: 8),
        if (loss != null)
          line('Стоп (SL)', _usd(-loss), c.forbidden, key: const Key('usd_sl')),
        if (tp1 != null)
          line(
            'TP1 весь лот',
            _usd(tp1),
            c.allowed,
            key: const Key('usd_tp1_full'),
          ),
        if (tp2 != null)
          line(
            'TP2 весь лот',
            _usd(tp2),
            c.allowed,
            key: const Key('usd_tp2_full'),
          ),
        const SizedBox(height: 12),
        const Caption('По плану (50% на TP1 + БУ)'),
        const SizedBox(height: 4),
        if (!r.canSplit)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              'Лот ${r.lot.toStringAsFixed(lotDec)} \u2014 50% закрыть нельзя',
              key: const Key('usd_no_split'),
              style: TextStyle(color: c.accent),
            ),
          )
        else ...[
          line(
            '50% на TP1',
            '${_usd(r.planTp1Half!)} (${r.planHalfLot.toStringAsFixed(lotDec)} лот)',
            c.allowed,
            key: const Key('usd_plan_half'),
          ),
          line(
            'Остаток в БУ: итог',
            _usd(r.planTotalBe!),
            c.allowed,
            key: const Key('usd_plan_be'),
          ),
          if (r.planTotalTp2 != null)
            line(
              'Остаток до TP2: итог',
              _usd(r.planTotalTp2!),
              c.allowed,
              key: const Key('usd_plan_tp2'),
            ),
        ],
      ],
    );
  }
}
