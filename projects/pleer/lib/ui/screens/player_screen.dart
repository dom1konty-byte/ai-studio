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
import '../widgets/dot_progress.dart';
import '../widgets/dot_text.dart';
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
                          ? math.min(320.0, c.maxHeight * 0.7)
                          : math.max(120.0, math.min(c.maxWidth - 32, c.maxHeight - 380));
                      final pager = _CoverPager(
                        controller: _page,
                        queue: queue,
                        size: coverSize,
                        width: wide ? math.min(c.maxWidth / 2, 420) : c.maxWidth,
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
                                          Expanded(child: Center(child: SingleChildScrollView(child: controls))),
                                        ],
                                      )
                                    : SingleChildScrollView(
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [pager, const SizedBox(height: 16), controls],
                                        ),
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
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          IconTapButton(
            icon: Symbols.expand_more_sharp,
            tooltip: 'Свернуть',
            size: 32,
            onTap: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: Center(child: Text('ИГРАЕТ СЕЙЧАС', style: captionStyle.copyWith(letterSpacing: 12 * 0.08))),
          ),
          const SizedBox(width: 48),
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
          Widget cover = CoverArt(albumId: m.albumId, seed: m.album, size: size, cacheWidth: 640);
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
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DotMatrixText(item.title, key: ValueKey(item.id), pitch: 4, maxLines: 2, typewriter: true),
          const SizedBox(height: 8),
          Text(
            (item.artist ?? '').toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: mono(size: 14, color: WolnaColors.textDim, letterSpacing: 14 * 0.04),
          ),
          const SizedBox(height: 4),
          DotProgress(total: item.duration ?? Duration.zero, onSeek: handler.seek),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconTapButton(
                icon: Symbols.shuffle_sharp,
                tooltip: shuffle ? 'Перемешивание включено' : 'Перемешать',
                active: shuffle,
                onTap: () =>
                    handler.setShuffleMode(shuffle ? AudioServiceShuffleMode.none : AudioServiceShuffleMode.all),
              ),
              IconTapButton(
                icon: Symbols.skip_previous_sharp,
                tooltip: 'Предыдущий',
                size: 32,
                onTap: handler.skipToPrevious,
              ),
              PlayCircleButton(playing: playing, onTap: () => playing ? handler.pause() : handler.play()),
              IconTapButton(
                icon: Symbols.skip_next_sharp,
                tooltip: 'Следующий',
                size: 32,
                onTap: handler.hasNext ? handler.skipToNext : null,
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
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconTapButton(
                icon: Symbols.favorite_sharp,
                tooltip: favorite ? 'Убрать из избранного' : 'В избранное',
                active: favorite,
                onTap: trackId == null ? null : () => ref.read(favoritesProvider.notifier).toggle(trackId),
              ),
              IconTapButton(
                icon: Symbols.queue_music_sharp,
                tooltip: 'Очередь',
                onTap: () => showQueue(context),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
