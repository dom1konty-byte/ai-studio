import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../models/track.dart';
import '../../state/player.dart';
import '../routes.dart';
import '../widgets/track_tile.dart';

/// Очередь: шторка снизу на 85% высоты.
Future<void> showQueue(BuildContext context) => showAppSheet<void>(context, (_) => const QueueSheet());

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

    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      maxChildSize: 0.85,
      minChildSize: 0.5,
      expand: false,
      builder: (context, scroll) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
            child: Row(
              children: [
                Text('Дальше', style: titleStyle),
                const SizedBox(width: 12),
                Text('${_items.length}', style: dimStyle),
                const Spacer(),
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
                ? Center(child: Text('Очередь пуста', style: txt(size: 14, color: WolnaColors.textDim)))
                : ListView.builder(
                    controller: scroll,
                    itemCount: _items.length,
                    itemBuilder: (context, i) {
                      final m = _items[i];
                      final playing = i == current;
                      final row = TrackTile(
                        track: m,
                        selected: playing,
                        showMenu: false,
                        onTap: () => handler.skipToQueueItem(i),
                      );
                      if (playing) return KeyedSubtree(key: ValueKey(m.id), child: row);
                      return Dismissible(
                        key: ValueKey(m.id),
                        direction: DismissDirection.horizontal,
                        background: const _RemoveHint(Alignment.centerLeft),
                        secondaryBackground: const _RemoveHint(Alignment.centerRight),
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
    );
  }
}

/// Подсказка под строкой при свайпе: «Убрать».
class _RemoveHint extends StatelessWidget {
  const _RemoveHint(this.alignment);

  final Alignment alignment;

  @override
  Widget build(BuildContext context) => Container(
    alignment: alignment,
    padding: const EdgeInsets.symmetric(horizontal: 24),
    color: WolnaColors.bg,
    child: Text('Убрать', style: txt(size: 14, color: WolnaColors.textDim)),
  );
}
