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
import '../widgets/cover_art.dart';
import '../widgets/glass_panel.dart';
import '../widgets/mini_player.dart';
import '../widgets/play_buttons.dart';
import '../widgets/states.dart';
import '../widgets/track_list.dart';
import 'playlists_view.dart';

/// Содержимое плейлиста. Кнопка «править» включает перетаскивание и удаление треков.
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
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Назад',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Symbols.arrow_back_rounded, weight: 300),
                      ),
                      Expanded(
                        child: Text(playlist?.name ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
                      ),
                      IconButton(
                        tooltip: _edit ? 'Готово' : 'Править',
                        onPressed: playlist == null ? null : () => setState(() => _edit = !_edit),
                        icon: Icon(_edit ? Symbols.check_rounded : Symbols.edit_rounded, weight: 300),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      PlaylistMosaic(tracks: tracks, size: 96),
                      const SizedBox(width: 16),
                      Expanded(child: Text('${tracksCount(tracks.length)} · ${formatDuration(sumDuration(tracks))}', style: dimStyle)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  PlayButtons(tracks: [...tracks]),
                  const SizedBox(height: 16),
                  Expanded(
                    child: GlassPanel(
                      child: tracks.isEmpty
                          ? const EmptyState(message: 'В плейлисте пусто. Добавь треки через «⋮» у трека', icon: Symbols.queue_music_rounded)
                          : _edit
                              ? _EditList(
                                  tracks: [...tracks],
                                  onReorder: (o, n) => controller.reorder(widget.playlistId, o, n),
                                  onRemove: (id) => controller.removeTrack(widget.playlistId, id),
                                )
                              : TrackList(tracks: [...tracks]),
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
}

/// Режим правки: ручки перетаскивания и «минус» у каждой строки. Строка при подъёме: масштаб 1.03, тень.
class _EditList extends StatelessWidget {
  const _EditList({required this.tracks, required this.onReorder, required this.onRemove});

  final List<Track> tracks;
  final void Function(int oldIndex, int newIndex) onReorder;
  final void Function(int trackId) onRemove;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(WolnaRadius.panel),
      child: ReorderableListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 8),
        buildDefaultDragHandles: false,
        itemCount: tracks.length,
        itemExtent: 64,
        onReorderStart: (_) => HapticFeedback.selectionClick(),
        onReorderItem: onReorder,
        proxyDecorator: (child, index, animation) => AnimatedBuilder(
          animation: animation,
          builder: (context, child) {
            final t = Curves.easeOut.transform(animation.value);
            return Transform.scale(
              scale: 1 + 0.03 * t,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Color.lerp(Colors.transparent, const Color(0xFF3A3842), t),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.4 * t), blurRadius: 24 * t, offset: Offset(0, 8 * t))],
                ),
                child: child,
              ),
            );
          },
          child: child,
        ),
        itemBuilder: (context, i) {
          final t = tracks[i];
          return SizedBox(
            key: ValueKey(t.id),
            height: 64,
            child: Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Убрать из плейлиста',
                    onPressed: () => onRemove(t.id),
                    icon: const Icon(Symbols.remove_circle_outline_rounded, weight: 300, color: WolnaColors.error),
                  ),
                  CoverArt(albumId: t.albumId, seed: t.album, size: 48),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                        Text(t.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: dimStyle),
                      ],
                    ),
                  ),
                  ReorderableDragStartListener(
                    index: i,
                    child: const SizedBox(width: 48, height: 48, child: Icon(Symbols.drag_handle_rounded, weight: 300, color: WolnaColors.textDim)),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
