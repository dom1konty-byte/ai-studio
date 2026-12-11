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
      backgroundColor: Colors.transparent,
      body: Narrow(
        child: ListenableBuilder(
          listenable: Listenable.merge([ctl, widget.deps.instruments]),
          builder: (context, _) => _body(context),
        ),
      ),
    );
  }

  void _openJournal(Instrument ins, LotResult res) {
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
    final canJournal = res != null && !res.hasError && res.lot > 0;
    final order = ctl.orderCopy;

    final rateError =
        errFor(CalcField.rate) ??
        (res == null &&
                ctl.rate.isNotEmpty &&
                !(parseNum(ctl.rate) != null && parseNum(ctl.rate)! > 0)
            ? 'Курс должен быть больше 0'
            : null);

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            children: [
              LineRow(
                minHeight: 48,
                child: Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        key: const Key('pick_instrument'),
                        onTap: _pickInstrument,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48),
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  ins.symbol,
                                  overflow: TextOverflow.ellipsis,
                                  style: DisciploText.number(
                                    size: 20,
                                    weight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              Icon(
                                Icons.expand_more,
                                size: 20,
                                color: c.textSecondary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    TextToggle<bool>(
                      options: const [(true, 'Buy'), (false, 'Sell')],
                      selected: ctl.isBuy,
                      onChanged: ctl.setBuy,
                      fontSize: 14,
                    ),
                  ],
                ),
              ),
              _Field(
                fieldKey: const Key('f_balance'),
                label: const Text('Баланс'),
                suffix: r'$',
                controller: _balance,
                onChanged: ctl.setBalance,
                error: errFor(CalcField.balance),
              ),
              _Field(
                fieldKey: const Key('f_risk'),
                label: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text('Риск'),
                    const SizedBox(width: 6),
                    TextToggle<RiskMode>(
                      options: const [
                        (RiskMode.percent, '%'),
                        (RiskMode.amount, r'$'),
                      ],
                      selected: ctl.riskMode,
                      onChanged: ctl.setRiskMode,
                    ),
                  ],
                ),
                suffix: ctl.riskMode == RiskMode.percent ? '%' : r'$',
                controller: _risk,
                onChanged: ctl.setRisk,
                error: errFor(CalcField.risk),
              ),
              _Field(
                fieldKey: const Key('f_entry'),
                label: const Text('Вход'),
                controller: _entry,
                onChanged: ctl.setEntry,
                error: errFor(CalcField.entry),
              ),
              _Field(
                fieldKey: const Key('f_stop'),
                label: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text('Стоп'),
                    const SizedBox(width: 6),
                    TextToggle<StopMode>(
                      options: const [
                        (StopMode.price, 'цена'),
                        (StopMode.points, 'пункты'),
                      ],
                      selected: ctl.stopMode,
                      onChanged: ctl.setStopMode,
                    ),
                  ],
                ),
                controller: ctl.stopMode == StopMode.price ? _sl : _points,
                onChanged: ctl.stopMode == StopMode.price
                    ? ctl.setSl
                    : ctl.setPoints,
                error: errFor(CalcField.stop),
                helper: pointLabel(ins),
              ),
              if (ctl.needsRate)
                _Field(
                  fieldKey: const Key('f_rate'),
                  label: Text(
                    ins.rateMode == RateMode.multiply
                        ? 'Курс ${ins.quoteCurrency}→USD'
                        : 'Курс USD→${ins.quoteCurrency}',
                  ),
                  controller: _rate,
                  onChanged: ctl.setRate,
                  onBlur: ctl.commitRate,
                  error: rateError,
                  helper: ctl.rateFromMemory
                      ? 'Последний курс — проверь'
                      : ctl.rateFromEntry
                      ? 'Берётся из цены входа, можно править. Вручную, без интернета'
                      : 'Вручную, без интернета',
                ),
              _Field(
                fieldKey: const Key('f_tp2'),
                label: const Text('TP2 по структуре'),
                hint: 'необязательно',
                controller: _tp2,
                onChanged: ctl.setTp2,
              ),
              const SizedBox(height: 16),
              _Result(ins: ins, res: res, ctl: ctl),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: canJournal ? () => _openJournal(ins, res) : null,
                  child: const Text('В дневник'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: order == null
                      ? null
                      : () => _copy(context, order.text, order.summary),
                  child: const Text('Копировать'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

String _tp2Text(CalculatorController ctl, Instrument ins) =>
    'TP2 ${ctl.tp2Value!.toStringAsFixed(ins.priceDigits)} '
    '(RR 1:${ctl.tp2Rr!.toStringAsFixed(1)})';

/// Поле «тикета»: подпись слева, значение справа, строка на тонкой линии.
class _Field extends StatelessWidget {
  const _Field({
    required this.fieldKey,
    required this.label,
    required this.controller,
    required this.onChanged,
    this.error,
    this.helper,
    this.hint,
    this.suffix,
    this.onBlur,
  });
  final Key fieldKey;
  final Widget label;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback? onBlur;
  final String? error;
  final String? helper;
  final String? hint;
  final String? suffix;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final field = TextField(
      key: fieldKey,
      onTapOutside: hideKeyboard,
      controller: controller,
      onChanged: onChanged,
      keyboardType: _numKeyboard,
      inputFormatters: [_numFormatter],
      textAlign: TextAlign.end,
      style: DisciploText.number(size: 16),
      cursorColor: c.accent,
      decoration: InputDecoration(
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        errorBorder: InputBorder.none,
        focusedErrorBorder: InputBorder.none,
        contentPadding: const EdgeInsets.symmetric(vertical: 10),
        hintText: hint,
        hintStyle: TextStyle(color: c.textSecondary, fontSize: 13),
        suffixText: suffix == null ? null : ' $suffix',
        suffixStyle: DisciploText.number(size: 16, color: c.textSecondary),
      ),
    );
    final input = onBlur == null
        ? field
        : Focus(
            onFocusChange: (f) {
              if (!f) onBlur!();
            },
            child: field,
          );
    final note = error ?? helper;
    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: error == null ? c.line : c.forbidden),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              children: [
                Expanded(
                  flex: 5,
                  child: DefaultTextStyle.merge(
                    style: TextStyle(fontSize: 13, color: c.textSecondary),
                    child: label,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(flex: 4, child: input),
              ],
            ),
          ),
          if (note != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                note,
                style: TextStyle(
                  fontSize: 12,
                  height: 16 / 12,
                  color: error == null ? c.textSecondary : c.forbidden,
                ),
              ),
            ),
        ],
      ),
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

class _Result extends StatelessWidget {
  const _Result({required this.ins, required this.res, required this.ctl});
  final Instrument ins;
  final LotResult? res;
  final CalculatorController ctl;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final r = res;
    final lotStyle = DisciploText.number(size: 52, weight: FontWeight.w500);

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
    final tp2 = ctl.tp2Rr == null ? null : ctl.tp2Value!.toStringAsFixed(d);
    final lotDec = decimalsOf(ins.lotStep);

    /// Строка «метка · цена ... сумма $»; нажатие копирует цену.
    Widget priceRow(
      String k,
      String price, {
      String? note,
      String? sum,
      Key? sumKey,
      Color? sumColor,
    }) {
      final line = Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 44,
            child: Text(
              k,
              style: TextStyle(fontSize: 13, color: c.textSecondary),
            ),
          ),
          Expanded(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text(price, style: DisciploText.number(size: 15)),
                if (note != null)
                  Text(
                    note,
                    style: TextStyle(fontSize: 12, color: c.textSecondary),
                  ),
              ],
            ),
          ),
          if (sum != null) ...[
            const SizedBox(width: 8),
            Text(
              sum,
              key: sumKey,
              textAlign: TextAlign.end,
              style: DisciploText.number(size: 15, color: sumColor),
            ),
          ],
        ],
      );
      return InkWell(
        key: Key('copy_$k'),
        onTap: () => _copy(context, price, '$k $price скопирован'),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: line,
        ),
      );
    }

    Widget sumRow(String k, String v, Color color, Key key) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              k,
              style: TextStyle(fontSize: 13, color: c.textSecondary),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            v,
            key: key,
            textAlign: TextAlign.end,
            style: DisciploText.number(size: 15, color: color),
          ),
        ],
      ),
    );

    Widget infoRow(String k, String v) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(k, style: TextStyle(fontSize: 12, color: c.textSecondary)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              v,
              textAlign: TextAlign.end,
              style: DisciploText.number(size: 12, color: c.textSecondary),
            ),
          ),
        ],
      ),
    );

    final loss = r.lossAtSl;
    final tp1Full = r.profitAtTp1Full;
    final tp2Full = r.profitAtTp2Full;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Caption('Лот'),
        InkWell(
          key: const Key('copy_Лот'),
          onTap: r.lot <= 0
              ? null
              : () => _copy(context, lotText, 'Лот $lotText скопирован'),
          child: Text(lotText, key: const Key('lot_value'), style: lotStyle),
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
            color: DisciploColors.text,
            icon: Icons.warning_amber,
            child: Text(r.warning!),
          ),
        ],
        const SizedBox(height: 8),
        Divider(color: c.line),
        priceRow(
          'SL',
          r.slPrice.toStringAsFixed(d),
          sum: loss == null ? null : _usd(-loss),
          sumKey: const Key('usd_sl'),
          sumColor: c.forbidden,
        ),
        if (r.warning == null)
          priceRow(
            'TP1',
            r.tp1.toStringAsFixed(d),
            note: 'RR 1:5',
            sum: tp1Full == null ? null : _usd(tp1Full),
            sumKey: const Key('usd_tp1_full'),
            sumColor: c.allowed,
          ),
        if (tp2 != null)
          priceRow(
            'TP2',
            tp2,
            note: 'RR 1:${ctl.tp2Rr!.toStringAsFixed(1)}',
            sum: tp2Full == null ? null : _usd(tp2Full),
            sumKey: const Key('usd_tp2_full'),
            sumColor: c.allowed,
          ),
        if (r.lot > 0) ...[
          Divider(color: c.line),
          const SizedBox(height: 8),
          const Caption('По плану (50% на TP1 + БУ)'),
          const SizedBox(height: 4),
          if (!r.canSplit)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                'Лот ${r.lot.toStringAsFixed(lotDec)} \u2014 50% закрыть нельзя',
                key: const Key('usd_no_split'),
                style: const TextStyle(color: DisciploColors.text),
              ),
            )
          else ...[
            sumRow(
              '50% на TP1 · ${r.planHalfLot.toStringAsFixed(lotDec)} лот',
              _usd(r.planTp1Half!),
              c.allowed,
              const Key('usd_plan_half'),
            ),
            sumRow(
              'Остаток в БУ: итог',
              _usd(r.planTotalBe!),
              c.allowed,
              const Key('usd_plan_be'),
            ),
            if (r.planTotalTp2 != null)
              sumRow(
                'Остаток до TP2: итог',
                _usd(r.planTotalTp2!),
                c.allowed,
                const Key('usd_plan_tp2'),
              ),
          ],
        ],
        if (r.warning == null) ...[
          const SizedBox(height: 8),
          Caption('На TP1 закрыть 50% и стоп в БУ'),
        ],
        const SizedBox(height: 12),
        infoRow('Факт. риск', '${r.actualRiskUsd.toStringAsFixed(2)} \$$pct'),
        infoRow(
          'Стоп',
          '${r.stopPoints.toStringAsFixed(decimalsOf(ins.pointSize) > 0 ? 1 : 0)} п.',
        ),
        infoRow(
          '1 п. на 1 лот',
          '${r.pointValueUsd.toStringAsFixed(2)} \$ (сверь с MT5)',
        ),
      ],
    );
  }
}

String _usd(double v, {bool sign = true}) {
  final two = v.abs().toStringAsFixed(2);
  // целые суммы без копеек: «+500 \$», остальные с копейками
  final t = two.endsWith('.00') ? two.substring(0, two.length - 3) : two;
  if (!sign) return '$t \$';
  return '${v < 0 ? '\u2212' : '+'}$t \$';
}
