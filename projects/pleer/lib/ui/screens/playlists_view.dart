import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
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

/// Вкладка «Плейлисты»: шапка с кнопкой «+ НОВЫЙ», ниже список.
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
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            children: [
              Expanded(child: Text('ПЛЕЙЛИСТЫ', style: mono(size: 13, weight: 500, letterSpacing: 13 * 0.08))),
              OutlinedButton(onPressed: create, child: const Text('+ НОВЫЙ')),
            ],
          ),
        ),
        Expanded(
          child: playlists.isEmpty
              ? EmptyState(message: 'ПЛЕЙЛИСТОВ ЕЩЁ НЕТ', actionLabel: '+ СОЗДАТЬ', onAction: create)
              : ListView.builder(
                  itemCount: playlists.length,
                  itemExtent: 64,
                  itemBuilder: (context, i) {
                    final p = playlists[i];
                    final tracks = repo.byIds(p.trackIds);
                    return RowTile(
                      leading: PlaylistMosaic(tracks: tracks),
                      title: p.name,
                      subtitle: tracksCount(tracks.length).toUpperCase(),
                      onTap: () => pushScreen<void>(context, PlaylistScreen(playlistId: p.id)),
                      trailing: _PlaylistMenu(playlist: p),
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
  const PlaylistMosaic({super.key, required this.tracks, this.size = 48});

  final List<Track> tracks;
  final double size;

  @override
  Widget build(BuildContext context) {
    final cell = size / 2;
    Widget at(int i) => i < tracks.length
        ? CoverArt(albumId: tracks[i].albumId, seed: tracks[i].album, size: cell, radius: 0, cacheWidth: 96)
        : SizedBox(width: cell, height: cell, child: const ColoredBox(color: WolnaColors.surface));
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(WolnaRadius.small),
        child: Container(
          width: size,
          height: size,
          foregroundDecoration: BoxDecoration(border: Border.all(color: WolnaColors.line)),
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

class _PlaylistMenu extends ConsumerWidget {
  const _PlaylistMenu({required this.playlist});

  final Playlist playlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PopupMenuButton<String>(
      tooltip: 'Меню плейлиста',
      icon: const Icon(Symbols.more_vert_sharp, size: 24, weight: 300, color: WolnaColors.textDim),
      onSelected: (v) async {
        final controller = ref.read(playlistsProvider.notifier);
        if (v == 'rename') {
          final name = await promptName(context, title: 'Переименовать', initial: playlist.name, action: 'Готово');
          if (name != null) controller.rename(playlist.id, name);
        } else {
          final ok = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text('УДАЛИТЬ «${playlist.name.toUpperCase()}»?'),
              content: const Text('Треки на телефоне останутся.'),
              actions: [
                TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('ОТМЕНА')),
                TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('УДАЛИТЬ')),
              ],
            ),
          );
          if (ok ?? false) controller.delete(playlist.id);
        }
      },
      itemBuilder: (context) => const [
        PopupMenuItem(value: 'rename', child: Text('ПЕРЕИМЕНОВАТЬ')),
        PopupMenuItem(value: 'delete', child: Text('УДАЛИТЬ')),
      ],
    );
  }
}
