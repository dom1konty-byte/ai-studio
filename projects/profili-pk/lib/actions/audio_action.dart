import '../models/action_config.dart';
import '../platform/apis.dart';
import 'action.dart';

class AudioAction implements ProfileAction {
  AudioAction(this.cfg, this.api);
  final AudioConfig cfg;
  final AudioApi api;

  @override
  Future<Snapshot> capture() async {
    final def = api.defaultDeviceId() ?? '';
    final target = cfg.deviceId.isNotEmpty ? cfg.deviceId : def;
    String mic = '';
    if (cfg.micId.isNotEmpty) {
      try {
        mic = api.defaultCaptureId() ?? '';
      } catch (_) {}
    }
    return {
      'micDefaultId': mic,
      'defaultId': def,
      'targetId': target,
      'volume': target.isEmpty ? null : api.getVolume(target),
      'mute': target.isEmpty ? null : api.getMute(target),
    };
  }

  @override
  Future<void> apply(Snapshot before) async {
    final target = before['targetId'] as String;
    if (cfg.deviceId.isNotEmpty && cfg.deviceId != before['defaultId']) api.setDefault(cfg.deviceId);
    if (cfg.volume != null) api.setVolume(target, cfg.volume!);
    if (cfg.mute != null) api.setMute(target, cfg.mute!);
    if (cfg.micId.isNotEmpty && cfg.micId != before['micDefaultId']) api.setDefaultCapture(cfg.micId);
  }

  @override
  Future<void> revert(Snapshot before) async {
    final target = before['targetId'] as String;
    final def = before['defaultId'] as String;
    final errors = <String>[];
    // Громкость возвращаем, даже если с устройством что-то не так; ошибки собираем.
    try {
      if (target.isNotEmpty) {
        final v = before['volume'] as int?;
        if (cfg.volume != null && v != null && api.getVolume(target) != v) api.setVolume(target, v);
        final m = before['mute'] as bool?;
        if (cfg.mute != null && m != null && api.getMute(target) != m) api.setMute(target, m);
      }
    } catch (e) {
      errors.add('громкость: $e');
    }
    try {
      if (def.isNotEmpty && api.defaultDeviceId() != def) {
        if (!api.devices().any((d) => d.id == def)) {
          errors.add('прежнее устройство звука не подключено');
        } else {
          api.setDefault(def);
        }
      }
    } catch (e) {
      errors.add('устройство: $e');
    }
    try {
      final mic = (before['micDefaultId'] as String?) ?? '';
      if (cfg.micId.isNotEmpty && mic.isNotEmpty && api.defaultCaptureId() != mic) {
        if (!api.captureDevices().any((d) => d.id == mic)) {
          errors.add('прежний микрофон не подключён');
        } else {
          api.setDefaultCapture(mic);
        }
      }
    } catch (e) {
      errors.add('микрофон: $e');
    }
    if (errors.isNotEmpty) throw StateError(errors.join('; '));
  }
}
