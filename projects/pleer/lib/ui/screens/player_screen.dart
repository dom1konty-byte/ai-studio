import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../models/track.dart';
import '../../state/player.dart';
import '../widgets/cover_art.dart';
import '../widgets/seek_dots.dart';
import '../widgets/mini_player.dart';
import '../widgets/play_pause_button.dart';
import 'queue_sheet.dart';
import '../../state/favorites.dart';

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
  // Смещение шторки при свайпе вниз (в пикселях).
  late final AnimationController _drag = AnimationController.unbounded(vsync: this, value: 0);
  bool _programmatic = false;

  @override
  void dispose() {
    _page.dispose();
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
      body: SafeArea(
        child: item == null
            ? const SizedBox.shrink()
            : LayoutBuilder(
                builder: (context, c) {
                  final wide = c.maxWidth > 600;
                  final controls = _Controls(item: item, state: state, playing: playing);
                  // Свайп вниз закрывает плеер только с шапки и обложки: управление и полоса времени свободны.
                  Widget top(Widget child) => GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onVerticalDragUpdate: (d) => _drag.value = math.max(0, _drag.value + d.delta.dy),
                    onVerticalDragEnd: (d) => _onDragEnd(d, height),
                    child: child,
                  );
                  Widget pager(double size, double width) => _CoverPager(
                    controller: _page,
                    queue: queue,
                    size: size,
                    width: width,
                    currentIndex: view?.index ?? handler.currentIndex,
                    onPageChanged: (i) {
                      if (!_programmatic && i != handler.currentIndex) handler.skipToQueueItem(i);
                    },
                  );
                  final Widget body = wide
                      ? ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 900),
                          child: Row(
                            children: [
                              Expanded(
                                child: top(
                                  Column(
                                    children: [
                                      const _Header(),
                                      Expanded(
                                        child: LayoutBuilder(
                                          builder: (context, c) {
                                            final size = math.max(0.0, math.min(c.maxWidth - 48, c.maxHeight - 16));
                                            return Center(child: pager(size, c.maxWidth));
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              Expanded(child: Center(child: SingleChildScrollView(child: controls))),
                            ],
                          ),
                        )
                      : ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 560),
                          child: Column(
                            children: [
                              Expanded(
                                child: top(
                                  Column(
                                    children: [
                                      const _Header(),
                                      Expanded(
                                        child: LayoutBuilder(
                                          builder: (context, c) {
                                            final size = math.max(0.0, math.min(c.maxWidth - 48, c.maxHeight - 16));
                                            return Center(child: pager(size, c.maxWidth));
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              controls,
                            ],
                          ),
                        );
                  return AnimatedBuilder(
                    animation: _drag,
                    builder: (context, child) => Transform.translate(offset: Offset(0, _drag.value), child: child),
                    child: Center(child: body),
                  );
                },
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
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: IconTapButton(
          icon: Symbols.expand_more_sharp,
          tooltip: 'Свернуть',
          size: 28,
          onTap: () => Navigator.of(context).maybePop(),
        ),
      ),
    );
  }
}

class _CoverPager extends StatelessWidget {
  const _CoverPager({
    required this.controller,
    required this.queue,
    required this.size,
    required this.width,
    required this.currentIndex,
    required this.onPageChanged,
  });

  final PageController controller;
  final List<Track> queue;
  final double size;
  final double width;
  final int currentIndex;
  final ValueChanged<int> onPageChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: size,
      child: PageView.builder(
        controller: controller,
        itemCount: queue.length,
        onPageChanged: onPageChanged,
        itemBuilder: (context, i) {
          final m = queue[i];
          Widget cover = CoverArt(albumId: m.albumId, size: size, radius: WolnaRadius.coverBig);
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
    final animations = ref.watch(animationsEnabledProvider);
    final shuffle = (state?.shuffleMode ?? AudioServiceShuffleMode.none) != AudioServiceShuffleMode.none;
    final repeat = state?.repeatMode ?? AudioServiceRepeatMode.none;
    final trackId = item.extras?['trackId'] as int?;
    final favorite = trackId != null && ref.watch(favoritesProvider).contains(trackId);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 8),
          AnimatedSwitcher(
            duration: scaled(Motion.fade, animations),
            layoutBuilder: (cur, prev) => Stack(alignment: Alignment.topLeft, children: [...prev, ?cur]),
            child: Column(
              key: ValueKey(item.id),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: titleStyle),
                const SizedBox(height: 4),
                Text(item.artist ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: txt(size: 14, color: WolnaColors.textDim)),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SeekDots(total: item.duration ?? Duration.zero, onSeek: handler.seek),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              IconTapButton(
                icon: Symbols.skip_previous_sharp,
                tooltip: 'Предыдущий',
                size: 32,
                bright: true,
                onTap: handler.skipToPrevious,
              ),
              PlayCircleButton(playing: playing, onTap: () => playing ? handler.pause() : handler.play()),
              IconTapButton(
                icon: Symbols.skip_next_sharp,
                tooltip: 'Следующий',
                size: 32,
                bright: true,
                onTap: handler.hasNext ? handler.skipToNext : null,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconTapButton(
                icon: Symbols.shuffle_sharp,
                tooltip: shuffle ? 'Перемешивание включено' : 'Перемешать',
                active: shuffle,
                onTap: () => handler.setShuffleMode(shuffle ? AudioServiceShuffleMode.none : AudioServiceShuffleMode.all),
              ),
              IconTapButton(
                icon: repeat == AudioServiceRepeatMode.one ? Symbols.repeat_one_sharp : Symbols.repeat_sharp,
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
              IconTapButton(
                icon: Symbols.favorite_sharp,
                tooltip: favorite ? 'Убрать из избранного' : 'В избранное',
                active: favorite,
                onTap: trackId == null ? null : () => ref.read(favoritesProvider.notifier).toggle(trackId),
              ),
              IconTapButton(icon: Symbols.queue_music_sharp, tooltip: 'Очередь', onTap: () => showQueue(context)),
            ],
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
