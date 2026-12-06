import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Подменяется в main.dart (настоящее хранилище) и в тестах (SharedPreferences.setMockInitialValues).
final sharedPrefsProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError('sharedPrefsProvider не задан'));
