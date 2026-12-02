import 'package:material_ui/material_ui.dart';

import '../platform/apis.dart';
import '../state/app_controller.dart';

/// Значок по имени устройства: наушники -> 🎧, остальное -> 🔊.
String audioIcon(String name) {
  final n = name.toLowerCase();
  return (n.contains('науш') || n.contains('headphone') || n.contains('headset') || n.contains('гарнитур'))
      ? '🎧'
      : '🔊';
}

/// Быстрый звук: устройство вывода и громкость. Работает без профиля.
class QuickSound extends StatefulWidget {
  const QuickSound({super.key, required this.controller});
  final AppController controller;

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
    final value = _devs.any((d) => d.id == _cur) ? _cur : null;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(
        width: 210,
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
      ),
      SizedBox(
        width: 140,
        child: Slider(
          key: const Key('quick-volume'),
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
      SizedBox(width: 44, child: Text(_hasVol ? '${_vol.round()}%' : '—', textAlign: TextAlign.end)),
    ]);
  }
}
