import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

enum AccessStatus { unknown, granted, denied, permanentlyDenied }

/// Доступ к музыке. Настоящий — на permission_handler, в тестах — фейк.
abstract class PermissionService {
  Future<AccessStatus> status();
  Future<AccessStatus> request();
  Future<void> openSettings();
}

class DevicePermissionService implements PermissionService {
  // Permission.audio на Android 13+ — READ_MEDIA_AUDIO, на старых — READ_EXTERNAL_STORAGE.
  static AccessStatus _map(PermissionStatus s) => switch (s) {
        PermissionStatus.granted || PermissionStatus.limited => AccessStatus.granted,
        PermissionStatus.permanentlyDenied => AccessStatus.permanentlyDenied,
        _ => AccessStatus.denied,
      };

  @override
  Future<AccessStatus> status() async => _map(await Permission.audio.status);

  @override
  Future<AccessStatus> request() async {
    final audio = await Permission.audio.request();
    if (audio.isGranted) {
      // Уведомление нужно для управления из шторки. Отказ не мешает играть.
      await Permission.notification.request();
    }
    return _map(audio);
  }

  @override
  Future<void> openSettings() async {
    await openAppSettings();
  }
}

final permissionServiceProvider = Provider<PermissionService>((ref) => DevicePermissionService());

class AccessController extends Notifier<AccessStatus> {
  @override
  AccessStatus build() {
    Future(refresh);
    return AccessStatus.unknown;
  }

  Future<void> refresh() async {
    final s = await ref.read(permissionServiceProvider).status();
    state = s;
  }

  Future<void> request() async {
    state = await ref.read(permissionServiceProvider).request();
  }

  Future<void> openSettings() => ref.read(permissionServiceProvider).openSettings();
}

final accessProvider = NotifierProvider<AccessController, AccessStatus>(AccessController.new);
