import '../models/action_config.dart';
import '../platform/apis.dart';
import 'action.dart';

class PowerAction implements ProfileAction {
  PowerAction(this.cfg, this.api);
  final PowerConfig cfg;
  final PowerApi api;

  @override
  Future<Snapshot> capture() async {
    final g = api.activeScheme();
    if (g == null) throw StateError('Не удалось узнать текущую схему питания');
    return {'guid': g};
  }

  @override
  Future<void> apply(Snapshot before) async {
    final want = cfg.guid.toLowerCase();
    if (!api.schemes().any((s) => s.guid.toLowerCase() == want)) {
      throw StateError('Схема питания не найдена в Windows');
    }
    if (api.activeScheme()?.toLowerCase() != want) api.setActive(cfg.guid);
  }

  @override
  Future<void> revert(Snapshot before) async {
    final old = before['guid'] as String?;
    if (old == null) return;
    if (api.activeScheme()?.toLowerCase() != old.toLowerCase()) api.setActive(old);
  }
}
