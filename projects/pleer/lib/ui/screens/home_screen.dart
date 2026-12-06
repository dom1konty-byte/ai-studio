import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../data/library_repository.dart';
import '../../state/library.dart';
import '../../state/player.dart';
import '../../state/session.dart';
import '../format.dart';
import '../routes.dart';
import '../widgets/blink.dart';
import '../widgets/cover_art.dart';
import '../widgets/mini_player.dart';
import '../widgets/row_tile.dart';
import '../widgets/states.dart';
import '../widgets/track_tile.dart';
import 'collection_screen.dart';
import 'favorites_view.dart';
import 'playlists_view.dart';
import 'recent_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';

const _sections = ['ТРЕКИ', 'АЛЬБОМЫ', 'АРТИСТЫ', 'ПАПКИ'];

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: _sections.length, vsync: this)..addListener(_onTab);
  int _section = 0;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    // Запускает запоминание последнего трека, «недавнее» и восстановление при старте.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(sessionSyncProvider);
    });
  }

  void _onTab() {
    if (_tabs.index != _section) setState(() => _section = _tabs.index);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryProvider);
    // Файл не открылся: красная точка и сообщение в снэкбаре.
    ref.listen(failedTrackProvider, (_, next) {
      final t = next.value;
      if (t == null) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const BlinkDot(),
                const SizedBox(width: 12),
                Expanded(child: Text('Не удалось открыть «${t.title}»')),
              ],
            ),
          ),
        );
    });
    final currentId = ref.watch(mediaItemProvider.select((m) => m.value?.extras?['trackId'] as int?));

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 16, right: 4),
                  child: ScreenHeader(
                    title: 'ВОЛНА',
                    actions: [
                      IconButton(
                        tooltip: 'Поиск',
                        onPressed: () => pushScreen<void>(context, const SearchScreen()),
                        icon: const Icon(Symbols.search_sharp, weight: 300),
                      ),
                      IconButton(
                        tooltip: 'Недавнее',
                        onPressed: () => pushScreen<void>(context, const RecentScreen()),
                        icon: const Icon(Symbols.history_sharp, weight: 300),
                      ),
                      IconButton(
                        tooltip: 'Настройки',
                        onPressed: () => pushScreen<void>(context, const SettingsScreen()),
                        icon: const Icon(Symbols.settings_sharp, weight: 300),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: IndexedStack(
                    index: _page,
                    children: [
                      _musicPage(library, currentId),
                      const PlaylistsView(),
                      const FavoritesView(),
                    ],
                  ),
                ),
                const MiniPlayer(),
                Container(
                  decoration: const BoxDecoration(border: Border(top: BorderSide(color: WolnaColors.line))),
                  child: NavigationBar(
                    selectedIndex: _page,
                    onDestinationSelected: (i) => setState(() => _page = i),
                    labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                    destinations: const [
                      NavigationDestination(
                        icon: _NavIcon(Symbols.library_music_sharp, selected: false),
                        selectedIcon: _NavIcon(Symbols.library_music_sharp, selected: true),
                        label: 'МУЗЫКА',
                      ),
                      NavigationDestination(
                        icon: _NavIcon(Symbols.queue_music_sharp, selected: false),
                        selectedIcon: _NavIcon(Symbols.queue_music_sharp, selected: true),
                        label: 'ПЛЕЙЛИСТЫ',
                      ),
                      NavigationDestination(
                        icon: _NavIcon(Symbols.favorite_sharp, selected: false),
                        selectedIcon: _NavIcon(Symbols.favorite_sharp, selected: true),
                        label: 'ИЗБРАННОЕ',
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _musicPage(LibraryState library, int? currentId) {
    return Column(
      children: [
        _SectionTabs(controller: _tabs, selected: _section),
        Expanded(child: KeyedSubtree(key: ValueKey('${library.status}-$_section'), child: _body(library, currentId))),
      ],
    );
  }

  Widget _body(LibraryState library, int? currentId) {
    if (library.isScanning && library.repository.isEmpty) return const ScanSkeleton();
    if (library.status == ScanStatus.failed && library.repository.isEmpty) {
      return EmptyState(
        message: 'НЕ ПОЛУЧИЛОСЬ ПРОЧИТАТЬ МУЗЫКУ',
        error: true,
        actionLabel: 'СКАНИРОВАТЬ ЗАНОВО',
        onAction: ref.read(libraryProvider.notifier).scan,
      );
    }
    final repo = library.repository;
    if (repo.isEmpty) {
      return EmptyState(
        message: 'НЕТ ТРЕКОВ',
        actionLabel: 'СКАНИРОВАТЬ ЗАНОВО',
        onAction: ref.read(libraryProvider.notifier).scan,
      );
    }
    return switch (_section) {
      0 => _TracksList(repo: repo, currentId: currentId),
      1 => _CardsGrid(
        cards: [
          for (final a in repo.albums)
            _CardData(
              title: a.name,
              count: a.tracks.length,
              albumId: a.albumId,
              onTap: (c) => openCollection(c, title: a.name, subtitle: a.artist, tracks: a.tracks, albumId: a.albumId),
            ),
        ],
      ),
      2 => _CardsGrid(
        cards: [
          for (final a in repo.artists)
            _CardData(
              title: a.name,
              count: a.tracks.length,
              albumId: a.tracks.first.albumId,
              onTap: (c) => openCollection(
                c,
                title: a.name,
                subtitle: tracksCount(a.tracks.length).toUpperCase(),
                tracks: a.tracks,
                albumId: a.tracks.first.albumId,
              ),
            ),
        ],
      ),
      _ => _FoldersList(repo: repo),
    };
  }
}

/// Значок нижней навигации: активный белый с красной точкой 4dp над ним.
class _NavIcon extends StatelessWidget {
  const _NavIcon(this.icon, {required this.selected});

  final IconData icon;
  final bool selected;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    alignment: Alignment.center,
    children: [
      Icon(icon, weight: 300, color: selected ? WolnaColors.text : WolnaColors.textDim),
      if (selected) const Positioned(top: -6, child: BlinkDot(size: 4)),
    ],
  );
}

/// Вкладки разделов: активная белая с красной точкой слева, остальные серые; под рядом линия 1px.
class _SectionTabs extends StatelessWidget {
  const _SectionTabs({required this.controller, required this.selected});

  final TabController controller;
  final int selected;

  @override
  Widget build(BuildContext context) {
    return TabBar(
      controller: controller,
      isScrollable: true,
      tabAlignment: TabAlignment.start,
      padding: const EdgeInsets.only(left: 8),
      labelPadding: const EdgeInsets.symmetric(horizontal: 8),
      indicatorColor: Colors.transparent,
      indicator: const BoxDecoration(),
      dividerColor: WolnaColors.line,
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      splashFactory: NoSplash.splashFactory,
      tabs: [
        for (var i = 0; i < _sections.length; i++)
          Tab(
            height: 48,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(width: 6, child: i == selected ? const BlinkDot() : null),
                const SizedBox(width: 6),
                Text(_sections[i], style: buttonStyle(color: i == selected ? WolnaColors.text : WolnaColors.textDim)),
              ],
            ),
          ),
      ],
    );
  }
}

class _TracksList extends ConsumerWidget {
  const _TracksList({required this.repo, required this.currentId});

  final LibraryRepository repo;
  final int? currentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracks = repo.tracks;
    return ListView.builder(
      itemCount: tracks.length,
      itemExtent: 64,
      itemBuilder: (context, i) => TrackTile(
        track: tracks[i],
        index: i,
        selected: tracks[i].id == currentId,
        onTap: () => ref.read(audioHandlerProvider).playTracks(tracks, index: i),
      ),
    );
  }
}

class _CardData {
  const _CardData({required this.title, required this.count, required this.albumId, required this.onTap});

  final String title;
  final int count;
  final int? albumId;
  final void Function(BuildContext) onTap;
}

/// Сетка 2 колонки: обложка-квадрат, ниже название 13 caps и «N ТРЕКОВ».
class _CardsGrid extends StatelessWidget {
  const _CardsGrid({required this.cards});

  final List<_CardData> cards;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        const pad = 16.0;
        const gap = 16.0;
        final cell = (c.maxWidth - pad * 2 - gap) / 2;
        return GridView.builder(
          padding: const EdgeInsets.all(pad),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: gap,
            crossAxisSpacing: gap,
            mainAxisExtent: cell + 60,
          ),
          itemCount: cards.length,
          itemBuilder: (context, i) => _Card(data: cards[i], size: cell),
        );
      },
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.data, required this.size});

  final _CardData data;
  final double size;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => data.onTap(context),
      splashFactory: NoSplash.splashFactory,
      highlightColor: WolnaColors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CoverArt(albumId: data.albumId, seed: data.title, size: size, cacheWidth: 360),
          const SizedBox(height: 8),
          Text(
            data.title.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: mono(size: 13, weight: 500, letterSpacing: 13 * 0.04),
          ),
          Text(tracksCount(data.count).toUpperCase(), style: captionStyle),
        ],
      ),
    );
  }
}

class _FoldersList extends StatelessWidget {
  const _FoldersList({required this.repo});

  final LibraryRepository repo;

  @override
  Widget build(BuildContext context) {
    final folders = repo.folders;
    return ListView.builder(
      itemCount: folders.length,
      itemExtent: 64,
      itemBuilder: (context, i) {
        final f = folders[i];
        return RowTile(
          leading: const SizedBox(
            width: 48,
            height: 48,
            child: Icon(Symbols.folder_sharp, size: 28, weight: 300, color: WolnaColors.textDim),
          ),
          title: f.name,
          subtitle: '${f.path} · ${tracksCount(f.tracks.length)}'.toUpperCase(),
          onTap: () => openCollection(context, title: f.name, subtitle: f.path, tracks: f.tracks, albumId: null),
        );
      },
    );
  }
}
