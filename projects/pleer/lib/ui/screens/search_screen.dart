import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../data/library_repository.dart';
import '../../state/library.dart';
import '../../state/player.dart';
import '../format.dart';
import '../widgets/cover_art.dart';
import '../widgets/mini_player.dart';
import '../widgets/row_tile.dart';
import '../widgets/states.dart';
import '../widgets/track_tile.dart';
import 'collection_screen.dart';

/// Поиск: поле с автофокусом, результаты группами «ТРЕКИ / АЛЬБОМЫ / АРТИСТЫ». Задержка 200 мс.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();
  Timer? _debounce;
  String _query = '';

  void _onQuery(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 200), () {
      if (mounted) setState(() => _query = value.trim());
    });
  }

  void _clear() {
    _debounce?.cancel();
    _controller.clear();
    setState(() => _query = '');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(libraryProvider).repository;
    final currentId = ref.watch(mediaItemProvider.select((m) => m.value?.extras?['trackId'] as int?));
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 8, 16, 8),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Назад',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Symbols.arrow_back_sharp, weight: 300),
                      ),
                      Expanded(
                        child: SizedBox(
                          height: 48,
                          child: TextField(
                            controller: _controller,
                            autofocus: true,
                            onChanged: _onQuery,
                            textInputAction: TextInputAction.search,
                            style: mono(size: 15),
                            decoration: InputDecoration(
                              hintText: 'ПОИСК',
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                              suffixIcon: ValueListenableBuilder(
                                valueListenable: _controller,
                                builder: (context, value, _) => value.text.isEmpty
                                    ? const SizedBox.shrink()
                                    : IconButton(
                                        tooltip: 'Очистить',
                                        onPressed: _clear,
                                        icon: const Icon(Symbols.close_sharp, weight: 300),
                                      ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(child: _query.isEmpty ? const EmptyState(message: 'ВВЕДИ НАЗВАНИЕ') : _results(repo, currentId)),
                const MiniPlayer(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _results(LibraryRepository repo, int? currentId) {
    final result = repo.search(_query);
    if (result.isEmpty) return const EmptyState(message: 'НИЧЕГО НЕ НАЙДЕНО');
    final handler = ref.read(audioHandlerProvider);
    final rows = <Widget>[
      if (result.tracks.isNotEmpty) ...[
        const _GroupTitle('ТРЕКИ'),
        for (var i = 0; i < result.tracks.length; i++)
          TrackTile(
            track: result.tracks[i],
            selected: result.tracks[i].id == currentId,
            onTap: () => handler.playTracks(result.tracks, index: i),
          ),
      ],
      if (result.albums.isNotEmpty) ...[
        const _GroupTitle('АЛЬБОМЫ'),
        for (final a in result.albums)
          RowTile(
            leading: CoverArt(albumId: a.albumId, seed: a.name, size: 48),
            title: a.name,
            subtitle: a.artist.toUpperCase(),
            onTap: () => openCollection(context, title: a.name, subtitle: a.artist, tracks: a.tracks, albumId: a.albumId),
          ),
      ],
      if (result.artists.isNotEmpty) ...[
        const _GroupTitle('АРТИСТЫ'),
        for (final a in result.artists)
          RowTile(
            leading: CoverArt(albumId: a.tracks.first.albumId, seed: a.name, size: 48),
            title: a.name,
            subtitle: tracksCount(a.tracks.length).toUpperCase(),
            onTap: () => openCollection(
              context,
              title: a.name,
              subtitle: tracksCount(a.tracks.length).toUpperCase(),
              tracks: a.tracks,
              albumId: a.tracks.first.albumId,
            ),
          ),
      ],
    ];
    return ListView.builder(itemCount: rows.length, itemBuilder: (context, i) => rows[i]);
  }
}

class _GroupTitle extends StatelessWidget {
  const _GroupTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
    child: Text(text, style: captionStyle.copyWith(letterSpacing: 12 * 0.08)),
  );
}
