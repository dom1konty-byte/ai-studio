import 'package:material_ui/material_ui.dart';

import '../state/panel_controller.dart';
import '../state/weather_controller.dart';
import '../theme.dart';
import '../widgets/control_row.dart';
import '../widgets/home_top.dart';
import '../widgets/metrics_row.dart';

/// Главная (вариант 1, без карточек): часы | погода | «Что играет»; 5 показателей; ряд управления.
class PanelPage extends StatelessWidget {
  const PanelPage({
    super.key,
    required this.controller,
    required this.weather,
    required this.city,
    required this.now,
    required this.onPower,
    this.showSeek = true,
    this.showSkip = true,
  });

  final PanelController controller;
  final WeatherController weather;
  final String Function() city;
  final DateTime Function() now;

  /// 'shutdown' или 'sleep' — экран-хозяин ведёт двухшаговое подтверждение.
  final void Function(String action) onPower;

  /// Кнопки плеера из настроек.
  final bool showSeek;
  final bool showSkip;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
      child: Column(
        children: [
          Expanded(
            flex: 11,
            child: Row(
              children: [
                Expanded(
                  flex: 13,
                  child: Row(
                    children: [
                      const SizedBox(width: 10),
                      ClockBlock(now: now),
                      const SizedBox(width: 16),
                      const VerticalDivider(
                        width: 1,
                        thickness: 1,
                        indent: 18,
                        endIndent: 18,
                        color: C.line,
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: ListenableBuilder(
                          listenable: weather,
                          builder: (context, _) => WeatherBlock(
                            weather: weather.weather,
                            stale: weather.stale,
                            cityNotFound: weather.cityNotFound,
                            city: city(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const VerticalDivider(
                  width: 1,
                  thickness: 1,
                  indent: 8,
                  endIndent: 8,
                  color: C.line,
                ),
                Expanded(
                  flex: 12,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 16),
                    child: NowPlayingBlock(
                      media: c.media,
                      online: c.online,
                      onPrev: c.mediaPrev,
                      onPlayPause: c.mediaPlayPause,
                      onNext: c.mediaNext,
                      onSeek: c.mediaSeekForward,
                      onSeekBack: c.mediaSeekBack,
                      showSeek: showSeek,
                      showSkip: showSkip,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, thickness: 1, color: C.line),
          Expanded(flex: 10, child: MetricsRow(stats: c.stats)),
          const Divider(height: 1, thickness: 1, color: C.line),
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 2),
            child: ControlRow(
              audio: c.audio,
              enabled: c.online,
              onVolume: c.setVolume,
              onMute: c.toggleMute,
              onNextDevice: c.nextAudioDevice,
              onLock: c.lock,
              onSleep: () => onPower('sleep'),
              onShutdown: () => onPower('shutdown'),
            ),
          ),
        ],
      ),
    );
  }
}
