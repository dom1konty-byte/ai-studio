import '../models/action_config.dart';
import '../platform/apis.dart';
import 'action.dart';

class DisplayAction implements ProfileAction {
  DisplayAction(this.cfg, this.api);
  final DisplayConfig cfg;
  final DisplayApi api;

  String _device() {
    final d = cfg.device.isNotEmpty ? cfg.device : api.primaryDevice();
    if (d == null || d.isEmpty) throw StateError('Монитор не найден');
    return d;
  }

  @override
  Future<Snapshot> capture() async {
    final dev = _device();
    final m = api.current(dev);
    if (m == null) throw StateError('Не удалось узнать текущий режим экрана');
    return {'device': dev, 'width': m.width, 'height': m.height, 'hz': m.hz};
  }

  @override
  Future<void> apply(Snapshot before) async {
    final dev = before['device'] as String;
    if (api.current(dev) == cfg.mode) return;
    if (!api.supported(dev).contains(cfg.mode)) {
      throw StateError('Монитор не поддерживает режим ${cfg.mode}');
    }
    api.apply(dev, cfg.mode);
  }

  @override
  Future<void> revert(Snapshot before) async {
    final dev = before['device'] as String;
    final old = DisplayMode(before['width'] as int, before['height'] as int, before['hz'] as int);
    if (api.current(dev) == old) return;
    api.restore(dev, old);
  }
}
