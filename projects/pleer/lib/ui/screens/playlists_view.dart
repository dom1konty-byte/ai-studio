import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';
import '../../state/library.dart';
import '../../state/playlists.dart';
import '../../state/recent.dart';
import '../format.dart';
import '../routes.dart';
import '../widgets/cover_art.dart';
import '../widgets/glass_panel.dart';
import '../widgets/row_tile.dart';
import '../widgets/states.dart';
import 'playlist_screen.dart';
import 'recent_screen.dart';

/// Вкладка «Плейлисты»: первая строка «Недавнее», дальше плейлисты, кнопка «Новый».
class PlaylistsView extends ConsumerWidget {
  const PlaylistsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(playlistsProvider);
    final repo = ref.watch(libraryProvider).repository;
    final recentCount = repo.byIds(ref.watch(recentProvider)).length;

    return GlassPanel(
      child: Stack(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(WolnaRadius.panel),
            child: Column(
              children: [
                const SizedBox(height: 8),
                RowTile(
                  leading: const SizedBox(width: 48, height: 48, child: Icon(Symbols.history_rounded, size: 28, weight: 300, color: WolnaColors.textDim)),
                  title: 'Недавнее',
                  subtitle: tracksCount(recentCount),
                  onTap: () => pushScreen<void>(context, const RecentScreen()),
                ),
                Expanded(
                  child: playlists.isEmpty
                      ? const EmptyState(message: 'Плейлистов пока нет', icon: Symbols.queue_music_rounded)
                      : ListView.builder(
                          padding: const EdgeInsets.only(bottom: 80),
                          itemCount: playlists.length,
                          itemExtent: 64,
                          itemBuilder: (context, i) {
                            final p = playlists[i];
                            final tracks = repo.byIds(p.trackIds);
                            return RowTile(
                              leading: PlaylistMosaic(tracks: tracks),
                              title: p.name,
                              subtitle: tracksCount(tracks.length),
                              onTap: () => pushScreen<void>(context, PlaylistScreen(playlistId: p.id)),
                              trailing: _PlaylistMenu(playlist: p),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          Positioned(
            right: 12,
            bottom: 12,
            child: GlassPanel(
              blur: false,
              radius: 24,
              color: WolnaColors.glassSel,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () async {
                    final name = await promptName(context, title: 'Новый плейлист', action: 'Создать');
                    if (name != null) ref.read(playlistsProvider.notifier).create(name);
                  },
                  child: const SizedBox(
                    height: 48,
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 20),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Symbols.add_rounded, weight: 300),
                          SizedBox(width: 8),
                          Text('Новый', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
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

/// Мозаика 2x2 из обложек (48dp).
class PlaylistMosaic extends StatelessWidget {
  const PlaylistMosaic({super.key, required this.tracks, this.size = 48});

  final List<Track> tracks;
  final double size;

  @override
  Widget build(BuildContext context) {
    final cell = size / 2;
    Widget at(int i) => i < tracks.length
        ? CoverArt(albumId: tracks[i].albumId, seed: tracks[i].album, size: cell, radius: 0, cacheWidth: 96)
        : SizedBox(width: cell, height: cell, child: ColoredBox(color: Colors.white.withValues(alpha: 0.06)));
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size / 4),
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

class _PlaylistMenu extends ConsumerWidget {
  const _PlaylistMenu({required this.playlist});

  final Playlist playlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PopupMenuButton<String>(
      tooltip: 'Меню плейлиста',
      icon: const Icon(Symbols.more_vert_rounded, size: 22, weight: 300, color: WolnaColors.textDim),
      onSelected: (v) async {
        final controller = ref.read(playlistsProvider.notifier);
        if (v == 'rename') {
          final name = await promptName(context, title: 'Переименовать', initial: playlist.name, action: 'Готово');
          if (name != null) controller.rename(playlist.id, name);
        } else {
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
        }
      },
      itemBuilder: (context) => const [
        PopupMenuItem(value: 'rename', child: Text('Переименовать')),
        PopupMenuItem(value: 'delete', child: Text('Удалить')),
      ],
    );
  }
}
