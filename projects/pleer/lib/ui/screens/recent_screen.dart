import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/library.dart';
import '../../state/recent.dart';
import '../widgets/collection_header.dart';
import '../widgets/mini_player.dart';
import '../widgets/states.dart';
import '../widgets/track_list.dart';

/// Недавно игравшие (до 50). «Очистить» с подтверждением.
class RecentScreen extends ConsumerWidget {
  const RecentScreen({super.key});

  Future<void> _confirmClear(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Очистить недавнее?'),
        content: const Text('Треки на телефоне останутся.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Отмена')),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Очистить')),
        ],
      ),
    );
    if (ok ?? false) ref.read(recentProvider.notifier).clear();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracks = ref.watch(libraryProvider).repository.byIds(ref.watch(recentProvider));
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              children: [
                BackBar(
                  actions: [
                    if (tracks.isNotEmpty) TextButton(onPressed: () => _confirmClear(context, ref), child: const Text('Очистить')),
                  ],
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: ScreenHeader(title: 'Недавнее'),
                ),
                Expanded(
                  child: tracks.isEmpty
                      ? const EmptyState(message: 'Пока ничего не играло')
                      : TrackList(tracks: tracks),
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
