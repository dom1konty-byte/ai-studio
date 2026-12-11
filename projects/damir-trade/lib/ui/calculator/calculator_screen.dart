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
import '../widgets/v3.dart';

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
      body: ListenableBuilder(
        listenable: Listenable.merge([ctl, widget.deps.instruments]),
        builder: (context, _) => _body(context),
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
      return const V3Screen(
        title: 'Лот',
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Нет инструментов. Добавьте их в Настройках',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ],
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
    final ok = res != null && !res.hasError;

    final rateError =
        errFor(CalcField.rate) ??
        (res == null &&
                ctl.rate.isNotEmpty &&
                !(parseNum(ctl.rate) != null && parseNum(ctl.rate)! > 0)
            ? 'Курс должен быть больше 0'
            : null);

    final lotDec = decimalsOf(ins.lotStep);
    final riskText = ctl.risk.trim().isEmpty
        ? ''
        : ' · риск ${ctl.risk.trim()}${ctl.riskMode == RiskMode.percent ? '%' : ' \$'}';
    final dirText = ctl.isBuy ? 'Buy' : 'Sell';

    final lotValue = ok ? res.lot : 0.0;
    final Widget big = ok
        ? InkWell(
            key: const Key('copy_Лот'),
            onTap: res.lot <= 0
                ? null
                : () {
                    final t = res.lot.toStringAsFixed(lotDec);
                    _copy(context, t, 'Лот $t скопирован');
                  },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                AnimatedNumber(
                  textKey: const Key('lot_value'),
                  value: lotValue,
                  format: (v) => v.toStringAsFixed(lotDec),
                  style: bigStyle(),
                ),
                const SizedBox(width: 6),
                Text('лот', style: bigUnitStyle()),
              ],
            ),
          )
        : Text('—', style: bigStyle(c.textSecondary));

    final Widget? headerExtra = ok
        ? null
        : Text(
            res == null
                ? 'Заполните вход и стоп'
                : 'Исправьте поле: ${res.error}',
            style: TextStyle(
              fontSize: 14,
              color: res == null
                  ? const Color(0xFF8D8D92)
                  : const Color(0xFFFF7A70),
            ),
          );

    return V3Screen(
      title: 'Лот',
      subtitle: '${ins.symbol} · $dirText$riskText',
      big: big,
      pill: PillButton(
        label: 'Копировать',
        onTap: order == null
            ? null
            : () => _copy(context, order.text, order.summary),
      ),
      headerExtra: headerExtra,
      card: ok ? _GoldCard(ins: ins, res: res, ctl: ctl) : null,
      slivers: [
        sheetList([
          if (ok && res.riskWarning != null)
            _Note(
              color: c.forbidden,
              icon: Icons.warning_amber,
              text: res.riskWarning!,
            ),
          if (ok && res.warning != null)
            _Note(
              color: DisciploColors.text,
              icon: Icons.warning_amber,
              text: res.warning!,
            ),
          WhiteBlock(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    key: const Key('pick_instrument'),
                    onTap: _pickInstrument,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 52),
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              ins.symbol,
                              overflow: TextOverflow.ellipsis,
                              style: DisciploText.number(
                                size: 18,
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
          if (ok) _InfoBlock(ins: ins, res: res, ctl: ctl),
          const SizedBox(height: 4),
          SizedBox(
            height: 56,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF111113),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(30),
                ),
              ),
              onPressed: canJournal ? () => _openJournal(ins, res) : null,
              child: const Text('В дневник'),
            ),
          ),
        ]),
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.color, required this.icon, required this.text});
  final Color color;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => WhiteBlock(
    child: StripeBlock(color: color, icon: icon, child: Text(text)),
  );
}

String _tp2Text(CalculatorController ctl, Instrument ins) =>
    'TP2 ${ctl.tp2Value!.toStringAsFixed(ins.priceDigits)} '
    '(RR 1:${ctl.tp2Rr!.toStringAsFixed(1)})';

/// Поле «тикета»: белая строка, подпись слева, значение справа.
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
    return WhiteBlock(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      borderColor: error == null ? null : c.forbidden,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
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
              padding: const EdgeInsets.only(bottom: 10),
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

const _lossOnGold = Color(0xFFB8322B);
const _gainOnGold = Color(0xFF137A40);

/// Золотая карточка сделки: SL / TP1 / TP2 / план 50% -> БУ, суммы в \$.
class _GoldCard extends StatelessWidget {
  const _GoldCard({required this.ins, required this.res, required this.ctl});
  final Instrument ins;
  final LotResult res;
  final CalculatorController ctl;

  @override
  Widget build(BuildContext context) {
    final r = res;
    final d = ins.priceDigits;
    final lotDec = decimalsOf(ins.lotStep);
    final tp2 = ctl.tp2Rr == null ? null : ctl.tp2Value!.toStringAsFixed(d);
    const dim = Color(0xFF4A4A4E);

    /// Строка «метка цена ... сумма \$»; нажатие копирует цену.
    Widget priceRow(
      String k,
      String price, {
      String? note,
      String? sum,
      Key? sumKey,
      Color? sumColor,
    }) {
      return InkWell(
        key: Key('copy_$k'),
        onTap: () => _copy(context, price, '$k $price скопирован'),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 36),
          child: Row(
            children: [
              SizedBox(
                width: 44,
                child: Text(
                  k,
                  style: const TextStyle(fontSize: 14, color: dim),
                ),
              ),
              Expanded(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    Text(price, style: DisciploText.number(size: 16)),
                    if (note != null)
                      Text(
                        note,
                        style: const TextStyle(fontSize: 12, color: dim),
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
                  style: DisciploText.number(
                    size: 16,
                    weight: FontWeight.w600,
                    color: sumColor,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    Widget sumRow(String k, String v, Key key) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(k, style: const TextStyle(fontSize: 13, color: dim)),
          ),
          const SizedBox(width: 12),
          Text(
            v,
            key: key,
            textAlign: TextAlign.end,
            style: DisciploText.number(
              size: 14,
              weight: FontWeight.w600,
              color: _gainOnGold,
            ),
          ),
        ],
      ),
    );

    final loss = r.lossAtSl;
    final tp1Full = r.profitAtTp1Full;
    final tp2Full = r.profitAtTp2Full;

    return MetalCard(
      metal: Metal.gold,
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const MetalLabel('Сделка · RR 1:5'),
          const SizedBox(height: 8),
          priceRow(
            'SL',
            r.slPrice.toStringAsFixed(d),
            sum: loss == null ? null : _usd(-loss),
            sumKey: const Key('usd_sl'),
            sumColor: _lossOnGold,
          ),
          if (r.warning == null)
            priceRow(
              'TP1',
              r.tp1.toStringAsFixed(d),
              sum: tp1Full == null ? null : _usd(tp1Full),
              sumKey: const Key('usd_tp1_full'),
              sumColor: _gainOnGold,
            ),
          if (tp2 != null)
            priceRow(
              'TP2',
              tp2,
              note: 'RR 1:${ctl.tp2Rr!.toStringAsFixed(1)}',
              sum: tp2Full == null ? null : _usd(tp2Full),
              sumKey: const Key('usd_tp2_full'),
              sumColor: _gainOnGold,
            ),
          if (r.lot > 0) ...[
            const SizedBox(height: 6),
            const Divider(color: Color(0x33000000)),
            const SizedBox(height: 6),
            const Text(
              'По плану (50% на TP1 + БУ)',
              style: TextStyle(fontSize: 12, color: dim),
            ),
            const SizedBox(height: 2),
            if (!r.canSplit)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  'Лот ${r.lot.toStringAsFixed(lotDec)} — 50% закрыть нельзя',
                  key: const Key('usd_no_split'),
                  style: const TextStyle(fontSize: 13),
                ),
              )
            else ...[
              sumRow(
                '50% на TP1 · ${r.planHalfLot.toStringAsFixed(lotDec)} лот',
                _usd(r.planTp1Half!),
                const Key('usd_plan_half'),
              ),
              sumRow(
                'Остаток в БУ: итог',
                _usd(r.planTotalBe!),
                const Key('usd_plan_be'),
              ),
              if (r.planTotalTp2 != null)
                sumRow(
                  'Остаток до TP2: итог',
                  _usd(r.planTotalTp2!),
                  const Key('usd_plan_tp2'),
                ),
            ],
          ],
        ],
      ),
    );
  }
}

/// Факт. риск, стоп в пунктах, стоимость пункта + подсказка про план.
class _InfoBlock extends StatelessWidget {
  const _InfoBlock({required this.ins, required this.res, required this.ctl});
  final Instrument ins;
  final LotResult res;
  final CalculatorController ctl;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final r = res;
    final pct = ctl.balance.isEmpty || (parseNum(ctl.balance) ?? 0) <= 0
        ? ''
        : ' (${(r.actualRiskUsd / parseNum(ctl.balance)! * 100).toStringAsFixed(3)}%)';

    Widget infoRow(String k, String v) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(k, style: TextStyle(fontSize: 13, color: c.textSecondary)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              v,
              textAlign: TextAlign.end,
              style: DisciploText.number(size: 13, color: c.textSecondary),
            ),
          ),
        ],
      ),
    );

    return WhiteBlock(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          infoRow('Факт. риск', '${r.actualRiskUsd.toStringAsFixed(2)} \$$pct'),
          infoRow(
            'Стоп',
            '${r.stopPoints.toStringAsFixed(decimalsOf(ins.pointSize) > 0 ? 1 : 0)} п.',
          ),
          infoRow(
            '1 п. на 1 лот',
            '${r.pointValueUsd.toStringAsFixed(2)} \$ (сверь с MT5)',
          ),
          if (r.warning == null) ...[
            const SizedBox(height: 6),
            const Caption('На TP1 закрыть 50% и стоп в БУ'),
          ],
        ],
      ),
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
