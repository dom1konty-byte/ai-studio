import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/qr_pairing.dart';
import '../services/app_services.dart';
import '../services/qr_scanner.dart';
import '../state/connect_controller.dart';
import '../models/pc.dart';
import '../theme.dart';

/// Подключение: поиск ПК, ручной IP, ввод PIN.
class ConnectScreen extends StatefulWidget {
  const ConnectScreen({
    super.key,
    required this.services,
    required this.onPaired,
    this.onCancel,
  });

  final AppServices services;
  final Future<void> Function(PairedPc pc) onPaired;

  /// Есть сохранённый ПК — можно вернуться к нему.
  final VoidCallback? onCancel;

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen>
    with SingleTickerProviderStateMixin {
  late final ConnectController c;
  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
  );
  final _ip = TextEditingController();
  int _shownShakes = 0;

  @override
  void initState() {
    super.initState();
    final s = widget.services;
    c = ConnectController(
      discovery: s.discovery,
      factory: s.transport,
      deviceName: s.deviceName,
      onPaired: widget.onPaired,
    )..startSearch();
    c.addListener(() {
      if (c.shakes != _shownShakes) {
        _shownShakes = c.shakes;
        _shake.forward(from: 0);
      }
    });
  }

  @override
  void dispose() {
    c.dispose();
    _shake.dispose();
    _ip.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListenableBuilder(
          listenable: c,
          builder: (context, _) => Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                SizedBox(width: 250, child: _left()),
                const SizedBox(width: 12),
                Expanded(child: _right()),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _scanQr() async {
    if (c.busy || c.locked) return;
    final r = await widget.services.scanner.scan(context);
    if (!mounted) return;
    switch (r.status) {
      case QrScanStatus.cancelled:
        return;
      case QrScanStatus.denied:
        c.setError(
          'Нет доступа к камере. Разрешите её в настройках или введите PIN вручную',
        );
      case QrScanStatus.unavailable:
        c.setError('Камера недоступна. Введите PIN вручную');
      case QrScanStatus.scanned:
        final q = QrPairing.parse(r.text ?? '');
        if (q == null) {
          c.setError('Это не QR ПК-панели');
        } else {
          await c.pairFromQr(q);
        }
    }
  }

  Widget _left() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          height: 56,
          child: FilledButton.icon(
            onPressed: c.busy || c.locked ? null : _scanQr,
            icon: const Icon(Icons.qr_code_scanner),
            label: const Text(
              'Сканировать QR с ПК',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            if (c.searching)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            if (c.searching) const SizedBox(width: 8),
            Expanded(
              child: Text(
                c.searching
                    ? 'Ищем ПК…'
                    : (c.found.isEmpty ? 'ПК не найден' : 'Найденные ПК'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 18, color: C.text),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: c.found.isEmpty && !c.showManual
              ? const Text(
                  'Включите ПК с агентом «ПК-панель» в той же сети Wi-Fi.',
                  style: TextStyle(fontSize: 12, color: C.muted),
                )
              : ListView(
                  children: [
                    for (final pc in c.found)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Material(
                          color: identical(pc, c.selected)
                              ? C.tilePressed
                              : C.tile,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: identical(pc, c.selected)
                                ? const BorderSide(color: C.game, width: 2)
                                : BorderSide.none,
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => c.select(pc),
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 56),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              alignment: Alignment.centerLeft,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    pc.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      color: C.text,
                                    ),
                                  ),
                                  Text(
                                    pc.ip,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: C.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (c.showManual) ...[
                      TextField(
                        controller: _ip,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'IP-адрес ПК',
                          hintText: '192.168.1.10',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        onSubmitted: c.useManual,
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        height: 48,
                        child: OutlinedButton(
                          onPressed: () => c.useManual(_ip.text),
                          child: const Text('Использовать адрес'),
                        ),
                      ),
                    ],
                  ],
                ),
        ),
        if (!c.showManual && c.found.isEmpty && !c.searching)
          const SizedBox.shrink(),
        Row(
          children: [
            if (!c.showManual)
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: TextButton(
                    onPressed: () => setState(() => c.showManual = true),
                    child: const Text(
                      'Ввести адрес вручную',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            Expanded(
              child: SizedBox(
                height: 48,
                child: TextButton(
                  onPressed: c.startSearch,
                  child: const Text('Искать снова', maxLines: 1),
                ),
              ),
            ),
          ],
        ),
        if (widget.onCancel != null)
          SizedBox(
            height: 40,
            child: TextButton(
              onPressed: widget.onCancel,
              child: const Text('Отмена'),
            ),
          ),
      ],
    );
  }

  Widget _right() {
    final sel = c.selected;
    final dots = AnimatedBuilder(
      animation: _shake,
      builder: (context, child) => Transform.translate(
        offset: Offset(
          math.sin(_shake.value * math.pi * 6) * 10 * (1 - _shake.value),
          0,
        ),
        child: child,
      ),
      child: Row(
        children: [
          for (var i = 0; i < 6; i++)
            Container(
              width: 16,
              height: 16,
              margin: const EdgeInsets.only(right: 10),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < c.pin.length ? C.text : Colors.transparent,
                border: Border.all(
                  color: c.error != null && c.pin.isEmpty ? C.error : C.muted,
                  width: 1.5,
                ),
              ),
            ),
        ],
      ),
    );
    final String status;
    if (c.locked) {
      status = 'Слишком много попыток. Подождите ${c.lockLeft} с';
    } else {
      status = c.error ?? '';
    }
    return Row(
      children: [
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                sel == null ? 'Выберите ПК слева' : 'PIN для ${sel.name}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 18, color: C.text),
              ),
              const SizedBox(height: 4),
              const Text(
                '6 цифр из значка агента у часов',
                style: TextStyle(fontSize: 12, color: C.muted),
              ),
              const SizedBox(height: 18),
              dots,
              const SizedBox(height: 10),
              SizedBox(
                height: 36,
                child: Text(
                  status,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, color: C.error),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: 160,
                height: 48,
                child: FilledButton(
                  onPressed: c.canSubmit ? c.submit : null,
                  child: c.busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Войти'),
                ),
              ),
            ],
          ),
        ),
        SizedBox(width: 3 * 64 + 2 * 8, child: _keypad()),
      ],
    );
  }

  Widget _keypad() {
    Widget key(String label, VoidCallback? onTap, {IconData? icon}) => SizedBox(
      width: 64,
      height: 56,
      child: Material(
        color: C.tile,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Center(
            child: icon != null
                ? Icon(icon, color: C.text)
                : Text(
                    label,
                    style: const TextStyle(fontSize: 22, color: C.text),
                  ),
          ),
        ),
      ),
    );
    final rows = <List<Widget>>[
      for (var r = 0; r < 3; r++)
        [
          for (var k = 1; k <= 3; k++)
            key('${r * 3 + k}', () => c.addDigit('${r * 3 + k}')),
        ],
      [
        const SizedBox(width: 64, height: 56),
        key('0', () => c.addDigit('0')),
        key('', c.backspace, icon: Icons.backspace_outlined),
      ],
    ];
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: r,
            ),
          ),
      ],
    );
  }
}
