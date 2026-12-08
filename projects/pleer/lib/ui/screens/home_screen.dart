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
import '../widgets/cover_art.dart';
import '../../platform/platform.dart';
import '../../state/import.dart';
import '../../update/update_state.dart';
import '../widgets/mini_player.dart';
import '../widgets/update_bar.dart';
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
const _pages = ['Музыка', 'Плейлисты', 'Избранное'];

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int _section = 0;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    // Запускает запоминание последнего трека, «недавнее» и восстановление при старте.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(sessionSyncProvider);
      if (!isIos) ref.read(updateProvider.notifier).checkOnStart();
    });
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryProvider);
    // Файл не открылся: сообщение в снэкбаре.
    ref.listen(failedTrackProvider, (_, next) {
      final t = next.value;
      if (t == null) return;
      showInfo(context, 'Не удалось открыть «${t.title}»');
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
                    title: 'Волна',
                    dot: true,
                    size: 24,
                    actions: [
                      _HeaderIcon(Symbols.search_sharp, 'Поиск', () => pushScreen<void>(context, const SearchScreen())),
                      _HeaderIcon(Symbols.history_sharp, 'Недавнее', () => pushScreen<void>(context, const RecentScreen())),
                      _HeaderIcon(Symbols.settings_sharp, 'Настройки', () => pushScreen<void>(context, const SettingsScreen())),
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
                const UpdateBar(),
                const MiniPlayer(),
                _BottomNav(selected: _page, onSelect: (i) => setState(() => _page = i)),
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
        _SectionTabs(selected: _section, onSelect: (i) => setState(() => _section = i)),
        Expanded(child: KeyedSubtree(key: ValueKey('${library.status}-$_section'), child: _body(library, currentId))),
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
      if (isIos) {
        return EmptyState(
          message: 'Добавь музыку кнопкой ниже или перетащи файлы в „Файлы → На iPhone → Волна“',
          actionLabel: 'Добавить музыку',
          onAction: () => addMusic(context, ref),
        );
      }
      return EmptyState(
        message: 'Нет треков',
        actionLabel: 'Сканировать заново',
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
                subtitle: tracksCount(a.tracks.length),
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

/// Тонкий серый значок в шапке.
class _HeaderIcon extends StatelessWidget {
  const _HeaderIcon(this.icon, this.tooltip, this.onTap);

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onTap,
    icon: Icon(icon, size: 22, weight: 200, color: WolnaColors.textDim),
  );
}

/// Нижняя навигация: только текст, активный белый.
class _BottomNav extends StatelessWidget {
  const _BottomNav({required this.selected, required this.onSelect});

  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < _pages.length; i++)
          Expanded(
            child: Semantics(
              button: true,
              selected: i == selected,
              child: InkWell(
                onTap: () => onSelect(i),
                splashFactory: NoSplash.splashFactory,
                highlightColor: Colors.transparent,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Center(
                    child: Text(
                      _pages[i],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: txt(size: 13, weight: 500, color: i == selected ? WolnaColors.text : WolnaColors.textFaint),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Вкладки разделов: текст 12 с разрядкой, активная белая, остальные #666. Без подчёркиваний и плашек.
class _SectionTabs extends StatelessWidget {
  const _SectionTabs({required this.selected, required this.onSelect});

  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          for (var i = 0; i < _sections.length; i++)
            Semantics(
              button: true,
              selected: i == selected,
              child: InkWell(
                onTap: () => onSelect(i),
                splashFactory: NoSplash.splashFactory,
                highlightColor: Colors.transparent,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Center(
                      child: Text(_sections[i], style: labelStyle(color: i == selected ? WolnaColors.text : WolnaColors.textFaint)),
                    ),
                  ),
                ),
              ),
            ),
        ],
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
    return ListView.builder(
      itemCount: tracks.length,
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

/// Сетка 2 колонки: обложка-квадрат, ниже название и «N треков». Высота подписи зависит от размера шрифта.
class _CardsGrid extends StatelessWidget {
  const _CardsGrid({required this.cards});

  final List<_CardData> cards;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final captionHeight = 8 + scaler.scale(14) * 1.4 + scaler.scale(11) * 1.4 + 2;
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
            mainAxisExtent: cell + captionHeight,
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
          CoverArt(albumId: data.albumId, size: size),
          const SizedBox(height: 8),
          Text(data.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: rowTitleStyle),
          Text(tracksCount(data.count), maxLines: 1, overflow: TextOverflow.ellipsis, style: dimStyle),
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
      itemBuilder: (context, i) {
        final f = folders[i];
        return RowTile(
          leading: const CoverPlaceholder(size: 40, icon: Symbols.folder_sharp),
          title: f.name,
          subtitle: '${f.shortPath} · ${tracksCount(f.tracks.length)}',
          onTap: () => openCollection(context, title: f.name, subtitle: f.shortPath, tracks: f.tracks, albumId: null),
        );
      },
    );
  }
}
