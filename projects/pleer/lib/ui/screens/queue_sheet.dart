import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../models/track.dart';
import '../../state/player.dart';
import '../routes.dart';
import '../widgets/cover_art.dart';
import '../widgets/glass_panel.dart';

/// Очередь: шторка снизу на 85% высоты.
Future<void> showQueue(BuildContext context) => showGlassSheet<void>(context, (_) => const QueueSheet());

class QueueSheet extends ConsumerStatefulWidget {
  const QueueSheet({super.key});

  @override
  ConsumerState<QueueSheet> createState() => _QueueSheetState();
}

class _QueueSheetState extends ConsumerState<QueueSheet> {
  // Локальная копия: список меняется сразу, не ждём поток (иначе Dismissible ругается).
  late List<Track> _items = List.of(ref.read(audioHandlerProvider).tracks);

  @override
  Widget build(BuildContext context) {
    ref.listen(queueViewProvider, (_, next) {
      final q = next.value;
      if (q != null) setState(() => _items = List.of(q.tracks));
    });
    final handler = ref.read(audioHandlerProvider);
    final current = ref.watch(queueViewProvider.select((s) => s.value?.index));
    final accent = Theme.of(context).colorScheme.primary;

    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      maxChildSize: 0.85,
      minChildSize: 0.5,
      expand: false,
      builder: (context, scroll) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
        child: GlassPanel(
          blur: true,
          color: sheetColor,
          child: Column(
            children: [
              Container(
                margin: const EdgeInsets.only(top: 8),
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text('Дальше', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
                    ),
                    TextButton(
                      onPressed: _items.length > 1
                          ? () {
                              final keep = current != null && current < _items.length ? _items[current] : null;
                              setState(() => _items = [?keep]);
                              handler.clearUpcoming();
                            }
                          : null,
                      child: const Text('Очистить'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _items.isEmpty
                    ? const Center(child: Text('Очередь пуста', style: dimStyle))
                    : ReorderableListView.builder(
                        scrollController: scroll,
                        buildDefaultDragHandles: false,
                        itemCount: _items.length,
                        proxyDecorator: (child, _, _) => Material(
                          color: WolnaColors.glassSel,
                          borderRadius: BorderRadius.circular(12),
                          child: child,
                        ),
                        onReorderItem: (oldIndex, newIndex) {
                          setState(() => _items.insert(newIndex, _items.removeAt(oldIndex)));
                          handler.moveQueueItem(oldIndex, newIndex);
                        },
                        itemBuilder: (context, i) {
                          final m = _items[i];
                          final playing = i == current;
                          final row = _QueueRow(
                            key: ValueKey('row-${m.id}'),
                            item: m,
                            index: i,
                            playing: playing,
                            accent: accent,
                            onTap: () => handler.skipToQueueItem(i),
                          );
                          if (playing) return KeyedSubtree(key: ValueKey(m.id), child: row);
                          return Dismissible(
                            key: ValueKey(m.id),
                            direction: DismissDirection.endToStart,
                            background: Container(
                              alignment: Alignment.centerRight,
                              padding: const EdgeInsets.only(right: 24),
                              color: WolnaColors.error.withValues(alpha: 0.2),
                              child: const Icon(Symbols.delete_rounded, color: WolnaColors.error, weight: 300),
                            ),
                            onDismissed: (_) {
                              setState(() => _items.removeAt(i));
                              handler.removeQueueItemAt(i);
                            },
                            child: row,
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QueueRow extends StatelessWidget {
  const _QueueRow({
    super.key,
    required this.item,
    required this.index,
    required this.playing,
    required this.accent,
    required this.onTap,
  });

  final Track item;
  final int index;
  final bool playing;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: playing ? WolnaColors.glassSel : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 64,
          child: Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Row(
              children: [
                CoverArt(albumId: item.albumId, seed: item.album, size: 48),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: playing ? accent : WolnaColors.text,
                        ),
                      ),
                      Text(item.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: dimStyle),
                    ],
                  ),
                ),
                ReorderableDragStartListener(
                  index: index,
                  child: const SizedBox(
                    width: 48,
                    height: 48,
                    child: Icon(Symbols.drag_handle_rounded, weight: 300, color: WolnaColors.textDim),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
