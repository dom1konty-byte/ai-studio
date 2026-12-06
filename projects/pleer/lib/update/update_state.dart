import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

import '../storage/prefs.dart';
import 'updater.dart';

const _lastCheckKey = 'update_last_check';
const checkInterval = Duration(hours: 6);

final httpClientProvider = Provider<http.Client>((ref) => http.Client());
final apkInstallerProvider = Provider<ApkInstaller>((ref) => ChannelApkInstaller());
final updaterProvider = Provider<Updater>((ref) => Updater(ref.watch(httpClientProvider)));

/// Версия и номер сборки приложения.
final packageInfoProvider = FutureProvider<PackageInfo>((ref) => PackageInfo.fromPlatform());

class UpdateState {
  const UpdateState({this.info, this.progress, this.downloading = false, this.message});

  final UpdateInfo? info;

  /// 0..1 при скачивании, null — размер неизвестен.
  final double? progress;
  final bool downloading;

  /// Короткая подсказка для пользователя (снэкбар).
  final String? message;

  bool get available => info != null;
}

class UpdateController extends Notifier<UpdateState> {
  @override
  UpdateState build() => const UpdateState();

  Future<int?> _currentBuild() async {
    try {
      return int.tryParse((await ref.read(packageInfoProvider.future)).buildNumber);
    } catch (_) {
      return null;
    }
  }

  /// При запуске: не чаще раза в 6 часов, ошибки молча.
  Future<void> checkOnStart() async {
    final prefs = ref.read(sharedPrefsProvider);
    final last = prefs.getInt(_lastCheckKey) ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - last < checkInterval.inMilliseconds && now >= last) return;
    await check();
  }

  /// Проверка по кнопке. Возвращает исход, чтобы показать результат.
  Future<CheckOutcome> check() async {
    final build = await _currentBuild();
    if (build == null) return CheckOutcome.failed;
    final result = await ref.read(updaterProvider).check(build);
    if (result.outcome != CheckOutcome.failed) {
      unawaited(ref.read(sharedPrefsProvider).setInt(_lastCheckKey, DateTime.now().millisecondsSinceEpoch));
    }
    if (result.outcome == CheckOutcome.available && !state.downloading) {
      state = UpdateState(info: result.info);
    } else if (result.outcome == CheckOutcome.upToDate) {
      state = const UpdateState();
    }
    return result.outcome;
  }

  void clearMessage() {
    state = UpdateState(info: state.info, progress: state.progress, downloading: state.downloading);
  }

  /// Скачать и запустить установку.
  Future<void> install() async {
    final info = state.info;
    if (info == null || state.downloading) return;
    final installer = ref.read(apkInstallerProvider);
    try {
      if (!await installer.canInstall()) {
        state = UpdateState(info: info, message: 'Разреши Волне устанавливать обновления');
        await installer.openInstallSettings();
        return;
      }
      state = UpdateState(info: info, downloading: true, progress: 0);
      final dir = await installer.cacheDir();
      final file = await ref.read(updaterProvider).download(info, dir, (p) {
        state = UpdateState(info: info, downloading: true, progress: p);
      });
      state = UpdateState(info: info);
      await installer.install(file.path);
    } catch (_) {
      state = UpdateState(info: info, message: 'Не удалось скачать обновление');
    }
  }
}

final updateProvider = NotifierProvider<UpdateController, UpdateState>(UpdateController.new);
