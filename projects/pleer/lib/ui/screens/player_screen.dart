import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../models/track.dart';
import '../../state/player.dart';
import '../format.dart';
import '../widgets/cover_art.dart';
import '../widgets/glass_panel.dart';
import '../widgets/mini_player.dart';
import '../widgets/play_pause_button.dart';
import 'queue_sheet.dart';
import '../../state/favorites.dart';
import '../widgets/press_scale.dart';

/// Открывает полный плеер: панель выезжает снизу, обложка летит из мини-плеера (Hero).
Future<void> openPlayer(BuildContext context) {
  final on = ProviderScope.containerOf(context).read(animationsEnabledProvider);
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      transitionDuration: scaled(Motion.hero, on),
      reverseTransitionDuration: scaled(Motion.heroBack, on),
      pageBuilder: (_, _, _) => const PlayerScreen(),
      transitionsBuilder: (context, animation, secondary, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeInOutCubicEmphasized,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.08), end: Offset.zero).animate(curved),
            child: child,
          ),
        );
      },
    ),
  );
}

class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({super.key});

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen> with TickerProviderStateMixin {
  late final PageController _page = PageController(
    initialPage: math.max(0, ref.read(audioHandlerProvider).currentIndex),
  );
  late final AnimationController _glow = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
    value: 0.5,
  );

  // Смещение шторки при свайпе вниз (в пикселях).
  late final AnimationController _drag = AnimationController.unbounded(vsync: this, value: 0);
  bool _programmatic = false;

  @override
  void initState() {
    super.initState();
    if (ref.read(animationsEnabledProvider)) _glow.repeat(reverse: true);
  }

  @override
  void dispose() {
    _page.dispose();
    _glow.dispose();
    _drag.dispose();
    super.dispose();
  }

  Future<void> _syncPage(int index) async {
    if (!_page.hasClients || _page.page?.round() == index) return;
    final distance = ((_page.page ?? 0) - index).abs();
    _programmatic = true;
    try {
      if (distance > 1.5) {
        _page.jumpToPage(index);
      } else {
        await _page.animateToPage(index, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic);
      }
    } finally {
      _programmatic = false;
    }
  }

  void _onDragEnd(DragEndDetails d, double height) {
    final v = d.primaryVelocity ?? 0;
    if (_drag.value > height * 0.25 || v > 700) {
      Navigator.of(context).maybePop();
    } else {
      _drag.animateWith(
        SpringSimulation(const SpringDescription(mass: 1, stiffness: 300, damping: 28), _drag.value, 0, v),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final handler = ref.read(audioHandlerProvider);
    ref.listen(queueViewProvider.select((s) => s.value?.index), (_, index) {
      if (index == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncPage(index));
    });
    // Очередь опустела (например, сервис остановили): закрываем плеер.
    ref.listen(mediaItemProvider, (_, next) {
      if (next.hasValue && next.value == null && mounted) Navigator.of(context).maybePop();
    });

    final item = ref.watch(mediaItemProvider).value;
    final state = ref.watch(playbackStateProvider).value;
    final view = ref.watch(queueViewProvider).value;
    final queue = view?.tracks ?? handler.tracks;
    final playing = state?.playing ?? false;
    final height = MediaQuery.sizeOf(context).height;

    return Scaffold(
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onVerticalDragUpdate: (d) => _drag.value = math.max(0, _drag.value + d.delta.dy),
        onVerticalDragEnd: (d) => _onDragEnd(d, height),
        child: AnimatedBuilder(
          animation: _drag,
          builder: (context, child) => Transform.translate(offset: Offset(0, _drag.value), child: child),
          child: SafeArea(
            child: item == null
                ? const SizedBox.shrink()
                : LayoutBuilder(
                    builder: (context, c) {
                      final wide = c.maxWidth > 600;
                      final coverSize = wide
                          ? math.min(320.0, c.maxHeight * 0.6)
                          : math.max(120.0, math.min(math.min(230.0, c.maxWidth * 0.64), c.maxHeight - 450));
                      final pager = _CoverPager(
                        controller: _page,
                        queue: queue,
                        size: coverSize,
                        glow: _glow,
                        currentIndex: view?.index ?? handler.currentIndex,
                        onPageChanged: (i) {
                          if (!_programmatic && i != handler.currentIndex) handler.skipToQueueItem(i);
                        },
                      );
                      final controls = _Controls(item: item, state: state, playing: playing);
                      return Column(
                        children: [
                          const _Header(),
                          Expanded(
                            child: Center(
                              child: ConstrainedBox(
                                constraints: BoxConstraints(maxWidth: wide ? 900 : 560),
                                child: wide
                                    ? Row(
                                        children: [
                                          Expanded(child: Center(child: pager)),
                                          Expanded(
                                            child: Center(child: SingleChildScrollView(child: controls)),
                                          ),
                                        ],
                                      )
                                    : Column(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [pager, const SizedBox(height: 24), controls],
                                      ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          IconTapButton(
            icon: Symbols.keyboard_arrow_down_rounded,
            tooltip: 'Свернуть',
            size: 32,
            onTap: () => Navigator.of(context).maybePop(),
          ),
          const Expanded(
            child: Center(child: Text('Сейчас играет', style: dimStyle)),
          ),
          IconTapButton(
            icon: Symbols.queue_music_rounded,
            tooltip: 'Очередь',
            size: 28,
            onTap: () => showQueue(context),
          ),
        ],
      ),
    );
  }
}

class _CoverPager extends StatelessWidget {
  const _CoverPager({
    required this.controller,
    required this.queue,
    required this.size,
    required this.glow,
    required this.currentIndex,
    required this.onPageChanged,
  });

  final PageController controller;
  final List<Track> queue;
  final double size;
  final Animation<double> glow;
  final int currentIndex;
  final ValueChanged<int> onPageChanged;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return SizedBox(
      width: math.min(width, size + 120),
      height: size + 48,
      child: PageView.builder(
        controller: controller,
        itemCount: queue.length,
        onPageChanged: onPageChanged,
        itemBuilder: (context, i) {
          final m = queue[i];
          Widget cover = AnimatedBuilder(
            animation: glow,
            child: CoverArt(
              albumId: m.albumId,
              seed: m.album,
              size: size,
              radius: WolnaRadius.bigCover,
              cacheWidth: 640,
            ),
            builder: (context, child) {
              final accent = Theme.of(context).colorScheme.primary;
              final pulse = 0.2 + 0.15 * Curves.easeInOut.transform(glow.value);
              return DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(WolnaRadius.bigCover),
                  boxShadow: [
                    BoxShadow(color: Colors.black.withValues(alpha: 0.4), blurRadius: 32, offset: const Offset(0, 16)),
                    BoxShadow(color: accent.withValues(alpha: pulse), blurRadius: 40),
                  ],
                ),
                child: child,
              );
            },
          );
          if (i == currentIndex) cover = Hero(tag: coverHeroTag, child: cover);
          return Center(child: cover);
        },
      ),
    );
  }
}

class _Controls extends ConsumerWidget {
  const _Controls({required this.item, required this.state, required this.playing});

  final MediaItem item;
  final PlaybackState? state;
  final bool playing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final handler = ref.read(audioHandlerProvider);
    final shuffle = (state?.shuffleMode ?? AudioServiceShuffleMode.none) != AudioServiceShuffleMode.none;
    final repeat = state?.repeatMode ?? AudioServiceRepeatMode.none;
    final trackId = item.extras?['trackId'] as int?;
    final favorite = trackId != null && ref.watch(favoritesProvider).contains(trackId);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            switchInCurve: Curves.easeOut,
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: SlideTransition(
                position: Tween(begin: const Offset(0, 0.3), end: Offset.zero).animate(anim),
                child: child,
              ),
            ),
            child: Column(
              key: ValueKey(item.id),
              children: [
                Text(
                  item.title,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  item.artist ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16, color: WolnaColors.textDim),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _SeekBar(total: item.duration ?? Duration.zero, onSeek: handler.seek),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconTapButton(
                icon: Symbols.skip_previous_rounded,
                tooltip: 'Предыдущий',
                size: 32,
                onTap: handler.skipToPrevious,
              ),
              const SizedBox(width: 16),
              PressScale(
                heavy: true,
                onTap: () => playing ? handler.pause() : handler.play(),
                child: Semantics(
                  button: true,
                  label: playing ? 'Пауза' : 'Играть',
                  child: GlassPanel(
                    blur: false,
                    radius: 28,
                    color: WolnaColors.glassSel,
                    child: SizedBox(
                      width: 56,
                      height: 56,
                      child: Center(child: PlayPauseIcon(playing: playing)),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              IconTapButton(
                icon: Symbols.skip_next_rounded,
                tooltip: 'Следующий',
                size: 32,
                onTap: handler.hasNext ? handler.skipToNext : null,
              ),
            ],
          ),
          const SizedBox(height: 8),
          const _VolumeRow(),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconTapButton(
                icon: Symbols.shuffle_rounded,
                tooltip: shuffle ? 'Перемешивание включено' : 'Перемешать',
                active: shuffle,
                onTap: () =>
                    handler.setShuffleMode(shuffle ? AudioServiceShuffleMode.none : AudioServiceShuffleMode.all),
              ),
              const SizedBox(width: 32),
              IconTapButton(
                icon: Symbols.favorite_rounded,
                tooltip: favorite ? 'Убрать из избранного' : 'В избранное',
                active: favorite,
                onTap: trackId == null ? null : () => ref.read(favoritesProvider.notifier).toggle(trackId),
              ),
              const SizedBox(width: 32),
              IconTapButton(
                icon: repeat == AudioServiceRepeatMode.one ? Symbols.repeat_one_rounded : Symbols.repeat_rounded,
                tooltip: switch (repeat) {
                  AudioServiceRepeatMode.none => 'Повтор выключен',
                  AudioServiceRepeatMode.one => 'Повтор трека',
                  _ => 'Повтор всех',
                },
                active: repeat != AudioServiceRepeatMode.none,
                onTap: () => handler.setRepeatMode(switch (repeat) {
                  AudioServiceRepeatMode.none => AudioServiceRepeatMode.all,
                  AudioServiceRepeatMode.all || AudioServiceRepeatMode.group => AudioServiceRepeatMode.one,
                  AudioServiceRepeatMode.one => AudioServiceRepeatMode.none,
                }),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SeekBar extends ConsumerStatefulWidget {
  const _SeekBar({required this.total, required this.onSeek});

  final Duration total;
  final Future<void> Function(Duration) onSeek;

  @override
  ConsumerState<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends ConsumerState<_SeekBar> {
  double? _dragMs;

  @override
  Widget build(BuildContext context) {
    final totalMs = math.max(1, widget.total.inMilliseconds).toDouble();
    final pos = ref.watch(positionProvider).value ?? Duration.zero;
    final value = (_dragMs ?? pos.inMilliseconds.toDouble()).clamp(0.0, totalMs);
    return Column(
      children: [
        Slider(
          value: value,
          max: totalMs,
          onChanged: (v) => setState(() => _dragMs = v),
          onChangeEnd: (v) async {
            await widget.onSeek(Duration(milliseconds: v.round()));
            if (mounted) setState(() => _dragMs = null);
          },
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(formatDuration(Duration(milliseconds: value.round())), style: timeStyle),
              Text(formatDuration(widget.total), style: timeStyle),
            ],
          ),
        ),
      ],
    );
  }
}

/// Громкость плеера (не системная): volume_down, тонкий слайдер, volume_up.
class _VolumeRow extends ConsumerStatefulWidget {
  const _VolumeRow();

  @override
  ConsumerState<_VolumeRow> createState() => _VolumeRowState();
}

class _VolumeRowState extends ConsumerState<_VolumeRow> {
  late double _value = ref.read(audioHandlerProvider).volume;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Icon(Symbols.volume_down_rounded, size: 24, weight: 300, color: WolnaColors.textDim),
        Expanded(
          child: Slider(
            value: _value,
            semanticFormatterCallback: (v) => 'Громкость ${(v * 100).round()}%',
            onChanged: (v) {
              setState(() => _value = v);
              ref.read(audioHandlerProvider).setVolume(v);
            },
          ),
        ),
        const Icon(Symbols.volume_up_rounded, size: 24, weight: 300, color: WolnaColors.textDim),
      ],
    );
  }
}
