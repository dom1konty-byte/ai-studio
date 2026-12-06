import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../models/track.dart';
import '../../state/favorites.dart';
import '../../state/player.dart';
import '../../state/playlists.dart';
import '../routes.dart';

/// Меню трека «⋮»: в плейлист, играть следующим, избранное.
Future<void> showTrackMenu(BuildContext context, Track track) {
  return showAppSheet<void>(context, (sheet) => _TrackMenu(track: track, parent: context));
}

class _TrackMenu extends ConsumerWidget {
  const _TrackMenu({required this.track, required this.parent});

  final Track track;
  final BuildContext parent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fav = ref.watch(favoritesProvider).contains(track.id);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Material(
          color: Colors.transparent,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: mono(size: 15, weight: 500)),
                ),
              ),
              _item(Symbols.playlist_add_sharp, 'ДОБАВИТЬ В ПЛЕЙЛИСТ', () {
                Navigator.of(context).pop();
                if (parent.mounted) showPlaylistPicker(parent, track);
              }),
              _item(Symbols.queue_play_next_sharp, 'ИГРАТЬ СЛЕДУЮЩИМ', () {
                Navigator.of(context).pop();
                ref.read(audioHandlerProvider).playNext(track);
                if (parent.mounted) showInfo(parent, 'Будет следующим');
              }),
              _item(Symbols.favorite_sharp, fav ? 'УБРАТЬ ИЗ ИЗБРАННОГО' : 'В ИЗБРАННОЕ', () {
                ref.read(favoritesProvider.notifier).toggle(track.id);
                Navigator.of(context).pop();
              }, fill: fav),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Widget _item(IconData icon, String label, VoidCallback onTap, {bool fill = false}) => ListTile(
        minTileHeight: 48,
        leading: Icon(icon, weight: 300, fill: fill ? 1 : 0),
        title: Text(label),
        onTap: onTap,
      );
}

/// Выбор плейлиста для трека (или создание нового).
Future<void> showPlaylistPicker(BuildContext context, Track track) {
  return showAppSheet<void>(context, (sheet) => _PlaylistPicker(track: track, parent: context));
}

class _PlaylistPicker extends ConsumerWidget {
  const _PlaylistPicker({required this.track, required this.parent});

  final Track track;
  final BuildContext parent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(playlistsProvider);
    final controller = ref.read(playlistsProvider.notifier);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Material(
          color: Colors.transparent,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text('ДОБАВИТЬ В ПЛЕЙЛИСТ', style: mono(size: 13, weight: 500, letterSpacing: 13 * 0.08, color: WolnaColors.textDim)),
                  ),
                ),
                ListTile(
                  minTileHeight: 48,
                  leading: const Icon(Symbols.add_sharp, weight: 300),
                  title: const Text('НОВЫЙ ПЛЕЙЛИСТ'),
                  onTap: () async {
                    Navigator.of(context).pop();
                    final name = await promptName(parent, title: 'НОВЫЙ ПЛЕЙЛИСТ', action: 'Создать');
                    if (name == null) return;
                    final p = controller.create(name);
                    controller.addTrack(p.id, track.id);
                    if (parent.mounted) showInfo(parent, 'Добавлено в «${p.name}»');
                  },
                ),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: playlists.length,
                    itemBuilder: (context, i) {
                      final p = playlists[i];
                      return ListTile(
                        minTileHeight: 48,
                        leading: const Icon(Symbols.queue_music_sharp, weight: 300),
                        title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                        onTap: () {
                          final added = controller.addTrack(p.id, track.id);
                          Navigator.of(context).pop();
                          if (parent.mounted) showInfo(parent, added ? 'Добавлено в «${p.name}»' : 'Уже есть в «${p.name}»');
                        },
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
