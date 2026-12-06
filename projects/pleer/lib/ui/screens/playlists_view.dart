import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';
import '../../state/library.dart';
import '../../state/playlists.dart';
import '../format.dart';
import '../routes.dart';
import '../widgets/cover_art.dart';
import '../widgets/row_tile.dart';
import '../widgets/states.dart';
import 'playlist_screen.dart';

/// Вкладка «Плейлисты»: кнопка «+ Новый плейлист», ниже список. Меню — по долгому нажатию.
class PlaylistsView extends ConsumerWidget {
  const PlaylistsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(playlistsProvider);
    final repo = ref.watch(libraryProvider).repository;

    Future<void> create() async {
      final name = await promptName(context, title: 'Новый плейлист', action: 'Создать');
      if (name != null) ref.read(playlistsProvider.notifier).create(name);
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton(onPressed: create, child: const Text('+ Новый плейлист')),
          ),
        ),
        Expanded(
          child: playlists.isEmpty
              ? EmptyState(message: 'Плейлистов ещё нет', actionLabel: 'Создать', onAction: create)
              : ListView.builder(
                  itemCount: playlists.length,
                  itemBuilder: (context, i) {
                    final p = playlists[i];
                    final tracks = repo.byIds(p.trackIds);
                    return RowTile(
                      leading: PlaylistMosaic(tracks: tracks),
                      title: p.name,
                      subtitle: tracksCount(tracks.length),
                      onTap: () => pushScreen<void>(context, PlaylistScreen(playlistId: p.id)),
                      onLongPress: () => _showPlaylistMenu(context, ref, p),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// Мозаика 2x2 из обложек.
class PlaylistMosaic extends StatelessWidget {
  const PlaylistMosaic({super.key, required this.tracks, this.size = 40});

  final List<Track> tracks;
  final double size;

  @override
  Widget build(BuildContext context) {
    final cell = size / 2;
    Widget at(int i) => i < tracks.length
        ? CoverArt(albumId: tracks[i].albumId, size: cell, radius: 0)
        : SizedBox(width: cell, height: cell, child: const ColoredBox(color: WolnaColors.cover));
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(WolnaRadius.cover),
        child: SizedBox(
          width: size,
          height: size,
          child: Column(
            children: [
              Row(children: [at(0), at(1)]),
              Row(children: [at(2), at(3)]),
            ],
          ),
        ),
      ),
    );
  }
}

/// Меню плейлиста по долгому нажатию: переименовать, удалить.
Future<void> _showPlaylistMenu(BuildContext context, WidgetRef ref, Playlist playlist) {
  final controller = ref.read(playlistsProvider.notifier);
  return showAppSheet<void>(
    context,
    (sheet) => SafeArea(
      child: Material(
        color: Colors.transparent,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(playlist.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: titleStyle),
              ),
            ),
            ListTile(
              minTileHeight: 48,
              title: const Text('Переименовать'),
              onTap: () async {
                Navigator.of(sheet).pop();
                final name = await promptName(context, title: 'Переименовать', initial: playlist.name, action: 'Готово');
                if (name != null) controller.rename(playlist.id, name);
              },
            ),
            ListTile(
              minTileHeight: 48,
              title: const Text('Удалить'),
              onTap: () async {
                Navigator.of(sheet).pop();
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: Text('Удалить «${playlist.name}»?'),
                    content: const Text('Треки на телефоне останутся.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Отмена')),
                      TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Удалить')),
                    ],
                  ),
                );
                if (ok ?? false) controller.delete(playlist.id);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ),
  );
}
