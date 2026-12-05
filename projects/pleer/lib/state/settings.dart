import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../storage/prefs.dart';

/// Значение выключателя «Анимации» (хранится в shared_preferences).
class AnimationsSetting extends Notifier<bool> {
  static const key = 'animations';

  @override
  bool build() => ref.read(sharedPrefsProvider).getBool(key) ?? true;

  void set(bool value) {
    state = value;
    unawaited(ref.read(sharedPrefsProvider).setBool(key, value));
  }
}

final animationsSettingProvider = NotifierProvider<AnimationsSetting, bool>(AnimationsSetting.new);

/// Версия для экрана настроек (совпадает с pubspec.yaml).
const appVersion = '1.0.0 (1)';
