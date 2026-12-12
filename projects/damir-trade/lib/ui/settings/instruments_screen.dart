import 'package:damir_trade/ui/keyboard.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import '../../logic/instrument.dart';
import '../../state/app_deps.dart';
import '../../state/calculator_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';

class InstrumentsScreen extends StatelessWidget {
  const InstrumentsScreen({super.key, required this.deps});
  final AppDeps deps;

  void _open(BuildContext context, [Instrument? i]) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => InstrumentFormScreen(deps: deps, instrument: i),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return Scaffold(
      appBar: AppBar(title: const Text('Инструменты')),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Добавить инструмент',
        onPressed: () => _open(context),
        child: const Icon(Icons.add),
      ),
      body: Narrow(
        child: ListenableBuilder(
          listenable: deps.instruments,
          builder: (context, _) => ListView(
            padding: const EdgeInsets.only(bottom: 88),
            children: [
              for (final i in deps.instruments.all)
                Container(
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: c.line)),
                  ),
                  child: ListTile(
                    minTileHeight: 56,
                    onTap: () => _open(context, i),
                    title: Text(
                      i.symbol,
                      style: DisciploText.number(
                        size: 18,
                        color: i.archived ? c.textSecondary : null,
                      ),
                    ),
                    subtitle: Text(
                      '${pointLabel(i)}${i.archived ? ' · скрыт' : ''}',
                    ),
                    trailing: Icon(Icons.chevron_right, color: c.textSecondary),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class InstrumentFormScreen extends StatefulWidget {
  const InstrumentFormScreen({super.key, required this.deps, this.instrument});
  final AppDeps deps;
  final Instrument? instrument;

  @override
  State<InstrumentFormScreen> createState() => _InstrumentFormScreenState();
}

class _InstrumentFormScreenState extends State<InstrumentFormScreen> {
  late final _symbol = TextEditingController(
    text: widget.instrument?.symbol ?? '',
  );
  late final _contract = TextEditingController(
    text: widget.instrument == null ? '' : '${widget.instrument!.contractSize}',
  );
  late final _point = TextEditingController(
    text: widget.instrument == null ? '' : '${widget.instrument!.pointSize}',
  );
  late final _currency = TextEditingController(
    text: widget.instrument?.quoteCurrency ?? 'USD',
  );
  late final _minLot = TextEditingController(
    text: '${widget.instrument?.minLot ?? 0.01}',
  );
  late final _step = TextEditingController(
    text: '${widget.instrument?.lotStep ?? 0.01}',
  );
  late final _digits = TextEditingController(
    text: '${widget.instrument?.priceDigits ?? 2}',
  );
  late RateMode _mode = widget.instrument?.rateMode ?? RateMode.none;
  bool _submitted = false;
  String? _dupError;

  bool get _isPreset => widget.instrument?.isPreset ?? false;

  @override
  void dispose() {
    for (final c in [
      _symbol,
      _contract,
      _point,
      _currency,
      _minLot,
      _step,
      _digits,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _pos(TextEditingController c) {
    final v = parseNum(c.text);
    return (v == null || v <= 0) ? 'Введите число больше 0' : null;
  }

  String? get _minLotError =>
      _pos(_minLot) ??
      minLotError(parseNum(_minLot.text), parseNum(_step.text));

  String? get _digitsError {
    final v = int.tryParse(_digits.text.trim());
    return (v == null || v < 0 || v > 8) ? 'Целое число от 0 до 8' : null;
  }

  Future<void> _save() async {
    setState(() {
      _submitted = true;
      _dupError = null;
    });
    if (_symbol.text.trim().isEmpty ||
        _pos(_contract) != null ||
        _pos(_point) != null ||
        _minLotError != null ||
        _pos(_step) != null ||
        _digitsError != null ||
        _currency.text.trim().isEmpty) {
      return;
    }
    final base = widget.instrument;
    final i = Instrument(
      id: base?.id,
      symbol: _symbol.text.trim().toUpperCase(),
      contractSize: parseNum(_contract.text)!,
      pointSize: parseNum(_point.text)!,
      quoteCurrency: _currency.text.trim().toUpperCase(),
      rateMode: _mode,
      lastRate: base?.lastRate,
      minLot: parseNum(_minLot.text)!,
      lotStep: parseNum(_step.text)!,
      priceDigits: int.parse(_digits.text.trim()),
      isPreset: base?.isPreset ?? false,
      sortOrder: base?.sortOrder ?? 0,
      archived: base?.archived ?? false,
    );
    try {
      if (base == null) {
        await widget.deps.instruments.add(i);
      } else {
        await widget.deps.instruments.update(i);
      }
      if (mounted) Navigator.of(context).pop();
    } on DatabaseException {
      if (mounted) setState(() => _dupError = 'Такой инструмент уже есть');
    }
  }

  Widget _field(
    String label,
    TextEditingController c, {
    String? error,
    String? helper,
    bool text = false,
    bool enabled = true,
    bool digitsOnly = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextField(
        onTapOutside: hideKeyboard,
        controller: c,
        enabled: enabled,
        keyboardType: text
            ? TextInputType.text
            : const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: text
            ? null
            : [
                FilteringTextInputFormatter.allow(
                  RegExp(digitsOnly ? r'[0-9]' : r'[0-9.,\s]'),
                ),
              ],
        textCapitalization: text
            ? TextCapitalization.characters
            : TextCapitalization.none,
        style: DisciploText.number(size: 16),
        decoration: InputDecoration(
          labelText: label,
          errorText: _submitted ? error : null,
          helperText: helper,
          helperMaxLines: 3,
          errorMaxLines: 3,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final i = widget.instrument;
    return Scaffold(
      appBar: AppBar(
        title: Text(i == null ? 'Новый инструмент' : i.symbol),
        actions: [TextButton(onPressed: _save, child: const Text('Сохранить'))],
      ),
      body: Narrow(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            _field(
              'Название (символ)',
              _symbol,
              text: true,
              enabled: !_isPreset,
              error:
                  _dupError ??
                  (_symbol.text.trim().isEmpty ? 'Введите название' : null),
            ),
            _field(
              'Размер контракта (единиц в 1 лоте)',
              _contract,
              error: _pos(_contract),
              helper: 'Сверь со спецификацией в MT5',
            ),
            _field(
              'Размер пункта (сколько цены в 1 п.)',
              _point,
              error: _pos(_point),
              helper:
                  'Сверь со спецификацией в MT5. XAUUSD 0.01, EURUSD 0.0001',
            ),
            _field(
              'Валюта котировки',
              _currency,
              text: true,
              error: _currency.text.trim().isEmpty ? 'Введите валюту' : null,
            ),
            const Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: Caption('Режим курса'),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: Transform.translate(
                offset: const Offset(-5, 0),
                child: TextToggle<RateMode>(
                  options: const [
                    (RateMode.none, 'USD'),
                    (RateMode.multiply, 'XXXUSD'),
                    (RateMode.divide, 'USDXXX'),
                  ],
                  selected: _mode,
                  onChanged: (v) => setState(() => _mode = v),
                  fontSize: 15,
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 4, bottom: 16),
              child: Caption(
                'USD: котировка в долларах. XXXUSD: курс как EURUSD (умножить). USDXXX: курс как USDJPY (разделить).',
              ),
            ),
            _field('Минимальный лот', _minLot, error: _minLotError),
            _field('Шаг лота', _step, error: _pos(_step)),
            _field(
              'Знаков в цене',
              _digits,
              error: _digitsError,
              digitsOnly: true,
            ),
            if (i != null) ...[
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () async {
                  await widget.deps.instruments.setArchived(i, !i.archived);
                  if (context.mounted) Navigator.of(context).pop();
                },
                child: Text(
                  i.archived ? 'Показать в списках' : 'Скрыть из списков',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
