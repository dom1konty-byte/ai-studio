import 'package:material_ui/material_ui.dart';

import '../core/accent.dart';
import '../models/audio_kind.dart';
import '../platform/apis.dart';
import '../state/app_controller.dart';

/// Значок по имени устройства: наушники -> 🎧, остальное -> 🔊.
String audioIcon(String name) => isHeadphoneName(name) ? '🎧' : '🔊';

/// Быстрый звук: устройство вывода и громкость. Работает без профиля.
class QuickSound extends StatefulWidget {
  const QuickSound({super.key, required this.controller, this.accent = const Color(0xFF6EA8FF), this.compact = false});
  final AppController controller;

  /// Узкое окно: короткий ползунок.
  final bool compact;

  /// Акцент выбранного профиля: выбранный сегмент и ползунок.
  final Color accent;

  @override
  State<QuickSound> createState() => _QuickSoundState();
}

class _QuickSoundState extends State<QuickSound> {
  List<AudioDevice> _devs = const [];
  String? _cur;
  double _vol = 0;
  bool _drag = false;
  bool _dragFailed = false;
  bool _hasVol = true;

  AppController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    _read();
    c.addListener(_onChange);
  }

  @override
  void dispose() {
    c.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (!_drag && mounted) setState(_read);
  }

  void _read({bool refresh = false}) {
    final st = c.audioState(refresh: refresh);
    _devs = st.devices;
    _cur = st.currentId;
    _hasVol = st.volume != null;
    _vol = (st.volume ?? 0).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    if (_devs.isEmpty) return const SizedBox.shrink();
    if (_devs.length <= 3) return _row(_segments());
    final value = _devs.any((d) => d.id == _cur) ? _cur : null;
    return _row(SizedBox(
      width: widget.compact ? 130 : 210,
      child: DropdownButton<String>(
        key: const Key('quick-device'),
        isExpanded: true,
        isDense: true,
        value: value,
        hint: const Text('Звук'),
        underline: const SizedBox.shrink(),
        onTap: () => setState(() => _read(refresh: true)),
        items: [
          for (final d in _devs)
            DropdownMenuItem(
              value: d.id,
              child: Text('${audioIcon(d.name)} ${d.name}', maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (id) {
          if (id == null) return;
          c.switchAudioDevice(id);
          setState(() => _read(refresh: true));
        },
      ),
    ));
  }

  /// До трёх устройств: переключатель-сегменты «🔊 Колонки | 🎧 Наушники».
  Widget _segments() {
    return Container(
      key: const Key('quick-device'),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: const Color(0xCC0A0A0E), borderRadius: BorderRadius.circular(22)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final d in _devs)
          InkWell(
            key: ValueKey('quick-dev-${d.id}'),
            borderRadius: BorderRadius.circular(18),
            onTap: () {
              c.switchAudioDevice(d.id);
              setState(() => _read(refresh: true));
            },
            child: Container(
              constraints: const BoxConstraints(maxWidth: 128, minHeight: 36),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: d.id == _cur ? widget.accent : Colors.transparent,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Tooltip(
                message: d.name,
                child: Text('${audioIcon(d.name)} ${d.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: d.id == _cur ? FontWeight.w700 : FontWeight.w500,
                      color: d.id == _cur ? Color(onAccent(widget.accent.toARGB32())) : Colors.white,
                    )),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _row(Widget device) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      device,
      SizedBox(
        width: widget.compact ? 90 : 120,
        child: Slider(
          key: const Key('quick-volume'),
          activeColor: widget.accent,
          value: _vol.clamp(0, 100),
          min: 0,
          max: 100,
          onChangeStart: (_) {
            _drag = true;
            _dragFailed = false;
          },
          onChanged: !_hasVol
              ? null
              : (v) {
                  setState(() => _vol = v);
                  if (!c.setAudioVolume(v.round(), quiet: true)) _dragFailed = true;
                },
          onChangeEnd: (_) {
            _drag = false;
            if (_dragFailed) {
              _dragFailed = false;
              c.showInfo('Не удалось изменить громкость: ${c.audioError}');
            }
          },
        ),
      ),
      SizedBox(width: widget.compact ? 40 : 44, child: Text(_hasVol ? '${_vol.round()}%' : '—', textAlign: TextAlign.end)),
    ]);
  }
}
