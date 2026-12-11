import 'package:damir_trade/ui/keyboard.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../logic/sessions.dart';
import '../../logic/trade.dart';
import '../../models/violations.dart';
import '../../state/app_deps.dart';
import '../../state/calculator_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'screenshot_view.dart';

/// Данные, которые калькулятор подставляет в новую сделку.
class TradePrefill {
  const TradePrefill({
    required this.symbol,
    required this.isBuy,
    this.lot,
    this.riskUsd,
    this.note,
  });
  final String? note;
  final String symbol;
  final bool isBuy;
  final double? lot;
  final double? riskUsd;
}

class TradeFormScreen extends StatefulWidget {
  const TradeFormScreen({
    super.key,
    required this.deps,
    this.trade,
    this.prefill,
  });
  final AppDeps deps;

  /// Редактирование существующей сделки.
  final Trade? trade;
  final TradePrefill? prefill;

  @override
  State<TradeFormScreen> createState() => _TradeFormScreenState();
}

class _TradeFormScreenState extends State<TradeFormScreen> {
  late DateTime _openedAt;
  String? _symbol;
  Direction _direction = Direction.buy;
  Zone? _zone;
  bool _choch = false;
  TradeResult? _result;
  final _rr = TextEditingController();
  final _lot = TextEditingController();
  final _risk = TextEditingController();
  bool _plan = true;
  final Set<String> _violations = {};
  Session _session = Session.outside;
  bool _manual = false;
  SessionBounds _bounds = const SessionBounds();
  String? _screenshot;
  final _note = TextEditingController();

  final List<String> _newScreens = [];
  final List<String> _replacedScreens = [];
  bool _dirty = false;
  bool _submitted = false;
  bool _saving = false;
  String? _screenError;

  bool get _isEdit => widget.trade?.id != null;

  @override
  void initState() {
    super.initState();
    final t = widget.trade;
    final p = widget.prefill;
    if (t != null) {
      _openedAt = t.openedAt;
      _symbol = t.symbol;
      _direction = t.direction;
      _zone = t.zone;
      _choch = t.choch;
      _result = t.result;
      _rr.text = t.rr.toString();
      _lot.text = t.lot?.toString() ?? '';
      _risk.text = t.riskUsd?.toString() ?? '';
      _plan = t.planFollowed;
      _violations.addAll(t.violations);
      _session = t.session;
      _manual = t.sessionManual;
      _screenshot = t.screenshot;
      _note.text = t.note;
    } else {
      final n = DateTime.now().toUtc();
      _openedAt = DateTime.utc(n.year, n.month, n.day, n.hour, n.minute);
      if (p != null) {
        _symbol = p.symbol;
        _direction = p.isBuy ? Direction.buy : Direction.sell;
        _lot.text = p.lot?.toString() ?? '';
        _risk.text = p.riskUsd?.toStringAsFixed(2) ?? '';
        _note.text = p.note ?? '';
      } else {
        final v = widget.deps.instruments.visible;
        _symbol = v.isEmpty ? null : v.first.symbol;
      }
      _session = detectSession(_openedAt, _bounds);
    }
    widget.deps.settings.loadBounds().then((b) {
      if (!mounted) return;
      setState(() {
        _bounds = b;
        if (!_manual) _session = detectSession(_openedAt, _bounds);
      });
    });
  }

  @override
  void dispose() {
    _rr.dispose();
    _lot.dispose();
    _risk.dispose();
    _note.dispose();
    super.dispose();
  }

  void _touch([VoidCallback? fn]) => setState(() {
    _dirty = true;
    fn?.call();
  });

  String _two(int v) => v.toString().padLeft(2, '0');

  String get _dateText {
    final l = toLocalUtc5(_openedAt);
    return '${_two(l.day)}.${_two(l.month)}.${l.year}  ${_two(l.hour)}:${_two(l.minute)}';
  }

  Future<void> _pickDate() async {
    final l = toLocalUtc5(_openedAt);
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime(l.year, l.month, l.day),
      firstDate: DateTime(2015),
      lastDate: DateTime(2100),
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: l.hour, minute: l.minute),
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (t == null) return;
    _touch(() {
      _openedAt = DateTime.utc(
        d.year,
        d.month,
        d.day,
        t.hour,
        t.minute,
      ).subtract(localOffset);
      if (!_manual) _session = detectSession(_openedAt, _bounds);
    });
  }

  Future<void> _pickSymbol() async {
    final list = widget.deps.instruments.visible.map((e) => e.symbol).toList();
    if (_symbol != null && !list.contains(_symbol)) list.add(_symbol!);
    final s = await pickOption<String>(
      context,
      title: 'Инструмент',
      options: [for (final e in list) (e, e)],
      selected: _symbol,
    );
    if (s != null) _touch(() => _symbol = s);
  }

  Future<void> _pickSession() async {
    final s = await pickOption<String>(
      context,
      title: 'Сессия',
      selected: _manual ? _session.name : 'auto',
      options: [
        ('auto', 'Определить автоматически'),
        for (final e in Session.values) (e.name, e.label),
      ],
    );
    if (s == null) return;
    _touch(() {
      if (s == 'auto') {
        _manual = false;
        _session = detectSession(_openedAt, _bounds);
      } else {
        _manual = true;
        _session = Session.parse(s);
      }
    });
  }

  Future<void> _pickScreen() async {
    try {
      final x = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 2000,
        imageQuality: 85,
      );
      if (x == null) return;
      final name = await widget.deps.screens.save(x.path);
      _newScreens.add(name);
      if (_screenshot != null) _replacedScreens.add(_screenshot!);
      _touch(() {
        _screenshot = name;
        _screenError = null;
      });
    } catch (_) {
      if (mounted) setState(() => _screenError = 'Не удалось прикрепить файл');
    }
  }

  void _removeScreen() {
    if (_screenshot != null) _replacedScreens.add(_screenshot!);
    _touch(() => _screenshot = null);
  }

  double? get _rrValue => parseNum(_rr.text.replaceAll('−', '-'));

  String? get _rrError => rrResultError(_result, _rrValue);

  Future<void> _save() async {
    if (_saving) return;
    final rr = _rrValue;
    if (_symbol == null || _zone == null || _result == null || rr == null) {
      setState(() => _submitted = true);
      return;
    }
    if (rrResultError(_result, rr) != null) {
      setState(() => _submitted = true);
      return;
    }
    setState(() => _saving = true);
    try {
      final ins = widget.deps.instruments.bySymbol(_symbol);
      final base = widget.trade;
      final t = Trade(
        id: base?.id,
        openedAt: _openedAt,
        instrumentId: ins?.id ?? base?.instrumentId,
        symbol: _symbol!,
        direction: _direction,
        zone: _zone!,
        choch: _choch,
        rr: rr,
        result: _result!,
        planFollowed: _plan,
        violations: _plan
            ? const []
            : [
                for (final k in violationLabels.keys)
                  if (_violations.contains(k)) k,
              ],
        session: _session,
        sessionManual: _manual,
        lot: parseNum(_lot.text),
        riskUsd: parseNum(_risk.text),
        screenshot: _screenshot,
        note: _note.text.trim(),
        createdAt: base?.createdAt,
      );
      await widget.deps.journal.save(t);
      // Сделка сохранена: дальше любые сбои не должны вернуть на «Повторите»,
      // иначе повторное сохранение создаст дубль.
      _dirty = false;
      final old = _replacedScreens.where((n) => n != _screenshot).toList();
      _replacedScreens.clear();
      final screens = widget.deps.screens;
      if (mounted) Navigator.of(context).pop();
      for (final n in old) {
        try {
          await screens.delete(n);
        } catch (_) {}
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Не удалось сохранить. Повторите')),
      );
    }
  }

  Future<void> _close() async {
    if (_dirty) {
      final ok = await confirm(
        context,
        title: 'Выйти без сохранения?',
        body: 'Введённые данные пропадут.',
        ok: 'Выйти',
        cancel: 'Остаться',
      );
      if (!ok) return;
      for (final n in _newScreens) {
        await widget.deps.screens.delete(n);
      }
    }
    _dirty = false;
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Закрыть',
            icon: const Icon(Icons.close),
            onPressed: _close,
          ),
          title: Text(_isEdit ? 'Сделка' : 'Новая сделка'),
          actions: [
            _saving
                ? const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : TextButton(onPressed: _save, child: const Text('Сохранить')),
          ],
        ),
        body: Narrow(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              _Section(
                'Дата и время входа (UTC+5)',
                child: _TapField(
                  text: _dateText,
                  icon: Icons.event,
                  onTap: _pickDate,
                  mono: true,
                ),
              ),
              _Section(
                'Инструмент',
                error: _submitted && _symbol == null
                    ? 'Выберите инструмент'
                    : null,
                child: _TapField(
                  text: _symbol ?? 'Не выбран',
                  icon: Icons.expand_more,
                  onTap: _pickSymbol,
                  mono: true,
                ),
              ),
              _Section(
                'Направление',
                child: SegmentedButton<Direction>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: Direction.buy,
                      label: Text('Buy', style: TextStyle(color: c.buy)),
                    ),
                    ButtonSegment(
                      value: Direction.sell,
                      label: Text('Sell', style: TextStyle(color: c.sell)),
                    ),
                  ],
                  selected: {_direction},
                  onSelectionChanged: (s) => _touch(() => _direction = s.first),
                ),
              ),
              _Section(
                'Зона',
                error: _submitted && _zone == null ? 'Выберите зону' : null,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final z in Zone.values)
                      ChoiceChip(
                        label: Text(z.label),
                        selected: _zone == z,
                        onSelected: (_) => _touch(() => _zone = z),
                      ),
                  ],
                ),
              ),
              _Section(
                'CHoCH был',
                child: _YesNo(
                  value: _choch,
                  onChanged: (v) => _touch(() => _choch = v),
                ),
              ),
              _Section(
                'Результат',
                error: _submitted && _result == null
                    ? 'Выберите результат'
                    : null,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final r in TradeResult.values)
                      ChoiceChip(
                        label: Text(r.label),
                        selected: _result == r,
                        onSelected: (_) => _touch(() {
                          _result = r;
                          final d = defaultRrFor(r);
                          if (d != null && _rr.text.trim().isEmpty) {
                            _rr.text = d.toString();
                          }
                        }),
                      ),
                  ],
                ),
              ),
              _Section(
                'RR факт',
                error: _submitted && _rrValue == null
                    ? 'Введите RR, например 5 или -1'
                    : _rrError,
                child: TextField(
                  onTapOutside: hideKeyboard,
                  controller: _rr,
                  onChanged: (_) => _touch(),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\-−]')),
                  ],
                  style: DisciploText.number(size: 18),
                  decoration: InputDecoration(
                    hintText: '-1.0',
                    errorText:
                        (_submitted && _rrValue == null) || _rrError != null
                        ? ' '
                        : null,
                    errorStyle: const TextStyle(height: 0, fontSize: 0),
                  ),
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _Section(
                      'Лот',
                      child: _NumInput(
                        controller: _lot,
                        onChanged: () => _touch(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _Section(
                      r'Риск, $',
                      child: _NumInput(
                        controller: _risk,
                        onChanged: () => _touch(),
                      ),
                    ),
                  ),
                ],
              ),
              _Section(
                'План соблюдён',
                child: _YesNo(
                  value: _plan,
                  onChanged: (v) => _touch(() => _plan = v),
                ),
              ),
              if (!_plan)
                _Section(
                  'Нарушения',
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final e in violationLabels.entries)
                        FilterChip(
                          label: Text(e.value),
                          selected: _violations.contains(e.key),
                          showCheckmark: false,
                          selectedColor: c.forbidden.withValues(alpha: 0.12),
                          side: BorderSide(
                            color: _violations.contains(e.key)
                                ? c.forbidden
                                : c.line,
                            width: _violations.contains(e.key) ? 2 : 1,
                          ),
                          onSelected: (v) => _touch(
                            () => v
                                ? _violations.add(e.key)
                                : _violations.remove(e.key),
                          ),
                        ),
                    ],
                  ),
                ),
              _Section(
                'Сессия',
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ActionChip(
                    avatar: Icon(
                      Icons.schedule,
                      size: 18,
                      color: c.textSecondary,
                    ),
                    label: Text(
                      '${_session.label} · ${_manual ? 'вручную' : 'авто'}',
                    ),
                    onPressed: _pickSession,
                  ),
                ),
              ),
              _Section(
                'Скрин',
                error: _screenError,
                child: _ScreenBox(
                  deps: widget.deps,
                  name: _screenshot,
                  onPick: _pickScreen,
                  onRemove: _removeScreen,
                ),
              ),
              _Section(
                'Заметка',
                child: TextField(
                  onTapOutside: hideKeyboard,
                  controller: _note,
                  onChanged: (_) => _touch(),
                  minLines: 3,
                  maxLines: 8,
                  keyboardType: TextInputType.multiline,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, {required this.child, this.error});
  final String title;
  final Widget child;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Caption(title),
          ),
          child,
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                error!,
                style: TextStyle(color: c.forbidden, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }
}

class _TapField extends StatelessWidget {
  const _TapField({
    required this.text,
    required this.icon,
    required this.onTap,
    this.mono = false,
  });
  final String text;
  final IconData icon;
  final VoidCallback onTap;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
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
                text,
                style: mono ? DisciploText.number(size: 18) : null,
              ),
            ),
            Icon(icon, color: c.textSecondary),
          ],
        ),
      ),
    );
  }
}

class _NumInput extends StatelessWidget {
  const _NumInput({required this.controller, required this.onChanged});
  final TextEditingController controller;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => TextField(
    onTapOutside: hideKeyboard,
    controller: controller,
    onChanged: (_) => onChanged(),
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\s]'))],
    style: DisciploText.number(size: 18),
  );
}

class _YesNo extends StatelessWidget {
  const _YesNo({required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SegmentedButton<bool>(
    showSelectedIcon: false,
    segments: const [
      ButtonSegment(value: true, label: Text('Да')),
      ButtonSegment(value: false, label: Text('Нет')),
    ],
    selected: {value},
    onSelectionChanged: (s) => onChanged(s.first),
  );
}

class _ScreenBox extends StatelessWidget {
  const _ScreenBox({
    required this.deps,
    required this.name,
    required this.onPick,
    required this.onRemove,
  });
  final AppDeps deps;
  final String? name;
  final VoidCallback onPick;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    if (name == null) {
      return InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onPick,
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: c.line),
              color: c.surface1,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.add_photo_alternate_outlined,
                  color: c.textSecondary,
                ),
                const SizedBox(height: 8),
                const Text('Добавить из галереи'),
              ],
            ),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: ScreenshotView(path: deps.screens.pathFor(name!)),
          ),
        ),
        Row(
          children: [
            TextButton(onPressed: onPick, child: const Text('Заменить')),
            TextButton(onPressed: onRemove, child: const Text('Убрать')),
          ],
        ),
      ],
    );
  }
}
