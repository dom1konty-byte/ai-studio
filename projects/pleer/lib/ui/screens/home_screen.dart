import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../data/library_repository.dart';
import '../../models/collections.dart';
import '../../state/library.dart';
import '../../state/player.dart';
import '../format.dart';
import '../widgets/cover_art.dart';
import '../widgets/glass_panel.dart';
import '../widgets/mini_player.dart';
import '../widgets/states.dart';
import '../widgets/track_tile.dart';
import '../../state/session.dart';
import '../routes.dart';
import '../widgets/row_tile.dart';
import 'collection_screen.dart';
import 'favorites_view.dart';
import 'playlists_view.dart';
import 'recent_screen.dart';
import 'settings_screen.dart';

const _sections = ['Треки', 'Альбомы', 'Исполнители', 'Папки'];

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: _sections.length, vsync: this)..addListener(_onTab);
  final _searchController = TextEditingController();
  Timer? _debounce;
  int _section = 0;
  int _page = 0;
  String _query = '';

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

  // Поиск с задержкой 200 мс: не перестраиваем список на каждую букву.
  void _onQuery(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 200), () {
      if (mounted) setState(() => _query = value.trim());
    });
  }

  void _clearQuery() {
    _debounce?.cancel();
    _searchController.clear();
    setState(() => _query = '');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryProvider);
    final animations = ref.watch(animationsEnabledProvider);
    // Файл не открылся: стеклянный снэкбар с ошибкой.
    ref.listen(failedTrackProvider, (_, next) {
      final t = next.value;
      if (t == null) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Не удалось открыть «${t.title}»')));
    });
    final currentId = ref.watch(mediaItemProvider.select((m) => m.value?.extras?['trackId'] as int?));

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text('Волна', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w600)),
                        ),
                        IconButton(
                          tooltip: 'Настройки',
                          onPressed: () => pushScreen<void>(context, const SettingsScreen()),
                          icon: const Icon(Symbols.settings_rounded, weight: 300),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: scaled(Motion.tab, animations),
                      switchInCurve: Curves.easeInOut,
                      child: KeyedSubtree(
                        key: ValueKey(_page),
                        child: switch (_page) {
                          0 => _musicPage(library, currentId),
                          1 => const PlaylistsView(),
                          _ => const FavoritesView(),
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const MiniPlayer(),
                  const SizedBox(height: 8),
                  GlassPanel(
                    blur: true,
                    child: NavigationBar(
                      selectedIndex: _page,
                      onDestinationSelected: (i) => setState(() => _page = i),
                      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                      destinations: const [
                        NavigationDestination(
                          icon: Icon(Symbols.library_music_rounded, weight: 300),
                          selectedIcon: _SelectedIcon(Symbols.library_music_rounded),
                          label: 'Музыка',
                        ),
                        NavigationDestination(
                          icon: Icon(Symbols.queue_music_rounded, weight: 300),
                          selectedIcon: _SelectedIcon(Symbols.queue_music_rounded),
                          label: 'Плейлисты',
                        ),
                        NavigationDestination(
                          icon: Icon(Symbols.favorite_rounded, weight: 300),
                          selectedIcon: _SelectedIcon(Symbols.favorite_rounded),
                          label: 'Избранное',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _musicPage(LibraryState library, int? currentId) {
    final animations = ref.watch(animationsEnabledProvider);
    return Column(
      children: [
        _SectionTabs(controller: _tabs),
        const SizedBox(height: 12),
        _SearchBar(controller: _searchController, onChanged: _onQuery, onClear: _clearQuery),
        const SizedBox(height: 12),
        Expanded(
          child: GlassPanel(
            child: _query.isNotEmpty
                ? _SearchResults(repo: library.repository, query: _query, currentId: currentId)
                : AnimatedSwitcher(
                    duration: scaled(Motion.tab, animations),
                    switchInCurve: Curves.easeInOut,
                    child: KeyedSubtree(key: ValueKey('${library.status}-$_section'), child: _body(library, currentId)),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _body(LibraryState library, int? currentId) {
    if (library.isScanning && library.repository.isEmpty) return const ScanSkeleton();
    if (library.status == ScanStatus.failed && library.repository.isEmpty) {
      return EmptyState(
        message: 'Не получилось прочитать музыку',
        actionLabel: 'Сканировать заново',
        onAction: ref.read(libraryProvider.notifier).scan,
      );
    }
    final repo = library.repository;
    if (repo.isEmpty) {
      return EmptyState(
        message: 'Музыки не нашлось',
        actionLabel: 'Сканировать заново',
        onAction: ref.read(libraryProvider.notifier).scan,
      );
    }
    return switch (_section) {
      0 => _TracksList(repo: repo, currentId: currentId),
      1 => _AlbumsGrid(repo: repo),
      2 => _ArtistsList(repo: repo),
      _ => _FoldersList(repo: repo),
    };
  }
}

class _SelectedIcon extends StatelessWidget {
  const _SelectedIcon(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) => Icon(icon, weight: 300, fill: 1, color: Theme.of(context).colorScheme.primary);
}

/// Поле поиска (стекло, 48) и значок «Недавнее» рядом.
class _SearchBar extends StatelessWidget {
  const _SearchBar({required this.controller, required this.onChanged, required this.onClear});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, _) => Row(
        children: [
          Expanded(
            child: GlassPanel(
              blur: false,
              radius: 24,
              child: SizedBox(
                height: 48,
                child: Row(
                  children: [
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
                      child: Icon(Symbols.search_rounded, weight: 300, color: WolnaColors.textDim),
                    ),
                    Expanded(
                      child: TextField(
                        controller: controller,
                        onChanged: onChanged,
                        textInputAction: TextInputAction.search,
                        style: const TextStyle(fontSize: 16),
                        decoration: const InputDecoration(
                          hintText: 'Поиск',
                          hintStyle: TextStyle(color: WolnaColors.textDim),
                          border: InputBorder.none,
                          isCollapsed: true,
                        ),
                      ),
                    ),
                    ValueListenableBuilder(
                      valueListenable: controller,
                      builder: (context, value, _) => value.text.isEmpty
                          ? const SizedBox(width: 12)
                          : IconButton(
                              tooltip: 'Очистить',
                              onPressed: onClear,
                              icon: const Icon(Symbols.close_rounded, weight: 300, color: WolnaColors.textDim),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Недавнее',
            onPressed: () => pushScreen<void>(context, const RecentScreen()),
            icon: const Icon(Symbols.history_rounded, weight: 300, color: WolnaColors.textDim),
          ),
        ],
      ),
    );
  }
}

/// Результаты поиска по группам: Треки, Альбомы, Исполнители.
class _SearchResults extends ConsumerWidget {
  const _SearchResults({required this.repo, required this.query, required this.currentId});

  final LibraryRepository repo;
  final String query;
  final int? currentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final result = repo.search(query);
    if (result.isEmpty) {
      return EmptyState(message: 'Ничего не найдено по «$query»', icon: Symbols.search_off_rounded);
    }
    final handler = ref.read(audioHandlerProvider);
    final rows = <Widget>[
      if (result.tracks.isNotEmpty) ...[
        const _GroupTitle('Треки'),
        for (var i = 0; i < result.tracks.length; i++)
          TrackTile(
            track: result.tracks[i],
            selected: result.tracks[i].id == currentId,
            onTap: () => handler.playTracks(result.tracks, index: i),
          ),
      ],
      if (result.albums.isNotEmpty) ...[
        const _GroupTitle('Альбомы'),
        for (final a in result.albums)
          RowTile(
            leading: CoverArt(albumId: a.albumId, seed: a.name, size: 48),
            title: a.name,
            subtitle: a.artist,
            onTap: () =>
                openCollection(context, title: a.name, subtitle: a.artist, tracks: a.tracks, albumId: a.albumId),
          ),
      ],
      if (result.artists.isNotEmpty) ...[
        const _GroupTitle('Исполнители'),
        for (final a in result.artists)
          RowTile(
            leading: CoverArt(albumId: a.tracks.first.albumId, seed: a.name, size: 48, round: true),
            title: a.name,
            subtitle: tracksCount(a.tracks.length),
            onTap: () => openCollection(
              context,
              title: a.name,
              subtitle: tracksCount(a.tracks.length),
              tracks: a.tracks,
              albumId: a.tracks.first.albumId,
            ),
          ),
      ],
    ];
    return ClipRRect(
      borderRadius: BorderRadius.circular(WolnaRadius.panel),
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: rows.length,
        itemBuilder: (context, i) => rows[i],
      ),
    );
  }
}

class _GroupTitle extends StatelessWidget {
  const _GroupTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
    child: Text(text, style: dimStyle),
  );
}

/// Переключатель разделов: стеклянная плашка поверх TabBar со своим ползунком.
class _SectionTabs extends StatelessWidget {
  const _SectionTabs({required this.controller});

  final TabController controller;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      blur: false,
      radius: WolnaRadius.segment,
      child: SizedBox(
        height: 40,
        child: TabBar(
          controller: controller,
          dividerColor: Colors.transparent,
          indicatorSize: TabBarIndicatorSize.tab,
          indicatorPadding: const EdgeInsets.all(3),
          indicator: BoxDecoration(
            color: WolnaColors.glassSel,
            borderRadius: BorderRadius.circular(WolnaRadius.segment - 3),
          ),
          labelPadding: EdgeInsets.zero,
          labelColor: WolnaColors.text,
          unselectedLabelColor: WolnaColors.textDim,
          splashBorderRadius: BorderRadius.circular(WolnaRadius.segment),
          tabs: [
            for (final s in _sections)
              Tab(
                height: 40,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(s, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  ),
                ),
              ),
          ],
        ),
      ),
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
    return ClipRRect(
      borderRadius: BorderRadius.circular(WolnaRadius.panel),
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: tracks.length,
        itemExtent: 64,
        itemBuilder: (context, i) => TrackTile(
          track: tracks[i],
          selected: tracks[i].id == currentId,
          onTap: () => ref.read(audioHandlerProvider).playTracks(tracks, index: i),
        ),
      ),
    );
  }
}

class _AlbumsGrid extends StatelessWidget {
  const _AlbumsGrid({required this.repo});

  final LibraryRepository repo;

  @override
  Widget build(BuildContext context) {
    final albums = repo.albums;
    return LayoutBuilder(
      builder: (context, c) {
        final cols = c.maxWidth >= 600 ? 3 : 2;
        return GridView.builder(
          padding: const EdgeInsets.all(12),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 0.78,
          ),
          itemCount: albums.length,
          itemBuilder: (context, i) => _AlbumCard(album: albums[i]),
        );
      },
    );
  }
}

class _AlbumCard extends StatelessWidget {
  const _AlbumCard({required this.album});

  final Album album;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(WolnaRadius.panel),
      onTap: () => openCollection(
        context,
        title: album.name,
        subtitle: album.artist,
        tracks: album.tracks,
        albumId: album.albumId,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, c) => CoverArt(
                albumId: album.albumId,
                seed: album.name,
                size: c.maxWidth,
                radius: WolnaRadius.panel,
                cacheWidth: 360,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            album.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          Text(album.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: dimStyle),
        ],
      ),
    );
  }
}

class _ArtistsList extends StatelessWidget {
  const _ArtistsList({required this.repo});

  final LibraryRepository repo;

  @override
  Widget build(BuildContext context) {
    final artists = repo.artists;
    return ClipRRect(
      borderRadius: BorderRadius.circular(WolnaRadius.panel),
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: artists.length,
        itemExtent: 64,
        itemBuilder: (context, i) {
          final a = artists[i];
          return RowTile(
            leading: CoverArt(albumId: a.tracks.first.albumId, seed: a.name, size: 48, round: true),
            title: a.name,
            subtitle: tracksCount(a.tracks.length),
            onTap: () => openCollection(
              context,
              title: a.name,
              subtitle: tracksCount(a.tracks.length),
              tracks: a.tracks,
              albumId: a.tracks.first.albumId,
            ),
          );
        },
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
    return ClipRRect(
      borderRadius: BorderRadius.circular(WolnaRadius.panel),
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: folders.length,
        itemExtent: 64,
        itemBuilder: (context, i) {
          final f = folders[i];
          return RowTile(
            leading: const SizedBox(
              width: 48,
              height: 48,
              child: Icon(Symbols.folder_rounded, size: 28, weight: 300, color: WolnaColors.textDim),
            ),
            title: f.name,
            subtitle: '${f.path} · ${tracksCount(f.tracks.length)}',
            onTap: () => openCollection(context, title: f.name, subtitle: f.path, tracks: f.tracks, albumId: null),
          );
        },
      ),
    );
  }
}
