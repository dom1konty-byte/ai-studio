import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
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
  // Android 13+ (SDK 33): READ_MEDIA_AUDIO = Permission.audio.
  // Android 12 и старше: READ_EXTERNAL_STORAGE = Permission.storage
  // (Permission.audio там всегда «denied» — так было на Samsung S8 / Android 9).
  int? _sdk;

  Future<Permission> _musicPermission() async {
    if (!Platform.isAndroid) return Permission.audio;
    _sdk ??= (await DeviceInfoPlugin().androidInfo).version.sdkInt;
    return _sdk! >= 33 ? Permission.audio : Permission.storage;
  }

  static AccessStatus _map(PermissionStatus s) => switch (s) {
        PermissionStatus.granted || PermissionStatus.limited => AccessStatus.granted,
        PermissionStatus.permanentlyDenied => AccessStatus.permanentlyDenied,
        _ => AccessStatus.denied,
      };

  @override
  Future<AccessStatus> status() async => Platform.isIOS ? AccessStatus.granted : _map(await (await _musicPermission()).status);

  @override
  Future<AccessStatus> request() async {
    if (Platform.isIOS) return AccessStatus.granted;
    final audio = await (await _musicPermission()).request();
    if (audio.isGranted && (_sdk ?? 33) >= 33) {
      // Уведомление (Android 13+) нужно для управления из шторки. Отказ не мешает играть.
      await Permission.notification.request();
    }
    return _map(audio);
  }

  @override
  Future<void> openSettings() async {
    if (Platform.isIOS) return;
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
