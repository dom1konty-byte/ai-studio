import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../models/collections.dart';
import '../../models/track.dart';
import '../../state/library.dart';
import '../../state/playlists.dart';
import '../format.dart';
import '../routes.dart';
import '../widgets/collection_header.dart';
import '../widgets/cover_art.dart';
import '../widgets/mini_player.dart';
import '../widgets/play_buttons.dart';
import '../widgets/states.dart';
import '../widgets/track_list.dart';
import 'playlists_view.dart';

/// Содержимое плейлиста. «Править» включает перетаскивание, удаление треков и переименование.
class PlaylistScreen extends ConsumerStatefulWidget {
  const PlaylistScreen({super.key, required this.playlistId});

  final String playlistId;

  @override
  ConsumerState<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends ConsumerState<PlaylistScreen> {
  bool _edit = false;

  @override
  Widget build(BuildContext context) {
    final playlist = ref.watch(playlistsProvider.select((l) => l.where((p) => p.id == widget.playlistId).firstOrNull));
    final repo = ref.watch(libraryProvider).repository;
    final List<Track> tracks = playlist == null ? const [] : repo.byIds(playlist.trackIds);
    final controller = ref.read(playlistsProvider.notifier);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              children: [
                BackBar(
                  actions: [
                    if (_edit && playlist != null)
                      IconButton(
                        tooltip: 'Переименовать',
                        onPressed: () async {
                          final name = await promptName(context, title: 'Переименовать', initial: playlist.name, action: 'Готово');
                          if (name != null) controller.rename(playlist.id, name);
                        },
                        icon: const Icon(Symbols.edit_sharp, size: 22, weight: 200),
                      ),
                    TextButton(
                      onPressed: playlist == null ? null : () => setState(() => _edit = !_edit),
                      child: Text(_edit ? 'Готово' : 'Править'),
                    ),
                  ],
                ),
                CollectionHeader(
                  cover: (size) => PlaylistMosaic(tracks: tracks, size: size),
                  title: playlist?.name ?? '',
                  lines: ['${tracksCount(tracks.length)} · ${formatDuration(sumDuration(tracks))}'],
                ),
                Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 8), child: PlayButtons(tracks: [...tracks])),
                Expanded(
                  child: tracks.isEmpty
                      ? const EmptyState(message: 'В плейлисте пусто. Добавь треки: долгое нажатие на трек')
                      : _edit
                          ? _EditList(
                              tracks: [...tracks],
                              onReorder: (o, n) => controller.reorder(widget.playlistId, o, n),
                              onRemove: (id) => controller.removeTrack(widget.playlistId, id),
                            )
                          : TrackList(tracks: [...tracks]),
                ),
                const MiniPlayer(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Режим правки: ручка перетаскивания справа и «минус» слева. Поднятая строка: фон surface, без тени.
class _EditList extends StatelessWidget {
  const _EditList({required this.tracks, required this.onReorder, required this.onRemove});

  final List<Track> tracks;
  final void Function(int oldIndex, int newIndex) onReorder;
  final void Function(int trackId) onRemove;

  @override
  Widget build(BuildContext context) {
    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      itemCount: tracks.length,
      onReorderStart: (_) => HapticFeedback.selectionClick(),
      onReorderItem: onReorder,
      proxyDecorator: (child, index, animation) => DecoratedBox(
        decoration: const BoxDecoration(color: WolnaColors.surface),
        child: child,
      ),
      itemBuilder: (context, i) {
        final t = tracks[i];
        return Material(
          key: ValueKey(t.id),
          color: Colors.transparent,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Убрать из плейлиста',
                  onPressed: () => onRemove(t.id),
                  icon: const Icon(Symbols.remove_sharp, size: 22, weight: 200, color: WolnaColors.textDim),
                ),
                CoverArt(albumId: t.albumId, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: rowTitleStyle),
                      const SizedBox(height: 2),
                      Text(t.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: dimStyle),
                    ],
                  ),
                ),
                ReorderableDragStartListener(
                  index: i,
                  child: const SizedBox(width: 48, height: 48, child: Icon(Symbols.drag_handle_sharp, size: 22, weight: 200, color: WolnaColors.textDim)),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
