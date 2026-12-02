import '../models/action_config.dart';
import '../platform/apis.dart';
import 'audio_action.dart';
import 'close_apps_action.dart';
import 'display_action.dart';
import 'launch_action.dart';
import 'open_apps_action.dart';
import 'power_action.dart';

typedef Sleeper = Future<void> Function(Duration d);
typedef Snapshot = Map<String, dynamic>;

/// Действие профиля: снимок «как было» -> применить -> откатить по снимку.
/// Откат идемпотентный: если уже как было, ничего не делает.
abstract class ProfileAction {
  Future<Snapshot> capture();
  Future<void> apply(Snapshot before);
  Future<void> revert(Snapshot before);
}

/// Порядок применения: питание -> закрыть программы -> экран -> звук -> открыть программы -> запуск.
/// Приоритет применяется отдельно, когда появится процесс игры. null = не действие.
int? actionOrder(ActionConfig c) => switch (c) {
      PowerConfig() => 0,
      CloseAppsConfig() => 1,
      DisplayConfig() => 2,
      AudioConfig() => 3,
      OpenAppsConfig() => 4,
      LaunchConfig() => 5,
      PriorityConfig() => null,
      DndHintConfig() => null,
      HeavyCloseConfig() => null,
    };

ProfileAction? buildAction(ActionConfig c, Platforms pl, Sleeper sleep) => switch (c) {
      PowerConfig() => PowerAction(c, pl.power),
      CloseAppsConfig() => CloseAppsAction(c, pl.process, pl.shell, sleep),
      DisplayConfig() => DisplayAction(c, pl.display),
      AudioConfig() => AudioAction(c, pl.audio),
      OpenAppsConfig() => OpenAppsAction(c, pl.process, pl.shell, sleep, browser: pl.browser, windows: pl.windows),
      LaunchConfig() => LaunchAction(c, pl.shell),
      PriorityConfig() => null,
      DndHintConfig() => null,
      HeavyCloseConfig() => null,
    };
