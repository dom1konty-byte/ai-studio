import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/library.dart';
import '../../state/recent.dart';
import '../widgets/mini_player.dart';
import '../widgets/states.dart';
import '../widgets/track_list.dart';

/// Недавно игравшие (до 50). «ОЧИСТИТЬ» с подтверждением.
class RecentScreen extends ConsumerWidget {
  const RecentScreen({super.key});

  Future<void> _confirmClear(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('ОЧИСТИТЬ НЕДАВНЕЕ?'),
        content: const Text('Треки на телефоне останутся.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('ОТМЕНА')),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('ОЧИСТИТЬ')),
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
                Padding(
                  padding: const EdgeInsets.only(right: 16),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Назад',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Symbols.arrow_back_sharp, weight: 300),
                      ),
                      const Expanded(child: SizedBox.shrink()),
                      if (tracks.isNotEmpty) TextButton(onPressed: () => _confirmClear(context, ref), child: const Text('ОЧИСТИТЬ')),
                    ],
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: ScreenHeader(title: 'НЕДАВНЕЕ'),
                ),
                Expanded(
                  child: tracks.isEmpty
                      ? const EmptyState(message: 'ПОКА НИЧЕГО НЕ ИГРАЛО')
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
