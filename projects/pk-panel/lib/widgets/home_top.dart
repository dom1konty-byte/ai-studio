import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/media.dart';
import '../models/weather.dart';
import '../theme.dart';

/// Большие часы и дата.
class ClockBlock extends StatefulWidget {
  const ClockBlock({super.key, required this.now});

  final DateTime Function() now;

  @override
  State<ClockBlock> createState() => _ClockBlockState();
}

class _ClockBlockState extends State<ClockBlock> {
  late DateTime _t = widget.now();
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final n = widget.now();
      if (n.minute != _t.minute || n.day != _t.day) setState(() => _t = n);
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          formatTime(_t),
          maxLines: 1,
          style: const TextStyle(
            fontSize: 52,
            fontWeight: FontWeight.w300,
            height: 1.05,
            letterSpacing: -1,
            color: C.text,
          ),
        ),
        Text(
          formatDate(_t),
          maxLines: 1,
          style: const TextStyle(fontSize: 13, color: C.muted),
        ),
      ],
    );
  }
}

/// Погода: значок, температура, описание, завтра мин/макс. Устарело (нет интернета) — серым.
class WeatherBlock extends StatelessWidget {
  const WeatherBlock({
    super.key,
    required this.weather,
    required this.stale,
    this.cityNotFound = false,
    required this.city,
  });

  final Weather? weather;
  final bool stale;
  final bool cityNotFound;
  final String city;

  @override
  Widget build(BuildContext context) {
    final w = weather;
    if (w == null) {
      return Row(
        children: [
          const Icon(Icons.cloud_off_outlined, size: 40, color: C.muted),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              cityNotFound
                  ? 'Город «$city» не найден. Измените в настройках'
                  : 'Погода: нет данных',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: C.muted),
            ),
          ),
        ],
      );
    }
    final accent = stale ? C.muted : C.program;
    final text = stale ? C.muted : C.text;
    final min = w.tomorrowMin;
    final max = w.tomorrowMax;
    return Row(
      children: [
        Icon(wmoIcon(w.code), size: 44, color: accent),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                formatTemp(w.temp),
                maxLines: 1,
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w300,
                  height: 1.1,
                  color: text,
                ),
              ),
              Text(
                wmoText(w.code),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: C.muted),
              ),
              if (min != null && max != null)
                Text(
                  'завтра ${formatTemp(min)} / ${formatTemp(max)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: C.muted),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// «Что играет»: обложка, трек, исполнитель · программа, ⏮ ⏯ ⏭ и «+20».
class NowPlayingBlock extends StatelessWidget {
  const NowPlayingBlock({
    super.key,
    required this.media,
    required this.online,
    required this.onPrev,
    required this.onPlayPause,
    required this.onNext,
    required this.onSeek,
    required this.onSeekBack,
    this.showSeek = true,
    this.showSkip = true,
  });

  final MediaState? media;
  final bool online;
  final VoidCallback onPrev;
  final VoidCallback onPlayPause;
  final VoidCallback onNext;
  final VoidCallback onSeek;
  final VoidCallback onSeekBack;
  final bool showSeek;
  final bool showSkip;

  @override
  Widget build(BuildContext context) {
    final m = media;
    final cover = m?.cover;
    return Row(
      children: [
        Container(
          width: 80,
          height: 80,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF3B4F6B), Color(0xFF1E2A3A)],
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: cover != null
              ? Image.memory(
                  cover,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  errorBuilder: (_, __, ___) => const _Note(),
                )
              : Opacity(opacity: m == null ? 0.4 : 1, child: const _Note()),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                m == null
                    ? 'Тишина'
                    : (m.title.isEmpty ? 'Без названия' : m.title),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  color: m == null ? C.muted : C.text,
                ),
              ),
              if (m != null && m.subtitle.isNotEmpty)
                Text(
                  m.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: C.muted),
                ),
              const SizedBox(height: 4),
              // 6 кнопок по 40 dp на узкой панели: если места мало — слегка уменьшаются.
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(
                  children: [
                    if (showSeek)
                      _MediaBtn(
                        tooltip: 'Назад на 20 секунд',
                        label: '−20',
                        onTap: online && (m?.canSeek ?? false)
                            ? onSeekBack
                            : null,
                      ),
                    if (showSkip)
                      _MediaBtn(
                        tooltip: 'Предыдущий',
                        icon: Icons.skip_previous,
                        onTap: online && (m?.canPrev ?? false) ? onPrev : null,
                      ),
                    _MediaBtn(
                      tooltip: (m?.playing ?? false) ? 'Пауза' : 'Играть',
                      icon: (m?.playing ?? false)
                          ? Icons.pause
                          : Icons.play_arrow,
                      onTap: online && (m?.canPlayPause ?? false)
                          ? onPlayPause
                          : null,
                    ),
                    if (showSkip)
                      _MediaBtn(
                        tooltip: 'Следующий',
                        icon: Icons.skip_next,
                        onTap: online && (m?.canNext ?? false) ? onNext : null,
                      ),
                    if (showSeek)
                      _MediaBtn(
                        tooltip: 'Вперёд на 20 секунд',
                        label: '+20',
                        onTap: online && (m?.canSeek ?? false) ? onSeek : null,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note();

  @override
  Widget build(BuildContext context) => const Center(
    child: Icon(Icons.music_note_outlined, size: 32, color: Color(0xFF8FB4DC)),
  );
}

class _MediaBtn extends StatelessWidget {
  const _MediaBtn({
    required this.tooltip,
    this.icon,
    this.label,
    required this.onTap,
  });

  final String tooltip;
  final IconData? icon;
  final String? label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = onTap == null ? C.muted.withValues(alpha: 0.35) : C.text;
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onTap,
        radius: 24,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Center(
            child: icon != null
                ? Icon(icon, size: 28, color: color)
                : Text(
                    label!,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: color,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
