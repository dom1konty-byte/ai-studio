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
import 'collection_screen.dart';

const _sections = ['Треки', 'Альбомы', 'Исполнители', 'Папки'];

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: _sections.length, vsync: this)..addListener(_onTab);
  int _section = 0;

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
    // Файл не открылся: стеклянный снэкбар с ошибкой.
    ref.listen(failedTrackProvider, (_, next) {
      final t = next.value;
      if (t == null) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Не удалось открыть «${t.title}»')));
    });
    final currentId = ref.watch(mediaItemProvider).value?.extras?['trackId'] as int?;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Align(alignment: Alignment.centerLeft, child: Text('Волна', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w600))),
                  ),
                  _SectionTabs(controller: _tabs),
                  const SizedBox(height: 16),
                  Expanded(
                    child: GlassPanel(
                      child: AnimatedSwitcher(
                        duration: Motion.tab,
                        switchInCurve: Curves.easeInOut,
                        child: KeyedSubtree(
                          key: ValueKey('${library.status}-$_section'),
                          child: _body(library, currentId),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const MiniPlayer(),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
        ),
      ),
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
          indicator: BoxDecoration(color: WolnaColors.glassSel, borderRadius: BorderRadius.circular(WolnaRadius.segment - 3)),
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
                  child: FittedBox(fit: BoxFit.scaleDown, child: Text(s, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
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
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 0.78),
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
          Text(album.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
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
          return _RowTile(
            leading: CoverArt(albumId: a.tracks.first.albumId, seed: a.name, size: 48, round: true),
            title: a.name,
            subtitle: tracksCount(a.tracks.length),
            onTap: () => openCollection(context, title: a.name, subtitle: tracksCount(a.tracks.length), tracks: a.tracks, albumId: a.tracks.first.albumId),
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
          return _RowTile(
            leading: const SizedBox(width: 48, height: 48, child: Icon(Symbols.folder_rounded, size: 28, weight: 300, color: WolnaColors.textDim)),
            title: f.name,
            subtitle: '${f.path} · ${tracksCount(f.tracks.length)}',
            onTap: () => openCollection(context, title: f.name, subtitle: f.path, tracks: f.tracks, albumId: null),
          );
        },
      ),
    );
  }
}

class _RowTile extends StatelessWidget {
  const _RowTile({required this.leading, required this.title, required this.subtitle, required this.onTap});

  final Widget leading;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: dimStyle),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
